#!/usr/bin/env bash
# End-to-End VPN Lab Orchestrator (EXP-1 -> EXP-7 -> 70_report.py -> Cleanup)
# Usage:
#   sudo ./run_all.sh [--quick] [--skip-chacha20] [--with-bonus] [--skip-sec-dns]
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root

RUNS=3
DUR=10
WITH_CHACHA20=1
WITH_BONUS=0
WITH_SEC_DNS=1

while [ $# -gt 0 ]; do
  case "$1" in
    --quick)         RUNS=1; DUR=5 ;;
    --skip-chacha20) WITH_CHACHA20=0 ;;
    --with-bonus)    WITH_BONUS=1 ;;
    --skip-sec-dns)  WITH_SEC_DNS=0 ;;
    -h|--help)
      echo "Usage: sudo $0 [--quick] [--skip-chacha20] [--with-bonus] [--skip-sec-dns]"
      exit 0
      ;;
    *)
      echo "[ERROR] Unknown argument: $1" >&2
      exit 1
      ;;
  esac
  shift
done

export RUNS DUR

echo "======================================================================"
echo " VPN LAB E2E RUN (RUNS=$RUNS, DUR=${DUR}s, chacha20=$WITH_CHACHA20, bonus=$WITH_BONUS)"
echo "======================================================================"

# Fresh results CSVs for clean run
ensure_dirs
rm -f "$RES_DIR/throughput_raw.csv" "$RES_DIR/routing_comparison.txt" "$RES_DIR/config_complexity.csv"

echo ">>> [1/8] Core Topology Setup (5 namespaces)"
"$SCRIPT_DIR/00_setup.sh" --core

echo ">>> [2/8] Baseline (Plaintext) Capture & Raw Benchmark"
"$SCRIPT_DIR/10_baseline.sh" on
"$SCRIPT_DIR/40_capture.sh" baseline
STREAMS=1 "$SCRIPT_DIR/50_bench.sh" baseline
STREAMS=4 "$SCRIPT_DIR/50_bench.sh" baseline
"$SCRIPT_DIR/10_baseline.sh" off

echo ">>> [3/8] WireGuard Capture, Routing/ARP Inspect & Raw Benchmark"
"$SCRIPT_DIR/20_wg_up.sh"
"$SCRIPT_DIR/40_capture.sh" wg
"$SCRIPT_DIR/42_routing_inspect.sh" wg
STREAMS=1 "$SCRIPT_DIR/50_bench.sh" wg
STREAMS=4 "$SCRIPT_DIR/50_bench.sh" wg
"$SCRIPT_DIR/21_wg_down.sh"

echo ">>> [4/8] IPsec (AES-128-GCM) Capture, Routing/XFRM Inspect & Raw Benchmark"
"$SCRIPT_DIR/30_ipsec_up.sh" --profile esp-aes
"$SCRIPT_DIR/40_capture.sh" ipsec
"$SCRIPT_DIR/42_routing_inspect.sh" ipsec
STREAMS=1 "$SCRIPT_DIR/50_bench.sh" ipsec
STREAMS=4 "$SCRIPT_DIR/50_bench.sh" ipsec
"$SCRIPT_DIR/31_ipsec_down.sh"

if [ "$WITH_CHACHA20" -eq 1 ]; then
  echo ">>> [4b/8] IPsec (ChaCha20-Poly1305) Same-Cipher Fair Benchmark"
  if "$SCRIPT_DIR/30_ipsec_up.sh" --profile esp-chacha20; then
    STREAMS=1 "$SCRIPT_DIR/50_bench.sh" ipsec-chacha20
    STREAMS=4 "$SCRIPT_DIR/50_bench.sh" ipsec-chacha20
    "$SCRIPT_DIR/31_ipsec_down.sh"
  else
    echo "[WARN] IPsec ChaCha20 profile failed (missing kernel/strongSwan plugin?); skipping." >&2
    "$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null 2>&1 || true
  fi
fi

echo ">>> [5/8] EXP-1 Overhead & Leak Analysis"
"$SCRIPT_DIR/41_analyze.sh"

echo ">>> [6/8] EXP-4 MTU / PMTUD / TCP MSS Clamping"
"$SCRIPT_DIR/61_exp_mtu.sh"

echo ">>> [7/8] EXP-5B/C WAN Simulation (1-RTT vs 2-RTT & 100 Mbps Goodput)"
"$SCRIPT_DIR/62_exp_wan.sh"

echo ">>> [8/8] EXP-3 Dynamic NAT/PAT Traversal"
"$SCRIPT_DIR/60_exp_nat.sh"

if [ "$WITH_SEC_DNS" -eq 1 ]; then
  echo ">>> [EXP-7] Security Mechanics (Stealth, Rekey/PFS, Anti-Spoof) & DNS Leak"
  "$SCRIPT_DIR/64_exp_security_dns.sh"
fi

if [ "$WITH_BONUS" -eq 1 ]; then
  echo ">>> [EXP-6 Bonus] Roaming Test"
  "$SCRIPT_DIR/63_exp_roaming.sh"
fi

echo ">>> Generating Summary Markdown & 4 Slide Charts (70_report.py)"
python3 "$SCRIPT_DIR/70_report.py" --results-dir "$RES_DIR" --out-dir "$RES_DIR"

echo ">>> Cleaning up namespaces"
"$SCRIPT_DIR/99_cleanup.sh"

echo "======================================================================"
echo " ALL DONE! Check $RES_DIR/summary.md and $RES_DIR/charts/*.png"
echo "======================================================================"
