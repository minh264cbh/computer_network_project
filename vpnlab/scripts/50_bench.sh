#!/usr/bin/env bash
# EXP-5A: Raw CPU-bound Throughput (iperf3) + RTT (avg & mdev jitter) + Hardware Env snapshot
# Usage:
#   sudo ./50_bench.sh <baseline|wg|ipsec|ipsec-chacha20>
#   RUNS=3 DUR=10 STREAMS=4 sudo -E ./50_bench.sh wg
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root
require_cmds ip ping iperf3 python3

LABEL="${1:?Usage: sudo $0 <baseline|wg|ipsec|ipsec-chacha20>}"
RUNS="${RUNS:-3}"
DUR="${DUR:-10}"
STREAMS="${STREAMS:-1}"

ensure_dirs
mkdir -p "$RES_DIR/raw"

# Ensure no WAN tc shaping interferes with raw CPU benchmark
clear_wan_qdisc

# Record hardware & software environment for slide explanation
ENV_FILE="$RES_DIR/host_env.txt"
{
  echo "=== VPN Lab Host Environment ==="
  echo "Date        : $(date -Is)"
  echo "Kernel      : $(uname -r)"
  echo "vCPUs       : $(nproc)"
  echo "CPU Model   : $(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | xargs || echo unknown)"
  if grep -m1 -o -w aes /proc/cpuinfo >/dev/null 2>&1; then
    echo "AES-NI      : YES"
  else
    echo "AES-NI      : NO"
  fi
  echo "WireGuard   : $(wg --version 2>/dev/null || echo n/a)"
  echo "strongSwan  : $(swanctl --version 2>/dev/null | head -n1 || echo n/a)"
  echo "iperf3      : $(iperf3 --version 2>/dev/null | head -n1 || echo n/a)"
} > "$ENV_FILE"

CSV="$RES_DIR/throughput_raw.csv"
if [ ! -f "$CSV" ]; then
  echo "label,streams,run,mbps,retransmits,cpu_sender_pct,rtt_avg_ms,rtt_mdev_ms" > "$CSV"
fi

start_hostb_iperf

# Measure RTT avg & mdev (processing delay d_proc & jitter)
PING_OUT="$(ip netns exec hostA ping -c 10 -i 0.2 -q "$HOSTB_IP")"
read -r RTT_AVG RTT_MDEV < <(python3 - "$PING_OUT" <<'PYEOF'
import re, sys
m = re.search(r"=\s*[\d.]+/([\d.]+)/[\d.]+/([\d.]+)", sys.argv[1])
if m:
    print(m.group(1), m.group(2))
else:
    print("0.0", "0.0")
PYEOF
)

for i in $(seq 1 "$RUNS"); do
  JSON="$RES_DIR/raw/${LABEL}_P${STREAMS}_run${i}.json"
  ip netns exec hostA iperf3 -c "$HOSTB_IP" -t "$DUR" -P "$STREAMS" -J > "$JSON"
  read -r MBPS RETR CPU < <(python3 - "$JSON" <<'PYEOF'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
end = data["end"]
mbps = end["sum_received"]["bits_per_second"] / 1e6
retr = end.get("sum_sent", {}).get("retransmits", 0)
cpu = end.get("cpu_utilization_percent", {}).get("host_total", 0.0)
print(f"{mbps:.2f} {retr} {cpu:.1f}")
PYEOF
)
  echo "${LABEL},${STREAMS},${i},${MBPS},${RETR},${CPU},${RTT_AVG},${RTT_MDEV}" >> "$CSV"
  echo "[${LABEL} P=${STREAMS}] run ${i}/${RUNS}: ${MBPS} Mbps | retrans=${RETR} | CPU=${CPU}% | RTT=${RTT_AVG}±${RTT_MDEV} ms"
done

stop_hostb_iperf

echo "=== Average (${LABEL}, P=${STREAMS}) ==="
awk -F, -v l="$LABEL" -v s="$STREAMS" '
  $1==l && $2==s { sum+=$4; n++ }
  END { if (n>0) printf "  %s (P=%s): %.2f Mbps (%d runs)\n", l, s, sum/n, n }
' "$CSV"
