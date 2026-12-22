# VPN Lab — Pre-Authored Test Matrix & Hard Harness (`docs/tests/test-matrix.md`)

> Ma trận truy vết 1-1: **`FR` ↔ `AC` ↔ `Phase` ↔ `TC` ↔ `Gate / Verification Command`**.  
> Mọi kết quả kiểm chứng thực tế phải ghi trung thực vào `evidence/phase-X.md` với 3 nhãn: **`PASS`** / **`FAIL`** / **`Chưa chạy` (kèm lý do thiếu precondition)**.

---

## 1. Hard Harness Commands (`NG1..NG6`)

| Gate | Môi trường | Lệnh thực thi | Điều kiện |
| :--- | :--- | :--- | :--- |
| **NG1: Shell & LF Check** | Windows / Ubuntu | Kiểm tra 0 ký tự `\r` trong `vpnlab/scripts/*.sh` & `*.py` + `bash -n vpnlab/scripts/*.sh` | Chạy được ngay trên Windows (Git Bash/WSL/Python) hoặc Ubuntu |
| **NG2: Static Lint** | Windows / Ubuntu | `shellcheck vpnlab/scripts/*.sh` *(nếu cài)* + `python -m py_compile vpnlab/scripts/70_report.py` | Không cần root / không cần VM |
| **NG3: Offline Unit Tests** | Windows / Ubuntu | `python -m unittest discover -s vpnlab/tests -v` | Chạy 100% deterministic không cần VM |
| **NG4: Core Lab Verify** | Ubuntu VM (`sudo`) | `00_setup.sh` → `40_capture.sh` → `41_analyze.sh` → `42_routing_inspect.sh` → `50_bench.sh` | Ubuntu 22.04/24.04, kernel ≥ 5.6 |
| **NG5: Network Upgrades Verify** | Ubuntu VM (`sudo`) | `60_exp_nat.sh` → `61_exp_mtu.sh` → `62_exp_wan.sh` *(+ `63_exp_roaming.sh`)* | Ubuntu VM + `iptables`, `conntrack`, `tc` |
| **NG6: E2E & Cleanup** | Ubuntu VM (`sudo`) | `run_all.sh --quick` → `70_report.py` → `demo.sh` → `99_cleanup.sh` + `ip netns list` trống | Ubuntu VM |

---

## 2. Traceability Matrix (`FR` ↔ `AC` ↔ `TC`)

| TC ID | FR / AC | Phase | Loại Test | Kịch bản kiểm chứng (Expected Behavior) | Gate |
| :--- | :--- | :---: | :--- | :--- | :---: |
| `TC-01` | Toàn bộ scripts | P1–P4 | Static | 100% `vpnlab/scripts/*.sh` và `*.py` dùng chuẩn **LF (`\n`)**, 0 bytes `\r`, pass `bash -n` và `py_compile`. | `NG1`, `NG2` |
| `TC-02` | `FR-01` / `AC-01.1` | P1, P5 | VM Runtime | `00_setup.sh` tạo đúng 5 namespace; `gwA` ping `198.51.100.1` PASS; `hostA` ping `10.2.0.2` FAIL. | `NG4` |
| `TC-03` | `FR-01` / `AC-01.2` | P1, P5 | VM Runtime | `00_setup.sh --nat` tạo đúng 6 namespace (có `natA`); `gwA` (`192.168.100.2`) ping `198.51.100.1` PASS; `conntrack -L` có entry dịch sang `203.0.113.1`. | `NG5` |
| `TC-04` | `FR-01` / `AC-01.3` | P1, P5 | VM Runtime | Chạy `00_setup.sh` 2 lần liên tiếp không lỗi; `99_cleanup.sh` dọn sạch (`ip netns list` rỗng, không còn tiến trình `charon`/`iperf3`). | `NG4`, `NG6` |
| `TC-05` | `FR-02` / `AC-02.1` | P1, P5 | VM Runtime | `20_wg_up.sh` dựng `wg0` (MTU `1420`), tạo `wg_handshake.pcap`, `hostA` ping `hostB` PASS. | `NG4` |
| `TC-06` | `FR-02` / `AC-02.2` | P1, P5 | VM Runtime | `30_ipsec_up.sh` khởi chạy 2 `charon` cách ly (`/run/vpnlab-{gwA,gwB}`), dựng IKE SA + CHILD SA (ESP AES-128-GCM), `hostA` ping `hostB` PASS. | `NG4` |
| `TC-07` | `FR-02` / `AC-02.3` | P1, P5 | VM Runtime | `30_ipsec_up.sh --profile chacha20` và `--profile ah` dựng thành công trên Core Topology. | `NG4` |
| `TC-08` | `FR-03` / `AC-03.1` | P2, P5 | VM Runtime | `41_analyze.sh` báo `plaintext_icmp_leaks == 0` cho cả `wg` và `ipsec`, và `> 0` cho `baseline`. | `NG4` |
| `TC-09` | `FR-03` / `AC-03.2`, `AC-03.3` | P2, P5 | VM Runtime | `results/overhead.csv` khớp 0-byte sai số: `84→156/140`, `528→588/584`, `1024→1084/1080` cho WG/ESP. | `NG4` |
| `TC-10` | `FR-04` / `AC-04.1`, `AC-04.2` | P2, P5 | VM Runtime | `42_routing_inspect.sh` xuất `routing_comparison.txt` (`10.2.0.0/24 dev wg0` vs `ip xfrm policy/state`) và `config_complexity.csv`. | `NG4` |
| `TC-11` | `FR-05` / `AC-05.1` | P3, P5 | VM Runtime | `60_exp_nat.sh` Case 3A: WireGuard qua `natA` ping PASS dù `gwB` không khai báo Endpoint; `conntrack` có UDP 51820; overhead gói 1024B = `+60B`. | `NG5` |
| `TC-12` | `FR-05` / `AC-05.2` | P3, P5 | VM Runtime | `60_exp_nat.sh` Case 3B: IPsec ESP qua `natA` tự chuyển UDP 4500 (`espinudp`), ping PASS, overhead gói 1024B tăng đúng `+8B` (`1088B`). | `NG5` |
| `TC-13` | `FR-05` / `AC-05.3` | P3, P5 | VM Runtime | `60_exp_nat.sh` Case 3C: IPsec AH qua `natA` ping FAIL (`100% loss`) và lưu bằng chứng vào `nat_report.txt` + `nat_ipsec_ah.pcap`. | `NG5` |
| `TC-14` | `FR-06` / `AC-06.1` | P3, P5 | VM Runtime | `61_exp_mtu.sh` Part 4A: `wg` `ping -M do -s 1472` FAIL & bắt được ICMP Type 3 Code 4 (`MTU 1420`) trong `mtu_pmtud_icmp.pcap`; `-s 1392` PASS. | `NG5` |
| `TC-15` | `FR-06` / `AC-06.2` | P3, P5 | VM Runtime | `61_exp_mtu.sh` Part 4B: chặn ICMP gây TCP stall trong khi ping nhỏ thông; bật `TCPMSS --clamp-mss-to-pmtu` hạ `tcp.options.mss_val` từ `1460 → 1380` và TCP khôi phục. | `NG5` |
| `TC-16` | `FR-07` / `AC-07.1` | P2, P5 | VM Runtime | `50_bench.sh` ghi đủ `results/throughput_raw.csv` (`P=1`, `P=4`, `RUNS=3`) + `results/host_env.txt`. | `NG4` |
| `TC-17` | `FR-07` / `AC-07.2` | P3, P5 | VM Runtime | `62_exp_wan.sh` (Base RTT `40 ms`): WireGuard handshake ∈ `[38, 55] ms` (~1-RTT), IPsec IKEv2 ∈ `[78, 110] ms` (~2-RTT). | `NG5` |
| `TC-18` | `FR-07` / `AC-07.3`, `AC-07.4` | P3, P5 | VM Runtime | `62_exp_wan.sh` (`100 Mbps`, `loss 0%` & `0.5%`): Goodput đúng thứ tự `Baseline > WG/IPsec` và sạch `tc qdisc` sau khi thoát. | `NG5` |
| `TC-19` | `FR-08` / `AC-08.1`, `AC-08.2` | P3, P5 | VM Runtime (Bonus) | `63_exp_roaming.sh`: đổi IP `gA-wan` `203.0.113.1 → .2`, WG khôi phục `< 2s` & `gwB` cập nhật Endpoint; IPsec (`mobike=no`) mất gói kéo dài. | `NG5` |
| `TC-20` | `FR-03`, `FR-09` | P4 | Python Unit | `test_overhead_math`: kiểm chứng `calc_theoretical_overhead()` cho `baseline`, `wg` (padding 0..15B), `ipsec` (pad 4B), `ipsec + nat_t` (+8B) tại mọi biên. | `NG3` |
| `TC-21` | `FR-09` / `AC-09.1` | P4 | Python Unit | `test_report_parsers`: kiểm chứng `summarize_throughput()` và `summarize_handshake()` với CSV fixture đầy đủ và CSV thiếu/rỗng (0 crash). | `NG3` |
| `TC-22` | `FR-09` / `AC-09.2` | P4 | Python Unit | `test_chart_generation`: chạy `70_report.py` trên fixture data sinh đủ `summary.md` và 4 file PNG (`> 0 bytes`, valid PNG header). | `NG3` |
| `TC-23` | `FR-09` / `AC-09.3` | P4, P5 | VM Runtime | `run_all.sh --quick` và `demo.sh` chạy trọn vẹn không lỗi, `99_cleanup.sh` để lại 0 namespace. | `NG6` |
| `TC-24` | `FR-10` / `AC-10.1`, `AC-10.2` | P4 | Doc Review | `docs/theory_network.md` giữ đủ 100% Crypto từ `friend.md` + bổ sung đủ ARP, TCP-over-TCP Meltdown, CRC vs AEAD, DNS Leak, bảng 14 tiêu chí và 22 Q&A. | Review |
| `TC-25` | `FR-11` / `AC-11.1..11.4` | P3, P5 | VM Runtime | `64_exp_security_dns.sh`: WG stealth 0 reply vs IPsec UDP 500; `swanctl --rekey` đổi SPI không rớt ping; spoof IP `10.99.0.2` bị chặn; DNS ngoài lộ plaintext vs DNS qua tunnel = `0` leak. | `NG5` |
