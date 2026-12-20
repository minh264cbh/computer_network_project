# Virtual Private Networks: WireGuard và IPsec

> Tài liệu gồm 2 phần:
> - **Phần A – Lý thuyết:** VPN, tunneling, IPsec (AH, ESP, IKE, transport/tunnel), WireGuard, so sánh, tính overhead, câu hỏi Q&A. Mỗi mục có một khung **"Ví dụ trực quan"**: một phép so sánh đời thường, kèm số liệu hoặc output cụ thể lấy từ chính topology của lab.
> - **Phần B – Thực hành:** dựng 2 site LAN + Internet giả lập bằng network namespace trên Ubuntu (VMware), cấu hình WireGuard, IPsec (strongSwan), bắt gói, đo overhead và throughput.

---

## Mục lục

**Phần A – Lý thuyết**
1. [VPN là gì](#1-vpn-là-gì)
2. [Tunneling (đường hầm)](#2-tunneling-đường-hầm)
3. [Kiến thức mật mã cần dùng](#3-kiến-thức-mật-mã-cần-dùng)
4. [IPsec](#4-ipsec)
5. [WireGuard](#5-wireguard)
6. [So sánh WireGuard và IPsec](#6-so-sánh-wireguard-và-ipsec)
7. [Tính overhead](#7-tính-overhead-cụ-thể)
8. [Câu hỏi Q&A thường gặp](#8-câu-hỏi-qa-thường-gặp)

**Phần B – Thực hành**

9. [Chuẩn bị máy ảo](#9-chuẩn-bị-máy-ảo-ubuntu-trên-vmware)
10. [Topology](#10-topology)
11. [Cấu trúc thư mục & scripts](#11-cấu-trúc-thư-mục)
12. [Chạy thí nghiệm từng bước](#12-chạy-thí-nghiệm-từng-bước)
13. [Phân tích kết quả](#13-phân-tích-kết-quả)
14. [Script demo khi thuyết trình](#14-script-demo-khi-thuyết-trình)
15. [Xử lý sự cố](#15-xử-lý-sự-cố)
16. [Tài liệu tham khảo](#16-tài-liệu-tham-khảo)

---

# PHẦN A – LÝ THUYẾT

## 1. VPN là gì

**VPN (Virtual Private Network)** là mạng riêng được xây dựng *trên* một hạ tầng công cộng (Internet). Các gói tin giữa các thành viên được **bọc (encapsulate)** và **bảo vệ bằng mật mã**, nên với người dùng chúng giống như đang ở trong cùng một mạng nội bộ.

### 1.1. Tại sao cần VPN
Trước đây doanh nghiệp thuê **kênh riêng (leased line, MPLS)** để nối các chi nhánh. Cách này an toàn nhưng đắt. VPN dùng Internet (rẻ) nhưng phải tự giải quyết vấn đề Internet **không tin cậy**: ai cũng có thể nghe lén, sửa hoặc giả mạo gói tin.

> **Ví dụ trực quan – Hai chi nhánh ngân hàng**
> Ngân hàng X có trụ sở ở Hà Nội (LAN 10.1.0.0/24) và chi nhánh ở TP.HCM (LAN 10.2.0.0/24). Máy kế toán ở HCM cần truy cập máy chủ sổ sách ở Hà Nội.
> - **Cách 1 – Thuê kênh riêng:** giống như **tự làm một con đường riêng** từ Hà Nội vào HCM. Rất an toàn nhưng cực đắt.
> - **Cách 2 – Gửi thẳng qua Internet:** giống **gửi tiền mặt trong phong bì thường qua bưu điện công cộng**: rẻ, nhưng ai trên đường cũng có thể mở ra xem hoặc tráo.
> - **Cách 3 – VPN:** vẫn đi trên **đường công cộng (Internet)**, nhưng tiền được **khoá trong két sắt chống cạy** mà chỉ hai chi nhánh có chìa. Rẻ như cách 2, an toàn gần bằng cách 1.
>
> Trong lab: hostA (Hà Nội) ↔ hostB (HCM), gwA/gwB là "phòng bảo vệ" của hai chi nhánh, namespace `inet` là "đường công cộng".

### 1.2. Các mục tiêu an ninh mà VPN cung cấp
| Mục tiêu | Ý nghĩa | Cơ chế |
|---|---|---|
| **Confidentiality** (bí mật) | Người ở giữa không đọc được nội dung | Mã hoá đối xứng (AES, ChaCha20) |
| **Integrity** (toàn vẹn) | Phát hiện gói bị sửa | MAC/HMAC, AEAD tag |
| **Authentication** (xác thực nguồn gốc) | Gói đúng là do peer hợp lệ gửi | Khoá bí mật chung, chữ ký, PSK |
| **Anti-replay** (chống phát lại) | Kẻ tấn công không thể gửi lại gói cũ | Số thứ tự (sequence/counter) + cửa sổ trượt |
| (Tuỳ chọn) Traffic-flow confidentiality | Che địa chỉ thật bên trong | Tunnel mode: IP gốc bị mã hoá |

> **Ví dụ trực quan – Gửi lệnh "Chuyển 10 triệu cho Bình" từ chi nhánh HN sang HCM**
>
> | Mục tiêu | Nếu thiếu, kẻ xấu làm được gì | Trong đời thường |
> |---|---|---|
> | Confidentiality | Đọc được "10 triệu", "Bình" | Phong bì **dán kín, không nhìn xuyên** |
> | Integrity | Sửa thành "100 triệu" | **Dấu niêm phong sáp**: bị bóc là biết |
> | Authentication | Tự viết lệnh giả "Chuyển 10 triệu cho Mallory", mạo danh chi nhánh HN | **Chữ ký + con dấu** của giám đốc |
> | Anti-replay | Không sửa gì, chỉ **gửi lại đúng lệnh đó 5 lần**, thế là Bình nhận 50 triệu | **Séc đánh số**: séc số 0042 đã dùng thì lần sau bị từ chối |
> | Traffic-flow confidentiality | Biết "máy 10.1.0.7 đang nói chuyện với máy chủ lương 10.2.0.50" | Bỏ thư vào **túi chung của chi nhánh**, không ghi người nhận thật ở bên ngoài |
>
> Lưu ý: **mã hoá không tự động chống sửa.** Với mã dòng (như AES-CTR, ChaCha20), lật 1 bit ở ciphertext sẽ lật đúng bit đó ở plaintext. Ký tự '1' (0x31) XOR 0x08 thành '9' (0x39), nên kẻ tấn công **không cần biết khoá** vẫn sửa được "10 triệu" thành "90 triệu" nếu biết vị trí. Vì vậy VPN luôn cần **cả** mã hoá **và** xác thực toàn vẹn.

### 1.3. Phân loại VPN
- **Site-to-site:** nối **hai mạng LAN** qua hai gateway (đề tài này). Host trong LAN không cần cài gì, gateway lo toàn bộ việc mã hoá.
- **Remote-access (client-to-site):** một máy (laptop) kết nối vào mạng công ty.
- Theo tầng hoạt động:
  - Tầng 2: L2TP, VXLAN+mã hoá, …
  - **Tầng 3: IPsec, WireGuard**: bọc nguyên gói IP.
  - Tầng 4–7: TLS/SSL VPN (OpenVPN, AnyConnect).

> **Ví dụ trực quan**
> - **Site-to-site** = xây một **đường hầm nối hai toà nhà**: nhân viên đi lại giữa hai toà như trong cùng một toà mà không cần làm gì đặc biệt. VD: văn phòng Hà Nội ↔ HCM; mạng công ty ↔ VPC trên AWS. *(Đề tài này.)*
> - **Remote-access** = **thẻ từ của nhân viên**: từng người (ngồi ở quán cà phê, ở nhà) tự "quẹt thẻ" để vào mạng công ty. VD: nhân viên bật app WireGuard/AnyConnect trên laptop.
> - Các VPN "thương mại" (NordVPN, Cloudflare WARP, …) thực chất là remote-access tới **máy chủ của nhà cung cấp** để ẩn IP. Nhiều dịch vụ trong số đó dùng chính WireGuard bên dưới.

---

## 2. Tunneling (đường hầm)

### 2.1. Khái niệm
**Tunneling** là đặt *nguyên một gói tin* (gói **bên trong / inner**) vào phần payload của một gói khác (gói **bên ngoài / outer**).

```
Gói gốc (inner):   [ IP 10.1.0.2 → 10.2.0.2 | TCP | Data ]

Sau khi vào tunnel: [ IP 203.0.113.1 → 198.51.100.1 | Header tunnel | (IP 10.1.0.2 → 10.2.0.2 | TCP | Data) ]
                    └──── outer header: Internet nhìn thấy ────┘    └─────── inner packet: được bảo vệ ───────┘
```

- **Underlay:** mạng thật dùng để chở gói, ở đây là Internet và địa chỉ public của gateway.
- **Overlay:** mạng ảo nằm trên underlay, ở đây là hai LAN 10.1.0.0/24 và 10.2.0.0/24 "nhìn thấy" nhau.
- Router trên Internet chỉ đọc **outer header**. Chúng không cần biết gì về địa chỉ private 10.x.

Ví dụ tunnel **không có bảo mật**: IP-in-IP (protocol 4), GRE (protocol 47), VXLAN. VPN = **tunneling + mật mã**.

> **Ví dụ trực quan – Phong bì trong phong bì**
> Anh An ở phòng Kế toán Hà Nội gửi thư cho chị Bình ở phòng Kế toán HCM. Địa chỉ "Phòng Kế toán – Tầng 3" chỉ có nghĩa **bên trong công ty**; bưu điện quốc gia không hiểu nó.
> 1. An viết thư, ghi **"Từ: An, P.Kế toán HN → Đến: Bình, P.Kế toán HCM"** (= **inner header**, địa chỉ 10.x).
> 2. Văn thư Hà Nội (**gwA**) bỏ cả lá thư vào **phong bì lớn** ghi **"Từ: 12 Láng Hạ, HN → Đến: 34 Lê Lợi, TP.HCM"** (= **outer header**, IP public).
> 3. Bưu điện (**Internet / `inet`**) chỉ đọc phong bì ngoài và chuyển đi.
> 4. Văn thư HCM (**gwB**) bóc phong bì ngoài, đưa lá thư bên trong cho chị Bình.
>
> Với VPN, ở bước 2 lá thư còn được **khoá vào hộp** trước khi bỏ vào phong bì lớn. Bưu điện chỉ biết **hai văn phòng** đang liên lạc, không biết **ai với ai** và **nói gì**.
>
> Trong lab, cùng một gói ping hostA → hostB khi đi qua `inet` sẽ trông như sau:
> ```
> Không VPN : [IP 10.1.0.2 → 10.2.0.2       | ICMP echo request | "abcdefgh..."]           ← ai cũng đọc được
> Có WG     : [IP 203.0.113.1 → 198.51.100.1 | UDP 51820 → 51820 | WG hdr | 8f 3a c1 9e ...] ← chỉ thấy "rác" ngẫu nhiên
> ```

### 2.2. Hệ quả của tunneling: overhead & MTU
- Mỗi gói bị thêm header (outer IP, header của giao thức VPN, IV, tag xác thực, …). Phần thêm này gọi là **overhead**, làm giảm hiệu suất (goodput).
- **MTU** của Ethernet là 1500 byte. Nếu gói inner đã 1500 byte thì cộng overhead sẽ vượt MTU, và khi đó có 2 cách xử lý:
  1. **Phân mảnh (fragmentation)**: tốn CPU, dễ mất gói.
  2. **Giảm MTU của tunnel**: ví dụ WireGuard mặc định MTU 1420. Kết hợp với **PMTUD** (Path MTU Discovery): gateway gửi ICMP "Fragmentation Needed" về cho host để host gửi gói nhỏ hơn.
- Nếu ICMP bị chặn thì PMTUD hỏng, gây ra hiện tượng "MTU black hole": ping chạy được nhưng TCP lớn bị treo. Cách chữa là **MSS clamping** (gateway sửa giá trị TCP MSS trong gói SYN).

> **Ví dụ trực quan – Xe tải qua cầu**
> Cây cầu (đường Ethernet) chỉ chịu xe **tối đa 1500 kg** (MTU 1500). Hàng của bạn nặng đúng 1500 kg. Giờ phải bọc thêm **lớp vỏ két sắt nặng 60–80 kg** (overhead VPN), xe vượt tải. Chỉ còn hai cách: **chia hàng ra hai chuyến** (phân mảnh), hoặc **xếp ít hàng hơn ngay từ kho** (giảm MTU).
>
> **Trong lab (WireGuard, MTU của wg0 = 1420):**
> 1. hostA gửi gói TCP **1500 byte** có cờ **DF** (Don't Fragment), là mặc định của TCP trên Linux.
> 2. gwA định route gói vào `wg0`, nhưng 1500 > 1420. Vì có DF, gwA **huỷ gói** và gửi về hostA: *ICMP Type 3 Code 4 – "Fragmentation needed, next-hop MTU = 1420"*.
> 3. hostA ghi nhớ "đường tới 10.2.0.2 có MTU 1420" (thấy được bằng `ip netns exec hostA ip route get 10.2.0.2`, dòng `cache ... mtu 1420`), rồi gửi lại bằng các gói ≤ 1420 byte.
>
> **MSS clamping:** thay vì đợi lỗi rồi mới sửa, gateway sửa luôn gói **SYN**. hostA đề nghị `MSS = 1460` (1500 − 40), gwA viết lại thành `MSS = 1380` (1420 − 40). Nhờ đó hai bên không bao giờ gửi segment quá lớn ngay từ đầu.

---

## 3. Kiến thức mật mã cần dùng

| Khái niệm | Giải thích ngắn |
|---|---|
| **Mã hoá đối xứng** | Hai bên dùng chung một khoá. Nhanh, dùng để mã hoá dữ liệu. VD: AES, ChaCha20. |
| **MAC / HMAC** | "Checksum có khoá": chỉ ai có khoá mới tạo được, nhờ đó bảo đảm toàn vẹn và xác thực. VD: HMAC-SHA256. |
| **AEAD** | *Authenticated Encryption with Associated Data*: mã hoá và xác thực trong **một** thuật toán, output gồm ciphertext + **tag**. VD: **AES-GCM**, **ChaCha20-Poly1305**. Phần "associated data" (header) không được mã hoá nhưng vẫn được xác thực. |
| **Diffie–Hellman (DH/ECDH)** | Hai bên trao đổi khoá công khai qua kênh không an toàn mà vẫn tính ra được cùng một bí mật chung. VD: MODP 2048, ECP256, **Curve25519**. |
| **PFS** (Perfect Forward Secrecy) | Dùng khoá DH **tạm thời (ephemeral)** cho mỗi phiên. Nếu sau này lộ khoá dài hạn thì kẻ tấn công vẫn không giải mã được các phiên đã ghi lại. |
| **PSK** | Pre-Shared Key: bí mật dùng chung được cấu hình tay ở hai bên. |
| **Chứng chỉ / PKI** | Xác thực bằng chữ ký số và chứng chỉ X.509 do CA cấp. |
| **KDF / hash** | Hàm dẫn xuất khoá từ bí mật DH (HKDF, PRF). VD: SHA-256, BLAKE2s. |
| **Nonce / IV** | Giá trị dùng 1 lần cho mỗi gói. Không được lặp lại với cùng một khoá. |

> **Ví dụ trực quan cho từng khái niệm**
> - **Mã hoá đối xứng** = **ổ khoá có 2 chìa giống hệt nhau**: gwA giữ 1 chìa, gwB giữ 1 chìa. Vấn đề là làm sao trao chìa cho nhau mà không bị sao chép dọc đường? Câu trả lời là DH, ngay bên dưới.
> - **MAC** = **con dấu sáp có hoa văn bí mật**: ai cũng nhìn thấy dấu, nhưng chỉ người có khuôn dấu mới làm ra được dấu đúng. Sửa thư thì dấu không còn khớp.
> - **AEAD** = **hộp két có niêm phong**: một thao tác vừa khoá vừa niêm phong. **Nhãn dán ngoài hộp** (header, ví dụ SPI) **không bị khoá**, vì bưu điện cần đọc, nhưng **vẫn nằm trong niêm phong**: ai bóc nhãn đổi số sẽ bị phát hiện.
> - **Diffie–Hellman – trộn sơn:**
>   1. Hai bên công khai thống nhất màu **vàng** (tham số chung).
>   2. An bí mật chọn **đỏ**, trộn với vàng ra **cam**, gửi màu cam công khai. Bình bí mật chọn **xanh dương**, trộn ra **xanh lá**, gửi công khai.
>   3. An lấy xanh lá + đỏ của mình; Bình lấy cam + xanh dương của mình. Cả hai ra **cùng một màu nâu**.
>   4. Kẻ nghe lén có vàng, cam, xanh lá, nhưng **không "tách" màu ra được** để có màu nâu.
>
>   **Bằng số** (số nhỏ để minh hoạ; thực tế dùng số 256–2048 bit), với p = 23, g = 5:
>
>   | | An | Bình |
>   |---|---|---|
>   | Bí mật (không gửi đi) | a = 6 | b = 15 |
>   | Gửi công khai | A = 5⁶ mod 23 = **8** | B = 5¹⁵ mod 23 = **19** |
>   | Tự tính khoá chung | B^a = 19⁶ mod 23 = **2** | A^b = 8¹⁵ mod 23 = **2** |
>
>   Kẻ nghe lén biết 23, 5, 8, 19, nhưng muốn ra số 2 thì phải giải bài toán **logarit rời rạc**. Với số lớn, việc này là bất khả thi.
> - **PFS:** Năm 2025 kẻ tấn công **ghi lại** toàn bộ traffic đã mã hoá. Năm 2026 hắn trộm được **khoá dài hạn** (PSK hoặc private key) của gwA.
>   - Không có PFS: dùng khoá đó giải mã được **toàn bộ** dữ liệu ghi năm 2025.
>   - Có PFS: mỗi phiên dùng khoá DH tạm thời **đã bị xoá** sau phiên, nên dữ liệu ghi lại vẫn vô dụng. Khoá bị lộ chỉ giúp hắn **mạo danh từ nay về sau**.
> - **Nonce** = **mã OTP chỉ dùng một lần**. Nếu dùng lại cùng nonce với cùng khoá cho hai gói khác nhau, kẻ tấn công XOR hai ciphertext sẽ ra XOR của hai plaintext (lộ nội dung), và với AES-GCM còn có thể giả mạo tag. Vì vậy ESP dùng sequence number, WireGuard dùng counter, để nonce **không bao giờ lặp lại**.

---

## 4. IPsec

### 4.1. Tổng quan (RFC 4301 – Security Architecture for IP)
**IPsec** là một **bộ giao thức** (framework) bảo vệ ở **tầng mạng (IP)**, do IETF chuẩn hoá. Vì hoạt động ở tầng IP nên mọi giao thức phía trên (TCP, UDP, ICMP, …) đều được bảo vệ mà ứng dụng không phải sửa gì.

IPsec gồm 3 thành phần chính:
| Thành phần | Vai trò | Ghi chú |
|---|---|---|
| **AH** – Authentication Header (RFC 4302) | Toàn vẹn + xác thực nguồn + chống replay. **Không mã hoá** | IP protocol **51** |
| **ESP** – Encapsulating Security Payload (RFC 4303) | Bí mật + toàn vẹn + xác thực + chống replay | IP protocol **50** |
| **IKE** – Internet Key Exchange (IKEv2: RFC 7296) | Tự động đàm phán thuật toán, xác thực hai bên, sinh khoá, tạo SA | UDP **500** / **4500** |

Hai **mode**: **transport** và **tunnel** (mục 4.5).

> **Ví dụ trực quan – Dịch vụ chuyển phát bảo đảm**
> - **AH** = **túi nhựa trong suốt có niêm phong**: ai cũng đọc được thư bên trong, nhưng không ai sửa được mà không làm rách niêm phong. Đến cả **địa chỉ ghi trên túi** cũng nằm trong niêm phong.
> - **ESP** = **hộp kim loại khoá kín có niêm phong**: không đọc được, không sửa được.
> - **IKE** = **buổi gặp mặt trước giữa hai trưởng văn thư** để thống nhất dùng loại khoá nào, ai giữ chìa, bao lâu đổi khoá một lần, và kiểm tra giấy tờ tuỳ thân của nhau.
>
> Trong lab bạn sẽ thấy cả hai thứ: gói **UDP 500 (ISAKMP)** là "buổi gặp mặt" IKE, còn các gói **ESP (protocol 50)** là "những hộp kim loại" chở dữ liệu.

### 4.2. Security Association (SA)
**SA** là một "hợp đồng" **một chiều** giữa hai bên. Mỗi SA quy định:
- **SPI** (Security Parameter Index): số 32 bit dùng để nhận diện SA, nằm trong header AH/ESP.
- Giao thức (AH hay ESP) và mode (transport/tunnel).
- Thuật toán và **khoá** mã hoá/xác thực.
- **Sequence number** hiện tại và **cửa sổ anti-replay**.
- Thời gian sống (lifetime), sau đó phải rekey.
- Với tunnel mode: địa chỉ hai đầu tunnel.

Vì SA là một chiều nên kết nối hai chiều giữa gwA và gwB cần **2 SA** (A→B và B→A). Nếu có N chi nhánh thì số SA tăng theo.

> Kurose & Ross (8.7.3): router R1 phải lưu trạng thái của mỗi SA. IPsec vì thế là giao thức **có kết nối (connection-oriented)** trên nền IP vốn không kết nối.

> **Ví dụ trực quan – Hai làn đường một chiều**
> SA giống **một làn đường một chiều có trạm thu phí riêng**. Chiều Hà Nội → HCM có mã trạm riêng (SPI), sổ đếm xe riêng (sequence number) và chìa khoá riêng. Chiều ngược lại là một làn hoàn toàn khác.
>
> Sau khi chạy `30_ipsec_up.sh`, lệnh `sudo ip -n gwA xfrm state` sẽ in ra **2 SA** (SPI và khoá là ngẫu nhiên, mỗi lần chạy mỗi khác):
> ```
> src 203.0.113.1 dst 198.51.100.1                 ← SA chiều đi  A → B
>     proto esp spi 0xc8a1f2d3 reqid 1 mode tunnel
>     replay-window 0 flag af-unspec
>     aead rfc4106(gcm(aes)) 0x3f9a...e1 128       ← khoá AES-128 (+ salt), ICV 128 bit
> src 198.51.100.1 dst 203.0.113.1                 ← SA chiều về  B → A
>     proto esp spi 0xc5d0e4b7 reqid 1 mode tunnel
>     replay-window 32 flag af-unspec              ← chiều nhận mới cần cửa sổ chống replay
>     aead rfc4106(gcm(aes)) 0x7b21...4c 128
> ```
> - Hai SPI khác nhau, hai khoá khác nhau.
> - Mọi gói ESP gwA gửi đi đều mang SPI `0xc8a1f2d3`. Nhìn SPI này, gwB biết ngay phải lấy khoá nào để giải mã.

### 4.3. Ba cơ sở dữ liệu của IPsec (RFC 4301)
| CSDL | Vai trò | Trên Linux |
|---|---|---|
| **SPD** – Security Policy Database | Quyết định với **mỗi gói** (dựa trên selector: IP nguồn/đích, protocol, port) sẽ: **PROTECT** (dùng IPsec), **BYPASS** (gửi thường), hay **DISCARD** (huỷ) | `ip xfrm policy` |
| **SAD** – Security Association Database | Lưu các SA đang hoạt động (SPI, khoá, seq, …) | `ip xfrm state` |
| **PAD** – Peer Authorization Database | Ai được phép làm peer, xác thực bằng gì, được phép xin traffic selector nào | Cấu hình của IKE daemon (strongSwan) |

**Xử lý gói đi ra (outbound)**: tra SPD theo selector. Nếu kết quả là PROTECT thì tìm SA trong SAD (chưa có thì nhờ IKE tạo), rồi bọc AH/ESP và gửi.
**Xử lý gói đi vào (inbound)**: đọc SPI để tìm SA trong SAD, kiểm tra seq (anti-replay), kiểm tra ICV, giải mã, rồi đối chiếu lại SPD xem gói bên trong có đúng policy không.

> **Ví dụ trực quan – Bảo vệ ở cổng công ty**
> - **SPD** = **bảng nội quy ở cổng**: "Hàng gửi chi nhánh HCM: **phải khoá két** (PROTECT). Thư gửi khách hàng bên ngoài: **gửi thường** (BYPASS). Hàng gửi tới địa chỉ cấm: **tịch thu** (DISCARD)."
> - **SAD** = **tủ chìa khoá**: mỗi chìa gắn một số (SPI), ghi rõ dùng cho làn nào và còn hạn đến bao giờ.
> - **PAD** = **danh sách đối tác tin cậy**: "Chỉ chấp nhận người mang thẻ `gwB.lab` và đúng mật khẩu. Người đó chỉ được xin bảo vệ dải 10.2.0.0/24."
>
> **Theo dõi 3 gói tin cụ thể đi ra từ gwA:**
>
> | Gói | Tra SPD | Kết quả |
> |---|---|---|
> | 10.1.0.2 → 10.2.0.2 (hostA ping hostB) | Khớp `10.1.0.0/24 → 10.2.0.0/24` | **PROTECT**: lấy SA có SPI 0xc8a1f2d3, mã hoá ESP, gửi tới 198.51.100.1 |
> | 10.1.0.2 → 8.8.8.8 (lướt web) | Không khớp policy nào | **BYPASS**: gửi bình thường, không mã hoá |
> | 203.0.113.1 → 198.51.100.1, UDP 500 (chính gói IKE) | Không khớp | **BYPASS**: nếu gói IKE cũng phải đi qua IPsec thì sẽ thành vòng luẩn quẩn "con gà – quả trứng" |
>
> Xem SPD trong lab bằng `sudo ip -n gwA xfrm policy`:
> ```
> src 10.1.0.0/24 dst 10.2.0.0/24
>     dir out priority ...
>     tmpl src 203.0.113.1 dst 198.51.100.1 proto esp reqid 1 mode tunnel
> src 10.2.0.0/24 dst 10.1.0.0/24
>     dir fwd priority ...      ← gói đã giải mã đi XUYÊN QUA gwA vào LAN A
>     tmpl ...
> src 10.2.0.0/24 dst 10.1.0.0/24
>     dir in  priority ...      ← gói đã giải mã gửi tới CHÍNH gwA
>     tmpl ...
> ```
> gwA là router, nên gói từ hostB tới hostA đi theo hướng **fwd**, không phải **in**.

### 4.4. AH và ESP

#### 4.4.1. AH – Authentication Header (RFC 4302)
```
 0               8               16                              31
+---------------+---------------+-------------------------------+
| Next Header   | Payload Len   |          Reserved             |
+---------------+---------------+-------------------------------+
|                 Security Parameters Index (SPI)               |
+---------------------------------------------------------------+
|                    Sequence Number                            |
+---------------------------------------------------------------+
|        Integrity Check Value (ICV) – độ dài thay đổi          |
+---------------------------------------------------------------+
```
- ICV được tính trên **toàn bộ gói**, kể cả **các trường không đổi (immutable) của IP header** như địa chỉ nguồn/đích. Các trường thay đổi trên đường đi (TTL, checksum, DSCP/ECN, flags, fragment offset) được coi bằng 0 khi tính.
- **Không mã hoá**: ai cũng đọc được nội dung.
- **Không đi qua NAT được**: NAT sửa địa chỉ IP, mà IP lại nằm trong phần được ICV bảo vệ, nên phía nhận kiểm tra ICV sẽ thất bại.
- Vì hai lý do trên, ngày nay AH **rất ít dùng**. ESP (có thể dùng chế độ chỉ xác thực, NULL encryption) đã thay thế nó.

> **Ví dụ trực quan – Vì sao AH "chết" khi đi qua NAT**
> Giả sử bạn ký tên lên **cả nội dung thư lẫn địa chỉ người gửi ghi trên phong bì**. Đến bưu cục trung gian, nhân viên **sửa địa chỉ người gửi** (đúng là việc NAT làm). Người nhận kiểm tra chữ ký thì thấy phần đã ký không còn khớp, và thư bị huỷ.
>
> Bằng gói tin:
> ```
> gwA (sau NAT, IP 192.168.1.10) gửi: [IP src=192.168.1.10 dst=198.51.100.1 | AH: ICV = HMAC(key, "...192.168.1.10...") | data]
> Router NAT sửa src thành IP public: [IP src=203.0.113.1  dst=198.51.100.1 | AH: ICV giữ nguyên                    | data]
> gwB tính lại: HMAC(key, "...203.0.113.1...") ≠ ICV nhận được  →  DROP
> ```
> ESP thì khác: ICV **không** bao phủ outer IP header, nên NAT sửa IP không ảnh hưởng gì. Chỉ cần bọc thêm UDP để NAT có port mà ánh xạ (NAT-T).

#### 4.4.2. ESP – Encapsulating Security Payload (RFC 4303)
```
 0                                                              31
+---------------------------------------------------------------+  ─┐
|               Security Parameters Index (SPI)                 |   │ ESP header
+---------------------------------------------------------------+   │ (xác thực, không mã hoá)
|                    Sequence Number                            |  ─┘
+---------------------------------------------------------------+  ─┐
|         IV (với AES-GCM: 8 byte) – không mã hoá               |   │
+---------------------------------------------------------------+   │
|      Payload Data (gói inner/segment TCP) – MÃ HOÁ             |   │
+---------------------------------------------------------------+   │ được xác thực
|      Padding (0–255 byte) – MÃ HOÁ                             |   │ (ICV)
+-------------------------------+---------------+---------------+   │
|                               | Pad Length    | Next Header   |   │ ← ESP trailer (mã hoá)
+-------------------------------+---------------+---------------+  ─┘
|      Integrity Check Value (ICV) – vd. 16 byte                |  ← ESP auth trailer
+---------------------------------------------------------------+
```
- **SPI**: cho biết dùng SA nào. **Sequence Number**: tăng dần, dùng chống replay. Có bản 64 bit gọi là ESN (Extended Sequence Number), chỉ 32 bit thấp được gửi đi.
- **Padding**: để dữ liệu chia hết cho block size của thuật toán và căn lề 4 byte. Padding cũng có thể dùng để che kích thước thật của gói.
- **Next Header**: loại dữ liệu bên trong (4 = IPv4 với tunnel mode, 6 = TCP, …).
- **ICV**: tag xác thực, bao phủ ESP header + payload + trailer, **không bao phủ outer IP header**. Vì vậy ESP đi qua NAT được khi bọc thêm UDP (NAT-T).
- **Chống replay**: phía nhận giữ một **cửa sổ trượt** (thường 32 hoặc 64 gói). Gói có seq quá cũ hoặc đã nhận rồi sẽ bị huỷ.
- Thuật toán phổ biến: **AES-GCM** (AEAD, RFC 4106), AES-CBC + HMAC-SHA2, ChaCha20-Poly1305 (RFC 7634).

> **Kurose & Ross 8.7.4** mô tả "IPsec datagram" ở tunnel mode: R1 thêm ESP trailer vào sau datagram gốc, mã hoá, thêm ESP header phía trước, tính MAC, thêm MAC vào cuối, rồi bọc tất cả trong một IP header mới với protocol = 50.

> **Ví dụ trực quan – Mổ xẻ một gói ESP trong lab** (`ping -s 996`, inner = 1024 byte, AES-128-GCM)
> ```
> Outer IP  : 20 B   203.0.113.1 → 198.51.100.1, protocol = 50 (ESP)
> SPI       :  4 B   0xc8a1f2d3                   ← "dùng chìa số mấy"
> Seq       :  4 B   7                            ← gói thứ 7 trên SA này
> IV        :  8 B   (khác nhau ở mỗi gói)
> ┌─ được mã hoá ─────────────────────────────────────────
> │ Payload  : 1024 B  gói IP gốc 10.1.0.2 → 10.2.0.2 ICMP
> │ Padding  :    2 B  01 02                       ← để (1024 + 2 + pad) chia hết cho 4
> │ Pad Len  :    1 B  02
> │ Next Hdr :    1 B  04                          ← 4 = bên trong là gói IPv4 (tunnel mode)
> └───────────────────────────────────────────────────────
> ICV       : 16 B   tag GCM
> Tổng ip.len = 20 + 4 + 4 + 8 + 1024 + 2 + 1 + 1 + 16 = 1080 byte
> ```
>
> **Ví dụ anti-replay (cửa sổ 32 gói):** gwB đã nhận tới gói seq = 100, nên cửa sổ đang là [69..100].
>
> | Gói đến | Xử lý |
> |---|---|
> | seq 101 | Mới hơn → **nhận**, cửa sổ trượt thành [70..101] |
> | seq 95, chưa từng nhận (đến trễ do mạng) | Nằm trong cửa sổ, chưa đánh dấu → **nhận** |
> | seq 95 lần thứ 2 (kẻ tấn công phát lại) | Đã đánh dấu → **huỷ** |
> | seq 50 | Cũ hơn cửa sổ → **huỷ** |
>
> Nhờ có cửa sổ, gói đến **không theo thứ tự** (chuyện thường xảy ra trên Internet) vẫn được nhận, còn gói phát lại thì bị chặn.

### 4.5. Transport mode và Tunnel mode
```
Gói gốc:          [ IP | TCP | Data ]

ESP TRANSPORT:    [ IP | ESP hdr | TCP | Data | ESP trl | ICV ]
                                   └──── mã hoá ────┘
                         └────────── xác thực ──────┘

ESP TUNNEL:       [ IP mới | ESP hdr | IP gốc | TCP | Data | ESP trl | ICV ]
                                     └────────── mã hoá ──────────┘
                           └──────────────── xác thực ────────────┘

AH TRANSPORT:     [ IP | AH | TCP | Data ]          ← xác thực TOÀN BỘ (trừ trường mutable)
AH TUNNEL:        [ IP mới | AH | IP gốc | TCP | Data ]
```
| | Transport mode | Tunnel mode |
|---|---|---|
| Bảo vệ | Payload của IP (segment TCP/UDP) | **Toàn bộ gói IP gốc** |
| IP header | Giữ nguyên IP gốc | Thêm **IP header mới** (địa chỉ hai gateway) |
| Che địa chỉ thật? | Không | **Có**: địa chỉ 10.x bị mã hoá |
| Overhead | Nhỏ hơn | Lớn hơn (thêm 20 byte IP) |
| Dùng cho | **Host-to-host**, hoặc kết hợp GRE/L2TP | **Site-to-site** (gateway-to-gateway), remote access |

→ Đề tài này dùng **ESP tunnel mode**: gwA và gwB là hai đầu tunnel, host trong LAN không biết đến IPsec.

> **Ví dụ trực quan – Thư nội bộ**
> - **Transport mode** = **niêm phong lá thư nhưng giữ nguyên phong bì gốc**: bưu điện vẫn thấy "Từ An → Đến Bình", chỉ nội dung là bị khoá. Dùng khi **chính hai máy** nói chuyện với nhau (An tự mã hoá, Bình tự giải mã).
> - **Tunnel mode** = **bỏ nguyên lá thư, kèm cả phong bì gốc, vào một hộp mới** ghi "Từ văn thư HN → Đến văn thư HCM". Bưu điện không hề biết An và Bình tồn tại. Dùng khi **người khác mã hoá hộ** (gateway).
>
> **Wireshark trên Internet sẽ thấy gì:**
>
> | Mode | IP header nhìn thấy | Ai mã hoá |
> |---|---|---|
> | Transport (hai server có IP định tuyến được, tự chạy IPsec với nhau) | `IP server1 → IP server2`, ESP | Chính hai server |
> | **Tunnel (lab này)** | `203.0.113.1 → 198.51.100.1`, ESP | **gwA / gwB** |
>
> **Câu hỏi kiểm tra nhanh:** *Vì sao site-to-site không dùng transport mode được?* Nếu gwA dùng transport mode thì phải giữ nguyên IP header gốc `10.1.0.2 → 10.2.0.2`, mà Internet (`inet`) không biết đường tới 10.2.0.2, nên gói bị bỏ ngay. Tunnel mode thêm IP header mới với địa chỉ public nên gói mới đi được.

### 4.6. IKE – Internet Key Exchange
Tạo SA bằng tay (manual keying) là không thực tế: phải tự chép khoá, tự đổi khoá, không có PFS. **IKE** tự động hoá toàn bộ:
1. Đàm phán bộ thuật toán (**proposals**).
2. Trao đổi DH để sinh khoá.
3. **Xác thực** hai bên (PSK, chứng chỉ, EAP).
4. Tạo **CHILD_SA** (chính là các SA của ESP/AH) và **rekey** định kỳ.

IKE có 2 loại SA:
- **IKE SA**: kênh điều khiển được mã hoá giữa hai daemon IKE. Có tính hai chiều.
- **CHILD_SA** (IPsec SA): kênh dữ liệu, là một cặp SA ESP một chiều. Dữ liệu người dùng đi qua đây và do kernel xử lý.

#### IKEv2 (RFC 7296): thường chỉ cần 4 message (2 lượt khứ hồi)
```
 Initiator (gwA)                                         Responder (gwB)
     |                                                          |
     |  IKE_SA_INIT:  HDR, SAi1, KEi, Ni                         |   ① đề xuất thuật toán IKE,
     |-------------------------------------------------------->|      khoá DH công khai, nonce
     |  IKE_SA_INIT:  HDR, SAr1, KEr, Nr, [CERTREQ]              |   ② chọn thuật toán, DH, nonce
     |<--------------------------------------------------------|   → hai bên tính ra khoá IKE SA
     |                                                          |
     |  IKE_AUTH: HDR, SK{ IDi, [CERT], AUTH, SAi2, TSi, TSr }  |   ③ (đã mã hoá) danh tính, chứng minh
     |-------------------------------------------------------->|      (PSK/chữ ký), đề xuất CHILD_SA
     |  IKE_AUTH: HDR, SK{ IDr, [CERT], AUTH, SAr2, TSi, TSr }  |      + traffic selector (TS)
     |<--------------------------------------------------------|   ④ → IKE SA + CHILD_SA đầu tiên
     |                                                          |
     |  CREATE_CHILD_SA   (thêm CHILD_SA mới / rekey)           |
     |  INFORMATIONAL     (xoá SA, báo lỗi, DPD keepalive)      |
```
- **Traffic Selectors (TSi/TSr)**: dải địa chỉ được bảo vệ, ví dụ `10.1.0.0/24 ↔ 10.2.0.0/24`. Chúng được cài thành policy trong SPD.
- **NAT Traversal** (RFC 3948): trong IKE_SA_INIT, hai bên gửi hash của IP/port (NAT_DETECTION_*). Nếu phát hiện có NAT thì chuyển sang **UDP 4500** và bọc ESP trong UDP (ESP-in-UDP, thêm 8 byte).
- **IKEv1** (cũ, RFC 2409) có 2 phase: Main Mode (6 message) hoặc Aggressive Mode (3 message), sau đó Quick Mode (3 message). Nó phức tạp hơn và có nhiều lỗ hổng cấu hình. Hiện nay nên dùng IKEv2.
- Kurose & Ross (8.7.5) gọi đây là "IKE: Key Management in IPsec" và cũng mô tả 2 phase: tạo IKE SA bảo vệ, rồi trong đó tạo các IPsec SA.

> **Ví dụ trực quan – Hai nhà ngoại giao gặp nhau**
> 1. **IKE_SA_INIT (buổi 1, ở nơi công cộng):** "Tôi nói được tiếng Anh, Pháp, Nhật (proposals), anh chọn đi." – "Tiếng Anh." Hai bên trao nhau "màu sơn" DH (mục 3) và từ đó có **một đường dây điện thoại bí mật**. Lúc này họ **chưa biết đối phương là ai**, có thể là kẻ mạo danh.
> 2. **IKE_AUTH (buổi 2, qua đường dây bí mật):** trình **hộ chiếu** (ID + PSK/chứng chỉ). Đồng thời thống nhất "tài liệu nào phải chở bằng xe bọc thép" (traffic selector) và tạo luôn **chiếc xe bọc thép đầu tiên** (CHILD_SA).
> 3. **CREATE_CHILD_SA:** sau một thời gian, đổi xe mới và khoá mới (rekey) mà không cần gặp lại từ đầu.
>
> **Áp vào lab** (tóm tắt từ `~/vpnlab/logs/charon-gwA.log`):
> ```
> gwA → gwB  IKE_SA_INIT  đề xuất: AES_GCM_16_128 / PRF_HMAC_SHA2_256 / ECP_256, KE (khoá công khai ECDH), Nonce
> gwB → gwA  IKE_SA_INIT  chọn:    AES_GCM_16_128 / PRF_HMAC_SHA2_256 / ECP_256, KE, Nonce
> gwA → gwB  IKE_AUTH  [mã hoá] ID=gwA.lab, AUTH(PSK), SA(ESP AES_GCM_16_128), TSi=10.1.0.0/24, TSr=10.2.0.0/24
> gwB → gwA  IKE_AUTH  [mã hoá] ID=gwB.lab, AUTH(PSK), SA(đã chọn),           TSi=10.1.0.0/24, TSr=10.2.0.0/24
> → "IKE_SA site-to-site[1] established ..."
> → "CHILD_SA lan-to-lan{1} established with SPIs c5d0e4b7_i c8a1f2d3_o and TS 10.1.0.0/24 === 10.2.0.0/24"
> ```
>
> **Ví dụ cấu hình sai** (rất hay gặp; nên thử một lần trong lab cho hiểu):
>
> | Sửa gì ở swanctl.conf của gwB | Lỗi trong log | Ý nghĩa |
> |---|---|---|
> | `proposals = aes256-sha256-modp2048` (gwA vẫn là aes128gcm16) | `NO_PROPOSAL_CHOSEN` | Không có "ngôn ngữ chung" |
> | Đổi `secret` khác với gwA | `AUTHENTICATION_FAILED` | Sai "hộ chiếu" |
> | `remote_ts = 10.9.0.0/24` | `TS_UNACCEPTABLE` | Không thống nhất được "tài liệu cần bảo vệ" |
>
> **Ví dụ NAT-T:** laptop ở nhà có IP 192.168.1.20 và ra Internet qua modem nhà mạng (NAT thành 113.x.x.x). Trong IKE_SA_INIT, laptop gửi hash của "192.168.1.20:500", nhưng server thấy gói đến từ "113.x.x.x:500". Hash không khớp, hai bên biết có NAT ở giữa và chuyển sang UDP 4500, bọc ESP trong UDP.

### 4.7. IPsec trên Linux: kernel XFRM + strongSwan
```
            User space                               Kernel space
 ┌──────────────────────────────┐        ┌──────────────────────────────────┐
 │ swanctl (CLI) ──VICI──► charon│ Netlink│ XFRM framework                    │
 │                (IKEv2 daemon) │───────►│  - SPD: ip xfrm policy            │
 │  đọc swanctl.conf             │        │  - SAD: ip xfrm state             │
 │  đàm phán IKE qua UDP 500/4500│        │  - mã hoá/giải mã ESP từng gói    │
 └──────────────────────────────┘        └──────────────────────────────────┘
```
- **strongSwan** chỉ lo **control plane** (IKE): đàm phán, xác thực, tạo khoá. Sau đó nó cài SA và policy xuống kernel.
- **Data plane** (mã hoá từng gói ESP) do **kernel** đảm nhận, nên rất nhanh.
- `swanctl` + file `swanctl.conf` là giao diện hiện đại (qua VICI). `ipsec.conf`/`stroke` là giao diện cũ.
- IPsec trên Linux mặc định là **policy-based**: gói nào khớp policy thì bị mã hoá, không cần interface ảo. (Cũng có thể làm **route-based** với VTI/XFRM interface.)

> **Ví dụ trực quan – Giám đốc kinh doanh và công nhân**
> - **charon (strongSwan)** = **giám đốc kinh doanh**: đi gặp đối tác, đàm phán hợp đồng (IKE). Ký xong thì giao hợp đồng (SA + policy) xuống xưởng.
> - **Kernel XFRM** = **công nhân trong xưởng**: cứ theo hợp đồng mà đóng gói từng sản phẩm (từng gói tin) thật nhanh, không cần hỏi lại giám đốc.
>
> **Thí nghiệm chứng minh (làm được trong lab):**
> ```bash
> sudo kill -9 $(cat /run/vpnlab-gwA/charon.pid)   # "giám đốc" bị giết đột ngột, không kịp dọn dẹp
> sudo ip netns exec hostA ping -c 3 10.2.0.2        # VẪN PING ĐƯỢC!
> sudo ip -n gwA xfrm state                          # SA vẫn nằm trong kernel
> ```
> Dữ liệu do kernel xử lý. Chỉ khi SA **hết hạn** mà không còn ai rekey thì tunnel mới chết. (Nếu tắt bình thường bằng `kill`, charon sẽ xoá SA trước khi thoát.) Sau thí nghiệm, chạy `sudo ./31_ipsec_down.sh` để dọn.
>
> **Policy-based và route-based:**
> - IPsec policy-based giống **lọc thư theo địa chỉ ghi trên thư**: thư nào ghi "HCM" thì bị khoá két, bất kể đi đường nào.
> - WireGuard route-based giống **có một cánh cửa riêng tên "wg0"**: hàng nào đi qua cửa đó thì bị khoá két. Muốn gửi gì qua VPN thì chỉ việc chỉ đường cho nó tới cửa đó (`ip route add ... dev wg0`).

---

## 5. WireGuard

### 5.1. Tổng quan
**WireGuard** (Jason A. Donenfeld, NDSS 2017) là VPN tầng 3 có thiết kế tối giản:
- Được tích hợp vào **Linux kernel từ bản 5.6** (2020).
- Mã nguồn khoảng **4.000 dòng**, nhỏ hơn nhiều lần so với IPsec stack hay OpenVPN. Điều này giúp dễ kiểm toán và cho phép **kiểm chứng hình thức** giao thức.
- **Không có cipher agility**: bộ thuật toán cố định, không đàm phán. Nhờ vậy không có downgrade attack và không có lỗi cấu hình thuật toán. Nếu sau này thuật toán bị phá thì cả giao thức sẽ ra phiên bản mới.
- Chỉ chạy trên **UDP** (cổng mặc định **51820**). Xuất hiện dưới dạng một **network interface** (`wg0`), tức là **route-based**: muốn gửi gì vào tunnel thì chỉ cần route nó vào `wg0`.

> **Ví dụ trực quan – Dao đa năng và dao bếp**
> - IPsec giống **dao đa năng Thuỵ Sĩ 50 lưỡi**: làm được mọi thứ (đủ loại thuật toán, chứng chỉ, EAP, transport/tunnel, AH/ESP…), nhưng muốn dùng đúng thì phải đọc hướng dẫn rất dày, và càng nhiều lưỡi thì càng dễ có lưỡi hỏng (lỗ hổng, cấu hình sai).
> - WireGuard giống **một con dao bếp thật tốt**: chỉ một lưỡi, ai cầm lên cũng dùng được ngay.
>
> **"Không có cipher agility" – ví dụ nhà hàng:**
> - IPsec giống **gọi món tự chọn**: khách và bếp phải thương lượng món (proposals). Nếu quản trị viên vẫn để trong thực đơn những "món cũ" (3DES, MD5, modp1024) thì có ngày hai bên thoả thuận dùng đúng món yếu đó. (IKEv2 có cơ chế phát hiện kẻ xen giữa ép hạ cấp, nhưng không cứu được cấu hình kém.)
> - WireGuard là **set menu cố định**: không có gì để thương lượng, cũng không có gì để hạ cấp.
>
> **Route-based – ví dụ trong lab:** sau `wg-quick up`, bảng route của gwA có thêm dòng cho LAN B:
> ```
> $ sudo ip netns exec gwA ip route
> default via 203.0.113.254 dev gA-wan
> 10.1.0.0/24 dev gA-lan proto kernel scope link src 10.1.0.1
> 10.2.0.0/24 dev wg0 scope link          ← "hàng đi HCM thì ra cửa wg0"
> 10.255.0.0/30 dev wg0 proto kernel scope link src 10.255.0.1
> 203.0.113.0/24 dev gA-wan proto kernel scope link src 203.0.113.1
> ```

### 5.2. Bộ mật mã cố định
| Mục đích | Thuật toán |
|---|---|
| Trao đổi khoá (ECDH) | **Curve25519** |
| Mã hoá dữ liệu (AEAD) | **ChaCha20-Poly1305** |
| Hash / MAC trong handshake | **BLAKE2s** |
| KDF | **HKDF** (trên BLAKE2s) |
| Hashtable key | SipHash24 |
| Cookie (chống DoS) | XChaCha20-Poly1305 |
| Khung handshake | **Noise Protocol Framework**: `Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s` |

ChaCha20 chạy nhanh bằng phần mềm thuần (không cần lệnh AES-NI), nên phù hợp cả với điện thoại và router nhỏ.

> **Ví dụ trực quan:** điện thoại Android đời cũ hoặc router Wi-Fi giá rẻ (chip ARM/MIPS không có lệnh tăng tốc AES):
> - **AES bằng phần mềm**: chậm, và bản cài đặt dùng bảng tra dễ bị tấn công kênh kề (đo thời gian).
> - **ChaCha20** chỉ dùng phép cộng, XOR, xoay bit (ARX): nhanh, và **thời gian chạy không phụ thuộc dữ liệu**.
>
> Đây cũng là lý do Google đưa ChaCha20-Poly1305 vào HTTPS cho Chrome trên Android từ năm 2014. Ngược lại, trên laptop Intel/AMD có AES-NI thì AES-GCM thường nhanh ngang hoặc hơn ChaCha20. Bạn có thể tự so sánh trên VM:
> ```bash
> openssl speed -evp aes-128-gcm
> openssl speed -evp chacha20-poly1305
> ```

### 5.3. Danh tính và cấu hình: khoá công khai giống như SSH
- Mỗi peer có một cặp khoá Curve25519. **Khoá công khai (32 byte, base64) chính là danh tính.**
- Không có chứng chỉ, không có username. Việc trao đổi khoá công khai làm ngoài băng (copy tay, giống `authorized_keys` của SSH).
- Có thể thêm **PresharedKey** đối xứng (tuỳ chọn): thêm một lớp bảo vệ, kể cả trước máy tính lượng tử.

> **Ví dụ trực quan – Danh bạ điện thoại / khoá SSH**
> ```bash
> $ wg genkey | tee gwA.key | wg pubkey
> 4ZqP...(44 ký tự base64 = 32 byte)...Hk0=     ← public key của gwA
> ```
> - **Private key** (`gwA.key`) = **chìa khoá nhà**: không bao giờ đưa cho ai.
> - **Public key** = **số điện thoại**: đưa ai cũng được, và nó chính là "tên" của gwA trong mắt gwB.
> - Muốn gwB tin gwA, chỉ cần dán public key của gwA vào config của gwB, giống như lưu một số vào danh bạ hay thêm khoá vào `~/.ssh/authorized_keys`. Không cần CA, chứng chỉ hay username/password.
>
> Kiểm tra trong lab: `sudo cat ~/vpnlab/conf/wg/gwA.pub`, rồi so với dòng `PublicKey` trong `sudo cat ~/vpnlab/conf/wg/gwB/wg0.conf`. Hai giá trị phải giống hệt nhau.

### 5.4. Cryptokey Routing (ý tưởng cốt lõi)
Mỗi peer gắn với danh sách **AllowedIPs**:
```
[Peer] PublicKey = <khoá của gwB>   AllowedIPs = 10.2.0.0/24
```
- **Gửi ra**: gói có đích 10.2.0.5 được route vào wg0. WireGuard tìm peer có AllowedIPs khớp (longest-prefix match), rồi mã hoá bằng khoá của gwB và gửi tới Endpoint của gwB.
- **Nhận vào**: giải mã thành công (tức là biết chắc gói đến từ gwB), sau đó kiểm tra **IP nguồn bên trong có thuộc AllowedIPs của gwB không**. Nếu không thì huỷ.

→ AllowedIPs vừa đóng vai trò **bảng định tuyến** vừa là **ACL**. Nó thay thế cả SPD lẫn PAD của IPsec bằng một dòng cấu hình.

> **Ví dụ trực quan – Mở rộng thành 3 chi nhánh + 1 laptop**
> Giả sử gwA có 3 peer:
>
> | Peer | AllowedIPs |
> |---|---|
> | gwB (HCM) | 10.2.0.0/24 |
> | gwC (Đà Nẵng) | 10.3.0.0/24 |
> | Laptop của Minh | 10.9.0.5/32 |
>
> | Tình huống | WireGuard làm gì |
> |---|---|
> | hostA gửi gói tới **10.3.0.7** | Tra bảng thấy khớp 10.3.0.0/24 → **mã hoá bằng khoá của gwC**, gửi tới endpoint của gwC |
> | Gói tới **10.7.0.1** được route vào wg0 (ví dụ có route `10.0.0.0/8 dev wg0`) | Không peer nào khớp → **huỷ**, trả ICMP "host unreachable" |
> | Nhận gói từ **laptop Minh**, giải mã ra src **10.9.0.5** | Khớp AllowedIPs của Minh → **nhận** |
> | Nhận gói từ **laptop Minh**, giải mã ra src **10.2.0.9** | Minh đang **giả làm máy ở HCM**, không khớp AllowedIPs của Minh → **huỷ** |
>
> Dòng cuối là điểm hay: không cần viết firewall, WireGuard tự bảo đảm **"gói mang IP nào thì phải đến từ đúng khoá của IP đó"**. Để có hiệu quả tương tự với IPsec, bạn phải cấu hình traffic selector (SPD) và quyền của peer (PAD) cho từng chi nhánh.

### 5.5. Handshake (1-RTT, 2 message)
```
 Initiator                                                     Responder
    |  ① Handshake Initiation (type 1, 148 byte)                  |
    |    - ephemeral public key (khoá tạm)                         |
    |    - static public key của initiator (ĐÃ MÃ HOÁ → ẩn danh tính)|
    |    - timestamp TAI64N (ĐÃ MÃ HOÁ → chống replay handshake)    |
    |    - mac1, mac2                                              |
    |------------------------------------------------------------>|
    |  ② Handshake Response (type 2, 92 byte)                      |
    |    - ephemeral public key của responder                      |
    |    - empty (đã mã hoá, chứng minh có khoá) + mac1, mac2      |
    |<------------------------------------------------------------|
    |  ③ Transport Data (type 4) ... dữ liệu thật                  |
    |<===========================================================>|
```
- Khoá phiên được dẫn xuất từ nhiều phép DH: ephemeral–static, static–static, ephemeral–ephemeral, cộng thêm PSK. Nhờ vậy có **PFS**, có **identity hiding** và chống được tấn công KCI.
- **Rekey** định kỳ khoảng **mỗi 2 phút** (REKEY_AFTER_TIME = 120 s). Khoá quá 180 s sẽ bị từ chối hẳn. Vì thế PFS được làm mới liên tục.
- **Chống DoS bằng cookie** (type 3): khi responder bị quá tải, nó không tính DH mà trả về một cookie gắn với IP nguồn. Initiator phải gửi lại kèm `mac2` hợp lệ (chứng minh sở hữu IP nguồn).
- **"Im lặng" (stealth)**: WireGuard **không trả lời** bất kỳ gói nào không được xác thực, nên quét cổng không phát hiện được.
- **Roaming**: Endpoint của peer được tự động cập nhật theo IP nguồn của gói hợp lệ gần nhất. Laptop đổi Wi-Fi sang 4G vẫn giữ được tunnel.
- **Stateless với người dùng**: không có khái niệm "connect/disconnect". Handshake tự diễn ra khi có dữ liệu cần gửi.

> **Ví dụ trực quan**
> - **Im lặng (stealth) = nhà không có chuông cửa.** Người lạ gõ cửa (gửi gói UDP bất kỳ tới cổng 51820) thì trong nhà **không ai trả lời, đèn không bật**, người ngoài không biết có ai ở nhà. Chỉ ai nhét qua khe cửa **một mẩu giấy mã hoá đúng bằng public key của chủ nhà** mới được mở cửa. Ngược lại, máy chủ IPsec **trả lời** gói IKE_SA_INIT của bất kỳ ai, nên công cụ như `ike-scan` phát hiện được nó.
> - **Cookie chống DoS = phát phiếu ở quầy.** Khi có quá nhiều người chen vào (bị flood gói handshake), nhân viên không phục vụ ngay (không tính DH, vốn tốn CPU). Thay vào đó, họ đưa mỗi người một **phiếu có ghi địa chỉ của chính người đó**. Ai quay lại cầm đúng phiếu (chứng minh IP nguồn là thật, không giả mạo) mới được phục vụ.
> - **Roaming.** Bạn bật WireGuard trên điện thoại ở nhà (Wi-Fi, IP 14.x.x.x), ra đường thì chuyển sang 4G (IP 27.x.x.x). Gói tiếp theo đến từ IP mới vẫn giải mã đúng bằng khoá của bạn, nên server tự cập nhật "endpoint = 27.x.x.x". Cuộc gọi Zalo/Meet qua VPN **không bị rớt**, không phải kết nối lại.
> - **Dòng thời gian trong lab** (theo dõi bằng `sudo ip netns exec gwA wg show`):
>
>   | Thời điểm | Sự kiện |
>   |---|---|
>   | t = 0 | `wg-quick up`. Chưa có handshake, `wg show` chưa có dòng "latest handshake" |
>   | t = 5 s | hostA ping lần đầu: gwA gửi Initiation, gwB trả Response (1 RTT), ping đi qua |
>   | t ≈ 2 phút (vẫn có traffic) | Tự handshake lại, có khoá mới, "latest handshake: x seconds ago" được làm mới |
>   | Ngừng traffic vài phút | Khoá cũ bị huỷ. Lần gửi tiếp theo tự handshake lại, người dùng không nhận ra |

### 5.6. Định dạng gói dữ liệu (type 4)
```
[ IP ngoài 20 | UDP 8 | type(1)+reserved(3) | receiver index 4 | counter 8 | Encrypted( gói IP inner + padding ) | Poly1305 tag 16 ]
                       └──────────────── WireGuard header 16 byte ──────────┘
```
- **receiver index**: giống SPI của IPsec, cho biết dùng phiên nào.
- **counter** 64 bit: nonce của ChaCha20, đồng thời dùng chống replay (cửa sổ trượt).
- **Padding**: plaintext được đệm lên **bội số của 16 byte** để che bớt kích thước thật.
- Overhead cố định: 20 + 8 + 16 + 16 = **60 byte (IPv4)** hoặc **80 byte (IPv6)**, cộng 0–15 byte padding.
- **MTU mặc định 1420** = 1500 − 80, tính theo trường hợp xấu nhất là IPv6 bên ngoài.

> **Ví dụ trực quan – Mổ xẻ một gói WireGuard trong lab** (`ping -s 56`, inner = 84 byte)
> ```
> Outer IP      : 20 B  203.0.113.1 → 198.51.100.1, protocol = 17 (UDP)
> UDP           :  8 B  51820 → 51820
> Type+Reserved :  4 B  04 00 00 00                 ← type 4 = gói dữ liệu
> Receiver idx  :  4 B  (do gwB chọn lúc handshake)   ← vai trò giống SPI của IPsec
> Counter       :  8 B  3                           ← gói thứ 3, đồng thời là nonce
> ┌─ được mã hoá ──────────────────────────────────
> │ Gói IP gốc  : 84 B  10.1.0.2 → 10.2.0.2 ICMP
> │ Padding     : 12 B  00 … 00                  ← 84 → 96 (bội số của 16)
> └────────────────────────────────────────────────
> Poly1305 tag  : 16 B
> Tổng ip.len = 20 + 8 + 16 + 96 + 16 = 156 byte
> ```
> **Vì sao phải đệm (padding)?** Nếu không đệm, kẻ nghe lén thấy chính xác độ dài từng gói và đoán được nội dung. Ví dụ: trong phiên SSH, mỗi phím gõ là một gói có kích thước đặc trưng, nên đếm gói là đoán được nhịp gõ phím. Đệm lên bội số 16 làm nhiều kích thước khác nhau trông giống hệt nhau.

### 5.7. Hạn chế của WireGuard
- Chỉ dùng UDP. Mạng chặn UDP thì không qua được (không có TCP fallback).
- Không tự cấp phát IP động, không tích hợp xác thực người dùng (LDAP/RADIUS), không có PKI. Phải dùng công cụ bên ngoài như Tailscale, Netmaker, …
- Server lưu IP endpoint gần nhất của peer, có thể là vấn đề về quyền riêng tư.
- Không phải chuẩn IETF, nên thiết bị doanh nghiệp cũ (Cisco, Juniper, …) có thể không hỗ trợ.

> **Ví dụ trực quan**
> - **Wi-Fi khách sạn/sân bay, hoặc mạng công ty chỉ cho ra cổng TCP 80/443:** WireGuard (UDP) không kết nối được. OpenVPN chạy trên TCP 443 hoặc SSL VPN thì vẫn qua, vì trông giống HTTPS.
> - **Công ty 500 nhân viên:** với WireGuard thuần, khi một người nghỉ việc, admin phải tự tay xoá public key của họ trên server. Không có "đăng nhập bằng tài khoản công ty", không có MFA sẵn. Vì thế mới có các sản phẩm như Tailscale: bên dưới vẫn là WireGuard, bên trên thêm một lớp quản lý danh tính.

---

## 6. So sánh WireGuard và IPsec

| Tiêu chí | IPsec (strongSwan + XFRM) | WireGuard |
|---|---|---|
| Chuẩn hoá | IETF (RFC 4301, 4303, 7296, …) | Không phải RFC, dựa trên bài báo + whitepaper |
| Tầng / mô hình | L3, **policy-based** (SPD) hoặc route-based (VTI) | L3, **route-based** (interface `wg0`) |
| Giao thức trên dây | ESP (IP proto 50) hoặc ESP-in-UDP 4500; IKE trên UDP 500/4500 | Chỉ UDP (mặc định 51820) |
| Trao đổi khoá | IKEv2: 4 message, đàm phán nhiều thuật toán | Noise IK: 2 message (1-RTT), không đàm phán |
| Thuật toán | Linh hoạt (AES-GCM, AES-CBC+SHA2, ChaCha20, DH groups, …) | Cố định: Curve25519, ChaCha20-Poly1305, BLAKE2s |
| Xác thực | PSK, chứng chỉ X.509, EAP (user/password) | Khoá công khai tĩnh (+PSK tuỳ chọn) |
| Code base | Rất lớn (IKE daemon + kernel XFRM + crypto) | Khoảng 4.000 dòng |
| Cấu hình | Nhiều khái niệm: IKE SA, CHILD_SA, proposals, TS, auth, lifetime | Rất ít: key, endpoint, AllowedIPs |
| NAT traversal | Cần NAT-T (UDP 4500), AH thì không qua NAT được | Tự nhiên (vốn đã là UDP) |
| Phản hồi gói lạ | IKE trả lời → dễ bị quét | Im lặng |
| Roaming | Cần MOBIKE (RFC 4555) | Có sẵn |
| Hiệu năng | Rất cao với AES-NI (kernel) | Rất cao, đa lõi, ChaCha20 nhanh kể cả khi không có AES-NI |
| Tương thích doanh nghiệp | Hầu hết router/firewall đều hỗ trợ | Hạn chế hơn |

Số liệu benchmark trong bài báo WireGuard (2017, link 1 Gbps): WireGuard khoảng 1011 Mbps, IPsec AES-GCM khoảng 881 Mbps, IPsec ChaCha20 khoảng 825 Mbps, OpenVPN khoảng 258 Mbps. **Lưu ý:** phần cứng cũ, và IPsec trên kernel ngày nay đã được tối ưu nhiều, nên kết quả thực tế của bạn có thể khác.

> **Ví dụ trực quan – Chọn công nghệ cho từng tình huống**
>
> | Tình huống | Nên chọn | Vì sao |
> |---|---|---|
> | Ngân hàng nối trụ sở (firewall Cisco/Fortinet) với chi nhánh và với **AWS VPC** | **IPsec** | Thiết bị mạng và AWS Site-to-Site VPN đều dùng IPsec/IKEv2; cần chuẩn, chứng chỉ, kiểm toán |
> | Startup 10 lập trình viên cần vào server dev từ nhà hoặc quán cà phê | **WireGuard** | Cấu hình 5 phút, nhanh, roaming tốt |
> | iPhone/macOS kết nối VPN công ty **mà không cài thêm app** | **IPsec (IKEv2)** | Có sẵn trong hệ điều hành |
> | Router gia đình chạy OpenWrt, CPU yếu, muốn VPN về nhà | **WireGuard** | ChaCha20 nhanh trên CPU không có AES-NI |
> | Mạng chỉ cho ra TCP 443 | Không cái nào; dùng SSL VPN | Cả hai đều cần UDP (IKE/ESP-in-UDP, hoặc WG) |

---

## 7. Tính overhead cụ thể

### 7.1. Công thức (IPv4, không NAT)
| Giao thức | Thành phần thêm vào | Tổng |
|---|---|---|
| **WireGuard** | IP 20 + UDP 8 + WG header 16 + tag 16 + padding (0–15, để plaintext chia hết cho 16) | **60 + pad** |
| **ESP tunnel, AES-128-GCM** | IP 20 + ESP hdr 8 + IV 8 + (pad 0–3 + PadLen 1 + NextHdr 1) + ICV 16 | **54–57** |
| ESP tunnel + NAT-T | như trên + UDP 8 | 62–65 |
| ESP tunnel, AES-CBC + HMAC-SHA256-128 | IP 20 + 8 + IV 16 + (pad đến bội 16) + 2 + ICV 16 | khoảng 62–77 |
| ESP transport, AES-GCM | không có IP mới: 8 + 8 + 2..5 + 16 | 34–37 |
| AH transport, HMAC-SHA256-128 | 12 + ICV 16 | 28 |

### 7.2. Giá trị dự kiến trong thí nghiệm (dùng `ping -s`)
Gói ICMP inner có `ip.len = 28 + s` (IP 20 + ICMP 8 + data s).

| Lệnh ping | Inner `ip.len` | Outer WireGuard | Outer ESP (AES-GCM) |
|---|---|---|---|
| `ping -s 56` (mặc định) | 84 | 84 → pad 96 → **156** (+72) | 84+2 → pad 88 → **140** (+56) |
| `ping -s 996` | 1024 | 1024 (đã chia hết 16) → **1084** (+60) | 1024+2 → pad 1028 → **1080** (+56) |

> Trong Wireshark, `frame.len` lớn hơn `ip.len` 14 byte (Ethernet header).
> Với gói nhỏ, WireGuard có thể tốn hơn IPsec vì padding 16 byte. Với gói lớn, hai bên gần bằng nhau (khoảng 4–5% ở MTU 1500).

**Hiệu suất (efficiency)** = inner / outer. Ví dụ gói 1024 byte: WG 1024/1084 = 94,5%, ESP 1024/1080 = 94,8%.

> **Ví dụ trực quan – Phí vỏ hộp khi gửi hàng**
> Mỗi kiện hàng (gói tin) đều phải trả một **"phí vỏ hộp" gần như cố định**, khoảng 56–60 byte, bất kể bên trong nặng bao nhiêu. Gửi một cây bút (gói nhỏ) thì vỏ hộp nặng hơn cả cây bút; gửi một cái tủ (gói lớn) thì vỏ hộp không đáng kể.
>
> | Loại traffic | Inner | Outer (WireGuard) | Overhead tương đối |
> |---|---|---|---|
> | Ping mặc định | 84 B | 156 B | **+86%** |
> | Gói thoại VoIP G.711, 20 ms (160 B thoại + RTP 12 + UDP 8 + IP 20) | 200 B | 268 B | **+34%** |
> | Gói TCP đầy khi tải file (vừa MTU 1420 của wg0) | 1420 B | 1480 B | **+4,2%** |
>
> → VPN gần như "miễn phí" với tải file hay xem video, nhưng **khá đắt** với ứng dụng gửi nhiều gói nhỏ (VoIP, game online, DNS).

---

## 8. Câu hỏi Q&A thường gặp

1. **VPN khác gì tunnel thông thường (GRE)?** GRE chỉ bọc gói, không mã hoá và không xác thực. VPN = tunneling + bảo mật.
2. **Vì sao AH không đi qua NAT?** ICV của AH bao phủ địa chỉ IP trong header. NAT sửa IP nên ICV sai.
3. **Vậy ESP qua NAT bằng cách nào?** NAT-T: IKE phát hiện NAT rồi bọc ESP trong UDP 4500. Lúc này NAT có port để ánh xạ, và ICV của ESP không phủ outer IP header.
4. **Transport mode và tunnel mode, đề tài dùng cái nào, vì sao?** Tunnel mode, vì là site-to-site: gateway mã hoá thay cho host, và phải giữ nguyên gói IP gốc (địa chỉ 10.x) bên trong.
5. **SA là gì, vì sao là một chiều?** Là trạng thái bảo mật gồm khoá, SPI, seq. Mỗi chiều có khoá và bộ đếm riêng, nên kết nối hai chiều cần 2 SA.
6. **IKE dùng để làm gì? Không có IKE được không?** IKE tự đàm phán, xác thực, sinh khoá, rekey. Không có IKE thì phải manual keying (`ip xfrm state add ...`): không có PFS, khó quản lý.
7. **WireGuard có cho chọn thuật toán không, vì sao?** Không. Đây là chủ đích thiết kế: tránh downgrade attack và lỗi cấu hình, code đơn giản. Nếu thuật toán bị phá thì nâng phiên bản giao thức.
8. **Cryptokey routing là gì?** AllowedIPs ánh xạ địa chỉ IP với khoá công khai. Nó vừa dùng để chọn peer khi gửi, vừa là ACL kiểm tra IP nguồn khi nhận.
9. **Vì sao MTU của wg0 là 1420?** 1500 − 80 (overhead tối đa khi outer là IPv6: 40 + 8 + 16 + 16).
10. **PFS thể hiện ở đâu?** WG: ephemeral Curve25519 mỗi handshake, rekey khoảng 2 phút. IPsec: DH trong IKE_SA_INIT, và DH group trong `esp_proposals` cho mỗi lần rekey CHILD_SA.
11. **Chống replay thế nào?** ESP: sequence number + cửa sổ trượt. WG: counter 64 bit + cửa sổ trượt cho gói dữ liệu, timestamp TAI64N cho handshake.
12. **Vì sao throughput đo được như vậy?** (Xem mục 13.) Tất cả chạy trên cùng một VM nên kết quả bị giới hạn bởi CPU, không phải băng thông. Baseline rất cao nhờ veth + GSO/GRO, không có crypto. AES-GCM được tăng tốc bởi AES-NI. WireGuard song song hoá mã hoá trên nhiều lõi.
13. **Khi nào chọn IPsec thay vì WireGuard?** Khi cần tương thích thiết bị doanh nghiệp hoặc nhà cung cấp cloud (AWS/Azure VPN gateway dùng IPsec), cần chứng chỉ/PKI hay xác thực người dùng (EAP), hoặc cần chuẩn hoá/chứng nhận (FIPS).
14. **Khi nào chọn WireGuard?** Khi muốn cấu hình đơn giản, hiệu năng cao, roaming trên thiết bị di động, hoặc làm hạ tầng mesh tự quản.
15. **Policy-based và route-based khác nhau thế nào?** Policy-based quyết định mã hoá theo selector (SPD), không có interface. Route-based thì "cái gì route vào interface tunnel sẽ được mã hoá", nên dễ kết hợp với định tuyến động.
16. **Kẻ nghe lén trên Internet thấy được gì?** IP public của hai gateway, giao thức (UDP 51820 hoặc ESP), kích thước và thời điểm gói. Không thấy IP nội bộ, port hay nội dung.

---
---

# PHẦN B – HƯỚNG DẪN THỰC HÀNH

## 9. Chuẩn bị máy ảo Ubuntu trên VMware

### 9.1. Cấu hình VM
- Ubuntu **22.04** hoặc **24.04** (kernel ≥ 5.6 đã có sẵn WireGuard).
- **≥ 2 vCPU** (khuyến nghị 4), ≥ 4 GB RAM. Đo throughput cần CPU vì tất cả chạy trong một máy.
- VMware: *VM Settings → Processors*. Không cần bật "Virtualize Intel VT-x". Mạng để NAT là đủ (chỉ cần Internet để `apt install`).
- Kiểm tra VM có AES-NI không (ảnh hưởng tốc độ IPsec AES-GCM):
  ```bash
  nproc
  grep -m1 -o -w aes /proc/cpuinfo && echo "Có AES-NI" || echo "KHÔNG có AES-NI"
  ```

### 9.2. Cài gói
```bash
sudo apt update
sudo DEBIAN_FRONTEND=noninteractive apt install -y \
    iproute2 iputils-ping tcpdump tshark iperf3 python3 \
    wireguard-tools strongswan strongswan-swanctl apparmor-utils

# Không dùng service strongSwan mặc định của hệ thống (lab tự chạy charon trong namespace)
sudo systemctl disable --now strongswan-starter 2>/dev/null || true
sudo systemctl disable --now strongswan 2>/dev/null || true

# Kiểm tra
uname -r                                       # kernel ≥ 5.6
wg --version
ls /usr/lib/ipsec/charon /usr/libexec/ipsec/charon 2>/dev/null
ls /usr/lib/ipsec/plugins/ | grep vici         # phải thấy libstrongswan-vici.so
```
> Nếu không thấy plugin `vici`: `sudo apt install -y libcharon-extra-plugins`.
> Muốn mở file `.pcap` bằng giao diện đồ hoạ: `sudo apt install -y wireshark`.

---

## 10. Topology

```
   SITE A (LAN 10.1.0.0/24)            "INTERNET" (namespace inet)            SITE B (LAN 10.2.0.0/24)

 ┌────────┐            ┌────────┐                ┌────────┐                ┌────────┐            ┌────────┐
 │ hostA  │hA-eth0     │  gwA   │gA-wan       i-a│  inet  │i-b       gB-wan│  gwB   │      hB-eth0│ hostB  │
 │10.1.0.2├────────────┤        ├────────────────┤ router ├────────────────┤        ├────────────┤10.2.0.2│
 └────────┘     gA-lan │10.1.0.1│203.0.113.1     │.254 .254│    198.51.100.1│10.2.0.1│ gB-lan     └────────┘
                       └────────┘    203.0.113.0/24└────────┘198.51.100.0/24 └────────┘
                            ▲                                                    ▲
                            └──────────── tunnel WireGuard / IPsec ──────────────┘
```
- 5 **network namespace** (mỗi cái là một "máy" có stack mạng riêng) nối với nhau bằng các cặp **veth** (dây cáp ảo).
- `inet` mô phỏng Internet: nó **chỉ biết hai mạng public** 203.0.113.0/24 và 198.51.100.0/24, **không biết** các mạng private 10.x. Vì vậy khi chưa có VPN, hostA không ping được hostB, giống ngoài đời thật.
- `gwA`, `gwB` là hai VPN gateway: bật IP forwarding, và là nơi chạy WireGuard/strongSwan.
- Có 3 kịch bản đo:
  1. **baseline**: bật tạm route 10.x trên `inet`, gói đi **plaintext** (để so sánh).
  2. **wg**: tunnel WireGuard.
  3. **ipsec**: tunnel IPsec ESP (IKEv2, AES-128-GCM).

---

## 11. Cấu trúc thư mục

```
~/vpnlab/
├── scripts/
│   ├── common.sh          # biến & hàm dùng chung
│   ├── 00_setup.sh        # dựng topology
│   ├── 10_baseline.sh     # bật/tắt định tuyến plaintext (không VPN)
│   ├── 20_wg_up.sh        # bật WireGuard
│   ├── 21_wg_down.sh      # tắt WireGuard
│   ├── 30_ipsec_up.sh     # bật IPsec (strongSwan)
│   ├── 31_ipsec_down.sh   # tắt IPsec
│   ├── 40_capture.sh      # bắt gói inner/outer
│   ├── 41_analyze.sh      # phân tích pcap → overhead
│   ├── 50_bench.sh        # đo iperf3 + RTT → CSV
│   ├── 99_cleanup.sh      # xoá toàn bộ lab
│   └── demo.sh            # chạy demo từng bước khi thuyết trình
├── conf/      (sinh tự động: khoá, wg0.conf, swanctl.conf)
├── captures/  (file .pcap)
├── results/   (CSV, JSON iperf3)
└── logs/      (log của charon)
```

Tạo thư mục:
```bash
mkdir -p ~/vpnlab/scripts && cd ~/vpnlab/scripts
```
Sau đó tạo từng file theo nội dung bên dưới (`nano <tên file>`, dán vào), rồi:
```bash
chmod +x ~/vpnlab/scripts/*.sh
sed -i 's/\r$//' ~/vpnlab/scripts/*.sh     # phòng trường hợp copy từ Windows (CRLF)
```

### 11.1. `common.sh`
```bash
#!/usr/bin/env bash
# Biến và hàm dùng chung cho mọi script
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(dirname "$SCRIPT_DIR")"
CONF_DIR="$LAB_DIR/conf"
CAP_DIR="$LAB_DIR/captures"
RES_DIR="$LAB_DIR/results"
LOG_DIR="$LAB_DIR/logs"
RUN_BASE=/run/vpnlab                 # /run/vpnlab-gwA, /run/vpnlab-gwB cho charon

NS_LIST="hostA gwA inet gwB hostB"

LAN_A=10.1.0.0/24;  HOSTA_IP=10.1.0.2;  GWA_LAN=10.1.0.1
LAN_B=10.2.0.0/24;  HOSTB_IP=10.2.0.2;  GWB_LAN=10.2.0.1
GWA_WAN=203.0.113.1;   INET_A=203.0.113.254
GWB_WAN=198.51.100.1;  INET_B=198.51.100.254

CAP_PIDS=()

need_root() { [ "$(id -u)" -eq 0 ] || { echo "Hãy chạy bằng sudo"; exit 1; }; }

# cap_start <netns> <interface> <file.pcap> [bộ lọc tcpdump]
cap_start() {
  local ns=$1 ifc=$2 file=$3; shift 3
  mkdir -p "$(dirname "$file")"
  ip netns exec "$ns" tcpdump -Z root -n -U -i "$ifc" -w "$file" "$@" >/dev/null 2>&1 &
  CAP_PIDS+=($!)
  sleep 1
}
cap_stop() {
  sleep 1
  if [ ${#CAP_PIDS[@]} -gt 0 ]; then
    kill "${CAP_PIDS[@]}" 2>/dev/null || true
    wait "${CAP_PIDS[@]}" 2>/dev/null || true    # chỉ chờ tcpdump, không chờ charon
  fi
  CAP_PIDS=()
  chmod a+r "$CAP_DIR"/*.pcap 2>/dev/null || true
}

# swan <gwA|gwB> <lệnh swanctl...>  — nói chuyện với charon của gateway tương ứng
swan() { local gw=$1; shift; swanctl "$@" --uri "unix://$RUN_BASE-$gw/charon.vici"; }
```

### 11.2. `00_setup.sh` – dựng topology
```bash
#!/usr/bin/env bash
# Dựng 2 site LAN + Internet giả lập bằng network namespaces
set -euo pipefail
source "$(dirname "$0")/common.sh"; need_root

"$SCRIPT_DIR/99_cleanup.sh" >/dev/null 2>&1 || true

# 1) Tạo namespace
for ns in $NS_LIST; do
  ip netns add "$ns"
  ip -n "$ns" link set lo up
  ip netns exec "$ns" sysctl -qw net.ipv4.conf.all.rp_filter=0 net.ipv4.conf.default.rp_filter=0
  # Tắt IPv6 để file capture sạch (không có router solicitation, MLD...)
  ip netns exec "$ns" sysctl -qw net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1
done

# 2) Tạo các cặp veth ("dây cáp")
ip link add hA-eth0 netns hostA type veth peer name gA-lan netns gwA
ip link add gA-wan  netns gwA   type veth peer name i-a    netns inet
ip link add gB-wan  netns gwB   type veth peer name i-b    netns inet
ip link add hB-eth0 netns hostB type veth peer name gB-lan netns gwB

# 3) Gán địa chỉ IP
ip -n hostA addr add $HOSTA_IP/24 dev hA-eth0
ip -n gwA   addr add $GWA_LAN/24  dev gA-lan
ip -n gwA   addr add $GWA_WAN/24  dev gA-wan
ip -n inet  addr add $INET_A/24   dev i-a
ip -n inet  addr add $INET_B/24   dev i-b
ip -n gwB   addr add $GWB_WAN/24  dev gB-wan
ip -n gwB   addr add $GWB_LAN/24  dev gB-lan
ip -n hostB addr add $HOSTB_IP/24 dev hB-eth0

# 4) Bật interface
ip -n hostA link set hA-eth0 up
ip -n gwA   link set gA-lan up;  ip -n gwA link set gA-wan up
ip -n inet  link set i-a up;     ip -n inet link set i-b up
ip -n gwB   link set gB-wan up;  ip -n gwB link set gB-lan up
ip -n hostB link set hB-eth0 up

# 5) Định tuyến
ip -n hostA route add default via $GWA_LAN
ip -n hostB route add default via $GWB_LAN
ip -n gwA   route add default via $INET_A
ip -n gwB   route add default via $INET_B
for ns in gwA inet gwB; do ip netns exec $ns sysctl -qw net.ipv4.ip_forward=1; done

# 6) (Tuỳ chọn) độ trễ Internet: DELAY_MS=10 sudo ./00_setup.sh
if [ -n "${DELAY_MS:-}" ]; then
  ip netns exec inet tc qdisc add dev i-a root netem delay ${DELAY_MS}ms
  ip netns exec inet tc qdisc add dev i-b root netem delay ${DELAY_MS}ms
fi

# 7) Kiểm tra
echo "== gwA -> gwB (qua Internet, IP public): phải THÀNH CÔNG"
ip netns exec gwA ping -c 2 -W 1 $GWB_WAN
echo "== hostA -> hostB (chưa có VPN): phải THẤT BẠI"
if ip netns exec hostA ping -c 2 -W 1 $HOSTB_IP >/dev/null; then
  echo "!! Bất thường: đã ping được"; else echo "OK: không tới được (Internet không biết 10.x)"; fi
```
> Không bật `DELAY_MS` khi đo throughput: netem có giới hạn hàng đợi, sẽ làm giới hạn băng thông và che mất khác biệt giữa các VPN.

### 11.3. `10_baseline.sh` – định tuyến plaintext (để so sánh)
```bash
#!/usr/bin/env bash
# on : "Internet" định tuyến thẳng 10.x → gói đi KHÔNG MÃ HOÁ (baseline)
# off: gỡ route, trở lại như Internet thật
set -euo pipefail
source "$(dirname "$0")/common.sh"; need_root
case "${1:-}" in
  on)  ip -n inet route replace $LAN_A via $GWA_WAN
       ip -n inet route replace $LAN_B via $GWB_WAN
       echo "Baseline ON (plaintext)";;
  off) ip -n inet route del $LAN_A 2>/dev/null || true
       ip -n inet route del $LAN_B 2>/dev/null || true
       echo "Baseline OFF";;
  *)   echo "Cách dùng: $0 on|off"; exit 1;;
esac
```

### 11.4. `20_wg_up.sh` – WireGuard site-to-site
```bash
#!/usr/bin/env bash
# Bật tunnel WireGuard giữa gwA và gwB
set -euo pipefail
source "$(dirname "$0")/common.sh"; need_root

"$SCRIPT_DIR/21_wg_down.sh"    >/dev/null 2>&1 || true
"$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null 2>&1 || true
"$SCRIPT_DIR/10_baseline.sh" off >/dev/null
mkdir -p "$CONF_DIR/wg/gwA" "$CONF_DIR/wg/gwB" "$CAP_DIR"

(
  umask 077
  # 1) Sinh cặp khoá Curve25519 cho mỗi gateway (chỉ sinh lần đầu)
  for gw in gwA gwB; do
    [ -s "$CONF_DIR/wg/$gw.key" ] || wg genkey > "$CONF_DIR/wg/$gw.key"
    wg pubkey < "$CONF_DIR/wg/$gw.key" > "$CONF_DIR/wg/$gw.pub"
  done

  # 2) Viết file cấu hình (định dạng wg-quick)
  write_conf() {  # gw tunnel_ip peer peer_tunnel_ip peer_wan peer_lan
    cat > "$CONF_DIR/wg/$1/wg0.conf" <<EOF
[Interface]
PrivateKey = $(cat "$CONF_DIR/wg/$1.key")
Address    = $2/30
ListenPort = 51820

[Peer]
PublicKey  = $(cat "$CONF_DIR/wg/$3.pub")
Endpoint   = $5:51820
AllowedIPs = $6, $4/32
EOF
  }
  write_conf gwA 10.255.0.1 gwB 10.255.0.2 $GWB_WAN $LAN_B
  write_conf gwB 10.255.0.2 gwA 10.255.0.1 $GWA_WAN $LAN_A
)

# 3) Bật wg0 trong từng namespace (wg-quick tự đặt MTU 1420 và thêm route tới AllowedIPs)
for gw in gwA gwB; do
  ip netns exec $gw wg-quick up "$CONF_DIR/wg/$gw/wg0.conf"
done

# 4) Bắt gói handshake + thử ping
cap_start gwA gA-wan "$CAP_DIR/wg_handshake.pcap" udp port 51820
ip netns exec hostA ping -c 3 $HOSTB_IP
cap_stop

echo; ip netns exec gwA wg show
```

### 11.5. `21_wg_down.sh`
```bash
#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"; need_root
for gw in gwA gwB; do
  ip netns exec $gw wg-quick down "$CONF_DIR/wg/$gw/wg0.conf" 2>/dev/null \
    || ip -n $gw link del wg0 2>/dev/null || true
done
echo "WireGuard OFF"
```

### 11.6. `30_ipsec_up.sh` – IPsec với strongSwan (IKEv2, ESP tunnel, AES-GCM)

**Lưu ý kỹ thuật:** chạy 2 tiến trình `charon` trên cùng một máy sẽ gây xung đột file `/run/charon.pid` và socket `/run/charon.vici`. Script giải quyết như sau: mỗi gateway có một thư mục riêng (`/run/vpnlab-gwA`), được **bind-mount đè lên `/run`** bên trong mount namespace riêng mà `ip netns exec` tạo ra. Ngoài ra, AppArmor của Ubuntu chặn charon và swanctl đọc file cấu hình ngoài `/etc`, nên script chuyển hai profile này sang chế độ *complain*. Việc này chấp nhận được vì đây là máy ảo lab.

```bash
#!/usr/bin/env bash
# Bật IPsec site-to-site (strongSwan) giữa gwA và gwB
set -euo pipefail
source "$(dirname "$0")/common.sh"; need_root

"$SCRIPT_DIR/21_wg_down.sh"    >/dev/null 2>&1 || true
"$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null 2>&1 || true
"$SCRIPT_DIR/10_baseline.sh" off >/dev/null

CHARON=$(ls /usr/lib/ipsec/charon /usr/libexec/ipsec/charon 2>/dev/null | head -n1 || true)
[ -n "$CHARON" ] || { echo "Không tìm thấy charon (cài strongswan)"; exit 1; }

# AppArmor: cho phép charon/swanctl đọc config & ghi log trong ~/vpnlab
if command -v aa-complain >/dev/null; then
  aa-complain "$CHARON"        >/dev/null 2>&1 || true
  aa-complain /usr/sbin/swanctl >/dev/null 2>&1 || true
fi

mkdir -p "$CONF_DIR/ipsec/gwA" "$CONF_DIR/ipsec/gwB" "$LOG_DIR" "$CAP_DIR"
[ -s "$CONF_DIR/ipsec/psk" ] || (umask 077; head -c 32 /dev/urandom | base64 > "$CONF_DIR/ipsec/psk")
PSK=$(cat "$CONF_DIR/ipsec/psk")

# ---------- swanctl.conf cho mỗi gateway ----------
write_swanctl() {  # gw local_wan remote_wan local_id remote_id local_ts remote_ts
  (umask 077; cat > "$CONF_DIR/ipsec/$1/swanctl.conf" <<EOF
# IKEv2; proposals = thuật toán cho IKE SA
connections {
  site-to-site {
    version = 2
    local_addrs  = $2
    remote_addrs = $3
    proposals = aes128gcm16-prfsha256-ecp256
    local {
      auth = psk
      id = $4
    }
    remote {
      auth = psk
      id = $5
    }
    # CHILD_SA: ESP tunnel mode, AES-128-GCM, DH ecp256 (PFS)
    # start_action = trap: có traffic khớp policy thì tự dựng SA
    children {
      lan-to-lan {
        mode = tunnel
        local_ts  = $6
        remote_ts = $7
        esp_proposals = aes128gcm16-ecp256
        start_action = trap
      }
    }
  }
}
secrets {
  ike-lab {
    id-a = gwA.lab
    id-b = gwB.lab
    secret = "$PSK"
  }
}
EOF
  )
}
write_swanctl gwA $GWA_WAN $GWB_WAN gwA.lab gwB.lab $LAN_A $LAN_B
write_swanctl gwB $GWB_WAN $GWA_WAN gwB.lab gwA.lab $LAN_B $LAN_A

# ---------- chạy charon riêng trong từng namespace ----------
start_charon() {
  local gw=$1 rundir="$RUN_BASE-$1"
  mkdir -p "$rundir"; rm -f "$rundir"/charon.*
  cat > "$CONF_DIR/ipsec/$gw/strongswan.conf" <<EOF
charon {
  load_modular = yes
  plugins {
    include /etc/strongswan.d/charon/*.conf
  }
  filelog {
    vpnlab {
      path = $LOG_DIR/charon-$gw.log
      time_format = %T
      append = no
      default = 1
      ike = 2
      flush_line = yes
    }
  }
}
EOF
  STRONGSWAN_CONF="$CONF_DIR/ipsec/$gw/strongswan.conf" \
    setsid ip netns exec "$gw" sh -c "mount --bind '$rundir' /run && exec '$CHARON'" \
    >"$LOG_DIR/charon-$gw.out" 2>&1 </dev/null &
  for _ in $(seq 50); do [ -S "$rundir/charon.vici" ] && return 0; sleep 0.2; done
  echo "charon ($gw) không khởi động được — xem $LOG_DIR/charon-$gw.*"; exit 1
}
start_charon gwA
start_charon gwB

# ---------- nạp cấu hình ----------
swan gwA --load-all --file "$CONF_DIR/ipsec/gwA/swanctl.conf"
swan gwB --load-all --file "$CONF_DIR/ipsec/gwB/swanctl.conf"

# ---------- dựng tunnel, bắt gói IKE + ESP ----------
cap_start gwA gA-wan "$CAP_DIR/ipsec_handshake.pcap" "udp port 500 or udp port 4500 or esp"
swan gwA --initiate --child lan-to-lan
ip netns exec hostA ping -c 3 $HOSTB_IP
cap_stop

echo; swan gwA --list-sas
echo; echo "== SPD (policy) trên gwA:";  ip -n gwA xfrm policy
echo; echo "== SAD (state)  trên gwA:";  ip -n gwA xfrm state
```

### 11.7. `31_ipsec_down.sh`
```bash
#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"; need_root
for gw in gwA gwB; do
  pidf="$RUN_BASE-$gw/charon.pid"
  [ -f "$pidf" ] && kill "$(cat "$pidf")" 2>/dev/null || true
done
sleep 1
for gw in gwA gwB; do
  ip -n $gw xfrm state flush  2>/dev/null || true
  ip -n $gw xfrm policy flush 2>/dev/null || true
  ip -n $gw route flush table 220 2>/dev/null || true   # bảng route strongSwan cài
done
echo "IPsec OFF"
```

### 11.8. `40_capture.sh` – bắt gói "trước" và "sau" tunnel
Script bắt **đồng thời** trên 2 interface của gwA:
- `gA-lan` (**inner**, trước khi vào tunnel): gói gốc dạng plaintext.
- `gA-wan` (**outer**, sau tunnel, trên Internet): gói đã bọc và mã hoá.

```bash
#!/usr/bin/env bash
# Cách dùng: sudo ./40_capture.sh <baseline|wg|ipsec>
set -euo pipefail
source "$(dirname "$0")/common.sh"; need_root
name=${1:?Cách dùng: $0 <baseline|wg|ipsec>}

cap_start gwA gA-lan "$CAP_DIR/${name}_inner.pcap" icmp
cap_start gwA gA-wan "$CAP_DIR/${name}_outer.pcap"
for s in 56 996; do
  echo "== ping -s $s (inner ip.len = $((s+28)))"
  ip netns exec hostA ping -c 3 -s $s $HOSTB_IP
done
cap_stop
echo "Đã lưu: $CAP_DIR/${name}_inner.pcap, ${name}_outer.pcap"
```

### 11.9. `41_analyze.sh` – tính overhead từ pcap
```bash
#!/usr/bin/env bash
# Thống kê (giao thức, ip.len) của mọi pcap + kiểm tra rò rỉ plaintext
source "$(dirname "$0")/common.sh"
for f in "$CAP_DIR"/*.pcap; do
  echo "================ $(basename "$f")"
  echo " count  protocols                                  ip.len"
  tshark -r "$f" -T fields -e frame.protocols -e ip.len 2>/dev/null | sort | uniq -c
done
echo
for v in wg ipsec; do
  f="$CAP_DIR/${v}_outer.pcap"
  [ -f "$f" ] || continue
  n=$(tshark -r "$f" -Y icmp 2>/dev/null | wc -l)
  echo "Kiểm tra rò rỉ: số gói ICMP plaintext trên Internet ($v) = $n  (phải = 0)"
done
```

### 11.10. `50_bench.sh` – đo throughput (iperf3) và RTT
```bash
#!/usr/bin/env bash
# Cách dùng: sudo ./50_bench.sh <baseline|wg|ipsec>
# Tuỳ chọn:  RUNS=3 DUR=10 STREAMS=1 sudo -E ./50_bench.sh wg
set -euo pipefail
source "$(dirname "$0")/common.sh"; need_root
label=${1:?Cách dùng: $0 <label>}
RUNS=${RUNS:-3}; DUR=${DUR:-10}; STREAMS=${STREAMS:-1}
mkdir -p "$RES_DIR"
csv="$RES_DIR/throughput.csv"
[ -f "$csv" ] || echo "label,streams,run,mbps,retransmits,cpu_sender_pct,rtt_avg_ms" > "$csv"

# iperf3 server trong hostB
for p in $(ip netns pids hostB); do kill "$p" 2>/dev/null || true; done
ip netns exec hostB iperf3 -s -D; sleep 1

rtt=$(ip netns exec hostA ping -c 10 -i 0.2 -q $HOSTB_IP | awk -F/ '/rtt|round-trip/ {print $5}')

for i in $(seq "$RUNS"); do
  j="$RES_DIR/${label}_P${STREAMS}_run$i.json"
  ip netns exec hostA iperf3 -c $HOSTB_IP -t "$DUR" -P "$STREAMS" -J > "$j"
  read -r mbps retr cpu < <(python3 -c '
import json,sys
e=json.load(open(sys.argv[1]))["end"]
print("%.1f %d %.1f" % (e["sum_received"]["bits_per_second"]/1e6,
                        e["sum_sent"].get("retransmits",0),
                        e["cpu_utilization_percent"]["host_total"]))' "$j")
  echo "$label,$STREAMS,$i,$mbps,$retr,$cpu,$rtt" >> "$csv"
  echo "[$label] lần $i: $mbps Mbit/s, retrans=$retr, CPU=$cpu%, RTT=$rtt ms"
done

echo "== Trung bình:"
awk -F, -v l="$label" -v s="$STREAMS" '$1==l && $2==s {sum+=$4; n++} END {if(n) printf "%s (P=%s): %.1f Mbit/s (%d lần)\n", l, s, sum/n, n}' "$csv"
```

### 11.11. `99_cleanup.sh`
```bash
#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"; need_root
for ns in $NS_LIST; do
  for p in $(ip netns pids "$ns" 2>/dev/null); do kill "$p" 2>/dev/null || true; done
done
sleep 1
for ns in $NS_LIST; do ip netns del "$ns" 2>/dev/null || true; done
rm -rf "$RUN_BASE-gwA" "$RUN_BASE-gwB"
echo "Đã dọn sạch lab."
```

---

## 12. Chạy thí nghiệm từng bước

```bash
cd ~/vpnlab/scripts
```

### Bước 1 – Dựng topology
```bash
sudo ./00_setup.sh
sudo ip netns list                        # thấy 5 namespace
sudo ip netns exec gwA ip -br addr        # xem IP của gwA
```

### Bước 2 – Baseline (không VPN, plaintext)
```bash
sudo ./10_baseline.sh on
sudo ./40_capture.sh baseline             # bắt gói: thấy ICMP 10.1.0.2 → 10.2.0.2 trên Internet!
sudo ./50_bench.sh baseline
sudo ./10_baseline.sh off
```
> Ý nghĩa: nếu không có VPN, kẻ nghe lén ở `inet` thấy toàn bộ địa chỉ nội bộ và nội dung.

### Bước 3 – WireGuard
```bash
sudo ./20_wg_up.sh                        # sinh khoá, bật wg0, ping thử, in `wg show`
sudo ./40_capture.sh wg
sudo ./50_bench.sh wg
STREAMS=4 sudo -E ./50_bench.sh wg        # (tuỳ chọn) 4 luồng song song
cat ../conf/wg/gwA/wg0.conf               # xem cấu hình (để đưa lên slide)
sudo ./21_wg_down.sh
```
Lệnh quan sát:
```bash
sudo ip netns exec gwA wg show            # latest handshake, transfer
sudo ip netns exec gwA ip route           # 10.2.0.0/24 dev wg0
sudo ip netns exec gwA ip link show wg0   # mtu 1420
```

### Bước 4 – IPsec (strongSwan)
```bash
sudo ./30_ipsec_up.sh                     # chạy charon, nạp config, initiate, ping, in SA/SPD/SAD
sudo ./40_capture.sh ipsec
sudo ./50_bench.sh ipsec
cat ../conf/ipsec/gwA/swanctl.conf
sudo ./31_ipsec_down.sh
```
Lệnh quan sát:
```bash
source common.sh
sudo swanctl --list-sas  --uri unix:///run/vpnlab-gwA/charon.vici   # IKE SA + CHILD SA, SPI
sudo swanctl --list-conns --uri unix:///run/vpnlab-gwA/charon.vici
sudo ip -n gwA xfrm policy                # SPD: dir out/in/fwd, tmpl proto esp mode tunnel
sudo ip -n gwA xfrm state                 # SAD: 2 SA (2 chiều), SPI, aead rfc4106(gcm(aes))
tail -f ../logs/charon-gwA.log            # log IKE
```

### Bước 5 – Phân tích & so sánh
```bash
./41_analyze.sh
column -s, -t ../results/throughput.csv
```

### Bước 6 – Dọn dẹp
```bash
sudo ./99_cleanup.sh
```
> Namespace mất sau khi reboot VM. Chỉ cần chạy lại `00_setup.sh`; khoá và PSK trong `conf/` được giữ lại.

### (Tuỳ chọn) Thí nghiệm mở rộng để ghi điểm
- **So sánh cùng thuật toán:** đổi `esp_proposals = chacha20poly1305-ecp256` (IPsec dùng ChaCha20 giống WG), đo lại.
- **NAT-T:** thêm `encap = yes` vào connection, sau đó capture sẽ thấy ESP nằm trong UDP 4500 (+8 byte).
- **Độ trễ:** `DELAY_MS=10 sudo -E ./00_setup.sh`, so sánh thời gian thiết lập tunnel (IKEv2 cần 2 RTT, WG cần 1 RTT).
- **Rekey WG:** chờ hơn 2 phút có traffic, `wg show` sẽ thấy "latest handshake" được làm mới.

---

## 13. Phân tích kết quả

### 13.1. Capture "trước/sau tunnel"
Mở bằng Wireshark (`wireshark ~/vpnlab/captures/wg_outer.pcap`) hoặc đọc output của `41_analyze.sh`:

| File | Bạn sẽ thấy |
|---|---|
| `baseline_outer.pcap` | `ip:icmp`, IP **10.1.0.2 → 10.2.0.2**, nội dung đọc được → **không an toàn** |
| `*_inner.pcap` | Gói ICMP gốc (84 và 1024 byte), giống nhau ở cả 3 kịch bản |
| `wg_handshake.pcap` | Handshake Initiation (148 B payload) → Response (92 B) → Transport Data |
| `wg_outer.pcap` | `ip:udp:wg`, IP **203.0.113.1 → 198.51.100.1**, port 51820, payload đã mã hoá |
| `ipsec_handshake.pcap` | 4 gói `isakmp` (IKE_SA_INIT ×2, IKE_AUTH ×2) rồi đến `esp` |
| `ipsec_outer.pcap` | `ip:esp`, IP public, chỉ thấy SPI + sequence number |

Bảng overhead để đưa lên slide (điền số đo được và so với lý thuyết ở mục 7.2):

| Inner ip.len | Outer WG | Overhead WG | Outer ESP | Overhead ESP |
|---|---|---|---|---|
| 84 | 156 | 72 (60 + 12 pad) | 140 | 56 |
| 1024 | 1084 | 60 | 1080 | 56 |

### 13.2. Throughput: giải thích kết quả
- **Baseline cao nhất** (có thể hàng chục Gbit/s) vì veth chỉ copy bộ nhớ và có GSO/GRO (gom gói lớn), không có mã hoá.
- **WG và IPsec thấp hơn** vì phải mã hoá và xác thực **từng gói** bằng CPU. Mọi thứ chạy trên cùng một VM nên đây là **giới hạn CPU**, không phải giới hạn mạng.
- **IPsec AES-GCM** rất nhanh nếu CPU có **AES-NI** (mục 9.1). Không có AES-NI thì chậm hẳn.
- **WireGuard** dùng ChaCha20 (SIMD, không cần phần cứng riêng), song song hoá trên nhiều lõi. Thử `STREAMS=4` để thấy rõ.
- Nên chạy mỗi cấu hình **3 lần**, báo cáo trung bình, và **nói rõ giới hạn** của phép đo (cùng một máy, VM, CPU dùng chung).

### 13.3. Độ phức tạp cấu hình
Đếm số dòng cấu hình (bỏ comment và dòng trống):
```bash
grep -cvE '^\s*(#|$)' ~/vpnlab/conf/wg/gwA/wg0.conf
grep -cvE '^\s*(#|$)' ~/vpnlab/conf/ipsec/gwA/swanctl.conf
```

| | WireGuard | IPsec (strongSwan) |
|---|---|---|
| Số dòng cấu hình mỗi gateway | khoảng 8 | khoảng 35 |
| Khái niệm cần hiểu | private/public key, endpoint, AllowedIPs | IKE SA, CHILD_SA, proposals (IKE + ESP), DH group, ID, auth, traffic selectors, mode, start_action, secrets |
| Thành phần chạy | Module kernel + công cụ `wg` | Daemon `charon` + kernel XFRM + `swanctl` + (VICI, plugins) |
| Lỗi thường gặp | Sai khoá, sai AllowedIPs | `NO_PROPOSAL_CHOSEN`, `AUTHENTICATION_FAILED`, `TS_UNACCEPTABLE`, MTU |
| Debug | `wg show` | `swanctl --list-sas`, `ip xfrm state/policy`, log charon |

---

## 14. Script demo khi thuyết trình

`demo.sh`: mỗi bước dừng lại chờ bấm Enter để bạn giải thích. Nên **chạy trước `50_bench.sh` cho cả 3 kịch bản** để có sẵn kết quả, khi demo chỉ cần chiếu ra (không chạy iperf trực tiếp cho đỡ mất thời gian).

```bash
#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"; need_root
pause() { echo; read -rp ">>> $*  [Enter]" _; }
wan_watch() {  # xem 4 gói trên đường Internet (link inet <-> gwA)
  timeout 6 ip netns exec inet tcpdump -nl -i i-a -c 4 2>/dev/null &
  local tp=$!
  sleep 0.5
  ip netns exec hostA ping -c 2 $HOSTB_IP >/dev/null
  wait $tp
}

pause "B1. Dựng 2 site LAN + Internet giả lập"
"$SCRIPT_DIR/00_setup.sh"

pause "B2. KHÔNG có VPN + Internet định tuyến 10.x: kẻ nghe lén thấy gì?"
"$SCRIPT_DIR/10_baseline.sh" on; wan_watch; "$SCRIPT_DIR/10_baseline.sh" off

pause "B3. Bật WireGuard"
"$SCRIPT_DIR/20_wg_up.sh"
pause "B4. Trên Internet bây giờ chỉ thấy UDP 51820 giữa 2 IP public"
wan_watch
"$SCRIPT_DIR/21_wg_down.sh"

pause "B5. Bật IPsec (IKEv2 + ESP tunnel, AES-GCM)"
"$SCRIPT_DIR/30_ipsec_up.sh"
pause "B6. Trên Internet bây giờ chỉ thấy ESP (protocol 50)"
wan_watch

pause "B7. Kết quả đo throughput & overhead"
column -s, -t "$RES_DIR/throughput.csv"
"$SCRIPT_DIR/41_analyze.sh" | tail -n 3
```
Gợi ý chia 5 phút demo: B1–B2 (1 phút) → B3–B4 (1,5 phút) → B5–B6 (1,5 phút) → B7 (1 phút).
**Luôn quay sẵn một video dự phòng** phòng khi máy gặp sự cố lúc thuyết trình.

---

## 15. Xử lý sự cố

| Triệu chứng | Nguyên nhân / Cách xử lý |
|---|---|
| `$'\r': command not found` | File có CRLF: `sed -i 's/\r$//' *.sh` |
| `RTNETLINK answers: Operation not supported` khi tạo wg0 | `sudo modprobe wireguard`; kiểm tra `uname -r` ≥ 5.6 |
| `File exists` khi chạy `00_setup.sh` | Chạy `sudo ./99_cleanup.sh` rồi chạy lại |
| charon không khởi động | Xem `~/vpnlab/logs/charon-gwA.out` và `.log`. Kiểm tra plugin vici (mục 9.2). Kiểm tra AppArmor: `sudo aa-status \| grep -i charon`, rồi `sudo dmesg \| grep -i denied` |
| `aa-complain` lỗi | Tắt hẳn profile: `sudo ln -s /etc/apparmor.d/usr.lib.ipsec.charon /etc/apparmor.d/disable/ && sudo apparmor_parser -R /etc/apparmor.d/usr.lib.ipsec.charon` (tương tự với `usr.sbin.swanctl`) |
| `connecting to 'unix:///run/vpnlab-gwA/charon.vici' failed` | charon chưa chạy, hoặc đã chết (xem log) |
| Log: `NO_PROPOSAL_CHOSEN` | `proposals`/`esp_proposals` hai bên không khớp |
| Log: `AUTHENTICATION_FAILED` | Sai `id` hoặc PSK giữa hai bên |
| Log: `TS_UNACCEPTABLE` | `local_ts`/`remote_ts` hai bên không đối xứng |
| Ping được nhưng iperf3 treo hoặc rất chậm | Vấn đề MTU/PMTUD. Thử `iperf3 -M 1300` (giảm MSS); kiểm tra `ip -n gwA link show wg0` |
| WG: `latest handshake` không xuất hiện | Sai khoá công khai, sai Endpoint, hoặc chưa có traffic. Kiểm tra `ip netns exec gwA ping 198.51.100.1` |
| Không có gì sau reboot | Namespace không tồn tại sau reboot, chạy lại `00_setup.sh` |

---

## 16. Tài liệu tham khảo

1. J. F. Kurose, K. W. Ross, *Computer Networking: A Top-Down Approach*, 8th ed., **Section 8.7** – Network-Layer Security: IPsec and Virtual Private Networks.
2. **RFC 4301** – Security Architecture for the Internet Protocol (SPD, SAD, PAD, SA, transport/tunnel).
3. **RFC 4303** – IP Encapsulating Security Payload (ESP).
4. RFC 4302 – IP Authentication Header (AH); RFC 7296 – IKEv2; RFC 4106 – AES-GCM trong ESP; RFC 3948 – UDP Encapsulation of ESP (NAT-T).
5. J. A. Donenfeld, **"WireGuard: Next Generation Kernel Network Tunnel"**, NDSS 2017. https://www.wireguard.com/papers/wireguard.pdf
6. **strongSwan documentation**: https://docs.strongswan.org (swanctl.conf, IKEv2, proposals).
7. Noise Protocol Framework: https://noiseprotocol.org
