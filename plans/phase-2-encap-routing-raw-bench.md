# Phase 2: EXP-1 (Encapsulation & Overhead), EXP-2 (Routing) & EXP-5A (Raw Bench)

- **Prerequisite:** `Phase 1` hoàn tất (`NG1`, `NG2` PASS).
- **Specs cần đọc:**
  - [`docs/specs/02-exp-encap-routing-and-overhead.md`](../docs/specs/02-exp-encap-routing-and-overhead.md)
  - [`docs/specs/04-exp-wan-benchmark-and-roaming.md`](../docs/specs/04-exp-wan-benchmark-and-roaming.md) (§1)
- **FR bao phủ:** `FR-03`, `FR-04`, `FR-07` (Phần 5A)

## Atomic Steps
1. **P2.1 — `40_capture.sh` & `41_analyze.sh` (EXP-1):**
   - `40_capture.sh <baseline|wg|ipsec>` bắt đồng thời `gA-lan` (`inner`) và `gA-wan` (`outer`) với 3 kích thước `ping -s` (`56`, `500`, `996`).
   - `41_analyze.sh` lọc chuẩn `icmp` / `wg.type == 4` / `esp` bằng `tshark`, đối chiếu công thức lý thuyết, kiểm tra `plaintext_icmp_leaks == 0`, xuất `results/overhead.csv` đúng schema `SPEC.md §4`.
2. **P2.2 — `42_routing_inspect.sh` (EXP-2):**
   - Hỗ trợ chạy cho `wg`, `ipsec`, hoặc `all`.
   - Thu thập `ip link`, `ip route`, `ip route show table 220`, `ip route get 10.2.0.2`, `wg show`, `ip xfrm policy`, `ip xfrm state`, `swanctl --list-sas` vào `results/routing_comparison.txt`.
   - Đếm số dòng cấu hình thực (bỏ comment/trống) xuất `results/config_complexity.csv`.
3. **P2.3 — `50_bench.sh` (EXP-5A Raw CPU Throughput):**
   - Gọi `clear_wan_qdisc`, ghi thông số phần cứng vào `results/host_env.txt` (CPU, kernel, AES-NI, phiên bản WG/strongSwan).
   - Chạy `iperf3` (`RUNS=3`, `DUR=10`, `STREAMS=1|4`), lưu raw JSON và append `results/throughput_raw.csv`.

## Kết Quả Để Review & Gates
- Chạy `NG1`, `NG2` trên tất cả script mới.
- Ghi `evidence/phase-2.md` và cập nhật `CURRENT.md`.
