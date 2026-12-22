# Spec 05 — Reporting (`70_report.py`), Orchestrator, Demo & Theory Doc

> **Bao phủ:** `FR-09`, `FR-10` | **Mục tiêu:** Tự động hoá hoàn toàn khâu tổng hợp kết quả & vẽ biểu đồ để cắm thẳng vào Slide thuyết trình.

---

## 1. Đặc Tả `vpnlab/scripts/70_report.py`

### 1.1. Giao diện CLI
```bash
python3 vpnlab/scripts/70_report.py [--results-dir vpnlab/results] [--out-dir vpnlab/results]
```
- Chạy độc lập không cần `sudo`, tương thích Python `3.9+` trên cả **Windows** và **Ubuntu**.
- Chỉ dùng thư viện chuẩn (`csv`, `json`, `math`, `pathlib`, `statistics`, `argparse`) + `matplotlib` (dùng backend `Agg` headless không cần X11/display).
- Nếu thiếu 1 file CSV tuỳ chọn (VD chưa chạy `EXP-3` hay `EXP-6`), bỏ qua mục đó một cách duyên dáng và ghi chú *(Chưa có dữ liệu)* trong `summary.md` — **không crash**.

### 1.2. Hàm lõi cần tách rõ để Unit Test (`NG3`)
1. `calc_theoretical_overhead(protocol: str, inner_ip_len: int, nat_t: bool = False) -> int`
   - Hỗ trợ `baseline`, `wg`, `ipsec` (`esp-aes` / `esp-chacha20`), có tuỳ chọn `nat_t=True` (+8B cho IPsec).
2. `calc_efficiency_pct(inner_len: int, outer_len: int) -> float`
3. `summarize_throughput(rows: list[dict]) -> list[dict]` (gom nhóm theo `(label, streams)` tính `mean`, `stdev`, `n`).
4. `summarize_handshake(rows: list[dict]) -> list[dict]` (tính trung bình `handshake_ms`, kiểm tra tỷ lệ `IPsec / WG`).
5. `generate_summary_markdown(results_dir: Path) -> str`
6. `generate_charts(results_dir: Path, charts_dir: Path) -> list[Path]`

### 1.3. Đặc tả 4 Biểu Đồ PNG cho Slide (`results/charts/`)
Tất cả biểu đồ: độ phân giải **180 DPI** (≥ 150 DPI), kích thước tỷ lệ `16:9` nhẹ (`8×4.8 inch`), font rõ ràng không bị chồng nhãn, có value labels ngay trên từng cột, palette nhất quán toàn bài:
- **Baseline:** Xám thép (`#64748B`)
- **WireGuard:** Xanh lam đậm (`#2563EB`)
- **IPsec (AES-GCM):** Cam hổ phách (`#EA580C`)
- **IPsec (ChaCha20 / NAT-T):** Tím mận (`#7C3AED`)

| File PNG | Loại biểu đồ | Dữ liệu đầu vào | Thông điệp trên Slide |
| :--- | :--- | :--- | :--- |
| `01_overhead_breakdown.png` | Grouped Bar Chart | `overhead.csv` (+ NAT-T từ `nat_summary.csv` nếu có) | So sánh Overhead (bytes) & Efficiency (%) ở 3 kích thước gói (`84B`, `528B`, `1024B`) + mức tăng `+8B` khi qua NAT-T |
| `02_throughput_raw.png` | Grouped Bar Chart + error bar (stdev) | `throughput_raw.csv` | So sánh Throughput CPU-bound ở `P=1` và `P=4` streams (thể hiện khả năng mở rộng đa lõi của WG vs. AES-NI của IPsec) |
| `03_wan_handshake_rtt.png` | Bar Chart + đường tham chiếu `1-RTT (40ms)` & `2-RTT (80ms)` | `wan_handshake.csv` | Chứng minh trực quan WireGuard thiết lập nhanh gấp đôi IPsec IKEv2 (`1-RTT` vs `2-RTT`) |
| `04_wan_goodput_efficiency.png` | Grouped Bar Chart (`0% loss` & `0.5% loss`) + đường lý thuyết | `wan_goodput.csv` | So sánh Goodput trên WAN `100 Mbps / 40 ms` khớp hiệu suất lý thuyết (~96% vs ~92%) |

---

## 2. Đặc Tả `run_all.sh` (End-to-End Runner)

```bash
sudo ./run_all.sh [--with-chacha20] [--with-bonus] [--quick]
```
- `--quick`: giảm `RUNS=1 DUR=5` để smoke test nhanh trong ~2 phút.
- Mặc định (`RUNS=3 DUR=10`): chạy tuần tự toàn bộ `EXP-1` → `EXP-5`:
  1. `00_setup.sh` (Core)
  2. Baseline: `10_baseline.sh on` → `40_capture.sh baseline` → `50_bench.sh baseline` (`P=1`, `P=4`) → `10_baseline.sh off`
  3. WireGuard: `20_wg_up.sh` → `40_capture.sh wg` → `42_routing_inspect.sh wg` → `50_bench.sh wg` (`P=1`, `P=4`) → `21_wg_down.sh`
  4. IPsec: `30_ipsec_up.sh` → `40_capture.sh ipsec` → `42_routing_inspect.sh ipsec` → `50_bench.sh ipsec` (`P=1`, `P=4`) → `31_ipsec_down.sh`
  5. *(Nếu `--with-chacha20`)*: chạy `50_bench.sh ipsec-chacha20`
  6. `41_analyze.sh` → `results/overhead.csv`
  7. `61_exp_mtu.sh` (EXP-4)
  8. `62_exp_wan.sh` (EXP-5B/C)
  9. `60_exp_nat.sh` (EXP-3 — chuyển sang 6-ns NAT rồi tự dọn)
  10. *(Nếu `--with-bonus`)*: `63_exp_roaming.sh` (EXP-6)
  11. `python3 70_report.py` → `results/summary.md` + `results/charts/*.png`
  12. `99_cleanup.sh` (dọn sạch sau cùng).

---

## 3. Đặc Tả `demo.sh` (Kịch Bản Thuyết Trình 5–7 Phút)

Chạy tương tác từng bước (nhấn `Enter` để qua bước), ưu tiên trực quan cao:
- **B1 (45s):** Dựng Core Topology (`00_setup.sh`) — chỉ rõ `gwA→gwB` thông nhưng `hostA→hostB` bị chặn.
- **B2 (45s):** Bật Baseline — `tcpdump` trên `inet` thấy lộ IP `10.1.0.2 → 10.2.0.2` & ICMP plaintext.
- **B3 (1m15s):** Bật WireGuard — show `ip route` (`10.2.0.0/24 dev wg0`, Route-based), `wg show`, `tcpdump` trên `inet` chỉ thấy `UDP 51820`.
- **B4 (1m15s):** Bật IPsec — show `ip xfrm policy` + `ip xfrm state` (Policy-based SPD/SAD), `tcpdump` chỉ thấy `ESP (proto 50)`.
- **B5 (1m):** Demo nhanh PMTUD (`ping -M do -s 1472` nhận ICMP *Frag Needed MTU 1420*) hoặc tóm tắt bảng kết quả NAT/WAN/Overhead đã chạy sẵn từ `results/summary.md`.

---

## 4. Đặc Tả Tài Liệu Lý Thuyết `docs/theory_network.md`

Giữ nguyên **100% chiều sâu Crypto & Security** từ `friend.md` đồng thời mở rộng toàn diện góc nhìn **Computer Networks** (phủ đủ Ch. 1 → Lec. 9 trong `kiến thức.md`), gồm 10 mục:
1. **Bài toán nối 2 LAN qua Internet & Mô hình Overlay/Underlay** (Ch. 1 & Ch. 4).
2. **Encapsulation, Phân tầng TCP/IP & ARP (`NOARP` L3 vs. L2 VPN)** (sơ đồ cấu trúc gói tin byte-by-byte: Baseline, AH, ESP Tunnel/Transport, WireGuard UDP, NAT-T).
3. **Nền tảng Mật mã học ứng dụng trong VPN (Full Crypto Depth từ `friend.md`)** (Symmetric AES/ChaCha20, MAC/HMAC, AEAD AES-GCM & ChaCha20-Poly1305, ECDH/Curve25519, PFS, PSK, PKI/X.509, HKDF, BLAKE2s, SipHash24, Nonce/IV; đối chiếu **Error Control CRC/Checksum Ch. 3** vs. **Cryptographic Integrity & Anti-Replay**).
4. **Kiến trúc IPsec toàn diện** (AH RFC 4302, ESP RFC 4303, Transport vs. Tunnel, SA/SPD/SAD/PAD trên Linux XFRM, IKEv2 2-RTT RFC 7296, NAT-T UDP 4500 RFC 3948, và IPsec Route-Based hiện đại `xfrm` interface / VTI).
5. **Kiến trúc WireGuard toàn diện** (Bộ mật mã cố định `Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s`, Route-based `wg0`, Cryptokey Routing `AllowedIPs`, Handshake 1-RTT, Rekey 120s, Cookie DoS, Stealth, Roaming, hạn chế).
6. **Các bài toán Mạng cốt lõi của VPN:** Overhead & Efficiency, Processing Delay & Jitter ($d_{proc}$), Dynamic NAT/PAT Traversal, MTU/Fragmentation/PMTUD & TCP MSS Clamping, **TCP-over-TCP Meltdown** (Lec. 8), và **Split-Tunnel vs. Full-Tunnel & DNS Leak** (Lec. 9).
7. **Bảng So Sánh Tổng Hợp WireGuard vs. IPsec** (14 tiêu chí Network, Crypto & Vận hành).
8. **22 Câu Hỏi Q&A Bảo Vệ Toàn Diện** (đủ cả câu hỏi Crypto từ `friend.md` và câu hỏi Network xoáy vào Routing, ARP, NAT, MTU/MSS, TCP-over-TCP, DNS Leak, 1-RTT/2-RTT).
