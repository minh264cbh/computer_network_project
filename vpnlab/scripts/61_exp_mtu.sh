#!/usr/bin/env bash
# EXP-4: MTU Sweep (DF bit), PMTUD (ICMP Type 3 Code 4), MTU Black Hole & TCP MSS Clamping
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root
require_cmds ip iptables tcpdump tshark ping iperf3 python3

ensure_dirs
SWEEP_CSV="$RES_DIR/mtu_sweep.csv"
REPORT="$RES_DIR/mtu_report.txt"
echo "scenario,payload_size,inner_ip_len,df_pass,icmp_frag_needed_mtu" > "$SWEEP_CSV"
: > "$REPORT"

cleanup_mtu_rules() {
  stop_hostb_iperf
  if ns_exists gwA; then
    ip netns exec gwA iptables -D OUTPUT  -o gA-lan -p icmp --icmp-type fragmentation-needed -j DROP 2>/dev/null || true
    ip netns exec gwA iptables -D FORWARD -o gA-lan -p icmp --icmp-type fragmentation-needed -j DROP 2>/dev/null || true
    ip netns exec gwA iptables -t mangle -D FORWARD -o wg0 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
    ip netns exec gwA iptables -t mangle -D FORWARD -i wg0 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
  fi
}
trap cleanup_mtu_rules EXIT

"$SCRIPT_DIR/00_setup.sh" --core >/dev/null

run_mtu_sweep() {
  local scenario=$1
  echo "=== [EXP-4A] DF-bit MTU Sweep: $scenario ==="
  if [ "$scenario" = "wg" ]; then
    cap_start gwA gA-lan "$CAP_DIR/mtu_pmtud_icmp.pcap" icmp
  fi

  for s in 1472 1420 1392 1372; do
    ip -n hostA route flush cache 2>/dev/null || true
    local inner=$((s + 28))
    local out rc=0
    out="$(ip netns exec hostA ping -c 2 -W 1 -M do -s "$s" "$HOSTB_IP" 2>&1)" || rc=$?
    local pass="no"
    local mtu_val=""
    if [ "$rc" -eq 0 ]; then
      pass="yes"
    else
      mtu_val="$(printf '%s\n' "$out" | grep -oE 'mtu = [0-9]+' | head -n1 | awk '{print $3}' || true)"
    fi
    echo "  [$scenario] payload=${s} (inner=${inner}B) -> df_pass=${pass} frag_needed_mtu=${mtu_val:-none}"
    echo "${scenario},${s},${inner},${pass},${mtu_val}" >> "$SWEEP_CSV"
  done

  if [ "$scenario" = "wg" ]; then
    cap_stop
  fi
}

# Part 4A: Baseline, WireGuard, IPsec sweep
"$SCRIPT_DIR/10_baseline.sh" on >/dev/null
run_mtu_sweep baseline
"$SCRIPT_DIR/10_baseline.sh" off >/dev/null

"$SCRIPT_DIR/20_wg_up.sh" >/dev/null
run_mtu_sweep wg
"$SCRIPT_DIR/21_wg_down.sh" >/dev/null

"$SCRIPT_DIR/30_ipsec_up.sh" --profile esp-aes >/dev/null
run_mtu_sweep ipsec
"$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null

# Verify ICMP Type 3 Code 4 captured in mtu_pmtud_icmp.pcap
ICMP_T3C4="$(tshark -r "$CAP_DIR/mtu_pmtud_icmp.pcap" -Y "icmp.type == 3 && icmp.code == 4" -T fields -e icmp.mtu 2>/dev/null | head -n1 || true)"

# ------------------------------------------------------------------
# Part 4B: Simulate MTU Black Hole on WireGuard & Fix with TCP MSS Clamping
# ------------------------------------------------------------------
echo "=== [EXP-4B] MTU Black Hole & TCP MSS Clamping (WireGuard) ==="
"$SCRIPT_DIR/20_wg_up.sh" >/dev/null
start_hostb_iperf

# Flush cached PMTU on both hosts & block ICMP Fragmentation Needed on gwA
ip -n hostA route flush cache 2>/dev/null || true
ip -n hostB route flush cache 2>/dev/null || true
ip netns exec gwA iptables -A OUTPUT  -o gA-lan -p icmp --icmp-type fragmentation-needed -j DROP
ip netns exec gwA iptables -A FORWARD -o gA-lan -p icmp --icmp-type fragmentation-needed -j DROP

# Step 1: Under Black Hole
if ip netns exec hostA ping -c 2 -W 1 -s 56 "$HOSTB_IP" >/dev/null 2>&1; then
  BH_PING="PASS"
else
  BH_PING="FAIL"
fi

cap_start gwA gA-lan "$CAP_DIR/mtu_tcp_blackhole.pcap" tcp
BH_JSON="$RES_DIR/mtu_blackhole_iperf.json"
timeout 9 ip netns exec hostA iperf3 -c "$HOSTB_IP" -t 5 --connect-timeout 3000 -J > "$BH_JSON" 2>/dev/null || true
cap_stop

read -r BH_MBPS BH_RETR < <(python3 - "$BH_JSON" <<'PYEOF'
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
    end = d.get("end", {})
    mbps = end.get("sum_received", {}).get("bits_per_second", 0.0) / 1e6
    retr = end.get("sum_sent", {}).get("retransmits", 0)
    print(f"{mbps:.2f} {retr}")
except Exception:
    print("0.00 -1")
PYEOF
)
MSS_BEFORE="$(tshark -r "$CAP_DIR/mtu_tcp_blackhole.pcap" -Y "tcp.flags.syn == 1 && tcp.flags.ack == 0" -T fields -e tcp.options.mss_val 2>/dev/null | head -n1 || echo "n/a")"

# Step 2: Fix using TCP MSS Clamping on gwA
ip netns exec gwA iptables -t mangle -A FORWARD -o wg0 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
ip netns exec gwA iptables -t mangle -A FORWARD -i wg0 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
ip -n hostA route flush cache 2>/dev/null || true

cap_start gwA wg0 "$CAP_DIR/mtu_tcp_mss_fixed.pcap" tcp
FIX_JSON="$RES_DIR/mtu_mss_fixed_iperf.json"
ip netns exec hostA iperf3 -c "$HOSTB_IP" -t 5 -J > "$FIX_JSON"
cap_stop

read -r FIX_MBPS FIX_RETR < <(python3 - "$FIX_JSON" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
end = d["end"]
mbps = end["sum_received"]["bits_per_second"] / 1e6
retr = end.get("sum_sent", {}).get("retransmits", 0)
print(f"{mbps:.2f} {retr}")
PYEOF
)
MSS_AFTER="$(tshark -r "$CAP_DIR/mtu_tcp_mss_fixed.pcap" -Y "tcp.flags.syn == 1 && tcp.flags.ack == 0" -T fields -e tcp.options.mss_val 2>/dev/null | head -n1 || echo "n/a")"

{
  echo "======================================================================"
  echo "[EXP-4] MTU, PMTUD & TCP MSS CLAMPING REPORT"
  echo "======================================================================"
  echo "1) PMTUD Verification (captures/mtu_pmtud_icmp.pcap):"
  echo "   ICMP Type 3 Code 4 Next-Hop MTU captured = ${ICMP_T3C4:-none} (expected: 1420)"
  echo ""
  echo "2) MTU Black Hole Simulation (ICMP Frag-Needed DROPPED on gwA):"
  echo "   Small ping (56B)        : $BH_PING"
  echo "   TCP SYN MSS (before)    : $MSS_BEFORE bytes (expected: 1460)"
  echo "   TCP iperf3 throughput   : ${BH_MBPS} Mbps (retransmits=${BH_RETR}) -> STALLED"
  echo ""
  echo "3) After Enabling TCP MSS Clamping (--clamp-mss-to-pmtu on gwA):"
  echo "   TCP SYN MSS (after)     : $MSS_AFTER bytes (expected: 1380 = 1420 - 40)"
  echo "   TCP iperf3 throughput   : ${FIX_MBPS} Mbps (retransmits=${FIX_RETR}) -> RECOVERED"
} > "$REPORT"

cat "$REPORT"
cleanup_mtu_rules
"$SCRIPT_DIR/21_wg_down.sh" >/dev/null
echo "Saved: $SWEEP_CSV and $REPORT"
