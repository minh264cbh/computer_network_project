# Virtual Private Networks: WireGuard và IPsec — Lý Thuyết Toàn Diện (Network + Full Crypto)

> Tài liệu lý thuyết chuẩn hoá cho project môn **Computer Networks**, kế thừa trọn vẹn **100% chiều sâu mật mã & an ninh** từ `friend.md` đồng thời mở rộng toàn diện góc nhìn **kiến trúc mạng L2/L3/L4/L7** bám sát giáo trình `kiến thức.md` (Ch. 1 → Lec. 9) để phục vụ trực tiếp cho slide thuyết trình và phần Q&A bảo vệ.

---

## 1. Bài Toán Nối Hai Mạng LAN & Mô Hình Overlay / Underlay

### 1.1. Tại sao cần VPN?
Trước đây doanh nghiệp thuê **kênh riêng vật lý (leased line, MPLS)** để nối các chi nhánh. Cách này an toàn nhưng rất đắt đỏ. **VPN (Virtual Private Network)** dựng một mạng riêng *trên* hạ tầng công cộng (Internet), tận dụng chi phí thấp của Internet nhưng giải quyết bài toán cốt lõi: **Internet là môi trường chuyển mạch gói không tin cậy** — router trên Internet không định tuyến địa chỉ private (`10.0.0.0/8`, `192.168.0.0/16`) và bất kỳ nút trung gian nào cũng có thể nghe lén, sửa đổi hoặc giả mạo gói tin.

### 1.2. Phân loại VPN theo mô hình & tầng TCP/IP
- **Theo mô hình triển khai:**
  - **Site-to-Site (Gateway-to-Gateway — trọng tâm project):** Nối hai mạng LAN (`10.1.0.0/24` ↔ `10.2.0.0/24`) qua hai VPN gateway (`gwA`, `gwB`). Host trong LAN không cần cài phần mềm VPN.
  - **Remote-Access (Client-to-Site):** Một thiết bị đơn lẻ (laptop/điện thoại) kết nối từ xa vào mạng nội bộ.
- **Theo tầng mô hình OSI / TCP-IP (`kiến thức.md` Ch. 1):**
  - **Tầng 2 (Datalink):** L2TP, VXLAN+IPsec, OpenVPN TAP — bọc nguyên Ethernet frame (mang theo cả MAC và broadcast ARP).
  - **Tầng 3 (Network — IPsec, WireGuard):** Bọc nguyên gói IP (`IP packet`). Gọn nhẹ, không mang rác broadcast L2 qua WAN.
  - **Tầng 4–7 (Transport/Application):** TLS/SSL VPN (OpenVPN TUN, Cisco AnyConnect).

### 1.3. Tunneling: Underlay vs. Overlay
**Tunneling** đặt *toàn bộ gói tin gốc* (**inner packet**) vào phần payload của một gói tin mới (**outer packet**):

```text
Gói gốc (inner):   [ IP 10.1.0.2 → 10.2.0.2 | TCP | Data ]

Sau khi vào tunnel: [ IP 203.0.113.1 → 198.51.100.1 | Header VPN | Encrypted( IP 10.1.0.2 → 10.2.0.2 | TCP | Data ) | Auth Tag ]
                    └──── outer header: Internet nhìn thấy ────┘  └────────────── inner packet: được bảo vệ ──────────────────┘
```

- **Underlay:** Mạng thật vận chuyển gói (Internet + IP public của hai gateway `203.0.113.1` ↔ `198.51.100.1`). Router Internet chỉ đọc **outer header**.
- **Overlay:** Mạng ảo nằm phía trên underlay (`10.1.0.0/24` và `10.2.0.0/24` nhìn thấy nhau như nối trực tiếp).
- **Khác biệt với tunnel thuần (IP-in-IP proto 4, GRE proto 47):** Tunnel thuần chỉ bọc gói, không mã hoá và không xác thực. **VPN = Tunneling + Mật mã học**.

---

## 2. Phân Tầng TCP/IP, Cấu Trúc Gói Tin & ARP (`NOARP` L3 vs. L2)

### 2.1. Đóng gói đa tầng (Encapsulation Stack)
So sánh khung Ethernet đi trên liên kết WAN (`gA-wan ↔ inet`):
- **Baseline (Plaintext):** `[ Eth 14 | IP 10.1.0.2→10.2.0.2 (20) | TCP/ICMP | Data ]` → lộ hoàn toàn IP nội bộ & nội dung.
- **IPsec ESP Tunnel (không NAT):** `[ Eth 14 | Outer IP (20, proto=50) | ESP Hdr (8) | IV (8) | Encrypted(Inner IP + Payload + Pad + Trailer 2) | ICV (16) ]`
- **IPsec ESP Tunnel + NAT-T:** `[ Eth 14 | Outer IP (20, proto=17) | UDP 4500 (8) | ESP Hdr (8) | IV (8) | Encrypted(...) | ICV (16) ]`
- **WireGuard:** `[ Eth 14 | Outer IP (20, proto=17) | UDP 51820 (8) | WG Hdr (16) | Encrypted(Inner IP + Payload + Pad 0..15) | Poly1305 Tag (16) ]`

### 2.2. Vai trò của ARP trong Site-to-Site L3 VPN (`kiến thức.md` Ch. 4)
- Trong LAN A, khi `hostA` (`10.1.0.2`) gửi gói tới `hostB` (`10.2.0.2`), vì `hostB` khác subnet nên `hostA` dùng **ARP** phân giải địa chỉ MAC của **default gateway `gwA` (`10.1.0.1`)**, *không bao giờ* gửi ARP hỏi `10.2.0.2`.
- Tại `gwA`, giao diện tunnel `wg0` mang cờ **`POINTOPOINT,NOARP`**: nó hoạt động thuần tầng 3 (IP), không có địa chỉ MAC, không gắn Ethernet header bên trong tunnel và không chuyển tiếp ARP broadcast giữa hai chi nhánh.

---

## 3. Nền Tảng Mật Mã Học & An Ninh Trong VPN (Full Crypto Depth)

### 3.1. Các mục tiêu an ninh của VPN
| Mục tiêu | Ý nghĩa | Cơ chế thực hiện |
| :--- | :--- | :--- |
| **Confidentiality (Bí mật)** | Kẻ nghe lén trên Internet không đọc được nội dung | Mã hoá đối xứng tốc độ cao (`AES-GCM`, `ChaCha20`) |
| **Integrity (Toàn vẹn)** | Phát hiện ngay nếu gói tin bị chỉnh sửa dù chỉ 1 bit | `MAC/HMAC`, `AEAD tag` (`GMAC`, `Poly1305`) |
| **Authentication (Xác thực nguồn)** | Bảo đảm gói tin đúng do peer hợp lệ tạo ra | Khoá bí mật chung (`PSK`), chứng chỉ `X.509`, khoá công khai tĩnh (`Curve25519`) |
| **Anti-Replay (Chống phát lại)** | Chặn kẻ tấn công bắt rồi gửi lại gói cũ | Số thứ tự tăng đơn điệu (`Sequence Number` / `64-bit Counter`) + cửa sổ trượt |
| **Traffic-Flow Confidentiality** | Che địa chỉ IP thật và cấu trúc mạng nội bộ | **Tunnel mode**: mã hoá luôn cả Inner IP header (+ padding che kích thước) |

### 3.2. Từ điển các khái niệm mật mã cốt lõi
| Khái niệm | Giải thích kỹ thuật |
| :--- | :--- |
| **Mã hoá đối xứng** | Hai đầu dùng chung khoá phiên, tốc độ cực nhanh để mã hoá dữ liệu từng gói. VD: `AES` (tăng tốc phần cứng qua lệnh CPU `AES-NI`), `ChaCha20` (tối ưu SIMD phần mềm thuần, nhanh ngay cả trên thiết bị không có `AES-NI`). |
| **MAC / HMAC** | "Checksum có khoá": chỉ bên giữ khoá bí mật mới tính được giá trị khớp. VD: `HMAC-SHA256`. |
| **AEAD** | *Authenticated Encryption with Associated Data*: gộp mã hoá + xác thực trong **một** bước, xuất ciphertext + **tag xác thực** (16 byte). Phần *Associated Data* (như SPI, Seq) không mã hoá nhưng vẫn được xác thực. VD: **`AES-128-GCM`**, **`ChaCha20-Poly1305`**. |
| **Diffie–Hellman (`DH` / `ECDH`)** | Trao đổi khoá công khai qua kênh công cộng để hai bên tự tính ra cùng một bí mật chung mà kẻ nghe lén không suy ra được. VD: `MODP 2048`, `ECP256`, **`Curve25519`**. |
| **PFS (Perfect Forward Secrecy)** | Mỗi phiên/lần rekey dùng cặp khoá DH **tạm thời (ephemeral)** mới. Nếu tương lai lộ khoá dài hạn (PSK/static key), kẻ tấn công vẫn **không giải mã được** dữ liệu các phiên cũ đã thu thập. |
| **PSK & PKI (X.509)** | `PSK`: bí mật cấu hình sẵn ở hai đầu. `PKI`: xác thực bằng chữ ký số và chứng chỉ X.509 do CA cấp (dễ mở rộng cho hàng nghìn thiết bị doanh nghiệp). |
| **KDF / Hash** | Hàm băm (`SHA-256`, `BLAKE2s`) và hàm dẫn xuất khoá (`HKDF`, `PRF`) sinh các khoá phiên độc lập từ bí mật DH. |
| **Nonce / IV** | Giá trị dùng đúng 1 lần cho mỗi gói (`8 byte` IV cho AES-GCM, `64-bit counter` cho ChaCha20). Tuyệt đối không lặp lại cùng 1 cặp `(Key, Nonce)`. |

### 3.3. Error Control (Ch. 3) vs. Cryptographic Integrity & Anti-Replay
Trong `kiến thức.md` (Ch. 3 — Datalink Layer), **Parity / Checksum / CRC (FCS)** chỉ phát hiện **lỗi bit ngẫu nhiên** do nhiễu vật lý; kẻ tấn công hoàn toàn có thể sửa dữ liệu rồi tự tính lại CRC hợp lệ. VPN bổ sung hai lớp bảo vệ chủ động:
1. **Cryptographic Integrity (AEAD Tag / ICV):** Không có khoá bí mật thì không thể giả mạo tag khi sửa payload hoặc header liên kết.
2. **Anti-Replay Sliding Window:** Phía nhận giữ cửa sổ trượt (thường 32–64 gói ở IPsec, ≥ 2000 gói ở WireGuard). Gói có số thứ tự đã nhận rồi hoặc rơi về phía sau cửa sổ sẽ bị kernel huỷ ngay lập tức.

---

## 4. Kiến Trúc IPsec Toàn Diện (RFC 4301, 4302, 4303, 7296, 3948)

### 4.1. Bộ khung 3 thành phần
| Thành phần | RFC | Vai trò | Giao thức trên dây |
| :--- | :---: | :--- | :--- |
| **AH** (*Authentication Header*) | RFC 4302 | Toàn vẹn + xác thực nguồn + chống replay (**KHÔNG mã hoá**) | IP protocol **51** |
| **ESP** (*Encapsulating Security Payload*) | RFC 4303 | Bí mật + toàn vẹn + xác thực + chống replay | IP protocol **50** (hoặc **UDP 4500** khi NAT-T) |
| **IKEv2** (*Internet Key Exchange*) | RFC 7296 | Đàm phán proposals, trao đổi DH, xác thực, tạo & rekey SA | **UDP 500** / **UDP 4500** |

### 4.2. Security Association (SA) và 3 cơ sở dữ liệu (SPD, SAD, PAD)
- **SA** là "hợp đồng bảo mật **một chiều**" định danh bằng bộ ba `(SPI 32-bit, Dest IP, Protocol AH/ESP)`, chứa thuật toán, khoá, sequence number, anti-replay window và lifetime. Kết nối hai chiều giữa `gwA ↔ gwB` luôn cần **2 SA** (`A→B` và `B→A`). Theo Kurose & Ross (8.7.3), IPsec vì thế là cơ chế **có trạng thái / hướng kết nối** đặt trên nền IP vốn không kết nối.
- **Ba CSDL trên Linux (`strongSwan` + Kernel `XFRM`):**
  - **SPD** (*Security Policy Database* — `ip xfrm policy`): Tra theo selector (IP nguồn/đích, protocol, port) để quyết định `PROTECT`, `BYPASS`, hay `DISCARD`.
  - **SAD** (*Security Association Database* — `ip xfrm state`): Lưu toàn bộ SA đang chạy (SPI, khoá AEAD, seq, cờ `encap espinudp` nếu qua NAT).
  - **PAD** (*Peer Authorization Database* — `swanctl.conf`): Quy định peer nào hợp lệ, phương thức xác thực và Traffic Selector nào được cấp.

```text
            User space (Control Plane)                Kernel space (Data Plane)
 ┌────────────────────────────────────────┐   Netlink  ┌────────────────────────────────────┐
 │ swanctl (CLI) ──VICI──► charon daemon  │───────────►│ Linux XFRM Framework               │
 │  • Đọc swanctl.conf (PAD)              │            │  • SPD: ip xfrm policy             │
 │  • Đàm phán IKEv2 qua UDP 500 / 4500   │            │  • SAD: ip xfrm state (SPI + Keys) │
 │  • Tự động rekey CHILD_SA (PFS)        │            │  • Mã hoá/giải mã ESP trong kernel │
 └────────────────────────────────────────┘            └────────────────────────────────────┘
```

### 4.3. Cấu trúc Header AH & ESP; Transport Mode vs. Tunnel Mode
#### Header AH (RFC 4302)
```text
 0               8               16                              31
+---------------+---------------+-------------------------------+
| Next Header   | Payload Len   |           Reserved            |
+---------------+---------------+-------------------------------+
|                Security Parameters Index (SPI)                |
+---------------------------------------------------------------+
|                        Sequence Number                        |
+---------------------------------------------------------------+
|            Integrity Check Value (ICV — biến thiên)           |
+---------------------------------------------------------------+
```
- **Điểm chí mạng của AH:** ICV bao phủ cả các trường bất biến của **Outer IP header** (bao gồm địa chỉ IP nguồn/đích). Khi đi qua NAT/PAT, router NAT sửa IP nguồn → phía nhận kiểm tra ICV **thất bại hoàn toàn** (chứng minh thực nghiệm trong `EXP-3C`).

#### Header ESP (RFC 4303 — AES-GCM)
```text
 0                                                              31
+---------------------------------------------------------------+ ─┐ ESP Header
|                Security Parameters Index (SPI)                |  │ (xác thực, không mã hoá)
+---------------------------------------------------------------+  │
|                        Sequence Number                        | ─┘
+---------------------------------------------------------------+ ─┐
|               IV (AES-GCM: 8 byte, không mã hoá)              |  │
+---------------------------------------------------------------+  │ Được xác thực
|       Payload Data (Gói IP inner hoặc segment) — MÃ HOÁ       |  │ bởi ICV
+---------------------------------------------------------------+  │
|                   Padding (0–255 byte) — MÃ HOÁ               |  │
+-----------------------------------------------+-------+-------+  │
|                                               |PadLen |NextHdr| ─┘ ESP Trailer (mã hoá)
+-----------------------------------------------+-------+-------+
|             Integrity Check Value (ICV — 16 byte)             | ← Auth Tag
+---------------------------------------------------------------+
```
- ICV của ESP **không bao phủ Outer IP header** ⇒ cho phép đi qua NAT khi bọc thêm lớp UDP 4500 (**NAT-T**).

#### Transport Mode vs. Tunnel Mode
```text
Gói gốc:        [ IP gốc | TCP | Data ]
ESP Transport:  [ IP gốc | ESP hdr | TCP | Data | ESP trl | ICV ]         (Host-to-Host)
ESP Tunnel:     [ IP mới | ESP hdr | IP gốc | TCP | Data | ESP trl | ICV ] (Site-to-Site — dùng trong lab)
```

### 4.4. IKEv2 Handshake (2-RTT, 4 bản tin — RFC 7296)
```text
 Initiator (gwA)                                           Responder (gwB)
     |  1) IKE_SA_INIT: HDR, SAi1, KEi, Ni, [NAT_DETECTION]     |  (RTT #1: đàm phán thuật toán IKE,
     |--------------------------------------------------------->|   trao đổi DH, phát hiện NAT)
     |  2) IKE_SA_INIT: HDR, SAr1, KEr, Nr, [NAT_DETECTION]     |
     |<---------------------------------------------------------|  → Sinh khoá IKE SA
     |  3) IKE_AUTH: HDR, SK{ IDi, AUTH, SAi2, TSi, TSr }       |  (RTT #2: xác thực đã mã hoá,
     |--------------------------------------------------------->|   đề xuất CHILD_SA + Traffic Selectors)
     |  4) IKE_AUTH: HDR, SK{ IDr, AUTH, SAr2, TSi, TSr }       |
     |<---------------------------------------------------------|  → Tạo xong IKE SA + 2 CHILD_SA ESP
     |  === ESP Encrypted Data (Protocol 50 / UDP 4500) ===     |
```
- Ngoài ra còn có bản tin `CREATE_CHILD_SA` (dùng khi **rekey PFS** — chứng minh ở `EXP-7B`) và `INFORMATIONAL` (DPD keepalive, xoá SA).

### 4.5. Policy-Based vs. Route-Based IPsec Hiện Đại
- Mặc định trên Linux (`strongSwan` + `XFRM`), IPsec chạy theo mô hình **Policy-Based**: không tạo interface tunnel ảo; kernel chặn gói theo `ip xfrm policy` (SPD).
- Tuy nhiên, Linux kernel hiện đại (≥ 4.19) cũng hỗ trợ **Route-Based IPsec** bằng `XFRM interface` (`ip link add xfrm0 type xfrm if_id ...`) hoặc `VTI`, giúp IPsec kết hợp được với các giao thức định tuyến động như OSPF/BGP tương tự WireGuard.

---

## 5. Kiến Trúc WireGuard Toàn Diện (Donenfeld, NDSS 2017)

### 5.1. Triết lý thiết kế tối giản
- Tích hợp chính thức vào **Linux kernel từ bản 5.6** (~4.000 dòng code so với hàng trăm nghìn dòng của IPsec + IKE stack) → bề mặt tấn công cực nhỏ, cho phép kiểm chứng hình thức (formal verification).
- **Không có Cipher Agility (Opinionated Cryptography):** Bộ thuật toán cố định, không đàm phán → loại bỏ hoàn toàn *downgrade attack* và lỗi cấu hình lệch proposal. Khi một thuật toán lỗi thời, giao thức nâng phiên bản mới.
- Chỉ chạy trên **UDP** (cổng mặc định **51820**), xuất hiện dưới dạng một **L3 interface chuẩn (`wg0`, `POINTOPOINT,NOARP`)**.

### 5.2. Bộ mật mã cố định của WireGuard
| Vai trò | Thuật toán cố định |
| :--- | :--- |
| Khung Handshake | **Noise Protocol Framework:** `Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s` |
| Trao đổi khoá (ECDH) | **Curve25519** |
| Mã hoá & Xác thực dữ liệu (AEAD) | **ChaCha20-Poly1305** |
| Băm & MAC trong handshake | **BLAKE2s** |
| Dẫn xuất khoá (KDF) | **HKDF** (trên nền BLAKE2s) |
| Bảng băm nội bộ | **SipHash24** |
| Cookie chống DoS (Type 3) | **XChaCha20-Poly1305** |
| Bảo vệ lượng tử tuỳ chọn | **PresharedKey (PSK)** 256-bit đối xứng |

### 5.3. Cryptokey Routing (`AllowedIPs`)
Danh tính của mỗi peer chính là **PublicKey 32 byte (Base64)** (tương tự SSH). Mỗi peer gắn một danh sách **`AllowedIPs`** đóng đồng thời **2 vai trò**:
1. **Chiều đi (Forwarding / Routing):** Khi gói IP được bảng định tuyến Linux (`ip route`) đẩy vào `wg0`, WireGuard tra Longest-Prefix Match trên `AllowedIPs` để chọn đúng peer, mã hoá bằng khoá phiên của peer đó rồi gửi tới `Endpoint`.
2. **Chiều về (ACL / Anti-Spoofing):** Sau khi giải mã AEAD thành công (biết chắc đến từ peer nào), WireGuard kiểm tra **IP nguồn bên trong** có thuộc `AllowedIPs` của peer đó hay không — nếu không thì huỷ (chứng minh trong `EXP-7C`).

### 5.4. Handshake 1-RTT (2 bản tin), Rekey, Stealth & Roaming
```text
 Initiator (gwA)                                           Responder (gwB)
     |  1) Type 1 — Handshake Initiation (148 B payload)        |
     |     ephemeral pubkey + Encrypted(static pubkey, TAI64N)  |
     |     + mac1, mac2                                         |
     |--------------------------------------------------------->|
     |  2) Type 2 — Handshake Response (92 B payload)           |
     |     ephemeral pubkey + Encrypted(empty) + mac1, mac2     |
     |<---------------------------------------------------------|  → 1-RTT xong phiên!
     |  3) Type 4 — Transport Data (chạy ngay lập tức)          |
     |<========================================================>|
```
- **Rekey liên tục (PFS mạnh):** Tự động thương lượng khoá phiên mới mỗi **120 giây** (`REKEY_AFTER_TIME`) hoặc sau $2^{60}$ gói; từ chối hẳn khoá quá 180 giây.
- **Stealth (Im lặng):** Không bao giờ trả lời bất kỳ gói tin nào không xác thực được `mac1` → miễn nhiễm port scan (`EXP-7A`).
- **Cookie DoS Protection (Type 3):** Khi bị quá tải CPU bởi gói Initiation giả mạo, responder không tính DH mà trả về cookie gắn với IP nguồn để buộc initiator chứng minh sở hữu IP.
- **Roaming tự nhiên:** `Endpoint` của peer được tự động cập nhật theo cặp `(IP nguồn, Port nguồn)` của gói tin xác thực hợp lệ gần nhất (`EXP-6`).

### 5.5. Định dạng gói Transport Data (Type 4)
```text
[ Outer IP 20 | UDP 8 | type(1)+res(3) | receiver_idx(4) | counter(8) | Encrypted(Inner IP + Pad 0..15) | Poly1305 Tag 16 ]
                      └─────────── WireGuard Header 16B ──────────────┘
```
- Overhead cố định IPv4: $20 + 8 + 16 + 16 = \mathbf{60\text{ byte}}$, cộng padding `0..15 byte` để phần plaintext chia hết cho 16.
- **MTU mặc định `1420`** $= 1500 - 80$ (tính theo trường hợp xấu nhất Outer IPv6: $40 + 8 + 16 + 16 = 80$).

### 5.6. Hạn chế của WireGuard
- Chỉ dùng UDP (gặp khó trong mạng doanh nghiệp chặn cứng UDP, không có TCP fallback).
- Không tích hợp sẵn cấp IP động, quản lý user (LDAP/RADIUS), PKI X.509 (phải kết hợp control plane ngoài như Tailscale, Netmaker).
- Chưa phải chuẩn RFC IETF → hỗ trợ hạn chế trên thiết bị router phần cứng đời cũ (Cisco/Juniper truyền thống).

---

## 6. Các Bài Toán Mạng Cốt Lõi Của VPN (Kết Nối `kiến thức.md` Ch. 1 → Lec. 9)

### 6.1. Overhead & Efficiency (`EXP-1`, Ch. 1 & Ch. 3)
Với gói IP inner kích thước $L_{\text{inner}}$ (IPv4, không NAT):
- **WireGuard:** $\text{Overhead}_{\text{WG}} = 60 + \bigl((16 - (L_{\text{inner}} \bmod 16)) \bmod 16\bigr)$
- **IPsec ESP AES-GCM:** $\text{Overhead}_{\text{ESP}} = 54 + \bigl((4 - ((L_{\text{inner}} + 2) \bmod 4)) \bmod 4\bigr)$ (thêm `+8B` nếu có NAT-T UDP 4500)
- **Efficiency:** $\eta = L_{\text{inner}} / L_{\text{outer}} \times 100\%$. Với gói nhỏ (`84B`), WG tốn `+72B` vs ESP `+56B`; với gói lớn (`1024B`), chênh lệch chỉ còn `4 byte` (`94.46%` vs `94.81%`).

### 6.2. Processing Delay & Jitter ($d_{\text{proc}}$ — Ch. 1)
Trong công thức độ trễ tổng $d_{\text{nodal}} = d_{\text{proc}} + d_{\text{queue}} + d_{\text{trans}} + d_{\text{prop}}$, VPN làm tăng trực tiếp thành phần **$d_{\text{proc}}$** tại hai gateway do chi phí tra bảng (SPD/SAD hoặc AllowedIPs) + mã hoá/giải mã AEAD, thể hiện qua chênh lệch `rtt_avg_ms` và `rtt_mdev_ms` giữa Baseline và VPN trong `EXP-5A`.

### 6.3. Dynamic NAT / PAT Traversal (`EXP-3`, Ch. 4)
NAT/PAT ánh xạ `Inside IP:Port ↔ Outside IP:Port` trong **NAT Table** (`conntrack`):
- **WireGuard (UDP 51820):** Đi qua NAT hoàn toàn tự nhiên, cần thêm `PersistentKeepalive = 25` để giữ sống mục NAT timeout.
- **IPsec ESP (proto 50):** Không có số Port L4 → IKEv2 dùng `NAT_DETECTION_*` phát hiện NAT và chuyển sang **NAT-T (UDP 4500, `ESP-in-UDP`)**, tăng overhead đúng **+8 byte**.
- **IPsec AH (proto 51):** Bất tương thích tuyệt đối với NAT vì ICV phủ lên địa chỉ IP trong Outer IP header.

### 6.4. MTU, IP Fragmentation, PMTUD & TCP MSS Clamping (`EXP-4`, Ch. 3, Ch. 4 & Lec. 8)
- Khi gói inner `1500B` bật cờ **DF (Don't Fragment)** đi vào `wg0` (`MTU 1420`), gateway huỷ gói và gửi ngược **ICMP Type 3 Code 4 (*Fragmentation Needed*, Next-Hop MTU = `1420`)** → **PMTUD**.
- Nếu firewall chặn nhầm bản tin ICMP này → xảy ra **MTU Black Hole** (ping nhỏ thông, TCP SYN thông, nhưng truyền dữ liệu lớn bị treo do mất gói dữ liệu liên tục).
- Khắc phục chuẩn ở gateway: **TCP MSS Clamping** (`iptables -t mangle ... TCPMSS --clamp-mss-to-pmtu`), sửa option `MSS` trong gói `TCP SYN` từ `1460` xuống `1380` (`1420 - 40`).

### 6.5. Tại sao L3 VPN tránh chạy trên TCP? — *TCP-over-TCP Meltdown* (Lec. 8)
Trong `kiến thức.md` (Lec. 8), TCP tự có cơ chế **retransmission** và **congestion control** (giảm cửa sổ gửi khi mất gói). Nếu dựng tunnel VPN chạy trên TCP (như OpenVPN-over-TCP) để chở lưu lượng TCP bên trong:
- Khi đường truyền WAN mất gói, **TCP ngoài** tạm dừng để gửi lại, khiến độ trễ tăng vọt;
- **TCP bên trong** tưởng gói bị mất nên cũng timeout và gửi lại hàng loạt bản sao nhồi vào TCP ngoài → hai vòng điều khiển tắc nghẽn đánh nhau làm thông lượng tụt thảm hại (**TCP-over-TCP Meltdown**).
- Vì vậy cả **WireGuard (`UDP 51820`)** và **IPsec (`ESP` / `UDP 4500`)** đều vận chuyển không tin cậy (stateless/unreliable), để tầng TCP của ứng dụng bên trong tự xử lý mất gói và kiểm soát tắc nghẽn.

### 6.6. Split-Tunnel vs. Full-Tunnel & DNS Leak (`EXP-7D`, Lec. 9)
Theo `kiến thức.md` (Lec. 9), DNS chạy ở tầng Ứng dụng trên **UDP/TCP cổng 53**.
- **Split-Tunnel (`AllowedIPs = 10.2.0.0/24`):** Chỉ lưu lượng sang LAN B đi qua VPN; nếu máy trạm gửi truy vấn DNS ra máy chủ ngoài (`8.8.8.8:53` / ISP DNS), toàn bộ tên miền truy cập bị lộ dạng **plaintext trên Internet (DNS Leak)**.
- **Full-Tunnel (`0.0.0.0/0`) hoặc Internal DNS qua Tunnel (`10.2.0.2:53`):** Bản tin DNS cổng 53 được mã hoá trong tunnel → `0` gói DNS plaintext lộ ra ngoài.

---

## 7. Bảng So Sánh Tổng Hợp WireGuard vs. IPsec (14 Tiêu Chí)

| # | Tiêu chí | IPsec (strongSwan + Linux XFRM) | WireGuard |
| :-: | :--- | :--- | :--- |
| 1 | **Chuẩn hoá** | IETF RFC (`4301`, `4302`, `4303`, `7296`, `3948`) | Whitepaper (NDSS 2017) + Linux kernel ≥ 5.6 |
| 2 | **Mô hình L3** | Mặc định **Policy-Based (SPD/SAD)** *(có thể Route-Based qua XFRM/VTI)* | Thuần **Route-Based** (`wg0` `POINTOPOINT,NOARP` + `ip route`) |
| 3 | **Giao thức trên dây** | `ESP` (IP proto 50) hoặc `UDP 4500` (NAT-T); `IKE` UDP 500/4500 | Chỉ **UDP** (mặc định `51820`) |
| 4 | **Control-Plane Handshake** | **IKEv2: 2-RTT (4 bản tin)**, đàm phán proposals | **Noise IK: 1-RTT (2 bản tin)**, không đàm phán |
| 5 | **Thuật toán mật mã** | Linh hoạt (*cipher agility*): AES-GCM, AES-CBC+SHA2, ChaCha20, nhiều DH groups | Cố định: Curve25519, ChaCha20-Poly1305, BLAKE2s, HKDF |
| 6 | **Xác thực** | PSK, Chứng chỉ X.509/PKI, EAP (user/password) | Public Key tĩnh (+ PSK tuỳ chọn) |
| 7 | **Codebase & Kiến trúc** | Lớn (userspace daemon `charon` + kernel XFRM) | Rất nhỏ (~4.000 dòng, 100% trong kernel) |
| 8 | **Độ phức tạp cấu hình** | ~30–40 dòng (`swanctl.conf`), nhiều khái niệm (SA, TS, proposals) | ~8–10 dòng (`wg0.conf`: key, endpoint, AllowedIPs) |
| 9 | **Overhead IPv4 (1024B)** | `+56B` (AES-GCM, không NAT) / `+64B` (NAT-T) | `+60B` (không đổi khi qua NAT; gói nhỏ thêm pad 16B) |
| 10 | **NAT / PAT Traversal** | Cần NAT-T (`UDP 4500`, `+8B`); **AH không qua được NAT** | **Tự nhiên** (vốn chạy UDP + `PersistentKeepalive`) |
| 11 | **Stealth (Quét cổng)** | Không — `charon` phản hồi gói probe trên UDP 500 | **Im lặng tuyệt đối** (`0` phản hồi với gói chưa xác thực) |
| 12 | **Roaming (Đổi IP)** | Cần phần mở rộng **MOBIKE (RFC 4555)** | **Tích hợp sẵn** (tự cập nhật Endpoint theo gói hợp lệ) |
| 13 | **Hiệu năng CPU** | Rất nhanh khi có **AES-NI** (AES-GCM); chậm hơn với ChaCha20 | Rất nhanh, **không phụ thuộc AES-NI**, mở rộng đa lõi tốt |
| 14 | **Ứng dụng thực tế** | Doanh nghiệp lớn, Cloud VPN (AWS/Azure), router Cisco/Juniper, chuẩn FIPS | Hạ tầng Linux/Cloud hiện đại, di động roaming, mạng mesh (Tailscale) |

---

## 8. Bộ 22 Câu Hỏi Q&A Bảo Vệ (Full Network + Crypto)

1. **VPN khác gì tunnel thông thường như GRE / IP-in-IP?** GRE chỉ bọc gói để vượt qua mạng underlay, không mã hoá và không xác thực. VPN = Tunneling + Mật mã (Confidentiality, Integrity, Authentication, Anti-replay).
2. **Vì sao VPN tầng 3 (`wg0` `NOARP`) không truyền gói ARP giữa hai chi nhánh?** Vì `hostA` dùng ARP để tìm MAC của gateway `gwA` trong cùng LAN; qua tunnel L3 chỉ có gói IP đi qua, không mang Ethernet frame hay broadcast ARP như VPN L2.
3. **Vì sao AH không đi qua được NAT/PAT?** Vì ICV của AH tính phủ lên cả địa chỉ IP nguồn/đích trong Outer IP header. NAT sửa IP nên phía nhận kiểm tra ICV thất bại và huỷ gói (`EXP-3C`).
4. **ESP vượt qua NAT/PAT bằng cách nào và tốn thêm bao nhiêu byte?** Nhờ **NAT-T (RFC 3948)**: IKEv2 phát hiện NAT trong `IKE_SA_INIT`, chuyển sang **UDP 4500** và bọc ESP trong UDP (`ESP-in-UDP`), làm tăng overhead đúng **+8 byte** (`EXP-3B`).
5. **Tại sao đề tài dùng Tunnel mode thay vì Transport mode?** Vì đây là mô hình **Site-to-Site**: gateway mã hoá thay cho host, cần bọc toàn bộ gói IP gốc (che địa chỉ private `10.x`) bằng Outer IP header của hai gateway.
6. **SA là gì và vì sao SA lại là một chiều?** Security Association lưu trạng thái bảo mật (SPI, khoá, sequence number, anti-replay window). Mỗi chiều truyền dùng khoá và bộ đếm riêng nên kết nối hai chiều cần 2 SA.
7. **Không dùng IKE (manual keying) thì sao?** Phải cấu hình khoá tay bằng `ip xfrm state add`: không có PFS, không tự rekey, dễ lộ khoá và không thể mở rộng.
8. **Route-based (WireGuard) và Policy-based (IPsec XFRM) khác nhau ra sao ở tầng định tuyến?** Route-based có interface `wg0` nằm thẳng trong bảng chuyển tiếp (`ip route`); Policy-based không có interface ảo mà chặn gói bằng bộ chọn trong `SPD` (`ip xfrm policy`).
9. **Cryptokey Routing (`AllowedIPs`) hoạt động như thế nào?** Vừa là bảng định tuyến chọn peer theo Longest-Prefix Match khi gửi đi, vừa là ACL kiểm tra IP nguồn bên trong khi nhận về (chặn IP spoofing — `EXP-7C`).
10. **Vì sao WireGuard cố tình không cho chọn thuật toán (no cipher agility)?** Để loại bỏ tấn công hạ cấp (*downgrade attack*), tránh cấu hình sai, giữ codebase nhỏ (~4.000 dòng) dễ kiểm toán.
11. **Vì sao WireGuard thiết lập tunnel nhanh gấp đôi IPsec dưới độ trễ WAN?** WireGuard dùng Noise IK chỉ tốn **1-RTT (2 bản tin)**, còn IKEv2 tốn **2-RTT (4 bản tin: `IKE_SA_INIT` + `IKE_AUTH`)** — dưới WAN RTT 40ms đo được ~40ms vs ~80ms (`EXP-5B`).
12. **Vì sao MTU mặc định của `wg0` là 1420 byte?** $1500 - 80 = 1420$, trừ sẵn overhead lớn nhất khi Outer header là IPv6 (`40 IPv6 + 8 UDP + 16 WG + 16 tag`).
13. **MTU Black Hole là gì và sửa bằng cách nào?** Khi gói TCP lớn (DF=1) vượt MTU tunnel nhưng firewall chặn mất ICMP *Fragmentation Needed*, `ping` nhỏ vẫn thông còn TCP lớn bị treo. Sửa bằng **TCP MSS Clamping** hạ MSS trong gói `SYN` xuống `PMTU - 40` (`1380` với WG — `EXP-4B`).
14. **Vì sao cả WireGuard và IPsec đều không chạy trên TCP?** Để tránh **TCP-over-TCP Meltdown**: hai cơ chế retransmission và congestion control chồng lên nhau sẽ gây nghẽn dây chuyền khi mạng WAN có mất gói.
15. **CRC/Checksum ở tầng Datalink khác gì AEAD tag (Poly1305 / AES-GCM) của VPN?** CRC chỉ phát hiện lỗi bit ngẫu nhiên trên dây dẫn; AEAD tag dùng khoá bí mật để chống kẻ tấn công cố tình chỉnh sửa dữ liệu.
16. **PFS thể hiện ở đâu trong WireGuard và IPsec?** WireGuard dùng ephemeral Curve25519 và tự rekey mỗi ~120 giây; IPsec dùng DH trong `IKE_SA_INIT` và DH group trong `esp_proposals` mỗi khi rekey CHILD_SA (`EXP-7B`).
17. **Chống phát lại (Anti-Replay) hoạt động thế nào?** Cả ESP (`Sequence Number`) và WireGuard (`64-bit counter`) đều dùng bộ đếm tăng dần + cửa sổ trượt ở phía nhận; WireGuard còn dùng timestamp `TAI64N` chống replay gói handshake.
18. **Tại sao WireGuard "im lặng" trước port scan còn IPsec thì không?** WireGuard huỷ âm thầm mọi gói không xác thực được `mac1`; còn `charon` trên UDP 500 phải phân tích và thường phản hồi gói IKEv2 không hợp lệ (`EXP-7A`).
19. **DNS Leak xảy ra khi nào và phòng tránh ra sao?** Xảy ra trong chế độ **Split-Tunnel** khi máy trạm vẫn gửi truy vấn DNS (UDP 53) ra máy chủ bên ngoài Internet dạng plaintext. Khắc phục bằng cách định tuyến DNS vào trong VPN tunnel tới DNS nội bộ hoặc bật Full-Tunnel (`EXP-7D`).
20. **Vì sao ở gói nhỏ (`84B`), overhead của WireGuard (`+72B`) lớn hơn IPsec AES-GCM (`+56B`)?** Vì WireGuard thêm 8B UDP và đệm plaintext lên bội số **16 byte** (`84 → 96`, `+12B` pad) để che kích thước gói, còn AES-GCM chỉ căn lề **4 byte**.
21. **Vì sao cần tách riêng bài đo Raw CPU (`EXP-5A`) và WAN 100 Mbps (`EXP-5C`)?** Chạy 5 namespace trên 1 VM thì Raw CPU phản ánh năng lực xử lý crypto của CPU (AES-NI vs đa luồng SIMD), còn WAN 100 Mbps phản ánh đúng **Goodput / Bandwidth Efficiency** (~96% Baseline vs ~92% VPN) như mạng thật.
22. **Trong thực tế khi nào chọn IPsec, khi nào chọn WireGuard?** Chọn **IPsec** khi cần tương thích router doanh nghiệp / Cloud VPN (AWS, Azure), cần chứng chỉ PKI/X.509, EAP hoặc tuân thủ chuẩn IETF/FIPS. Chọn **WireGuard** khi ưu tiên cấu hình tối giản, hiệu năng cao không cần AES-NI, roaming di động tốt, hoặc dựng mạng mesh hiện đại.
