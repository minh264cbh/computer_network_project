# Phase 3: Network Upgrades — EXP-3 (NAT), EXP-4 (MTU/MSS), EXP-5 (WAN) & EXP-6 (Roaming)

- **Prerequisite:** `Phase 1` hoàn tất (`NG1`, `NG2` PASS).
- **Specs cần đọc:**
  - [`docs/specs/03-exp-nat-and-mtu.md`](../docs/specs/03-exp-nat-and-mtu.md)
  - [`docs/specs/04-exp-wan-benchmark-and-roaming.md`](../docs/specs/04-exp-wan-benchmark-and-roaming.md) (§2–§4)
- **FR bao phủ:** `FR-05`, `FR-06`, `FR-07` (Phần 5B/5C), `FR-08`

## Atomic Steps
1. **P3.1 — `60_exp_nat.sh` (EXP-3: Dynamic NAT / PAT Traversal):**
   - Dựng `00_setup.sh --nat` (6 namespaces có `natA` `MASQUERADE`).
   - Thực thi tuần tự Case 3A (WireGuard qua NAT), Case 3B (IPsec ESP tự chuyển NAT-T UDP 4500, kiểm chứng `+8B`), Case 3C (IPsec AH qua NAT thất bại).
   - Dump `conntrack -L`, `wg show`, `ip xfrm state` vào `results/nat_report.txt` và ghi `results/nat_summary.csv`.
2. **P3.2 — `61_exp_mtu.sh` (EXP-4: MTU, PMTUD & TCP MSS Clamping):**
   - Part 4A: Quét `ping -M do -s {1472,1420,1392,1372}` trên `baseline`, `wg`, `ipsec`; bắt ICMP Type 3 Code 4 (`MTU 1420`) vào `captures/mtu_pmtud_icmp.pcap`; ghi `results/mtu_sweep.csv`.
   - Part 4B: Giả lập MTU Black Hole trên `gwA`, chứng minh ping nhỏ thông nhưng `iperf3` TCP stall; bật `iptables -t mangle ... TCPMSS --clamp-mss-to-pmtu`, xác nhận `tcp.options.mss_val` giảm `1460 → 1380` và TCP khôi phục; ghi `results/mtu_report.txt` rồi dọn sạch `iptables`.
3. **P3.3 — `62_exp_wan.sh` (EXP-5B/C: WAN Handshake RTT & 100 Mbps Goodput):**
   - Gắn `trap clear_wan_qdisc EXIT` đảm bảo không rò cấu hình `tc`.
   - Part 5B: `tc netem delay 20ms` mỗi chiều (Base RTT `40 ms`), đo thời gian Handshake bằng `tshark` (`RUNS=3`) cho WireGuard (~1-RTT) vs IPsec IKEv2 (~2-RTT) → `results/wan_handshake.csv`.
   - Part 5C: `tc tbf 100mbit` + `netem delay 20ms` tại `loss = 0%` và `0.5%`, đo `iperf3` cho `baseline`, `wg`, `ipsec` → `results/wan_goodput.csv`.
4. **P3.4 — `63_exp_roaming.sh` (EXP-6 Bonus: Roaming Test):**
   - Đổi IP `gA-wan` (`203.0.113.1 → 203.0.113.2`) giữa chừng lúc đang gửi `ping -i 0.2`, so sánh thời gian khôi phục WireGuard vs IPsec (`--no-mobike`) → `results/roaming_report.txt`.

## Kết Quả Để Review & Gates
- Chạy `NG1`, `NG2` trên toàn bộ `60..63_exp_*.sh`.
- Ghi `evidence/phase-3.md` và cập nhật `CURRENT.md`.
