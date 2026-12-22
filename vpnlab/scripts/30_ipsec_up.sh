#!/usr/bin/env bash
# Bring up Site-to-Site IPsec tunnel using strongSwan (swanctl/VICI) + Linux XFRM
# Supports --core and --nat topologies automatically via $STATE_FILE.
# Usage:
#   sudo ./30_ipsec_up.sh [--profile esp-aes|esp-chacha20|ah] [--no-mobike] [--no-init-ping]
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root
require_cmds ip swanctl tcpdump ping

PROFILE="esp-aes"
NO_MOBIKE=0
NO_INIT_PING=0

while [ $# -gt 0 ]; do
  case "$1" in
    --profile)
      shift
      PROFILE="${1:-}"
      ;;
    --no-mobike)    NO_MOBIKE=1 ;;
    --no-init-ping) NO_INIT_PING=1 ;;
    -h|--help)
      echo "Usage: sudo $0 [--profile esp-aes|esp-chacha20|ah] [--no-mobike] [--no-init-ping]"
      exit 0
      ;;
    *)
      echo "[ERROR] Unknown argument: $1" >&2
      exit 1
      ;;
  esac
  shift
done

case "$PROFILE" in
  esp-aes)
    IKE_PROPOSAL="aes128gcm16-prfsha256-ecp256"
    CHILD_PROP_LINE="esp_proposals = aes128gcm16-ecp256"
    ;;
  esp-chacha20)
    IKE_PROPOSAL="chacha20poly1305-prfsha256-ecp256"
    CHILD_PROP_LINE="esp_proposals = chacha20poly1305-ecp256"
    ;;
  ah)
    IKE_PROPOSAL="aes128gcm16-prfsha256-ecp256"
    CHILD_PROP_LINE="ah_proposals = sha256-ecp256"
    ;;
  *)
    echo "[ERROR] Unsupported --profile '$PROFILE' (expected: esp-aes, esp-chacha20, ah)" >&2
    exit 1
    ;;
esac

"$SCRIPT_DIR/21_wg_down.sh"    >/dev/null 2>&1 || true
"$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null 2>&1 || true
"$SCRIPT_DIR/10_baseline.sh" off >/dev/null 2>&1 || true

CHARON=""
for p in /usr/lib/ipsec/charon /usr/libexec/ipsec/charon; do
  if [ -x "$p" ]; then
    CHARON="$p"
    break
  fi
done
if [ -z "$CHARON" ]; then
  echo "[ERROR] strongSwan charon binary not found. Install: sudo apt install -y strongswan strongswan-swanctl" >&2
  exit 1
fi

# Put charon & swanctl AppArmor profiles in complain mode so lab configs outside /etc work
if command -v aa-complain >/dev/null 2>&1; then
  aa-complain "$CHARON"         >/dev/null 2>&1 || true
  aa-complain /usr/sbin/swanctl >/dev/null 2>&1 || true
fi

ensure_dirs
mkdir -p "$CONF_DIR/ipsec/gwA" "$CONF_DIR/ipsec/gwB"
[ -s "$CONF_DIR/ipsec/psk" ] || (umask 077; head -c 32 /dev/urandom | base64 > "$CONF_DIR/ipsec/psk")
PSK="$(cat "$CONF_DIR/ipsec/psk")"

MODE="$(get_topo_mode)"
if [ "$MODE" = "nat" ]; then
  GWA_LOCAL_ADDR="$GWA_WAN_NAT"
  GWB_REMOTE_ADDR="%any"
else
  GWA_LOCAL_ADDR="$GWA_WAN_CORE"
  GWB_REMOTE_ADDR="$GWA_WAN_CORE"
fi

MOBIKE_LINE="mobike = yes"
if [ "$NO_MOBIKE" -eq 1 ]; then
  MOBIKE_LINE="mobike = no"
fi

write_swanctl() {
  local gw=$1 local_wan=$2 remote_wan=$3 local_id=$4 remote_id=$5 local_ts=$6 remote_ts=$7
  (
    umask 077
    cat > "$CONF_DIR/ipsec/$gw/swanctl.conf" <<EOF
connections {
  site-to-site {
    version = 2
    $MOBIKE_LINE
    local_addrs  = $local_wan
    remote_addrs = $remote_wan
    proposals    = $IKE_PROPOSAL
    local {
      auth = psk
      id   = $local_id
    }
    remote {
      auth = psk
      id   = $remote_id
    }
    children {
      lan-to-lan {
        mode      = tunnel
        local_ts  = $local_ts
        remote_ts = $remote_ts
        $CHILD_PROP_LINE
        start_action = trap
      }
    }
  }
}

secrets {
  ike-lab {
    id-a   = gwA.lab
    id-b   = gwB.lab
    secret = "$PSK"
  }
}
EOF
  )
}

write_swanctl gwA "$GWA_LOCAL_ADDR" "$GWB_WAN"        gwA.lab gwB.lab "$LAN_A" "$LAN_B"
write_swanctl gwB "$GWB_WAN"        "$GWB_REMOTE_ADDR" gwB.lab gwA.lab "$LAN_B" "$LAN_A"

start_charon() {
  local gw=$1
  local rundir="$RUN_BASE-$gw"
  mkdir -p "$rundir"
  rm -f "$rundir"/charon.*

  cat > "$CONF_DIR/ipsec/$gw/strongswan.conf" <<EOF
charon {
  load_modular = yes
  plugins {
    include /etc/strongswan.d/charon/*.conf
  }
  filelog {
    vpnlab {
      path = $LOG_DIR/charon-$gw.log
      time_format = %T
      append = no
      default = 1
      ike = 2
      flush_line = yes
    }
  }
}
EOF

  STRONGSWAN_CONF="$CONF_DIR/ipsec/$gw/strongswan.conf" \
    setsid ip netns exec "$gw" sh -c "mount --bind '$rundir' /run && exec '$CHARON'" \
    >"$LOG_DIR/charon-$gw.out" 2>&1 </dev/null &

  local i
  for i in $(seq 1 50); do
    if [ -S "$rundir/charon.vici" ]; then
      return 0
    fi
    sleep 0.2
  done

  echo "[ERROR] charon ($gw) failed to create VICI socket." >&2
  tail -n 30 "$LOG_DIR/charon-$gw.log" "$LOG_DIR/charon-$gw.out" 2>/dev/null >&2 || true
  exit 1
}

start_charon gwA
start_charon gwB

swan gwA --load-all --file "$CONF_DIR/ipsec/gwA/swanctl.conf" >/dev/null
swan gwB --load-all --file "$CONF_DIR/ipsec/gwB/swanctl.conf" >/dev/null

if [ "$NO_INIT_PING" -eq 0 ]; then
  cap_start gwA gA-wan "$CAP_DIR/ipsec_handshake.pcap" "udp port 500 or udp port 4500 or esp or ah"
  swan gwA --initiate --child lan-to-lan
  ip netns exec hostA ping -c 3 -W 2 "$HOSTB_IP"
  cap_stop

  echo
  echo "=== IPsec SAs on gwA (profile=$PROFILE, mode=$MODE) ==="
  swan gwA --list-sas
  echo
  echo "=== SPD (ip xfrm policy) on gwA ==="
  ip -n gwA xfrm policy
  echo
  echo "=== SAD (ip xfrm state) on gwA ==="
  ip -n gwA xfrm state
else
  echo "IPsec charon & configs loaded (profile=$PROFILE, mode=$MODE, initiation deferred via --no-init-ping)"
fi
