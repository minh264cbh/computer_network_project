#!/usr/bin/env bash
# EXP-5B & 5C: WAN Simulation on 'inet' (tc netem + tbf)
#   5B: Control-Plane Handshake Latency under Base RTT = 40ms (WG 1-RTT vs IPsec IKEv2 2-RTT)
#   5C: WAN Goodput vs Link Bandwidth (100 Mbps, RTT 40ms, loss 0% and 0.5%)
# Usage: RUNS=3 DUR=10 sudo -E ./62_exp_wan.sh
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root
require_cmds ip tc ping tcpdump tshark iperf3 wg swanctl python3

RUNS="${RUNS:-3}"
DUR="${DUR:-10}"
DELAY_EACH_MS=20
BASE_RTT_MS=$((DELAY_EACH_MS * 2))
WAN_RATE_MBPS=100

ensure_dirs
mkdir -p "$RES_DIR/raw"

HS_CSV="$RES_DIR/wan_handshake.csv"
GP_CSV="$RES_DIR/wan_goodput.csv"
echo "vpn,base_rtt_ms,run,handshake_ms,packets_before_data,theoretical_rtts" > "$HS_CSV"
echo "label,rate_mbps,delay_each_ms,loss_pct,run,goodput_mbps,retransmits,efficiency_pct" > "$GP_CSV"

cleanup_wan() {
  stop_hostb_iperf
  clear_wan_qdisc
}
trap cleanup_wan EXIT

"$SCRIPT_DIR/00_setup.sh" --core >/dev/null

# ------------------------------------------------------------------
# Part 5B: Handshake Latency (Base RTT = 40ms: 20ms each direction)
# ------------------------------------------------------------------
echo "=== [EXP-5B] WAN Handshake Latency (Base RTT = ${BASE_RTT_MS} ms) ==="
ip netns exec inet tc qdisc replace dev i-a root netem delay "${DELAY_EACH_MS}ms" limit 2000
ip netns exec inet tc qdisc replace dev i-b root netem delay "${DELAY_EACH_MS}ms" limit 2000

MEASURED_BASE_RTT="$(ip netns exec gwA ping -c 5 -i 0.2 -q "$GWB_WAN" | awk -F/ '/rtt|round-trip/ {print $5}')"
echo "  Verified gwA <-> gwB base RTT: ${MEASURED_BASE_RTT} ms (target ${BASE_RTT_MS} ms)"

for i in $(seq 1 "$RUNS"); do
  # WireGuard 1-RTT
  "$SCRIPT_DIR/20_wg_up.sh" --no-init-ping >/dev/null
  WG_PCAP="$CAP_DIR/wan_wg_handshake_run${i}.pcap"
  cap_start gwA gA-wan "$WG_PCAP" "udp port 51820"
  ip netns exec hostA ping -c 2 -W 2 "$HOSTB_IP" >/dev/null
  cap_stop
  "$SCRIPT_DIR/21_wg_down.sh" >/dev/null

  read -r WG_MS WG_PKTS < <(python3 - "$WG_PCAP" <<'PYEOF'
import subprocess, sys
res = subprocess.run(
    ["tshark", "-r", sys.argv[1], "-T", "fields", "-e", "frame.time_relative", "-e", "wg.type"],
    capture_output=True, text=True, check=False
)
t_init = t_resp = t_data = None
pkts_before = 0
for line in res.stdout.splitlines():
    parts = line.strip().split("\t")
    if len(parts) < 2 or not parts[1].isdigit():
        continue
    ts, wtype = float(parts[0]), int(parts[1])
    if wtype == 1 and t_init is None:
        t_init = ts
        pkts_before += 1
    elif wtype == 2 and t_resp is None and t_init is not None:
        t_resp = ts
        pkts_before += 1
    elif wtype == 4 and t_data is None and t_init is not None:
        t_data = ts
        break
end_t = t_data if t_data is not None else t_resp
ms = (end_t - t_init) * 1000.0 if (t_init is not None and end_t is not None) else 0.0
print(f"{ms:.2f} {pkts_before}")
PYEOF
)
  echo "wg,${MEASURED_BASE_RTT},${i},${WG_MS},${WG_PKTS},1" >> "$HS_CSV"
  echo "  [WG    run ${i}/${RUNS}] handshake=${WG_MS} ms | msgs_before_data=${WG_PKTS} (1-RTT)"

  # IPsec IKEv2 2-RTT
  "$SCRIPT_DIR/30_ipsec_up.sh" --profile esp-aes --no-init-ping >/dev/null
  IPSEC_PCAP="$CAP_DIR/wan_ipsec_handshake_run${i}.pcap"
  cap_start gwA gA-wan "$IPSEC_PCAP" "udp port 500 or udp port 4500 or esp"
  swan gwA --initiate --child lan-to-lan >/dev/null
  ip netns exec hostA ping -c 2 -W 2 "$HOSTB_IP" >/dev/null
  cap_stop
  "$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null

  read -r IPSEC_MS IPSEC_PKTS < <(python3 - "$IPSEC_PCAP" <<'PYEOF'
import subprocess, sys
res = subprocess.run(
    ["tshark", "-r", sys.argv[1], "-T", "fields", "-e", "frame.time_relative", "-e", "frame.protocols"],
    capture_output=True, text=True, check=False
)
ike_ts = []
for line in res.stdout.splitlines():
    parts = line.strip().split("\t")
    if len(parts) < 2:
        continue
    ts, protos = float(parts[0]), parts[1]
    if "esp" in protos and ike_ts:
        break
    if "isakmp" in protos:
        ike_ts.append(ts)
ms = (ike_ts[-1] - ike_ts[0]) * 1000.0 if len(ike_ts) >= 2 else 0.0
print(f"{ms:.2f} {len(ike_ts)}")
PYEOF
)
  echo "ipsec,${MEASURED_BASE_RTT},${i},${IPSEC_MS},${IPSEC_PKTS},2" >> "$HS_CSV"
  echo "  [IPsec run ${i}/${RUNS}] handshake=${IPSEC_MS} ms | msgs_before_data=${IPSEC_PKTS} (2-RTT)"
done

# ------------------------------------------------------------------
# Part 5C: WAN Goodput (100 Mbps TBF + 20ms each-way Netem, loss 0% & 0.5%)
# ------------------------------------------------------------------
apply_wan_shaper() {
  local loss=$1
  clear_wan_qdisc
  # BDP = 100 Mbps * 0.04s = 500 KB -> burst 256kb, limit 2MB (2000 pkts) prevents tail-drop artifacts
  ip netns exec inet tc qdisc replace dev i-a root handle 1: tbf rate "${WAN_RATE_MBPS}mbit" burst 256kbit limit 2mb
  ip netns exec inet tc qdisc add     dev i-a parent 1:1 handle 10: netem delay "${DELAY_EACH_MS}ms" limit 2000

  ip netns exec inet tc qdisc replace dev i-b root handle 1: tbf rate "${WAN_RATE_MBPS}mbit" burst 256kbit limit 2mb
  if [ "$loss" = "0" ]; then
    ip netns exec inet tc qdisc add   dev i-b parent 1:1 handle 10: netem delay "${DELAY_EACH_MS}ms" limit 2000
  else
    ip netns exec inet tc qdisc add   dev i-b parent 1:1 handle 10: netem delay "${DELAY_EACH_MS}ms" loss "${loss}%" limit 2000
  fi
}

bench_wan_scenario() {
  local label=$1 loss=$2
  start_hostb_iperf
  local i
  for i in $(seq 1 "$RUNS"); do
    local j="$RES_DIR/raw/wan_${label}_loss${loss}_run${i}.json"
    ip netns exec hostA iperf3 -c "$HOSTB_IP" -t "$DUR" -P 1 -J > "$j"
    read -r GP RETR EFF < <(python3 - "$j" "$WAN_RATE_MBPS" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
rate = float(sys.argv[2])
end = d["end"]
gp = end["sum_received"]["bits_per_second"] / 1e6
retr = end.get("sum_sent", {}).get("retransmits", 0)
eff = (gp / rate) * 100.0
print(f"{gp:.2f} {retr} {eff:.2f}")
PYEOF
)
    echo "${label},${WAN_RATE_MBPS},${DELAY_EACH_MS},${loss},${i},${GP},${RETR},${EFF}" >> "$GP_CSV"
    printf "  [WAN %-8s loss=%s%%] run %s/%s: %s Mbps (%s%%) | retrans=%s\n" \
      "$label" "$loss" "$i" "$RUNS" "$GP" "$EFF" "$RETR"
  done
  stop_hostb_iperf
}

for LOSS in 0 0.5; do
  echo "=== [EXP-5C] WAN Goodput (${WAN_RATE_MBPS} Mbps, RTT ${BASE_RTT_MS} ms, loss=${LOSS}%) ==="
  apply_wan_shaper "$LOSS"

  "$SCRIPT_DIR/10_baseline.sh" on >/dev/null
  bench_wan_scenario baseline "$LOSS"
  "$SCRIPT_DIR/10_baseline.sh" off >/dev/null

  "$SCRIPT_DIR/20_wg_up.sh" >/dev/null
  bench_wan_scenario wg "$LOSS"
  "$SCRIPT_DIR/21_wg_down.sh" >/dev/null

  "$SCRIPT_DIR/30_ipsec_up.sh" --profile esp-aes >/dev/null
  bench_wan_scenario ipsec "$LOSS"
  "$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null
done

echo "Saved: $HS_CSV and $GP_CSV"
