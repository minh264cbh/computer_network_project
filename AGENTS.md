# VPN Lab (WireGuard vs. IPsec) — Repo-Level Agent Harness (`AGENTS.md`)

> Bộ luật thực thi **Strict Spec-Driven Development (SDD)** cho project môn **Computer Networks**: *Virtual Private Networks: WireGuard and IPsec (Network-Centric Edition)*.
> Kế thừa mô hình Linux Network Namespaces từ `friend.md`, nâng cấp trọng tâm vào tầng Mạng (L3) & tầng Giao vận (L4) theo `kiến thức.md`.

---

## 1. Startup Protocol (Progressive Disclosure)
Khi bắt đầu session mới, agent **PHẢI** đọc theo đúng thứ tự:
1. `CURRENT.md` (≤ 30 dòng): phase hiện tại, trạng thái gates, blockers, `Next Action`.
2. `PLAN.md` và đúng file `plans/phase-X-*.md` của phase đang làm.
3. Đọc đúng spec liên quan trong `docs/specs/` (không load toàn bộ nếu chưa cần):
   - `01-topology-and-core-vpn.md` (Topology 5-ns / 6-ns NAT, IP plan, WG & strongSwan XFRM isolation)
   - `02-exp-encap-routing-and-overhead.md` (EXP-1 Overhead/Leak Check & EXP-2 Routing/Forwarding)
   - `03-exp-nat-and-mtu.md` (EXP-3 NAT/PAT Traversal & EXP-4 MTU/PMTUD/TCP MSS Clamping)
   - `04-exp-wan-benchmark-and-roaming.md` (EXP-5 Raw CPU vs. WAN 100Mbps/40ms Handshake & Goodput, EXP-6 Roaming)
   - `05-reporting-demo-and-theory.md` (`70_report.py` schemas & charts, `run_all.sh`, `demo.sh`, `docs/theory_network.md`)
4. Đọc `docs/tests/test-matrix.md` để đối chiếu đúng `FR ↔ AC ↔ TC ↔ Gate`.

---

## 2. Quy Tắc Bất Biến (Non-Negotiable Invariants)
- **GIỮ NGUYÊN NỀN TẢNG 1-VM LINUX NAMESPACES:** Toàn bộ topology chạy cách ly trong Linux `ip netns`, **tuyệt đối không** sửa bảng định tuyến, `iptables`, `xfrm`, hoặc `tc` của host/VM gốc ngoài namespace.
- **LINE ENDINGS CHUẨN UNIX (LF):** 100% file `*.sh` và `*.py` phải lưu bằng **LF (`\n`)**, tuyệt đối không có CRLF (`\r\n`).
- **AN TOÀN & IDEMPOTENT:** Mọi script khởi tạo (`00_setup.sh`, `20_wg_up.sh`, `30_ipsec_up.sh`, `60_exp_*.sh`) phải tự dọn trạng thái cũ trước khi dựng mới; chạy lặp lại nhiều lần không báo lỗi `File exists` hay rò tiến trình `charon`/`iperf3`/`tcpdump`.
- **TRUNG THỰC SỐ LIỆU:** Không bao giờ bịa hoặc suy diễn kết quả benchmark/pcap. Khi chưa chạy trên Ubuntu VM, phải ghi rõ `Chưa chạy (cần Ubuntu VM)` trong `evidence/phase-X.md`.
- **TÁCH BẠCH SDD ZONE:**
  - *Strict SDD Zone:* Toàn bộ script mạng (`vpnlab/scripts/*.sh`), parser & công thức (`vpnlab/scripts/70_report.py`), unit tests (`vpnlab/tests/*.py`), CSV schemas.
  - *Flexible Content Zone:* Cách trình bày văn phong trong `docs/theory_network.md`, bảng màu/layout biểu đồ (miễn đủ nhãn & ≥ 150 DPI).

---

## 3. Hard Harness Gates (`NG1..NG6`)

| Gate | Môi trường | Lệnh kiểm chứng | Mục đích |
| :--- | :--- | :--- | :--- |
| **NG1: Shell & LF Check** | Windows / Linux | Python/PowerShell check 0 CRLF + `bash -n vpnlab/scripts/*.sh` | Đảm bảo không lỗi cú pháp bash & không dính `\r` |
| **NG2: Static Lint** | Windows / Linux | `shellcheck vpnlab/scripts/*.sh` *(nếu có)* + `python3 -m py_compile vpnlab/scripts/70_report.py` | Phát hiện lỗi quoting, biến chưa khai báo, lỗi Python |
| **NG3: Offline Unit Tests** | Windows / Linux | `python -m unittest discover -s vpnlab/tests -v` | Test công thức overhead, parser `tshark`/`iperf3`/CSV, chart generator trên fixture (không cần VM) |
| **NG4: Core Lab Verify** | Ubuntu VM (`sudo`) | `00_setup.sh` → `EXP-1` (`40/41`) → `EXP-2` (`42`) → `50_bench.sh` | Xác nhận 0 gói ICMP leak, overhead lệch 0 byte, routing đúng |
| **NG5: Network Upgrades Verify** | Ubuntu VM (`sudo`) | `60_exp_nat.sh` → `61_exp_mtu.sh` → `62_exp_wan.sh` *(+ `63`)* | Xác nhận NAT-T (+8B) & AH fail, ICMP Frag Needed + MSS clamp, 1-RTT vs 2-RTT |
| **NG6: E2E Report & Cleanup** | Ubuntu VM (`sudo`) | `run_all.sh` → `70_report.py` → `demo.sh` → `99_cleanup.sh` | Sinh đủ CSV + 4 PNG ≥ 150 DPI + `ip netns list` trống sau cleanup |

> Không báo hoàn thành Phase nếu chưa chạy đủ các Gate khả dụng và ghi kết quả trung thực (`PASS` / `FAIL` / `Chưa chạy`) vào `evidence/phase-X.md`.

---

## 4. Circuit Breaker
Dừng ngay và báo cáo người dùng nếu:
1. Bất kỳ cổng `NG1..NG6` nào fail liên tiếp sau 2 lần sửa có căn cứ.
2. strongSwan `charon` bị AppArmor hoặc thiếu plugin `vici`/`chacha20` trên Ubuntu VM mà không thể tự cấu hình an toàn.
3. Kết quả đo thực tế lệch bất thường so với lý thuyết (VD: overhead sai byte, RTT không khớp `tc netem`) hoặc có mâu thuẫn trong Spec cần quyết định lại.
