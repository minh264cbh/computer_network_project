#!/usr/bin/env bash
# Setup isolated VPN lab topology using Linux Network Namespaces
# Usage:
#   sudo ./00_setup.sh          (Core 5-ns topology: hostA - gwA - inet - gwB - hostB)
#   sudo ./00_setup.sh --nat    (NAT  6-ns topology: hostA - gwA - natA - inet - gwB - hostB)
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root
require_cmds ip ping sysctl

MODE="core"
while [ $# -gt 0 ]; do
  case "$1" in
    --core) MODE="core" ;;
    --nat)  MODE="nat" ;;
    -h|--help)
      echo "Usage: sudo $0 [--core|--nat]"
      exit 0
      ;;
    *)
      echo "[ERROR] Unknown argument: $1" >&2
      exit 1
      ;;
  esac
  shift
done

if [ "$MODE" = "nat" ]; then
  require_cmds iptables
fi

"$SCRIPT_DIR/99_cleanup.sh" >/dev/null 2>&1 || true
ensure_dirs

if [ "$MODE" = "nat" ]; then
  NS_TO_CREATE="$ALL_NS_LIST"
else
  NS_TO_CREATE="$CORE_NS_LIST"
fi

# 1) Create namespaces & baseline sysctls
for ns in $NS_TO_CREATE; do
  ip netns add "$ns"
  ip -n "$ns" link set lo up
  ip netns exec "$ns" sysctl -qw \
    net.ipv4.conf.all.rp_filter=0 \
    net.ipv4.conf.default.rp_filter=0 \
    net.ipv6.conf.all.disable_ipv6=1 \
    net.ipv6.conf.default.disable_ipv6=1
done

# 2) Create veth pairs & assign IPs
ip link add hA-eth0 netns hostA type veth peer name gA-lan netns gwA
ip link add gB-wan  netns gwB   type veth peer name i-b    netns inet
ip link add hB-eth0 netns hostB type veth peer name gB-lan netns gwB

ip -n hostA addr add "$HOSTA_IP/24" dev hA-eth0
ip -n gwA   addr add "$GWA_LAN/24"  dev gA-lan
ip -n inet  addr add "$INET_B/24"   dev i-b
ip -n gwB   addr add "$GWB_WAN/24"  dev gB-wan
ip -n gwB   addr add "$GWB_LAN/24"  dev gB-lan
ip -n hostB addr add "$HOSTB_IP/24" dev hB-eth0

if [ "$MODE" = "core" ]; then
  ip link add gA-wan netns gwA type veth peer name i-a netns inet
  ip -n gwA  addr add "$GWA_WAN_CORE/24" dev gA-wan
  ip -n inet addr add "$INET_A/24"       dev i-a

  ip -n gwA  link set gA-wan up
  ip -n inet link set i-a up

  ip -n gwA route add default via "$INET_A"
else
  ip link add gA-wan netns gwA  type veth peer name nA-in  netns natA
  ip link add nA-out netns natA type veth peer name i-a    netns inet

  ip -n gwA  addr add "$GWA_WAN_NAT/24" dev gA-wan
  ip -n natA addr add "$NATA_IN/24"     dev nA-in
  ip -n natA addr add "$NATA_OUT/24"    dev nA-out
  ip -n inet addr add "$INET_A/24"      dev i-a

  ip -n gwA  link set gA-wan up
  ip -n natA link set nA-in up
  ip -n natA link set nA-out up
  ip -n inet link set i-a up

  ip -n gwA  route add default via "$NATA_IN"
  ip -n natA route add default via "$INET_A"
  ip netns exec natA sysctl -qw net.ipv4.ip_forward=1
  ip netns exec natA iptables -t nat -A POSTROUTING -o nA-out -j MASQUERADE
fi

# 3) Bring remaining links up
ip -n hostA link set hA-eth0 up
ip -n gwA   link set gA-lan up
ip -n inet  link set i-b up
ip -n gwB   link set gB-wan up
ip -n gwB   link set gB-lan up
ip -n hostB link set hB-eth0 up

# 4) Default routes & forwarding
ip -n hostA route add default via "$GWA_LAN"
ip -n hostB route add default via "$GWB_LAN"
ip -n gwB   route add default via "$INET_B"
for ns in gwA inet gwB; do
  ip netns exec "$ns" sysctl -qw net.ipv4.ip_forward=1
done

# 5) Optional manual WAN delay: DELAY_MS=20 sudo -E ./00_setup.sh
if [ -n "${DELAY_MS:-}" ]; then
  ip netns exec inet tc qdisc replace dev i-a root netem delay "${DELAY_MS}ms" limit 2000
  ip netns exec inet tc qdisc replace dev i-b root netem delay "${DELAY_MS}ms" limit 2000
fi

echo "$MODE" > "$STATE_FILE"

# 6) Self-check verification
echo "=== Topology ready (mode=$MODE) ==="
echo "[Check 1] gwA -> gwB ($GWB_WAN): must SUCCEED"
ip netns exec gwA ping -c 2 -W 1 "$GWB_WAN" >/dev/null
echo "  PASS: gwA reached gwB"

if [ "$MODE" = "core" ]; then
  echo "[Check 2] hostA -> hostB ($HOSTB_IP, no VPN): must FAIL"
  if ip netns exec hostA ping -c 2 -W 1 "$HOSTB_IP" >/dev/null 2>&1; then
    echo "  [FAIL] Unexpected: hostA reached hostB without VPN!" >&2
    exit 1
  else
    echo "  PASS: hostA cannot reach hostB (inet has no private 10.x routes)"
  fi
else
  echo "[Check 2] inet -> gwA private WAN ($GWA_WAN_NAT): must FAIL"
  if ip netns exec inet ping -c 2 -W 1 "$GWA_WAN_NAT" >/dev/null 2>&1; then
    echo "  [FAIL] Unexpected: inet reached private subnet behind natA!" >&2
    exit 1
  else
    echo "  PASS: inet cannot reach 192.168.100.2 directly (behind NAT)"
  fi
fi
