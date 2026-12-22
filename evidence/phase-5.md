# Evidence — Phase 5: Ubuntu VM Verification & Real Results

- **Date:** 2026-12-21
- **Environment (`vpnlab/results/host_env.txt`):**
  - **OS / Kernel:** Ubuntu 26.04 LTS (`Linux 7.0.0-30-generic`)
  - **CPU:** `AMD Ryzen 7 7840H` (`4 vCPUs`, `AES-NI: YES`)
  - **Tools:** `wireguard-tools v1.0.20250521`, `strongSwan swanctl 6.0.4`, `iperf 3.20`

## 1. Gate Status

| Gate | Status | Details |
| :--- | :---: | :--- |
| `NG1` (LF & `bash -n`) | **PASS** | 0 CRLF; all 19 `.sh` scripts valid |
| `NG2` (`py_compile`) | **PASS** | `70_report.py` & `test_report.py` clean |
| `NG3` (Offline Unit Tests) | **PASS** | 7/7 tests OK |
| `NG4` (Core Lab: `EXP-1`, `EXP-2`, `EXP-5A`) | **PASS** | 9/9 overhead rows = 0B error; 0 ICMP leaks (after `BUG-01` fix); routing & raw bench (`P=1/P=4`, incl. `ipsec-chacha20`) complete |
| `NG5` (Network Upgrades: `EXP-3..7`) | **PASS** | `EXP-3` (`3A_wg_nat` ping 4/4, `rtt 1.87 ms`, `1084B` = `+60B`, `nat_wg.pcap` 7154B; `3B_ipsec_natt` `+64B` UDP 4500; `3C_ipsec_ah` fail), `EXP-4` (PMTUD 1420 + MSS 1460→1380 recovered 0→655.3 Mbps), `EXP-5B` (42.5ms vs 94.7ms), `EXP-5C` (WAN 100Mbps), `EXP-6` (WG 2.5% vs IPsec 75% loss), `EXP-7` (all 7/7 PASS). |
| `NG6` (E2E Report & Cleanup) | **PASS** | `run_all.sh --with-bonus` + `70_report.py` generated `summary.md` & 4 PNG charts (180 DPI); `99_cleanup.sh` left 0 namespaces. |

## 2. Key Artifacts Pulled to Workspace
- Report & Charts: `vpnlab/results/summary.md`, `vpnlab/results/charts/01..04_*.png`
- Raw & Upgrade Logs: `vpnlab/results/{overhead,config_complexity,nat_summary,mtu_sweep,throughput_raw,wan_handshake,wan_goodput,security_dns}.csv` + `*.txt`
- Packet Captures: `vpnlab/captures/*.pcap` (24 files)
