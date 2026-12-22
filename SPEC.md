# VPN Lab (WireGuard vs. IPsec) — Product & Technical Specification (`SPEC.md`)

> **Single Source of Truth (SSOT)** cho project môn **Computer Networks**: *Virtual Private Networks: WireGuard and IPsec (Network-Centric Edition)*.
> - **Nguồn kế thừa:** Nâng cấp từ bản thiết kế lab trong [`friend.md`](./friend.md)
> - **Khung môn học:** Bám sát [`kiến thức.md`](./kiến%20thức.md) (Ch. 1, Ch. 3, Ch. 4, Lec. 8)
> - **Môi trường đích:** 1 VM Ubuntu `22.04` / `24.04` LTS (Linux kernel ≥ `5.6`, `iproute2`, `wireguard-tools`, `strongswan-swanctl`, `iptables`, `conntrack`, `tshark`, `iperf3`, `python3` + `matplotlib`)
> - **Mô hình phát triển:** Strict Spec-Driven Development (SDD) + Repo-Level Agent Harness (`AGENTS.md`)

---

## 1. Tổng Quan, Định Vị & Ánh Xạ Môn Học

### 1.1. Tầm nhìn & Mục tiêu
Thay vì tiếp cận VPN như một bài toán mật mã học thuần tuý, project xây dựng một **bộ lab mạng thực nghiệm tự động hoá hoàn toàn** để phân tích, đo đạc và chứng minh sự khác biệt cốt lõi giữa **WireGuard** và **IPsec (IKEv2 + ESP Tunnel)** dưới góc nhìn **kiến trúc mạng (Network Architecture & Protocol Mechanics)**:
1. **Encapsulation & Overhead** ở tầng L2/L3/L4.
2. **Routing & Forwarding** (*Route-based* vs. *Policy-based*).
3. **Dynamic NAT / PAT Traversal** (NAT table `conntrack`, UDP 51820 vs. NAT-T UDP 4500 vs. AH failure).
4. **MTU, IP Fragmentation, PMTUD & TCP MSS Clamping** (tái hiện & khắc phục *MTU Black Hole*).
5. **Control-Plane Latency & Data-Plane Performance** (Handshake `1-RTT` vs. `2-RTT`, Raw CPU scaling `P=1/P=4` và WAN `100 Mbps / 40 ms RTT` Goodput vs. Bandwidth).
6. **Tự động sinh bằng chứng cho Slide** (bảng Markdown + 4 biểu đồ PNG ≥ 150 DPI + bộ `.pcap` sạch để mở Wireshark).

### 1.2. Ánh xạ trực tiếp với `kiến thức.md`

| Chương trong `kiến thức.md` | Khái niệm trọng tâm | Functional Requirements tương ứng |
| :--- | :--- | :--- |
| **Ch. 1 — Concept of Computer Networks** | TCP/IP layering, Packet Switching, Delay, Bandwidth vs. Throughput | `FR-03` (Encapsulation), `FR-07` (Raw & WAN Goodput / 1-RTT vs 2-RTT) |
| **Ch. 3 — Datalink Layer** | Framing, Ethernet MTU (`1500B`), Header Overhead | `FR-03` (Byte-level overhead), `FR-06` (MTU `1420` & Fragmentation) |
| **Ch. 4 — Network Layer** | Routing & Forwarding Table, Dynamic NAT / PAT (`Inside ↔ Outside IP:Port`), ICMP | `FR-04` (Route-based vs Policy-based), `FR-05` (NAT/PAT Traversal), `FR-06` (PMTUD ICMP Type 3 Code 4) |
| **Lec. 8 — Transport Layer** | TCP 3-way Handshake, MSS, Flow & Congestion Control, UDP vs. TCP | `FR-06` (TCP MSS Clamping & MTU Black Hole), `FR-07` (TCP Goodput dưới WAN loss `0.5%`), `FR-10` (TCP-over-TCP Meltdown) |
| **Lec. 9 — Application Layer** | DNS (Client/Server, UDP/TCP port 53, cấu trúc bản tin) | `FR-11` (EXP-7: Split-Tunnel DNS Leak vs. Encrypted DNS qua VPN tunnel) |
| **Crypto & Security (`friend.md`)** | AEAD (AES-GCM, ChaCha20-Poly1305), Curve25519/ECDH, PFS, HKDF, BLAKE2s, Noise_IKpsk2, Anti-Replay, Cookie DoS | Giữ nguyên 100% chiều sâu trong `FR-10` + kiểm chứng thực tế tại `FR-07` (`ipsec-chacha20`) & `FR-11` (Stealth scan, Live Rekey/PFS, Anti-Spoofing) |

---

## 2. Ranh Giới Kỹ Thuật & Giới Hạn Môi Trường

### 2.1. Kiến trúc thực nghiệm
- Toàn bộ mạng gồm **5 namespace (Core)** hoặc **6 namespace (NAT mode)** chạy trong cùng 1 kernel Linux, liên kết qua cặp `veth`.
- `inet` đóng vai trò Internet công cộng: **chỉ định tuyến các dải IP public** (`203.0.113.0/24`, `198.51.100.0/24`), hoàn toàn không có route tới các dải private (`10.1.0.0/24`, `10.2.0.0/24`, `192.168.100.0/24`).
- Chi tiết địa chỉ IP, cấu hình WireGuard & strongSwan nằm tại [`docs/specs/01-topology-and-core-vpn.md`](./docs/specs/01-topology-and-core-vpn.md).

### 2.2. Giới hạn vật lý/môi trường đã biết (Known Limitations)
1. **CPU dùng chung trong 1 VM:** Tất cả namespace (`hostA`, `gwA`, `inet`, `gwB`, `hostB`) chia sẻ chung CPU của VM. Do đó bài đo `iperf3` không giới hạn tốc độ (`EXP-5A`) phản ánh **năng lực xử lý CPU/crypto** (ảnh hưởng mạnh bởi cờ `AES-NI` và số vCPU), không phải băng thông dây thật — cần ghi rõ trên slide và tách riêng với bài đo **WAN 100 Mbps (`EXP-5C`)**.
2. **GSO/GRO trên `veth`:** `veth` trong Linux có offloading mặc định nên Baseline có thể đạt hàng chục Gbit/s; điều này là bình thường và cần giải thích khi so sánh với VPN (phải mã hoá từng gói).
3. **Chạy 2 daemon `charon` trên 1 máy:** Phải bind-mount `/run/vpnlab-<gw>` đè lên `/run` trong mount namespace của `ip netns exec` để tách biệt `charon.pid` và `charon.vici`, đồng thời đặt AppArmor profile của `charon`/`swanctl` sang chế độ `complain`.
4. **Giới hạn hàng đợi `tc netem`:** Không được gắn `netem` trần với limit mặc định khi đo throughput tốc độ cao; bài đo WAN (`FR-07`) phải dùng phân tầng `htb`/`tbf` (`100mbit`, burst/limit tính theo BDP ≥ 500 KB) kết hợp `netem`.
5. **Kiểm chứng trên Windows host vs. Ubuntu VM:** Môi trường phát triển hiện tại là Windows; do đó **toàn bộ logic parser, tính toán overhead, sinh báo cáo và biểu đồ** phải có bộ **Python Unit Tests offline (`NG3`)** chạy xanh trên Windows, còn các cổng runtime mạng (`NG4..NG6`) chạy trên Ubuntu VM.

---

## 3. Yêu Cầu Chức Năng & Tiêu Chí Nghiệm Thu (`FR` ↔ `AC`)

### `FR-01`: Dựng & Dọn Topology Mạng Cách Ly (Core 5-ns & NAT 6-ns)
- **Spec chi tiết:** [`docs/specs/01-topology-and-core-vpn.md`](./docs/specs/01-topology-and-core-vpn.md)
- **Mô tả:** Cung cấp `00_setup.sh` dựng sạch Core Topology (`hostA`, `gwA`, `inet`, `gwB`, `hostB`) và chế độ `--nat` (chèn thêm `natA` giữa `gwA` và `inet` với `MASQUERADE`), cùng `10_baseline.sh` (bật/tắt plaintext routing) và `99_cleanup.sh` (xoá sạch mọi namespace, tiến trình, socket).
- **Acceptance Criteria:**
  - `AC-01.1`: Ở Core mode (chưa bật VPN/baseline), `gwA` ping `gwB` (public IP `198.51.100.1`) **THÀNH CÔNG**, còn `hostA` (`10.1.0.2`) ping `hostB` (`10.2.0.2`) **THẤT BẠI** (chứng minh Internet không định tuyến IP private).
  - `AC-01.2`: Ở `--nat` mode, `gwA` có WAN IP private `192.168.100.2`, `natA` dịch sang `203.0.113.1` qua `MASQUERADE`; `gwA` ping được `198.51.100.1` và `conntrack -L` trong `natA` ghi nhận bản ghi dịch địa chỉ.
  - `AC-01.3`: `99_cleanup.sh` dọn sạch toàn bộ namespace, tiến trình con (`charon`, `iperf3`, `tcpdump`) và `/run/vpnlab-*`; chạy `00_setup.sh` nhiều lần liên tiếp không lỗi.

### `FR-02`: Triển Khai Tunnel WireGuard & IPsec (strongSwan + Kernel XFRM)
- **Spec chi tiết:** [`docs/specs/01-topology-and-core-vpn.md`](./docs/specs/01-topology-and-core-vpn.md)
- **Mô tả:** Cung cấp `20_wg_up.sh` / `21_wg_down.sh` (WireGuard site-to-site, hỗ trợ cả Core và NAT mode) và `30_ipsec_up.sh` / `31_ipsec_down.sh` (strongSwan IKEv2 + XFRM, hỗ trợ chế độ cấu hình: `esp-aes` mặc định, `esp-chacha20` để so cùng thuật toán, `ah` để test NAT fail, và hỗ trợ tự động NAT-T).
- **Acceptance Criteria:**
  - `AC-02.1`: `20_wg_up.sh` tự sinh cặp khoá Curve25519 (nếu chưa có), bật `wg0` (MTU `1420`), thiết lập handshake, `hostA` ping `hostB` thành công, và tắt sạch IPsec/baseline trước khi bật.
  - `AC-02.2`: `30_ipsec_up.sh` khởi chạy 2 `charon` độc lập trong `gwA`/`gwB`, nạp `swanctl.conf`, dựng `IKE SA` + `CHILD_SA` (`ESP tunnel`, `AES-128-GCM` mặc định), `hostA` ping `hostB` thành công.
  - `AC-02.3`: `30_ipsec_up.sh --profile chacha20` dựng thành công ESP dùng `chacha20poly1305` (nếu kernel hỗ trợ); `30_ipsec_up.sh --profile ah` dựng thành công AH tunnel (`proto 51`) trên Core mode.

### `FR-03`: Thí Nghiệm Encapsulation, Kiểm Tra Rò Rỉ & Tính Overhead Từng Byte (`EXP-1`)
- **Spec chi tiết:** [`docs/specs/02-exp-encap-routing-and-overhead.md`](./docs/specs/02-exp-encap-routing-and-overhead.md)
- **Mô tả:** Bắt gói đồng thời trên `gA-lan` (`inner`) và `gA-wan` (`outer`) với 3 kích thước ICMP payload `s ∈ {56, 500, 996}` (tương ứng `inner ip.len ∈ {84, 528, 1024}` byte), phân tích bằng `tshark` xuất `results/overhead.csv` và kiểm tra rò rỉ plaintext.
- **Acceptance Criteria:**
  - `AC-03.1`: Số gói `icmp` plaintext xuất hiện trên `outer` của `wg` và `ipsec` bằng đúng **`0`**; của `baseline` là **`> 0`**.
  - `AC-03.2`: Kích thước `outer ip.len` thực đo khớp **chính xác 0 byte sai số** so với công thức lý thuyết:
    - `inner = 84B` → WG = `156B` (`+72B`), IPsec ESP AES-GCM = `140B` (`+56B`).
    - `inner = 528B` → WG = `588B` (`+60B`), IPsec ESP AES-GCM = `584B` (`+56B`).
    - `inner = 1024B` → WG = `1084B` (`+60B`), IPsec ESP AES-GCM = `1080B` (`+56B`).
  - `AC-03.3`: Xuất được `results/overhead.csv` đúng schema quy định tại `§4`.

### `FR-04`: Phân Tích Routing, Forwarding & ARP — Route-Based vs. Policy-Based (`EXP-2`)
- **Spec chi tiết:** [`docs/specs/02-exp-encap-routing-and-overhead.md`](./docs/specs/02-exp-encap-routing-and-overhead.md)
- **Mô tả:** `42_routing_inspect.sh` tự động thu thập bảng định tuyến (`ip route`, `ip route get 10.2.0.2`), bảng ARP (`ip -n hostA neigh`, `ip -n gwA link show wg0` mang cờ `POINTOPOINT,NOARP`), XFRM SPD/SAD (`ip xfrm policy`, `ip xfrm state`), trạng thái peer (`wg show`, `swanctl --list-sas`), và thống kê độ phức tạp cấu hình.
- **Acceptance Criteria:**
  - `AC-04.1`: Xuất `results/routing_comparison.txt` và `results/config_complexity.csv` đầy đủ cho cả WireGuard và IPsec.
  - `AC-04.2`: Output thể hiện rõ `10.2.0.0/24 dev wg0` + `POINTOPOINT,NOARP` (WireGuard — Route-based L3, không truyền ARP qua tunnel) đối lập với `dir out/in/fwd ... proto esp mode tunnel` (IPsec — Policy-based) và chênh lệch số dòng cấu hình (~8–10 dòng vs ~30–40 dòng).

### `FR-05`: Thí Nghiệm Dynamic NAT / PAT Traversal (`EXP-3`)
- **Spec chi tiết:** [`docs/specs/03-exp-nat-and-mtu.md`](./docs/specs/03-exp-nat-and-mtu.md)
- **Mô tả:** `60_exp_nat.sh` dựng Topology B (6 namespaces có `natA` chạy `MASQUERADE`), chạy tuần tự 3 kịch bản qua NAT: **(3A) WireGuard**, **(3B) IPsec ESP tự động NAT-T**, **(3C) IPsec AH qua NAT**.
- **Acceptance Criteria:**
  - `AC-05.1`: **(3A) WireGuard qua NAT:** `hostA → hostB` ping thành công mà `gwB` không khai báo trước Endpoint của `gwA`; `conntrack -L` ghi nhận ánh xạ UDP `192.168.100.2:51820 → 203.0.113.1:<port>`; overhead không đổi (`+60B` cho gói `1024B`).
  - `AC-05.2`: **(3B) IPsec ESP NAT-T:** strongSwan tự phát hiện NAT, chuyển sang **UDP 4500 (`espinudp`)**; `hostA → hostB` ping thành công; `outer ip.len` cho gói `1024B` tăng đúng **`+8 byte`** (từ `1080B` lên `1088B`).
  - `AC-05.3`: **(3C) IPsec AH qua NAT:** `hostA → hostB` ping **THẤT BẠI** (`100% packet loss`) và ghi lại bằng chứng gói AH đi qua `natA` bị đổi IP nguồn dẫn đến lỗi xác thực ICV.
  - `AC-05.4`: Lưu đủ `captures/nat_{wg,ipsec_natt,ipsec_ah}.pcap` và `results/nat_report.txt` + `results/nat_summary.csv`.

### `FR-06`: Thí Nghiệm MTU, IP Fragmentation, PMTUD & TCP MSS Clamping (`EXP-4`)
- **Spec chi tiết:** [`docs/specs/03-exp-nat-and-mtu.md`](./docs/specs/03-exp-nat-and-mtu.md)
- **Mô tả:** `61_exp_mtu.sh` thực hiện: **(4A)** quét `ping -M do -s <size>` tìm Path MTU trên Baseline/WG/IPsec và bắt gói ICMP *Fragmentation Needed*; **(4B)** mô phỏng lỗi **MTU Black Hole** (chặn ICMP *Fragmentation Needed* trên `gwA` + hạ MTU WAN) khiến TCP lớn bị treo dù ping nhỏ thông, sau đó khắc phục bằng `iptables -t mangle ... TCPMSS --clamp-mss-to-pmtu`.
- **Acceptance Criteria:**
  - `AC-06.1`: **(4A)** Với WireGuard (`wg0` MTU `1420`), `ping -M do -s 1472` (`1500B`) thất bại và bắt được bản tin **ICMP Type 3 Code 4 (`next-hop MTU = 1420`)** trong `captures/mtu_pmtud_icmp.pcap`; `ping -M do -s 1392` (`1420B`) thành công.
  - `AC-06.2`: **(4B)** Khi bật Black Hole, `ping -s 56` vẫn thành công nhưng truyền TCP lớn (`iperf3`) bị suy giảm/treo rõ rệt; sau khi bật `TCPMSS --clamp-mss-to-pmtu`, `tshark` xác nhận `tcp.options.mss_val` giảm từ `1460` xuống đúng `PMTU - 40` và TCP khôi phục hoàn toàn.
  - `AC-06.3`: Xuất `results/mtu_report.txt` và `results/mtu_sweep.csv`.

### `FR-07`: Benchmark Hiệu Năng — Raw CPU, WAN Handshake (`1-RTT` vs. `2-RTT`) & WAN Goodput (`EXP-5`)
- **Spec chi tiết:** [`docs/specs/04-exp-wan-benchmark-and-roaming.md`](./docs/specs/04-exp-wan-benchmark-and-roaming.md)
- **Mô tả:**
  - `50_bench.sh` **(5A — Raw CPU):** Đo `iperf3` không `tc` (`STREAMS ∈ {1, 4}`, `RUNS = 3`, `DUR = 10s`) cho `baseline`, `wg`, `ipsec` (+ tuỳ chọn `ipsec-chacha20`), ghi `results/throughput_raw.csv` + thông số CPU/AES-NI.
  - `62_exp_wan.sh` **(5B — Handshake Latency):** Đặt `tc netem delay 20ms` mỗi chiều trên `inet` (Base RTT = `40 ms`), đo thời gian thiết lập từ gói handshake đầu đến gói dữ liệu mã hoá đầu tiên qua `tshark` (`RUNS = 3`).
  - `62_exp_wan.sh` **(5C — WAN Goodput):** Đặt phân tầng `tc htb/tbf 100mbit` + `netem delay 20ms` (Base RTT = `40 ms`), đo `iperf3` tại `loss = 0%` và `loss = 0.5%`, đối chiếu với hiệu suất lý thuyết.
- **Acceptance Criteria:**
  - `AC-07.1`: `results/throughput_raw.csv` ghi đủ `label,streams,run,mbps,retransmits,cpu_sender_pct,rtt_avg_ms`.
  - `AC-07.2`: Dưới Base RTT `40 ms`, Handshake Latency đo được cho **WireGuard nằm trong `[38 ms, 55 ms]` (~1-RTT)** và **IPsec IKEv2 nằm trong `[78 ms, 110 ms]` (~2-RTT)** (tỷ lệ IPsec/WG ≈ `2x`).
  - `AC-07.3`: Trên WAN `100 Mbps`, `loss = 0%`, Goodput đo được phản ánh đúng thứ tự `Baseline (~94–96 Mbps) > WG / IPsec (~89–93 Mbps)`, khớp hiệu suất lý thuyết trong biên sai số `≤ 3%`.
  - `AC-07.4`: Xoá sạch `tc qdisc` sau khi kết thúc `62_exp_wan.sh`.

### `FR-08` *(Bonus / P2)*: Thí Nghiệm Roaming — Đổi IP WAN Đột Ngột (`EXP-6`)
- **Spec chi tiết:** [`docs/specs/04-exp-wan-benchmark-and-roaming.md`](./docs/specs/04-exp-wan-benchmark-and-roaming.md)
- **Mô tả:** `63_exp_roaming.sh` đổi IP `gA-wan` từ `203.0.113.1/24` sang `203.0.113.2/24` giữa lúc đang gửi `ping -i 0.2`, đo thời gian mất kết nối & số gói rớt của WireGuard so với IPsec (không MOBIKE).
- **Acceptance Criteria:**
  - `AC-08.1`: WireGuard tự cập nhật Endpoint mới trên `gwB` và khôi phục kết nối tự động (`downtime < 2s`).
  - `AC-08.2`: IPsec (với `mobike = no`) ghi nhận mất gói kéo dài sau khi đổi IP, chứng minh lợi thế roaming tự nhiên của WireGuard.

### `FR-09`: Bộ Tổng Hợp Báo Cáo, Biểu Đồ Tự Động & Orchestrator (`70_report.py`, `run_all.sh`, `demo.sh`)
- **Spec chi tiết:** [`docs/specs/05-reporting-demo-and-theory.md`](./docs/specs/05-reporting-demo-and-theory.md)
- **Mô tả:**
  - `70_report.py`: Đọc toàn bộ CSV trong `results/`, tính trung bình/độ lệch chuẩn, kiểm chứng sai số so với công thức lý thuyết, xuất `results/summary.md` và **4 biểu đồ PNG (`≥ 150 DPI`)** trong `results/charts/`.
  - `run_all.sh`: Chạy trọn bộ `EXP-1 → EXP-5` (+ `--with-bonus` cho `EXP-6`) rồi gọi `70_report.py`.
  - `demo.sh`: Kịch bản demo tương tác 5–7 phút khi thuyết trình (dừng chờ Enter từng bước).
- **Acceptance Criteria:**
  - `AC-09.1`: `70_report.py` chạy sạch với cả dữ liệu thật lẫn dữ liệu fixture (pass toàn bộ unit test `NG3`), xử lý an toàn khi thiếu 1 số file CSV tuỳ chọn (không crash).
  - `AC-09.2`: Sinh đủ 4 file PNG: `01_overhead_breakdown.png`, `02_throughput_raw.png`, `03_wan_handshake_rtt.png`, `04_wan_goodput_efficiency.png`.
  - `AC-09.3`: `demo.sh` chạy mạch lạc, có sẵn bước xem NAT/MTU/Wireshark tóm tắt trong 5–7 phút.

### `FR-10`: Tài Liệu Lý Thuyết Đầy Đủ (Network + Full Crypto) & Bộ Q&A Bảo Vệ (`docs/theory_network.md`)
- **Spec chi tiết:** [`docs/specs/05-reporting-demo-and-theory.md`](./docs/specs/05-reporting-demo-and-theory.md)
- **Mô tả:** Kế thừa **100% phần lý thuyết mật mã & bảo mật** từ `friend.md` (AEAD, ECDH/Curve25519, PFS, HKDF, BLAKE2s, SipHash24, Noise_IKpsk2, Anti-replay, Cookie DoS, chi tiết header AH/ESP & IKEv2) và bổ sung sâu phần **Computer Networks** (Encapsulation, ARP/`NOARP`, Routing/Forwarding + IPsec `xfrm` interface, NAT/PAT, MTU/MSS, TCP-over-TCP Meltdown, CRC vs AEAD, Processing Delay $d_{proc}$, DNS Leak) kèm 22 câu hỏi Q&A bảo vệ.
- **Acceptance Criteria:**
  - `AC-10.1`: Giữ trọn vẹn toàn bộ thuật toán, header và bảng mật mã của `friend.md` + đủ sơ đồ gói tin ASCII cho Tunneling, ESP/AH, WireGuard, NAT-T, IKEv2 vs Noise IK.
  - `AC-10.2`: Có bảng tổng hợp so sánh WireGuard vs. IPsec theo 14 tiêu chí Network, Crypto & Vận hành.

### `FR-11`: Thí Nghiệm Bảo Mật Thực Chiến & DNS Leak (`EXP-7`: Stealth, Live Rekey/PFS, Anti-Spoofing, DNS Port 53)
- **Spec chi tiết:** [`docs/specs/04-exp-wan-benchmark-and-roaming.md`](./docs/specs/04-exp-wan-benchmark-and-roaming.md) (§5)
- **Mô tả:** `64_exp_security_dns.sh` kiểm chứng 4 cơ chế thực tế:
  1. **Stealth / Port Scan:** Từ `inet` gửi gói UDP thăm dò tới `gwB:51820` (WG) vs `gwB:500` (IKEv2) → đo số gói phản hồi.
  2. **Live Rekey (PFS):** Gọi `swanctl --rekey --child lan-to-lan` giữa lúc đang ping → chụp SPI trước/sau chứng minh đổi khoá nóng không đứt kết nối.
  3. **Anti-Spoofing ACL:** Gửi gói có IP nguồn giả mạo (`10.99.0.2`) không thuộc `AllowedIPs` / `SPD` → xác nhận bị drop ở kernel.
  4. **DNS Leak (Lec. 9 — UDP 53):** Gửi bản tin DNS query chuẩn (`UDP 53`) trong chế độ Split-Tunnel ra DNS ngoài (`inet`) vs DNS nội bộ qua tunnel (`10.2.0.2:53`) → đếm gói `dns` plaintext lộ trên `inet`.
- **Acceptance Criteria:**
  - `AC-11.1`: WireGuard trả `0` gói phản hồi trước gói thăm dò chưa xác thực trên UDP 51820; IPsec IKEv2 ghi nhận phản hồi/xử lý trên UDP 500.
  - `AC-11.2`: `swanctl --rekey` sinh cặp SPI mới khác SPI cũ trong `ip xfrm state` trong khi `hostA → hostB` ping vẫn thông.
  - `AC-11.3`: Gói nguồn giả mạo `10.99.0.2` bị chặn (`0` gói đến `hostB`).
  - `AC-11.4`: DNS query ngoài tunnel lộ `> 0` gói `dns` plaintext trên `inet`; DNS query qua tunnel có đúng `0` gói `dns` plaintext trên `inet`.

---

## 4. Quy Ước Schema Đầu Ra (`results/*.csv`)

Tất cả script đo đạc phải xuất đúng header CSV sau để `70_report.py` parse deterministic:

| File CSV | Header chuẩn | Nguồn sinh |
| :--- | :--- | :--- |
| `overhead.csv` | `scenario,ping_payload,inner_ip_len,outer_ip_len,overhead_bytes,theoretical_overhead,efficiency_pct,plaintext_icmp_leaks` | `41_analyze.sh` |
| `config_complexity.csv` | `vpn,gateway,config_file,effective_lines,total_lines,runtime_daemons,kernel_objects` | `42_routing_inspect.sh` |
| `throughput_raw.csv` | `label,streams,run,mbps,retransmits,cpu_sender_pct,rtt_avg_ms,rtt_mdev_ms` | `50_bench.sh` |
| `nat_summary.csv` | `case_name,vpn,nat_active,transport_proto,dst_port,ping_success,inner_ip_len,outer_ip_len,overhead_bytes,conntrack_entries` | `60_exp_nat.sh` |
| `mtu_sweep.csv` | `scenario,payload_size,inner_ip_len,df_pass,icmp_frag_needed_mtu` | `61_exp_mtu.sh` |
| `wan_handshake.csv` | `vpn,base_rtt_ms,run,handshake_ms,packets_before_data,theoretical_rtts` | `62_exp_wan.sh` |
| `wan_goodput.csv` | `label,rate_mbps,delay_each_ms,loss_pct,run,goodput_mbps,retransmits,efficiency_pct` | `62_exp_wan.sh` |
| `security_dns.csv` | `test_name,vpn,expected,observed,pass` | `64_exp_security_dns.sh` |

---

## 5. Bảng Out of Scope (Chặn Scope Creep)

Những hạng mục sau **KHÔNG nằm trong phạm vi** project hiện tại:
- ❌ Dựng nhiều VM thật, GNS3/EVE-NG, hoặc router Cisco/MikroTik phần cứng.
- ❌ Triển khai PKI/CA X.509, LDAP/RADIUS, EAP hoặc Web UI quản trị VPN.
- ❌ Test IPv6 (IPv6 bị tắt chủ động trong namespace để file `.pcap` sạch, chỉ nhắc lý thuyết MTU `1420 = 1500 - 80`).
- ❌ Benchmark OpenVPN / Tailscale trong lab (chỉ phân tích so sánh lý thuyết TCP-over-TCP Meltdown & bối cảnh).
- ❌ Làm file PowerPoint `.pptx` trong giai đoạn implement lab (sẽ thực hiện ở giai đoạn Slide riêng sau khi chạy lab xong).

---

## 6. Decision Log

| ID | Quyết định | Lý do |
| :--- | :--- | :--- |
| `DEC-01` | Giữ mô hình **5-ns Core Topology** của `friend.md` và tách **6-ns NAT Topology (`--nat`)** cho `EXP-3` | Giữ Core Topology cực sạch dễ trình bày, đồng thời test được Dynamic NAT/PAT thật mà không làm rối các bài đo khác. |
| `DEC-02` | Dùng `iptables MASQUERADE` + `conntrack -L` cho `EXP-3` | Khớp trực tiếp bảng NAT Table (`Inside IP:Port ↔ Outside IP:Port`) trong `kiến thức.md` Ch. 4. |
| `DEC-03` | Tách hẳn **Raw CPU Bench (`50_bench.sh`)** và **WAN Shaper Bench (`62_exp_wan.sh`)** | Tránh sai số `tc netem` bóp throughput ở bài Raw CPU, đồng thời chứng minh được cả **CPU scaling** lẫn **Network Link Goodput & 1-RTT/2-RTT**. |
| `DEC-04` | Hỗ trợ thêm `--profile chacha20` và `--profile ah` trong `30_ipsec_up.sh` | Cho phép so sánh công bằng cùng thuật toán mã hoá với WireGuard và chứng minh trực tiếp lỗi AH qua NAT. |
| `DEC-05` | Viết `70_report.py` + bộ `unittest` offline (`NG3`) chạy được trên cả Windows và Ubuntu | Cho phép verify logic tính toán, parser và vẽ biểu đồ ngay trên máy dev Windows trước khi đưa lên Ubuntu VM. |
| `DEC-06` | Dùng `strongSwan swanctl` (VICI) thay vì `ipsec.conf` cũ | Hiện đại, hỗ trợ nhiều profile rõ ràng, dễ cô lập 2 instance `charon` qua socket `unix:///run/vpnlab-<gw>/charon.vici`. |
| `DEC-07` | Giữ nguyên `friend.md` và `kiến thức.md` không sửa đè; tạo mới toàn bộ bản nâng cấp trong `vpnlab/` và `docs/` | Bảo toàn tài liệu tham khảo gốc của người dùng để dễ đối chiếu. |

---

## 7. Debug, Defect Log & Mandatory Regression Policy

### 7.1. Quy tắc xử lý lỗi
1. Mọi lỗi khi chạy trên Ubuntu VM (VD: `charon` fail, AppArmor chặn, `tshark` field rỗng, `tc` báo lỗi kernel module) phải thu thập log (`vpnlab/logs/*.log`, `dmesg`, exit code) trước khi sửa.
2. Ghi sự cố vào `§7.2 Defect Log` bên dưới kèm nguyên nhân gốc và cách vá.
3. Nếu lỗi nằm ở parser/report (`70_report.py`), bắt buộc thêm 1 regression test vào `vpnlab/tests/`.

### 7.2. Defect Log
| ID | Triệu chứng | Nguyên nhân gốc (Root Cause) | Cách khắc phục | Trạng thái |
| :--- | :--- | :--- | :--- | :---: |
| `BUG-01` | `41_analyze.sh` báo `ipsec` có `9` gói ICMP plaintext trên `ipsec_outer.pcap` dù 9/9 mức overhead khớp 0-byte | Bắt `outer` tại `gwA` (`gA-wan`): kernel Linux XFRM giải mã ESP rồi re-inject gói ICMP Reply đã giải mã ngược lại stack gắn cùng ingress `gA-wan`, khiến `tcpdump` trên `gwA` thấy cả gói sau giải mã | Chuyển điểm bắt `outer` trong `40_capture.sh` sang router `inet` (`i-a`) — đúng góc nhìn kẻ nghe lén trên dây Internet (`not arp`) | **FIXED** |
| `BUG-02` | `62_exp_wan.sh` dừng ở dòng 152 với lỗi `label: 8s: value too great for base` | Trong Bash, `${label:8s}` bị hiểu là substring expansion thay vì format chuỗi | Thay bằng `printf "  [WAN %-8s ...]" "$label"` | **FIXED** |
