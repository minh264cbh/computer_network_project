#!/usr/bin/env bash
# EXP-1 Analyzer: Parse inner/outer pcaps with tshark, verify 0 plaintext leaks,
# check exact byte-level overhead vs theory, and output results/overhead.csv
set -euo pipefail
source "$(dirname "$0")/common.sh"
require_cmds tshark python3

ensure_dirs

echo "=== Raw protocol & ip.len summary ==="
for f in "$CAP_DIR"/*_{inner,outer}.pcap; do
  [ -f "$f" ] || continue
  echo "--- $(basename "$f") ---"
  echo "  count  protocols                                ip.len"
  tshark -r "$f" -T fields -e frame.protocols -e ip.len 2>/dev/null | sort | uniq -c || true
done

python3 - "$CAP_DIR" "$RES_DIR/overhead.csv" <<'PYEOF'
import csv
import subprocess
import sys
from collections import Counter
from pathlib import Path

cap_dir = Path(sys.argv[1])
out_csv = Path(sys.argv[2])

EXPECTED_PAYLOADS = [56, 500, 996]
EXPECTED_INNER = [p + 28 for p in EXPECTED_PAYLOADS]


def theo_overhead(scenario: str, inner_len: int) -> int:
    if scenario == "baseline":
        return 0
    if scenario == "wg":
        pad = (16 - (inner_len % 16)) % 16
        return 60 + pad
    if scenario == "ipsec":
        pad = (4 - ((inner_len + 2) % 4)) % 4
        return 54 + pad
    raise ValueError(scenario)


def tshark_ip_lens(pcap: Path, display_filter: str) -> list[int]:
    if not pcap.exists():
        return []
    cmd = ["tshark", "-r", str(pcap), "-Y", display_filter, "-T", "fields", "-e", "ip.len"]
    res = subprocess.run(cmd, capture_output=True, text=True, check=False)
    vals = []
    for line in res.stdout.splitlines():
        line = line.strip()
        if line.isdigit():
            vals.append(int(line))
    return vals


rows = []
all_ok = True

print("\n=== Overhead & Leak Verification ===")
for scenario, outer_filter in [
    ("baseline", "icmp"),
    ("wg", "wg.type == 4 && ip.len > 60"),
    ("ipsec", "esp"),
]:
    inner_pcap = cap_dir / f"{scenario}_inner.pcap"
    outer_pcap = cap_dir / f"{scenario}_outer.pcap"
    if not inner_pcap.exists() or not outer_pcap.exists():
        print(f"[SKIP] Missing pcap for {scenario}")
        continue

    inner_counts = Counter(tshark_ip_lens(inner_pcap, "icmp"))
    outer_counts = Counter(tshark_ip_lens(outer_pcap, outer_filter))
    icmp_leaks = len(tshark_ip_lens(outer_pcap, "icmp"))

    inner_sizes = sorted(inner_counts.keys())
    outer_sizes = sorted(outer_counts.keys())

    # Match the 3 expected inner sizes against the 3 corresponding outer sizes
    if len(outer_sizes) >= len(EXPECTED_INNER):
        matched_outer = outer_sizes[-len(EXPECTED_INNER):]
    else:
        matched_outer = outer_sizes

    for idx, payload in enumerate(EXPECTED_PAYLOADS):
        inner_len = payload + 28
        if inner_len not in inner_sizes or idx >= len(matched_outer):
            print(f"[WARN] Incomplete capture for {scenario} payload={payload} (inner={inner_sizes}, outer={outer_sizes})")
            all_ok = False
            continue
        outer_len = matched_outer[idx]
        ovh = outer_len - inner_len
        theo = theo_overhead(scenario, inner_len)
        eff = round((inner_len / outer_len) * 100.0, 2)
        status = "PASS" if ovh == theo else f"DIFF(expected {theo})"
        if ovh != theo:
            all_ok = False
        print(
            f"  [{scenario:8s}] inner={inner_len:4d}B -> outer={outer_len:4d}B | "
            f"overhead=+{ovh:2d}B (theory +{theo:2d}B: {status}) | eff={eff:5.2f}%"
        )
        rows.append(
            {
                "scenario": scenario,
                "ping_payload": payload,
                "inner_ip_len": inner_len,
                "outer_ip_len": outer_len,
                "overhead_bytes": ovh,
                "theoretical_overhead": theo,
                "efficiency_pct": f"{eff:.2f}",
                "plaintext_icmp_leaks": icmp_leaks,
            }
        )

    if scenario in ("wg", "ipsec"):
        leak_status = "PASS" if icmp_leaks == 0 else "FAIL"
        if icmp_leaks != 0:
            all_ok = False
        print(f"  [{scenario:8s}] Plaintext ICMP leaks on Internet = {icmp_leaks} ({leak_status})")
    else:
        print(f"  [{scenario:8s}] Plaintext ICMP packets exposed on Internet = {icmp_leaks} (expected > 0)")

out_csv.parent.mkdir(parents=True, exist_ok=True)
fieldnames = [
    "scenario",
    "ping_payload",
    "inner_ip_len",
    "outer_ip_len",
    "overhead_bytes",
    "theoretical_overhead",
    "efficiency_pct",
    "plaintext_icmp_leaks",
]
with out_csv.open("w", newline="", encoding="utf-8") as f:
    writer = csv.DictWriter(f, fieldnames=fieldnames)
    writer.writeheader()
    writer.writerows(rows)

print(f"\nWrote {out_csv} ({len(rows)} rows).")
if not all_ok:
    sys.exit(1)
PYEOF
