#!/usr/bin/env bash
# EXP-3: Dynamic NAT / PAT Traversal (6-ns Topology with natA MASQUERADE)
# Tests:
#   3A: WireGuard behind NAT (UDP 51820, dynamic endpoint learning, +0B extra overhead)
#   3B: IPsec ESP behind NAT (auto NAT-T RFC 3948 -> UDP 4500 espinudp, +8B extra overhead)
#   3C: IPsec AH behind NAT  (expected FAIL: NAT mutates outer IP header covered by AH ICV)
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root
require_cmds ip iptables conntrack tcpdump tshark ping wg swanctl python3

ensure_dirs
REPORT="$RES_DIR/nat_report.txt"
CSV="$RES_DIR/nat_summary.csv"
: > "$REPORT"
echo "case_name,vpn,nat_active,transport_proto,dst_port,ping_success,inner_ip_len,outer_ip_len,overhead_bytes,conntrack_entries" > "$CSV"

get_max_iplen() {
  local pcap=$1 filter=$2
  python3 - "$pcap" "$filter" <<'PYEOF'
import subprocess, sys
res = subprocess.run(
    ["tshark", "-r", sys.argv[1], "-Y", sys.argv[2], "-T", "fields", "-e", "ip.len"],
    capture_output=True, text=True, check=False
)
vals = [int(x.strip()) for x in res.stdout.splitlines() if x.strip().isdigit()]
print(max(vals) if vals else 0)
PYEOF
}

echo "=== [EXP-3] Setting up 6-ns NAT Topology ==="
"$SCRIPT_DIR/00_setup.sh" --nat

# ------------------------------------------------------------------
# Case 3A: WireGuard behind NAT
# ------------------------------------------------------------------
echo "=== [EXP-3A] WireGuard behind Dynamic NAT/PAT ==="
ip netns exec natA conntrack -F >/dev/null 2>&1 || true

# Start capture BEFORE bringing up wg0 so handshake + data packets on nA-out are captured
cap_start natA nA-out "$CAP_DIR/nat_wg.pcap" "udp port 51820"
"$SCRIPT_DIR/20_wg_up.sh" --no-init-ping
sleep 0.5

WG_PING_OUT=""
if WG_PING_OUT="$(ip netns exec hostA ping -c 4 -W 2 -s 996 "$HOSTB_IP" 2>&1)"; then
  WG_OK="yes"
else
  WG_OK="no"
fi
cap_stop

WG_CT="$(ip netns exec natA conntrack -L 2>/dev/null || true)"
WG_CT_N="$(printf '%s\n' "$WG_CT" | grep -c 'udp' || true)"
WG_OUTER="$(get_max_iplen "$CAP_DIR/nat_wg.pcap" "wg.type == 4 && ip.len > 500")"
if [ "$WG_OUTER" -eq 0 ]; then
  WG_OUTER="$(get_max_iplen "$CAP_DIR/nat_wg.pcap" "udp.port == 51820 && ip.len > 500")"
fi
WG_OVH=$(( WG_OUTER > 0 ? WG_OUTER - 1024 : 0 ))
echo "3A_wg_nat,wg,yes,udp,51820,$WG_OK,1024,$WG_OUTER,$WG_OVH,$WG_CT_N" >> "$CSV"

{
  echo "======================================================================"
  echo "[EXP-3A] WIREGUARD OVER DYNAMIC NAT/PAT"
  echo "======================================================================"
  echo "Ping (1024B inner): $WG_OK | Outer IP len: ${WG_OUTER}B | Overhead: +${WG_OVH}B (expected +60B)"
  echo "--- hostA ping -c 4 -W 2 -s 996 $HOSTB_IP ---"
  printf '%s\n' "$WG_PING_OUT"
  echo "--- natA conntrack table (Inside IP:Port <-> Outside IP:Port) ---"
  printf '%s\n' "$WG_CT"
  echo "--- gwB wg show (dynamically learned NATed endpoint of gwA) ---"
  ip netns exec gwB wg show
  echo ""
} >> "$REPORT"
"$SCRIPT_DIR/21_wg_down.sh" >/dev/null

# ------------------------------------------------------------------
# Case 3B: IPsec ESP behind NAT (auto NAT-T UDP 4500)
# ------------------------------------------------------------------
echo "=== [EXP-3B] IPsec ESP behind NAT (auto NAT-T RFC 3948) ==="
ip netns exec natA conntrack -F >/dev/null 2>&1 || true
"$SCRIPT_DIR/30_ipsec_up.sh" --profile esp-aes --no-init-ping

cap_start natA nA-out "$CAP_DIR/nat_ipsec_natt.pcap" "udp port 500 or udp port 4500 or esp"
swan gwA --initiate --child lan-to-lan >/dev/null 2>&1 || true
if ip netns exec hostA ping -c 3 -W 2 -s 996 "$HOSTB_IP" >/dev/null 2>&1; then
  NATT_OK="yes"
else
  NATT_OK="no"
fi
cap_stop

NATT_CT="$(ip netns exec natA conntrack -L 2>/dev/null || true)"
NATT_CT_N="$(printf '%s\n' "$NATT_CT" | grep -c 'udp' || true)"
NATT_OUTER="$(get_max_iplen "$CAP_DIR/nat_ipsec_natt.pcap" "udp.port == 4500 && ip.len > 500")"
NATT_OVH=$(( NATT_OUTER > 0 ? NATT_OUTER - 1024 : 0 ))
echo "3B_ipsec_natt,ipsec-esp,yes,udp-espinudp,4500,$NATT_OK,1024,$NATT_OUTER,$NATT_OVH,$NATT_CT_N" >> "$CSV"

{
  echo "======================================================================"
  echo "[EXP-3B] IPSEC ESP OVER DYNAMIC NAT/PAT (NAT-T UDP 4500)"
  echo "======================================================================"
  echo "Ping (1024B inner): $NATT_OK | Outer IP len: ${NATT_OUTER}B | Overhead: +${NATT_OVH}B (expected +64B = +56B ESP + 8B UDP)"
  echo "--- natA conntrack table (UDP 500 -> UDP 4500) ---"
  printf '%s\n' "$NATT_CT"
  echo "--- gwA ip xfrm state (note: encap espinudp 4500) ---"
  ip -n gwA xfrm state
  echo "--- gwA swanctl --list-sas ---"
  swan gwA --list-sas
  echo ""
} >> "$REPORT"
"$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null

# ------------------------------------------------------------------
# Case 3C: IPsec AH behind NAT (expected FAIL)
# ------------------------------------------------------------------
echo "=== [EXP-3C] IPsec AH behind NAT (expected FAIL) ==="
ip netns exec natA conntrack -F >/dev/null 2>&1 || true
"$SCRIPT_DIR/30_ipsec_up.sh" --profile ah --no-init-ping

cap_start natA nA-out "$CAP_DIR/nat_ipsec_ah.pcap" "udp port 500 or udp port 4500 or ah"
swan gwA --initiate --child lan-to-lan >/dev/null 2>&1 || true
if ip netns exec hostA ping -c 3 -W 1 -s 56 "$HOSTB_IP" >/dev/null 2>&1; then
  AH_OK="yes"
else
  AH_OK="no"
fi
cap_stop

AH_CT="$(ip netns exec natA conntrack -L 2>/dev/null || true)"
AH_CT_N="$(printf '%s\n' "$AH_CT" | grep -cE 'udp|ah' || true)"
echo "3C_ipsec_ah,ipsec-ah,yes,ah-proto-51,0,$AH_OK,84,0,0,$AH_CT_N" >> "$CSV"

{
  echo "======================================================================"
  echo "[EXP-3C] IPSEC AH OVER DYNAMIC NAT/PAT (EXPECTED FAILURE)"
  echo "======================================================================"
  echo "Ping: $AH_OK (expected: no — AH ICV covers outer IP header, broken by NAT)"
  echo "--- natA conntrack table ---"
  printf '%s\n' "$AH_CT"
  echo "--- gwB xfrm state stats ---"
  ip -n gwB -s xfrm state 2>/dev/null || true
  echo "--- charon-gwB.log (last 20 lines) ---"
  tail -n 20 "$LOG_DIR/charon-gwB.log" 2>/dev/null || true
  echo ""
} >> "$REPORT"
"$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null

echo "=== [EXP-3] Complete. Restoring Core 5-ns Topology ==="
"$SCRIPT_DIR/00_setup.sh" --core >/dev/null

echo "NAT summary CSV: $CSV"
column -s, -t "$CSV" 2>/dev/null || cat "$CSV"
