#!/usr/bin/env bash
# Bring up Site-to-Site WireGuard tunnel between gwA and gwB
# Supports both --core and --nat topologies automatically via $STATE_FILE.
# Usage: sudo ./20_wg_up.sh [--no-init-ping]
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root
require_cmds ip wg wg-quick tcpdump ping

NO_INIT_PING=0
while [ $# -gt 0 ]; do
  case "$1" in
    --no-init-ping) NO_INIT_PING=1 ;;
    -h|--help)
      echo "Usage: sudo $0 [--no-init-ping]"
      exit 0
      ;;
    *)
      echo "[ERROR] Unknown argument: $1" >&2
      exit 1
      ;;
  esac
  shift
done

"$SCRIPT_DIR/21_wg_down.sh"    >/dev/null 2>&1 || true
"$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null 2>&1 || true
"$SCRIPT_DIR/10_baseline.sh" off >/dev/null 2>&1 || true
ensure_dirs
mkdir -p "$CONF_DIR/wg/gwA" "$CONF_DIR/wg/gwB"

MODE="$(get_topo_mode)"

(
  umask 077
  for gw in gwA gwB; do
    [ -s "$CONF_DIR/wg/$gw.key" ] || wg genkey > "$CONF_DIR/wg/$gw.key"
    wg pubkey < "$CONF_DIR/wg/$gw.key" > "$CONF_DIR/wg/$gw.pub"
  done

  # gwA config
  {
    echo "[Interface]"
    echo "PrivateKey = $(cat "$CONF_DIR/wg/gwA.key")"
    echo "Address    = $WG_TUN_A/30"
    echo "ListenPort = 51820"
    echo ""
    echo "[Peer]"
    echo "PublicKey  = $(cat "$CONF_DIR/wg/gwB.pub")"
    echo "Endpoint   = $GWB_WAN:51820"
    echo "AllowedIPs = $LAN_B, $WG_TUN_B/32"
    if [ "$MODE" = "nat" ]; then
      echo "PersistentKeepalive = 25"
    fi
  } > "$CONF_DIR/wg/gwA/wg0.conf"

  # gwB config (in NAT mode, omit Endpoint so gwB dynamically learns gwA's NATed IP:Port)
  {
    echo "[Interface]"
    echo "PrivateKey = $(cat "$CONF_DIR/wg/gwB.key")"
    echo "Address    = $WG_TUN_B/30"
    echo "ListenPort = 51820"
    echo ""
    echo "[Peer]"
    echo "PublicKey  = $(cat "$CONF_DIR/wg/gwA.pub")"
    if [ "$MODE" = "core" ]; then
      echo "Endpoint   = $GWA_WAN_CORE:51820"
    fi
    echo "AllowedIPs = $LAN_A, $WG_TUN_A/32"
  } > "$CONF_DIR/wg/gwB/wg0.conf"
)

# Bring up responder gwB first so gwA's initial handshake/keepalive (NAT mode) succeeds immediately
for gw in gwB gwA; do
  ip netns exec "$gw" wg-quick up "$CONF_DIR/wg/$gw/wg0.conf" >/dev/null
done

if [ "$NO_INIT_PING" -eq 0 ]; then
  cap_start gwA gA-wan "$CAP_DIR/wg_handshake.pcap" udp port 51820
  ip netns exec hostA ping -c 3 -W 2 "$HOSTB_IP"
  cap_stop
  echo
  echo "=== WireGuard status on gwA (mode=$MODE) ==="
  ip netns exec gwA wg show
else
  echo "WireGuard interfaces UP (mode=$MODE, handshake deferred via --no-init-ping)"
fi
