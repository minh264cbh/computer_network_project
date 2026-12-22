#!/usr/bin/env bash
# Shared variables and helper functions for VPN Lab (WireGuard vs. IPsec)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(dirname "$SCRIPT_DIR")"
CONF_DIR="$LAB_DIR/conf"
CAP_DIR="$LAB_DIR/captures"
RES_DIR="$LAB_DIR/results"
LOG_DIR="$LAB_DIR/logs"

RUN_BASE=/run/vpnlab
STATE_FILE="$RUN_BASE/topology.mode"

ALL_NS_LIST="hostA gwA natA inet gwB hostB"
CORE_NS_LIST="hostA gwA inet gwB hostB"

# IP Plan (Core & NAT)
LAN_A="10.1.0.0/24"
HOSTA_IP="10.1.0.2"
GWA_LAN="10.1.0.1"

LAN_B="10.2.0.0/24"
HOSTB_IP="10.2.0.2"
GWB_LAN="10.2.0.1"

GWA_WAN_CORE="203.0.113.1"
GWA_WAN_ALT="203.0.113.2"
INET_A="203.0.113.254"

NAT_SUBNET="192.168.100.0/24"
GWA_WAN_NAT="192.168.100.2"
NATA_IN="192.168.100.1"
NATA_OUT="203.0.113.1"

GWB_WAN="198.51.100.1"
INET_B="198.51.100.254"

# Backward-compatible alias for Core WAN IP of gwA
GWA_WAN="$GWA_WAN_CORE"

WG_TUN_A="10.255.0.1"
WG_TUN_B="10.255.0.2"

CAP_PIDS=()

need_root() {
  if [ "$(id -u)" -ne 0 ]; then
    echo "[ERROR] Please run this script with sudo / root privileges." >&2
    exit 1
  fi
}

require_cmds() {
  local missing=()
  local c
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || missing+=("$c")
  done
  if [ ${#missing[@]} -gt 0 ]; then
    echo "[ERROR] Missing required command(s): ${missing[*]}" >&2
    echo "        Install on Ubuntu: sudo apt install -y iproute2 iputils-ping iptables conntrack tcpdump tshark iperf3 wireguard-tools strongswan strongswan-swanctl apparmor-utils python3 python3-matplotlib" >&2
    exit 1
  fi
}

ns_exists() {
  ip netns list 2>/dev/null | awk '{print $1}' | grep -qx "$1"
}

get_topo_mode() {
  if [ -f "$STATE_FILE" ]; then
    cat "$STATE_FILE"
  else
    echo "core"
  fi
}

ensure_dirs() {
  mkdir -p "$CONF_DIR" "$CAP_DIR" "$RES_DIR" "$LOG_DIR" "$RUN_BASE"
}

# cap_start <netns> <interface> <file.pcap> [tcpdump BPF filter...]
cap_start() {
  local ns=$1 ifc=$2 file=$3
  shift 3
  mkdir -p "$(dirname "$file")"
  ip netns exec "$ns" tcpdump -Z root -n -U -i "$ifc" -w "$file" "$@" >/dev/null 2>&1 &
  CAP_PIDS+=($!)
  sleep 0.8
}

cap_stop() {
  sleep 0.8
  if [ ${#CAP_PIDS[@]} -gt 0 ]; then
    kill "${CAP_PIDS[@]}" 2>/dev/null || true
    wait "${CAP_PIDS[@]}" 2>/dev/null || true
  fi
  CAP_PIDS=()
  chmod a+r "$CAP_DIR"/*.pcap 2>/dev/null || true
}

# swan <gwA|gwB> <swanctl args...>
swan() {
  local gw=$1 rc=0
  shift
  swanctl "$@" --uri "unix://$RUN_BASE-$gw/charon.vici" 2>&1 \
    | { grep -Ev "^plugin '.*' failed to load|^opening directory '.*' failed" || true; }
  rc=${PIPESTATUS[0]}
  return "$rc"
}

clear_wan_qdisc() {
  if ns_exists inet; then
    ip netns exec inet tc qdisc del dev i-a root 2>/dev/null || true
    ip netns exec inet tc qdisc del dev i-b root 2>/dev/null || true
  fi
}

stop_hostb_iperf() {
  if ns_exists hostB; then
    local p
    for p in $(ip netns pids hostB 2>/dev/null || true); do
      if [ -r "/proc/$p/comm" ] && grep -qx "iperf3" "/proc/$p/comm" 2>/dev/null; then
        kill "$p" 2>/dev/null || true
      fi
    done
  fi
}

start_hostb_iperf() {
  stop_hostb_iperf
  ip netns exec hostB iperf3 -s -D
  sleep 0.6
}
