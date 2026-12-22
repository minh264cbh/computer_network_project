# Phase 5: Ubuntu VM Verification, Evidence Collection & Slide Handoff

- **Prerequisite:** `Phase 4` hoàn tất (`NG1`, `NG2`, `NG3` PASS 100%).
- **Specs cần đọc:** [`docs/tests/test-matrix.md`](../docs/tests/test-matrix.md)
- **FR bao phủ:** Toàn bộ `FR-01..FR-10`

## Atomic Steps
1. **P5.1 — Chuẩn bị môi trường Ubuntu VM:**
   - Cài đủ gói theo `SPEC.md` (`iproute2`, `iputils-ping`, `iptables`, `conntrack`, `tcpdump`, `tshark`, `iperf3`, `wireguard-tools`, `strongswan`, `strongswan-swanctl`, `apparmor-utils`, `python3`, `python3-matplotlib`).
   - Tắt service `strongswan-starter` mặc định để không đụng `charon` trong namespace.
   - Copy thư mục `vpnlab/` vào VM (`~/vpnlab`) và cấp quyền thực thi `chmod +x ~/vpnlab/scripts/*.sh`.
2. **P5.2 — Smoke Test & Core Gates (`NG4`):**
   - Chạy `sudo ./run_all.sh --quick` để kiểm tra toàn bộ luồng đầu-cuối trong ~2 phút.
   - Xác minh `TC-02..TC-10`, `TC-16`: 0 gói ICMP leak, overhead lệch 0 byte, bảng routing & XFRM sạch.
3. **P5.3 — Full Run & Network Upgrade Gates (`NG5`, `NG6`):**
   - Chạy `sudo ./run_all.sh --with-chacha20 --with-bonus` để thu dữ liệu đo chính thức (`RUNS=3`, `DUR=10`).
   - Xác minh `TC-11..TC-15`, `TC-17..TC-19`, `TC-23`: NAT-T +8B & AH fail, ICMP Frag Needed + TCP MSS clamp `1460→1380`, Handshake `~40ms` vs `~80ms`, WAN 100Mbps Goodput, và 4 file biểu đồ PNG trong `results/charts/`.
   - Chạy thử `sudo ./demo.sh` 1 lần và kiểm tra `sudo ip netns list` rỗng sau `99_cleanup.sh`.
4. **P5.4 — Đóng gói Bằng chứng & Bàn giao sang Giai đoạn Slide:**
   - Copy thư mục `results/` và các `.pcap` tiêu biểu về workspace (hoặc ghi đường dẫn ảnh Wireshark).
   - Điền đầy đủ trạng thái `PASS/FAIL` cho `TC-01..TC-24` vào `evidence/phase-5.md` và cập nhật `CURRENT.md`.
   - Khởi động giai đoạn thiết kế **Slide thuyết trình** dựa trên số liệu thật + 4 biểu đồ PNG + `docs/theory_network.md`.

## Kết Quả Để Review & Gates
- `NG4`, `NG5`, `NG6` đều `PASS` 100% trên Ubuntu VM.
- Có sẵn trọn bộ dữ liệu thật + biểu đồ + ảnh Wireshark sẵn sàng lên Slide.
