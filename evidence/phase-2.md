# Evidence — Phase 2: EXP-1 (Encap/Overhead), EXP-2 (Routing/ARP) & EXP-5A (Raw Bench)

- **Date:** 2026-12-20
- **FRs:** `FR-03`, `FR-04`, `FR-07` (5A)
- **Deliverables:**
  - `vpnlab/scripts/40_capture.sh` (3 kích thước payload: `56`, `500`, `996` → inner `84`, `528`, `1024` B)
  - `vpnlab/scripts/41_analyze.sh` (`tshark` + Python exact byte-level verification & `plaintext_icmp_leaks == 0` → `results/overhead.csv`)
  - `vpnlab/scripts/42_routing_inspect.sh` (`ip route`, `ip neigh` ARP, `wg0 POINTOPOINT,NOARP`, `ip xfrm policy/state`, `config_complexity.csv`)
  - `vpnlab/scripts/50_bench.sh` (`iperf3`, `rtt_avg_ms` + `rtt_mdev_ms` jitter, `host_env.txt`, `throughput_raw.csv`)

## Gate Results
| Gate | Status | Details |
| :--- | :---: | :--- |
| `NG1` (LF & `bash -n`) | **PASS** | 0 CRLF bytes; all 4 Phase 2 `.sh` scripts passed `bash -n` |
| `NG2` (`shellcheck`) | `Chưa chạy` | `shellcheck` chưa cài trên Windows host |
| `NG4` (Ubuntu VM Core Verify) | `Chưa chạy` | Cần Ubuntu VM (Phase 5) |
