# Project VPN: WireGuard và IPsec (bản dễ hiểu)

> Bản rút gọn dành cho người mới học mạng.
> - Mọi việc kỹ thuật nằm trong **một file duy nhất là `lab.sh`**. Bạn chỉ cần gõ vài lệnh ngắn.
> - Muốn đọc sâu hơn để chuẩn bị Q&A thì xem file [VPN_WireGuard_IPsec.md](VPN_WireGuard_IPsec.md).

---

## 0. Toàn cảnh trong 30 giây

Bạn sẽ dựng **trong một máy Ubuntu** một mạng nhỏ gồm 5 "máy":

```
   CHI NHÁNH A                     INTERNET                     CHI NHÁNH B
  ┌───────┐   ┌───────┐          ┌─────────┐          ┌───────┐   ┌───────┐
  │ hostA │───│  gwA  │══════════│  inet   │══════════│  gwB  │───│ hostB │
  └───────┘   └───────┘          └─────────┘          └───────┘   └───────┘
  10.1.0.2    10.1.0.1 | 203.0.113.1      198.51.100.1 | 10.2.0.1  10.2.0.2
  (máy nhân viên) (cổng VPN)  (mạng công cộng)  (cổng VPN)   (máy chủ)
```

Sau đó bạn làm **3 thí nghiệm** và so sánh kết quả:

| Thí nghiệm | Câu hỏi cần trả lời |
|---|---|
| ① **Không VPN** | Người nghe lén trên Internet thấy được gì? |
| ② **WireGuard** | Bây giờ họ thấy gì? Gói tin to thêm bao nhiêu? Tốc độ còn bao nhiêu? |
| ③ **IPsec** | Như ②, và cấu hình khó hơn hay dễ hơn WireGuard? |

---

## 1. Đề bài yêu cầu gì → làm ở đâu

| Yêu cầu trong đề | Bạn làm gì | Ở mục |
|---|---|---|
| Khái niệm VPN, tunneling | Hiểu 2 ý: VPN là gì, tunnel là gì | 2.1, 2.2 |
| IPsec: AH, ESP, IKE, transport vs tunnel | Hiểu "3 món" của IPsec và 2 chế độ | 2.3 |
| WireGuard | Hiểu khoá công khai và AllowedIPs | 2.4 |
| Dựng 2 LAN nối qua Internet giả lập bằng namespace | `sudo bash lab.sh setup` | 4 – Bước 1 |
| Cấu hình WireGuard site-to-site, bắt gói trước/sau tunnel, phân tích overhead | `wg-up`, `watch wireguard` | 4 – Bước 3 |
| Cấu hình IPsec bằng strongSwan trên cùng mạng | `ipsec-up`, `watch ipsec` | 4 – Bước 4 |
| So sánh tốc độ (iperf3) và độ phức tạp cấu hình | `bench`, `configs` | 4 – Bước 5 |

---

## 2. Lý thuyết tối thiểu (chỉ cần nắm chắc phần này)

### 2.0. Hai khái niệm của lab: namespace và veth
- **Network namespace** là một **"máy tính ảo siêu nhẹ" chỉ có phần mạng**: có card mạng, địa chỉ IP và bảng định tuyến riêng. Tạo ra mất 0,1 giây, không cần cài hệ điều hành. Lab có 5 cái: `hostA, gwA, inet, gwB, hostB`.
- **veth** là **một sợi dây cáp mạng ảo có 2 đầu**: cắm một đầu vào máy này, một đầu vào máy kia.
- Lệnh `ip netns exec gwA <lệnh>` nghĩa là "chạy lệnh này **bên trong máy gwA**".

### 2.1. VPN là gì?
> **Một câu:** VPN giúp hai mạng ở xa nói chuyện với nhau **qua Internet** mà **người ngoài không đọc được, không sửa được, không giả mạo được**.

**Ví dụ:** chi nhánh ngân hàng ở Hà Nội gửi sổ sách cho chi nhánh HCM.
- Không VPN: như **gửi thư thường qua bưu điện**, ai trên đường cũng mở ra đọc được.
- Có VPN: như **bỏ thư vào két sắt có khoá** rồi mới gửi. Chỉ hai chi nhánh có chìa.

VPN bảo đảm 4 điều (nhớ chữ **"BÍ – TOÀN – THẬT – MỚI"**):

| | Nghĩa | Ví dụ khi thiếu |
|---|---|---|
| **Bí** mật | Người ngoài không đọc được | Kẻ gian đọc được "chuyển 10 triệu" |
| **Toàn** vẹn | Không sửa được | Kẻ gian sửa thành "100 triệu" |
| **Thật** (xác thực) | Biết chắc ai là người gửi | Kẻ gian giả làm chi nhánh HN |
| **Mới** (chống phát lại) | Gói cũ gửi lại sẽ bị từ chối | Kẻ gian gửi lại lệnh "chuyển 10 triệu" 5 lần |

### 2.2. Tunnel (đường hầm) là gì?
> **Một câu:** tunnel là **bỏ nguyên một gói tin vào trong một gói tin khác**, giống như **bỏ lá thư vào trong một phong bì lớn hơn**.

```
Gói gốc của hostA:   [ Từ 10.1.0.2 → Đến 10.2.0.2 | nội dung ]
                       (Internet KHÔNG biết đường tới 10.2.0.2 – đây là địa chỉ nội bộ)

gwA bọc lại:          [ Từ 203.0.113.1 → Đến 198.51.100.1 | 🔒( Từ 10.1.0.2 → Đến 10.2.0.2 | nội dung ) ]
                       └── phong bì ngoài: Internet đọc ──┘  └────── bị khoá, không ai đọc được ──────┘
```
- Internet chỉ đọc **phong bì ngoài** (IP public của 2 gateway), nên nó chuyển được gói đi.
- gwB nhận được thì **bóc phong bì, mở khoá**, rồi đưa gói gốc cho hostB.
- **Cái giá phải trả:** mỗi gói **to thêm** vài chục byte, vì có thêm phong bì và thêm thông tin khoá. Phần thêm này gọi là **overhead**, và đây chính là thứ bạn sẽ đo.

### 2.3. IPsec = 3 món + 2 chế độ
IPsec là **bộ giao thức VPN chuẩn quốc tế** (RFC 4301), có mặt trong hầu hết router, firewall, iPhone, Windows.

**3 món:**

| Món | Làm gì | Ví dụ đời thường | Hay dùng? |
|---|---|---|---|
| **AH** | Chống sửa, chứng minh người gửi. **Không mã hoá** | **Túi nhựa trong suốt có niêm phong**: đọc được, không sửa được | Hầu như không. Không đi qua NAT (modem nhà mạng) được |
| **ESP** | Mã hoá **và** chống sửa | **Hộp kim loại khoá kín có niêm phong** | **Có**, lab dùng ESP |
| **IKE** | Hai gateway **gặp nhau để thống nhất** dùng khoá gì, kiểm tra danh tính, tạo chìa khoá | **Buổi họp** của hai trưởng phòng trước khi gửi hàng | **Có**, strongSwan chính là chương trình chạy IKE |

**IKE diễn ra thế nào (IKEv2: 4 tin nhắn):**
```
gwA → gwB:  "Tôi dùng được thuật toán X, Y. Đây là nửa khoá của tôi."    ┐ Lượt 1: chọn thuật toán,
gwB → gwA:  "Chọn X. Đây là nửa khoá của tôi."                           ┘ tạo khoá bí mật chung
gwA → gwB:  🔒 "Tôi là gwA.lab, đây là bằng chứng (mật khẩu chung).      ┐ Lượt 2 (đã mã hoá): xác minh
             Xin bảo vệ traffic 10.1.0.0/24 ↔ 10.2.0.0/24"               │ danh tính, thống nhất bảo vệ
gwB → gwA:  🔒 "Tôi là gwB.lab, đồng ý."                                 ┘ cái gì → tunnel sẵn sàng
```

**2 chế độ:**
```
Transport:  [ IP gốc | 🔒 dữ liệu ]                 ← giữ nguyên địa chỉ thật, chỉ khoá phần dữ liệu
Tunnel:     [ IP mới | 🔒 ( IP gốc | dữ liệu ) ]     ← khoá CẢ gói gốc, thêm địa chỉ mới bên ngoài
```
| | Transport | Tunnel |
|---|---|---|
| Ví dụ | Hai server tự mã hoá cho nhau | **Hai chi nhánh nối qua 2 gateway (lab này)** |
| Ẩn địa chỉ thật? | Không | Có |

> **Vì sao lab phải dùng tunnel mode?** Địa chỉ 10.x không đi được trên Internet. Phải thêm IP mới (IP public của gateway) ở ngoài thì gói mới tới được nơi.

**Thêm một từ hay gặp: SA (Security Association)** là "bản hợp đồng" ghi khoá, thuật toán và số thứ tự gói. Mỗi chiều có một SA riêng, nên A→B một cái, B→A một cái.

### 2.4. WireGuard: VPN kiểu mới, đơn giản
WireGuard (2017, có sẵn trong Linux từ 2020) có cùng mục đích với IPsec nhưng **đơn giản hơn rất nhiều**.

| Ý chính | Ví dụ đời thường |
|---|---|
| Mỗi máy có **cặp khoá**: *private key* (giữ kín) và *public key* (đưa cho bên kia) | Private key = **chìa khoá nhà**; public key = **số điện thoại** |
| Muốn kết nối, chỉ cần **dán public key của bên kia** vào cấu hình | Giống **lưu số vào danh bạ** |
| **AllowedIPs**: "gói đi tới địa chỉ nào thì gửi cho peer nào" | Giống **danh bạ**: "gọi HCM thì bấm số của gwB" |
| **Không cho chọn thuật toán**, dùng một bộ cố định (ChaCha20, Curve25519) | **Set menu cố định** thay vì gọi món tự chọn, nên không thể chọn nhầm món dở |
| Bắt tay chỉ **2 tin nhắn** (IPsec cần 4), sau đó **2 phút đổi khoá một lần** | |
| Tạo ra **card mạng ảo `wg0`**, gói nào đi qua `wg0` thì được mã hoá | **Một cánh cửa riêng**: hàng đi qua cửa này thì tự bị khoá két |

Toàn bộ cấu hình WireGuard của gwA trong lab chỉ có **7 dòng**:
```ini
[Interface]
PrivateKey = <chìa khoá bí mật của gwA>
ListenPort = 51820

[Peer]
PublicKey  = <public key của gwB>          # "số điện thoại" của gwB
Endpoint   = 198.51.100.1:51820             # gwB ở địa chỉ nào trên Internet
AllowedIPs = 10.2.0.0/24                    # gói đi mạng 10.2.x thì gửi cho gwB
```

### 2.5. So sánh nhanh

| | IPsec (strongSwan) | WireGuard |
|---|---|---|
| Ra đời | Thập niên 1990, chuẩn quốc tế (RFC) | 2017, không phải RFC |
| Cấu hình | ~35 dòng, nhiều khái niệm | ~7 dòng |
| Thuật toán | Tự chọn (nhiều lựa chọn) | Cố định |
| Bắt tay | IKEv2, 4 tin nhắn | 2 tin nhắn |
| Trên Internet nhìn thấy | Gói **ESP** (protocol 50) + IKE (UDP 500) | Gói **UDP cổng 51820** |
| Gói to thêm | ~56 byte | ~60 byte |
| Hỗ trợ | Gần như mọi thiết bị doanh nghiệp | Linux, Android, iOS, Windows (cần app) |
| Dùng khi | Công ty lớn, thiết bị Cisco/Fortinet, AWS | Cần nhanh, gọn, dễ cấu hình |

---

## 3. Chuẩn bị (làm một lần)

### 3.1. Máy ảo
- Ubuntu 22.04 hoặc 24.04 trên VMware, **ít nhất 2 CPU**, 4 GB RAM. Mạng để NAT (chỉ cần Internet để cài gói).

### 3.2. Cài phần mềm
Mở Terminal trong Ubuntu và dán:
```bash
sudo apt update
sudo DEBIAN_FRONTEND=noninteractive apt install -y \
  iproute2 iputils-ping tcpdump iperf3 wireguard-tools \
  strongswan strongswan-swanctl apparmor-utils wireshark
sudo systemctl disable --now strongswan-starter 2>/dev/null; true
```

### 3.3. Chép `lab.sh` vào Ubuntu
Chọn **một** trong hai cách:
- **Cách 1 – Copy-paste:** mở `lab.sh` trong VS Code trên Windows, chọn tất cả và copy. Trong Ubuntu:
  ```bash
  mkdir -p ~/vpnlab && cd ~/vpnlab
  nano lab.sh          # dán bằng Ctrl+Shift+V, lưu Ctrl+O → Enter, thoát Ctrl+X
  ```
- **Cách 2 – Shared Folder của VMware:** *VM → Settings → Options → Shared Folders → Add* thư mục `D:\CNlab`. Trong Ubuntu:
  ```bash
  mkdir -p ~/vpnlab && cp /mnt/hgfs/CNlab/lab.sh ~/vpnlab/ && cd ~/vpnlab
  ```

Sau đó chạy lệnh sau (sửa lỗi xuống dòng kiểu Windows, phòng trường hợp có):
```bash
sed -i 's/\r$//' lab.sh
bash lab.sh help        # thấy danh sách lệnh là OK
```

---

## 4. Làm lab – 6 bước

> Mọi lệnh chạy trong thư mục `~/vpnlab`. Kết quả, cấu hình và file bắt gói được lưu trong `~/vpnlab/lab-data/`.
> **Muốn chạy hết một lượt:** `sudo bash lab.sh all` (khoảng 2 phút). Nhưng nên làm từng bước dưới đây ít nhất một lần để hiểu.

### Bước 1 – Dựng mạng
```bash
sudo bash lab.sh setup
```
**Bạn sẽ thấy:**
```
[OK] gwA -> gwB qua Internet (IP public): THÔNG
[OK] hostA -> hostB: KHÔNG THÔNG (đúng: Internet không biết đường tới mạng riêng 10.x)
```
**Ý nghĩa:** hai gateway "nhìn thấy" nhau qua Internet, nhưng hai mạng nội bộ thì không. Đó là lý do cần VPN.

### Bước 2 – Thí nghiệm ①: KHÔNG có VPN
```bash
sudo bash lab.sh plain on          # cho Internet chuyển thẳng gói 10.x (không mã hoá)
sudo bash lab.sh watch khong-vpn   # bắt gói và in ra
sudo bash lab.sh bench khong-vpn   # đo tốc độ
sudo bash lab.sh plain off
```
**Bạn sẽ thấy (phần "SAU tunnel", tức là trên Internet):**
```
   Nguon > Dich                         Proto    Do dai goi IP (byte)
   10.1.0.2 > 10.2.0.2                  ICMP     84
   10.2.0.2 > 10.1.0.2                  ICMP     84
   10.1.0.2 > 10.2.0.2                  ICMP     1024
   ...
```
**Ý nghĩa:** người nghe lén trên Internet **thấy địa chỉ nội bộ, thấy loại gói, đọc được nội dung**. Không an toàn.

### Bước 3 – Thí nghiệm ②: WireGuard
```bash
sudo bash lab.sh wg-up             # tạo khoá, cấu hình, bật tunnel, ping thử
sudo bash lab.sh watch wireguard
sudo bash lab.sh bench wireguard
```
**Bạn sẽ thấy:**
```
==> [wireguard] TRƯỚC tunnel: gói gốc trong LAN A
   10.1.0.2 > 10.2.0.2                  ICMP     84
   10.1.0.2 > 10.2.0.2                  ICMP     1024
==> [wireguard] SAU tunnel: gói thực sự chạy trên Internet
   203.0.113.1.51820 > 198.51.100.1.51820  UDP   156
   203.0.113.1.51820 > 198.51.100.1.51820  UDP   1084
```
**Ý nghĩa:**
- Trên Internet **không còn thấy 10.x, không còn thấy ICMP**. Chỉ thấy hai gateway gửi UDP cho nhau, nội dung đã mã hoá.
- Gói 1024 byte thành 1084 byte, tức **to thêm 60 byte** = 20 (IP mới) + 8 (UDP) + 16 (header WireGuard) + 16 (mã chống sửa).
- Gói 84 byte thành 156 byte, tức to thêm 72 byte. Ngoài 60 byte trên còn có 12 byte "độn" để độ dài tròn bội số của 16, giúp giấu kích thước thật.

### Bước 4 – Thí nghiệm ③: IPsec (strongSwan)
```bash
sudo bash lab.sh ipsec-up          # tự tắt WireGuard, viết cấu hình, chạy strongSwan, bắt tay IKE
sudo bash lab.sh watch ipsec
sudo bash lab.sh bench ipsec
```
**Bạn sẽ thấy:**
```
==> [ipsec] SAU tunnel: gói thực sự chạy trên Internet
   203.0.113.1 > 198.51.100.1           ESP      140
   203.0.113.1 > 198.51.100.1           ESP      1080
```
**Ý nghĩa:**
- Trên Internet chỉ thấy gói **ESP** giữa hai gateway.
- Gói 1024 byte thành 1080 byte, tức **to thêm 56 byte** = 20 (IP mới) + 8 (ESP header) + 8 (IV) + 4 (đuôi ESP) + 16 (mã chống sửa).

Xem thêm "bên trong" IPsec (rất hợp để chụp đưa lên slide):
```bash
sudo bash lab.sh status
```
Lệnh này in ra 2 SA (hai chiều, mỗi chiều một mã SPI riêng), cùng với policy và SA mà kernel đang dùng.

### Bước 5 – So sánh
```bash
sudo bash lab.sh configs           # in 2 file cấu hình cạnh nhau, kèm số dòng
cat lab-data/ket-qua.txt           # tốc độ của 3 thí nghiệm
```
Mở file bắt gói bằng Wireshark (giao diện đồ hoạ) nếu muốn chụp hình cho slide:
```bash
wireshark lab-data/capture/wireguard_sau-tunnel.pcap &
```

### Bước 6 – Dọn dẹp
```bash
sudo bash lab.sh clean
```
> Tắt VM thì mạng lab mất, chỉ cần chạy lại `setup`. Khoá và kết quả vẫn còn trong `lab-data/`.

---

## 5. Bảng kết quả để đưa lên slide

**Bảng 1 – Overhead (số dự kiến; bạn điền số đo được)**

| Gói gốc | Không VPN | WireGuard | IPsec |
|---|---|---|---|
| 84 byte (ping thường) | 84 | 156 (+72) | 140 (+56) |
| 1024 byte | 1024 | 1084 (+60) | 1080 (+56) |

→ **Gói càng nhỏ, tỉ lệ tốn thêm càng lớn.** Gói 84 byte tốn thêm khoảng 86%, gói 1024 byte chỉ khoảng 6%.

**Bảng 2 – Tốc độ (điền từ `ket-qua.txt`)**

| | Không VPN | WireGuard | IPsec |
|---|---|---|---|
| Tốc độ (Mbit/s) | … | … | … |
| RTT (ms) | … | … | … |

Cách giải thích (chuẩn bị sẵn):
- **Không VPN nhanh nhất** vì không phải mã hoá.
- WireGuard và IPsec **chậm hơn** vì CPU phải mã hoá từng gói. Cả lab chạy trên một máy ảo, nên con số phụ thuộc vào **sức CPU**, không phải đường truyền.
- Cái nào nhanh hơn còn tuỳ CPU. IPsec dùng AES, được CPU Intel/AMD tăng tốc bằng phần cứng (AES-NI). WireGuard dùng ChaCha20, nhanh trên mọi CPU.

**Bảng 3 – Độ phức tạp cấu hình**

| | WireGuard | IPsec |
|---|---|---|
| Số dòng cấu hình mỗi bên | ~7 | ~35 |
| Chương trình cần chạy | Không có (nằm sẵn trong kernel) | Tiến trình `charon` + công cụ `swanctl` |
| Phải hiểu | khoá, endpoint, AllowedIPs | IKE, proposals, ID, PSK, traffic selector, mode, CHILD_SA |

---

## 6. Kịch bản thuyết trình 15 phút

### 5 phút lý thuyết – 6 slide
| Slide | Nội dung | Thời gian |
|---|---|---|
| 1 | VPN là gì + 4 điều "Bí – Toàn – Thật – Mới" (mục 2.1) | 45 s |
| 2 | Tunnel = phong bì trong phong bì (hình ở mục 2.2) | 45 s |
| 3 | IPsec: AH, ESP, IKE (bảng 3 món) | 1 phút |
| 4 | Transport và Tunnel (hình 2 dòng) | 45 s |
| 5 | WireGuard: khoá như số điện thoại, AllowedIPs, file 7 dòng | 1 phút |
| 6 | Sơ đồ mạng của lab (mục 0) | 45 s |

### 5 phút demo
```bash
sudo bash lab.sh all     # CHẠY TRƯỚC ở nhà để có sẵn kết quả tốc độ
sudo bash lab.sh demo    # lúc thuyết trình: bấm Enter để qua từng bước
```
Demo tự chạy: dựng mạng → không VPN (thấy 10.x) → WireGuard (thấy UDP) → IPsec (thấy ESP) → in bảng tốc độ.
**Nên quay sẵn video demo để dự phòng.**

### 5 phút Q&A
Xem mục 7.

---

## 7. 8 câu hỏi hay gặp (trả lời ngắn)

1. **VPN khác gì tunnel thường?** Tunnel chỉ là bọc gói. VPN = tunnel + mã hoá + xác thực.
2. **Vì sao AH ít dùng?** Không mã hoá, và không đi qua NAT được (NAT sửa địa chỉ IP, mà AH lại "niêm phong" cả địa chỉ).
3. **Vì sao lab dùng tunnel mode?** Địa chỉ 10.x không đi được trên Internet, nên phải bọc thêm IP public của gateway.
4. **IKE để làm gì?** Hai bên tự thống nhất thuật toán, kiểm tra danh tính, tạo khoá và định kỳ đổi khoá. Không phải làm bằng tay.
5. **AllowedIPs là gì?** Danh sách địa chỉ thuộc về một peer. Gửi đi thì dùng để chọn peer, nhận vào thì dùng để chặn gói giả mạo địa chỉ.
6. **Vì sao WireGuard không cho chọn thuật toán?** Để không ai cấu hình nhầm thuật toán yếu, và code ngắn, dễ kiểm tra.
7. **Vì sao gói to thêm khoảng 60 byte?** Thêm IP header mới (20), header VPN (UDP+WG hoặc ESP), và mã chống sửa (16).
8. **Khi nào chọn IPsec, khi nào chọn WireGuard?** IPsec khi cần làm việc với thiết bị doanh nghiệp hoặc cloud (Cisco, AWS) và cần chuẩn quốc tế. WireGuard khi cần nhanh, gọn, dễ cấu hình.

---

## 8. Gặp lỗi thì sao?

| Thông báo | Cách xử lý |
|---|---|
| `$'\r': command not found` | `sed -i 's/\r$//' lab.sh` |
| `Chưa dựng mạng` | `sudo bash lab.sh setup` |
| `Operation not supported` khi bật WireGuard | `sudo modprobe wireguard` |
| `charon của gwA không chạy` | Xem `cat lab-data/ipsec/gwA/charon.out`. Nếu thấy chữ *apparmor* hoặc *permission denied*, chạy `sudo aa-complain /usr/lib/ipsec/charon /usr/sbin/swanctl` rồi thử lại |
| `Bắt tay thất bại` | `less lab-data/ipsec/gwA/charon.log`: tìm `NO_PROPOSAL_CHOSEN` (thuật toán không khớp) hoặc `AUTHENTICATION_FAILED` (sai mật khẩu/ID) |
| Kết quả tốc độ = 0 | Tunnel chưa bật, hãy chạy lại `wg-up` hoặc `ipsec-up` trước `bench` |
| `Thiếu lệnh 'iperf3'` / `wg: command not found` | Chưa cài gói: `sudo apt install -y iperf3 wireguard-tools strongswan strongswan-swanctl apparmor-utils` |
| `sed: preserving permissions ... Operation not permitted` | Thư mục chia sẻ VMware (`/mnt/hgfs`) không cho `sed -i`. Sửa file trực tiếp trên Windows (VS Code) |
| `Warning: writing to world accessible file` | Vô hại, do `/mnt/hgfs` không hỗ trợ quyền file Linux |
| Nhiều dòng `plugin '...' failed to load` | Vô hại: strongSwan báo những plugin không cài. Bản `lab.sh` mới đã lọc bỏ |

Nếu vẫn lỗi, hãy chép **toàn bộ dòng lỗi** cùng nội dung file `charon.out`/`charon.log` để hỏi lại.

---

## 9. Giải thích code `lab.sh` từng phần

> Mục tiêu: đọc xong phần này, bạn hiểu **mỗi đoạn code làm gì và tương ứng với kiến thức mạng nào**, đủ để trả lời khi thầy hỏi "đoạn này làm gì?". Không cần nhớ cú pháp Bash, chỉ cần hiểu ý.

### 9.0. Bash tối thiểu để đọc được script

| Bạn thấy | Nghĩa |
|---|---|
| `HOSTA=10.1.0.2` | Tạo biến tên `HOSTA`. Dùng lại bằng `$HOSTA` |
| `ten_ham() { ...; }` | Định nghĩa hàm (một nhóm lệnh có tên). Gọi bằng `ten_ham a b` |
| `$1`, `$2`, ... | Tham số thứ 1, thứ 2 truyền vào hàm. `"$@"` = tất cả tham số |
| `local x=...` | Biến chỉ dùng bên trong hàm |
| `lệnh1 \| lệnh2` | **Ống**: đầu ra của lệnh 1 thành đầu vào của lệnh 2 |
| `> file` / `>> file` | Ghi đầu ra vào file (ghi đè / ghi nối thêm) |
| `>/dev/null 2>&1` | Vứt hết đầu ra và thông báo lỗi (cho màn hình gọn) |
| `lệnh &` | Chạy lệnh **ở nền** (không chờ nó xong). `$!` = mã số tiến trình (PID) vừa chạy nền |
| `A \|\| B` | Nếu A **thất bại** thì làm B. (`A && B`: nếu A thành công thì làm B) |
| `cat > file <<EOF ... EOF` | Ghi nguyên đoạn văn bản ở giữa vào file (dùng để sinh file cấu hình). `$BIEN` bên trong được thay bằng giá trị |
| `$(lệnh)` | Lấy kết quả của lệnh để dùng như một giá trị |
| `for x in a b c; do ...; done` | Lặp lần lượt với x = a, b, c |
| `case "$1" in on) ...;; off) ...;; esac` | Chọn nhánh theo giá trị (giống `switch` trong C) |

### 9.1. Bố cục file

```
lab.sh
├─ Đầu file      : biến (địa chỉ IP) + hàm tiện ích (in màu, chạy lệnh trong namespace)
├─ 1. setup      : dựng 5 "máy" + dây nối + IP + route
├─ 2. plain      : chế độ KHÔNG VPN (để so sánh)
├─ 3. WireGuard  : tạo khoá, viết config, tạo card wg0
├─ 4. IPsec      : viết swanctl.conf, chạy charon, bắt tay IKEv2
├─ 5. watch      : bắt gói trước/sau tunnel, in độ dài
├─ 6. bench      : đo tốc độ bằng iperf3
├─ 7. configs    : in 2 file cấu hình để so sánh
├─ 8-9. status / clean
├─ 10. all / demo: gọi lần lượt các phần trên
└─ Cuối file     : đọc lệnh bạn gõ (setup, wg-up, ...) và gọi đúng hàm
```

**Cách script chạy:** khi bạn gõ `sudo bash lab.sh wg-up`, Bash đọc hết file (chỉ định nghĩa hàm, chưa làm gì), rồi tới khối `case` **ở cuối file**: thấy chữ `wg-up` → gọi `need_root` (kiểm tra có sudo) → gọi `cmd_wg_up`. Mỗi lệnh bạn gõ = một hàm `cmd_...`.

### 9.2. Đầu file: biến và hàm tiện ích

```bash
set -uo pipefail
```
Chế độ an toàn: `-u` báo lỗi nếu dùng biến chưa có giá trị (tránh gõ nhầm tên biến); `pipefail` để biết khi một lệnh trong ống `|` bị lỗi.

```bash
DIR="$(cd "$(dirname "$0")" && pwd)"     # thư mục chứa lab.sh
DATA="$DIR/lab-data"                     # nơi lưu khoá, config, pcap, kết quả
HOSTA=10.1.0.2   GWA_LAN=10.1.0.1   LAN_A=10.1.0.0/24
...
```
Tất cả địa chỉ IP được khai báo **một lần ở đầu file**, phần sau chỉ dùng tên biến. Muốn đổi IP chỉ cần sửa ở đây.
- `203.0.113.x` và `198.51.100.x` là dải IP dành riêng cho tài liệu/ví dụ (RFC 5737) → đóng vai **IP public**.
- `10.x.x.x` là IP **riêng** (RFC 1918) → Internet thật không định tuyến dải này. Đây là lý do cần VPN.

Các hàm tiện ích:

| Hàm | Làm gì |
|---|---|
| `say`, `ok`, `warn`, `fail` | In chữ có màu. `fail` in lỗi rồi **dừng script** (`exit 1`) |
| `need_root` | Kiểm tra đang chạy bằng `sudo` (mã người dùng `id -u` = 0) |
| `run gwA ping ...` | Viết tắt của `ip netns exec gwA ping ...` = **chạy lệnh bên trong "máy" gwA** |
| `need_tool wg wireguard-tools` | Kiểm tra lệnh `wg` đã có chưa; chưa có thì báo cần cài gói nào |
| `lab_exists` | Kiểm tra đã chạy `setup` chưa (có namespace gwA chưa) |
| `pause` | Chờ bạn bấm Enter (dùng trong `demo`) |

### 9.3. `setup`: dựng mạng (Kiến thức: namespace, veth, IP, routing, forwarding)

**Bước 1: tạo 5 "máy"**
```bash
for ns in $NAMESPACES; do          # hostA gwA inet gwB hostB
  ip netns add "$ns"               # tạo namespace = một "máy" có bảng route, card mạng riêng
  ip -n "$ns" link set lo up       # bật card loopback (127.0.0.1) của máy đó
  run "$ns" sysctl -qw ...disable_ipv6=1 ...rp_filter=0
done
```
- `ip -n gwA ...` = chạy lệnh `ip` **trong** namespace gwA (giống `run gwA ip ...`).
- Tắt IPv6 để file bắt gói không lẫn gói IPv6 rác.
- Tắt `rp_filter` (bộ lọc chống giả mạo IP nguồn), vì gói đi vào qua tunnel có thể bị nó chặn nhầm.

**Bước 2: nối dây**
```bash
ip link add a-eth0 netns hostA type veth peer name a-lan netns gwA
```
Đọc là: "tạo một **sợi cáp ảo (veth)**, đầu `a-eth0` cắm vào hostA, đầu `a-lan` cắm vào gwA". Gói vào đầu này sẽ ra ở đầu kia. 4 dòng = 4 sợi cáp:
```
hostA[a-eth0]──[a-lan]gwA[a-wan]──[i-a]inet[i-b]──[b-wan]gwB[b-lan]──[b-eth0]hostB
```

**Bước 3: gán IP**
```bash
setip() { ip -n "$1" addr add "$3" dev "$2"; ip -n "$1" link set "$2" up; }
setip gwA a-wan 203.0.113.1/24     # máy gwA, card a-wan, IP 203.0.113.1/24
```
Mỗi đầu cáp nhận một IP và được bật lên (`up`). `/24` = 255.255.255.0.

**Bước 4: định tuyến**
```bash
ip -n hostA route add default via 10.1.0.1        # hostA: gói đi đâu cũng gửi cho gwA
ip -n gwA   route add default via 203.0.113.254   # gwA: gói ra ngoài thì gửi cho Internet
for ns in gwA inet gwB; do run $ns sysctl -qw net.ipv4.ip_forward=1; done
```
- `default via X` = **default gateway**, giống cấu hình "Default gateway" trên máy tính của bạn.
- `ip_forward=1` biến máy thành **router**: cho phép chuyển tiếp gói không phải gửi cho chính nó. Mặc định Linux tắt.
- Chú ý: **inet không có route tới 10.x**, chỉ biết 2 mạng public nối trực tiếp. Giống Internet thật không biết đường tới mạng riêng của bạn.

**Bước 5: kiểm tra**
- `gwA ping gwB` (IP public) → **phải thông**: Internet hoạt động.
- `hostA ping hostB` (IP riêng) → **phải không thông**: chứng minh cần VPN.

### 9.4. `plain on|off`: chế độ không VPN

```bash
on)  ip -n inet route replace 10.1.0.0/24 via 203.0.113.1    # "gói tới 10.1.x thì đưa cho gwA"
     ip -n inet route replace 10.2.0.0/24 via 198.51.100.1   # "gói tới 10.2.x thì đưa cho gwB"
off) ip -n inet route del 10.1.0.0/24; ip -n inet route del 10.2.0.0/24
```
"Dạy" Internet cách đi tới mạng riêng, chỉ để có **mốc so sánh**: gói đi thẳng không bọc, không mã hoá. Thực tế không ai làm được vậy trên Internet thật.

### 9.5. WireGuard (Kiến thức: khoá công khai, cryptokey routing)

**Bước 1: tạo khoá**
```bash
wg genkey > gwA.key           # sinh private key ngẫu nhiên (Curve25519), giữ bí mật
wg pubkey < gwA.key > gwA.pub # tính public key từ private key, đưa cho bên kia
```
`umask 077` = file tạo ra chỉ chủ sở hữu đọc được (khoá bí mật).

**Bước 2: viết config.** Hàm `wg_conf gwA gwB 198.51.100.1 10.2.0.0/24` sinh file `gwA.conf`:
```ini
[Interface]
PrivateKey = <khoá bí mật của gwA>
ListenPort = 51820                 # gwA nghe gói WireGuard ở cổng UDP 51820

[Peer]                             # thông tin về bên kia (gwB)
PublicKey  = <khoá công khai của gwB>   # "số điện thoại" của gwB
Endpoint   = 198.51.100.1:51820         # gwB ở đâu trên Internet
AllowedIPs = 10.2.0.0/24                # mạng nào nằm sau gwB
```
`AllowedIPs` có 2 vai trò (**cryptokey routing**):
- **Gửi đi**: gói tới 10.2.0.x → mã hoá bằng khoá của gwB, gửi tới Endpoint.
- **Nhận về**: gói giải mã được bằng khoá gwB nhưng IP nguồn không thuộc 10.2.0.0/24 → **vứt bỏ**.

**Bước 3: tạo card mạng wg0**
```bash
ip -n gwA link add wg0 type wireguard        # tạo card mạng ảo loại WireGuard (chạy trong kernel)
run gwA wg setconf wg0 gwA.conf              # nạp khoá + peer từ file config vào card
ip -n gwA link set wg0 up                    # bật card
ip -n gwA route add 10.2.0.0/24 dev wg0      # gói tới LAN B thì đi vào card wg0
```
Đường đi của 1 gói ping:
```
hostA → gwA → route: 10.2.0.0/24 dev wg0 → wg0 mã hoá, bọc vào UDP(203.0.113.1 → 198.51.100.1:51820)
     → inet (chỉ thấy UDP giữa 2 IP public) → gwB:51820 → giải mã → kiểm AllowedIPs → hostB
```
Không có bước "bắt tay" riêng: gói đầu tiên tự kích hoạt handshake (dòng `latest handshake: 2 seconds ago`).

**`wg-down`** chỉ cần xoá card `wg0`: route và khoá trong kernel biến mất theo.

### 9.6. IPsec với strongSwan (Kiến thức: IKEv2, SA, ESP tunnel mode, SPD/SAD)

IPsec chia làm 2 nửa, nên phần code dài hơn WireGuard:
- **charon** (chương trình chạy ngoài kernel): nói chuyện **IKEv2** với bên kia để thoả thuận thuật toán + sinh khoá.
- **Kernel Linux (XFRM)**: nhận khoá từ charon, **mã hoá ESP** từng gói.
- **swanctl**: công cụ dòng lệnh để ra lệnh cho charon (nạp cấu hình, khởi tạo kết nối, xem trạng thái).

**Bước 0: chuẩn bị**
```bash
charon=$(find_charon)                          # tìm file chương trình charon (/usr/lib/ipsec/charon)
aa-complain "$charon" /usr/sbin/swanctl        # AppArmor: chỉ cảnh báo, không chặn
head -c 24 /dev/urandom | base64 > psk         # sinh mật khẩu chung (PSK) ngẫu nhiên
```
AppArmor là lớp bảo vệ của Ubuntu, mặc định chỉ cho charon đọc file trong `/etc`. Config của lab nằm ở chỗ khác nên phải nới lỏng.

**Bước 1: viết `swanctl.conf`.** Hàm `swan_conf` sinh file, giải thích từng khối:
```
connections {
  site-to-site {                          # tên kết nối IKE (= IKE SA)
    version = 2                           # dùng IKEv2
    local_addrs  = 203.0.113.1            # IP public của mình
    remote_addrs = 198.51.100.1           # IP public bên kia
    proposals = aes128gcm16-prfsha256-ecp256   # thuật toán cho IKE: mã hoá AES-GCM,
                                               # hàm sinh khoá SHA-256, Diffie-Hellman ECP-256
    local  { auth = psk  id = gwA.lab }   # mình xác thực bằng PSK, tên là gwA.lab
    remote { auth = psk  id = gwB.lab }   # bên kia phải xưng tên gwB.lab
    children {
      lan-to-lan {                        # CHILD SA = SA dùng cho ESP (mã hoá dữ liệu thật)
        mode = tunnel                     # tunnel mode: bọc cả gói IP gốc vào gói IP mới
        local_ts  = 10.1.0.0/24           # traffic selector: lưu lượng từ LAN A ...
        remote_ts = 10.2.0.0/24           # ... tới LAN B thì phải mã hoá
        esp_proposals = aes128gcm16-ecp256     # thuật toán cho ESP
        start_action = trap               # có gói khớp TS thì tự bắt tay
      }
    }
  }
}
secrets {
  ike-lab { id-a = gwA.lab  id-b = gwB.lab  secret = "<PSK>" }   # mật khẩu chung giữa 2 ID
}
```
So với WireGuard: phải tự chọn thuật toán (`proposals`), khai báo ID, mode, traffic selector, và **2 bên phải khớp nhau từng chữ**, sai một chỗ là `NO_PROPOSAL_CHOSEN` hoặc `AUTHENTICATION_FAILED`.

**Bước 2: chạy 2 charon trên cùng 1 máy** (phần "mẹo" khó nhất)
```bash
STRONGSWAN_CONF=".../gwA/strongswan.conf" \
  setsid ip netns exec gwA sh -c "mount --bind /run/vpnlab-gwA /run && exec charon" &
```
Thường mỗi máy chỉ chạy 1 charon, và nó ghi file cố định `/run/charon.pid`, `/run/charon.vici`. Ở đây 2 "máy" dùng chung một ổ đĩa, nên 2 charon sẽ giành nhau file đó. Cách giải:
- `ip netns exec gwA`: charon chạy **bên trong** gwA (dùng card mạng, bảng route của gwA).
- `mount --bind /run/vpnlab-gwA /run`: với riêng charon này, thư mục `/run` được "tráo" thành `/run/vpnlab-gwA`. Vậy file của gwA nằm ở `/run/vpnlab-gwA/charon.vici`, của gwB ở `/run/vpnlab-gwB/...`, không đụng nhau.
- `STRONGSWAN_CONF`: mỗi charon đọc file `strongswan.conf` riêng, ghi log ra `lab-data/ipsec/gwX/charon.log`.
- `setsid ... &`: chạy nền, tách khỏi terminal.
- Vòng lặp `for _ in $(seq 50)` chờ tối đa 10 giây cho tới khi file `charon.vici` xuất hiện (charon sẵn sàng).

Hàm `swan gwA ...` = `swanctl ... --uri unix:///run/vpnlab-gwA/charon.vici`: gửi lệnh tới **đúng** charon của gwA.

**Bước 3: nạp cấu hình**
```bash
swan gwA --load-all --file .../gwA/swanctl.conf     # → "loaded connection 'site-to-site'"
```

**Bước 4: bắt tay IKEv2**
```bash
swan gwA --initiate --child lan-to-lan
```
Log in ra đúng **4 gói** của IKEv2:

| Gói | Log | Ý nghĩa |
|---|---|---|
| 1–2 | `IKE_SA_INIT request/response` (cổng 500) | Chọn thuật toán (`selected proposal: AES_GCM_16_128/...`), trao đổi Diffie-Hellman, nonce → 2 bên có chung khoá bí mật |
| 3–4 | `IKE_AUTH request/response` (cổng 4500, đã mã hoá) | Xác thực bằng PSK (`authentication of 'gwB.lab' ... successful`), tạo luôn CHILD SA cho ESP |

Kết quả: `CHILD_SA lan-to-lan{2} established with SPIs c9d526dc_i c23a9a24_o`, nghĩa là 2 SA (mỗi chiều một cái), mỗi SA có số **SPI** riêng để bên nhận biết dùng khoá nào.

charon sau đó cài vào kernel:
- **SPD** (`ip xfrm policy`): luật "gói 10.1.0.0/24 → 10.2.0.0/24 thì phải mã hoá ESP".
- **SAD** (`ip xfrm state`): khoá, SPI, thuật toán cụ thể.

Xem bằng `sudo bash lab.sh status`.

**`ipsec-down`**: tắt 2 charon (theo file pid), rồi xoá sạch policy/state trong kernel (`xfrm ... flush`) và bảng route 220 (strongSwan tự tạo).

### 9.7. `watch`: bắt gói trước/sau tunnel (Kiến thức: đóng gói, overhead)

```bash
ip netns exec gwA  tcpdump -Z root -n -U -c 100 -i a-lan -w truoc.pcap icmp    &
ip netns exec inet tcpdump -Z root -n -U -c 100 -i i-a   -w sau.pcap   not arp &
```
Đặt 2 "máy nghe lén" cùng lúc:
- **Trước tunnel**: trên cổng `a-lan` của gwA (phía LAN, gói còn nguyên bản). Chỉ lấy `icmp` (gói ping).
- **Sau tunnel**: trên cổng `i-a` của router Internet (gói đang đi trên Internet). Lấy mọi thứ trừ ARP.
- `-w file`: ghi ra file `.pcap` (mở bằng Wireshark). `-c 100`: tối đa 100 gói. `-n`: không đổi IP ra tên miền. `-U`: ghi ngay từng gói.

Rồi hostA ping hostB 2 lần với 2 kích thước:
- `ping -s 56`: dữ liệu 56 byte + ICMP 8 + IP 20 = **gói 84 byte**.
- `ping -s 996`: 996 + 8 + 20 = **gói 1024 byte**.

Cuối cùng `kill` 2 tcpdump và in bảng bằng hàm `summary`:
```bash
tcpdump -n -v -r file.pcap | awk '...'
```
`tcpdump -v -r` đọc lại file và in chi tiết, mỗi gói 2 dòng:
```
12:00:01 IP (tos 0x0, ttl 64, id 1, offset 0, flags [DF], proto UDP (17), length 156)
    203.0.113.1.51820 > 198.51.100.1.51820: UDP, length 128
```
`awk` (công cụ xử lý văn bản) lấy từ dòng 1 chữ sau `proto` (giao thức) và số sau `length` (độ dài cả gói IP), từ dòng 2 lấy nguồn và đích, rồi in thành 1 hàng của bảng.

**Overhead = độ dài sau − độ dài trước**:

| | Gói 84 | Gói 1024 | Thành phần thêm vào |
|---|---|---|---|
| WireGuard | 156 (+72) | 1084 (+60) | IP mới 20 + UDP 8 + header WG 16 + tag Poly1305 16 = 60 (+12 byte đệm cho gói nhỏ lên bội số 16) |
| IPsec ESP | 140 (+56) | 1080 (+56) | IP mới 20 + ESP header 8 + IV 8 + đuôi ESP 4 + ICV 16 = 56 |

### 9.8. `bench`: đo tốc độ (Kiến thức: throughput, RTT)

```bash
run hostB iperf3 -s -D                         # hostB chạy iperf3 làm SERVER, ở nền (-D)
for i in 1 2 3; do
  r=$(run hostA iperf3 -c 10.2.0.2 -t 10 -f m | awk '/receiver/ {print $(NF-2)}')
  ...
done
```
- hostA là **client**, đẩy dữ liệu TCP liên tục tới hostB trong 10 giây (`-t 10`), đơn vị Mbit/s (`-f m`).
- iperf3 in dòng cuối dạng `[  5]  0.00-10.00 sec  3.1 GBytes  2671 Mbits/sec  receiver`. `awk` lấy dòng có chữ `receiver` (tốc độ phía nhận thực sự nhận được), cột thứ 3 từ cuối đếm lên = con số Mbit/s.
- Đo 3 lần, lần nào lỗi thì bỏ qua, rồi lấy **trung bình**. Đo nhiều lần vì kết quả trong máy ảo dao động.
- `ping -c 5 -q` lấy RTT trung bình (thời gian đi + về).
- Ghi thêm 1 dòng vào `lab-data/ket-qua.txt`.

Kết quả lab thực tế:
```
khong-vpn | 24045 Mbit/s | RTT 0.066 ms
wireguard |  2668 Mbit/s | RTT 0.236 ms
ipsec     |  1645 Mbit/s | RTT 0.079 ms
```
Tốc độ giảm mạnh khi có VPN vì **CPU phải mã hoá/giải mã từng gói**. Không VPN thì kernel chỉ chép gói từ card này sang card kia.

### 9.9. Các lệnh còn lại

| Lệnh | Code làm gì |
|---|---|
| `configs` | In `gwA.conf` (WireGuard) và `swanctl.conf` (IPsec), đếm số dòng không trống (`grep -cvE '^\s*$'`). `sed` thay khoá bí mật bằng `<bí mật>` để không lộ khi chiếu lên slide |
| `status` | `wg show` (WireGuard), `swanctl --list-sas` (IPsec), `ip xfrm policy` (SPD), `ip xfrm state` (SAD) |
| `clean` | Tắt mọi tiến trình trong 5 namespace (`ip netns pids` liệt kê), rồi xoá namespace. Xoá namespace = các cáp veth cũng mất theo. Khoá và kết quả trong `lab-data` vẫn giữ |
| `all` | Gọi lần lượt: setup → plain (watch + bench) → wg (watch + bench) → ipsec (watch + bench) → configs |
| `demo` | Giống `all` nhưng dừng chờ Enter giữa các bước, và **không chạy bench** (mỗi lần mất 30 giây), chỉ in kết quả đã đo trước |

Trước khi bật một tunnel, script luôn **tắt tunnel kia và tắt plain** (`cmd_ipsec_down; cmd_wg_down; cmd_plain off` ở đầu `wg-up`/`ipsec-up`), để chắc chắn gói chỉ đi qua đúng một đường khi đo.

### 9.10. Tóm tắt: dòng code nào ↔ kiến thức nào

| Kiến thức | Dòng code tiêu biểu |
|---|---|
| Mạng riêng không đi được qua Internet | `inet` không có route 10.x → `hostA ping hostB` thất bại |
| Router / default gateway | `route add default via ...`, `ip_forward=1` |
| Tunnel = bọc gói | `route add 10.2.0.0/24 dev wg0`; ESP `mode = tunnel` |
| Mật mã khoá công khai | `wg genkey`, `wg pubkey`, `PublicKey =` |
| Cryptokey routing | `AllowedIPs = 10.2.0.0/24` |
| IKEv2, SA, SPI | `swanctl --initiate`, log `IKE_SA_INIT` / `IKE_AUTH`, `SPIs ..._i ..._o` |
| Thoả thuận thuật toán | `proposals = aes128gcm16-prfsha256-ecp256` |
| Xác thực PSK | `auth = psk`, khối `secrets` |
| SPD / SAD | `ip xfrm policy`, `ip xfrm state` |
| Overhead | `watch`: so `length` trước/sau tunnel |
| Throughput | `bench`: `iperf3 -c ... receiver` |

---

## 10. Bản tối giản `lab_toi_gian.sh`

> File [lab_toi_gian.sh](lab_toi_gian.sh) làm **đúng 3 thí nghiệm như `lab.sh`**, nhưng chỉ giữ lệnh cốt lõi (khoảng 150 dòng lệnh, còn lại là chú thích). Dùng để **đọc hiểu, ôn bài, chiếu lên slide**. Khi demo thật vẫn nên dùng `lab.sh` (có kiểm tra lỗi, in bảng gọn).

### 10.1. Khác gì `lab.sh`?

| | `lab.sh` (đầy đủ) | `lab_toi_gian.sh` (tối giản) |
|---|---|---|
| Kiểm tra lỗi, báo thiếu gói | Có | Không |
| WireGuard | Viết file config 7 dòng rồi `wg setconf` | Gõ thẳng 1 lệnh `wg set ...` (cùng nội dung) |
| IPsec | PSK ngẫu nhiên, log riêng từng bên, lọc dòng nhiễu | PSK cố định `matkhau-lab-123`, không log riêng |
| Kết quả `watch` | Bảng gọn: nguồn > đích, giao thức, độ dài | In thẳng output của `tcpdump -v` (phải tự đọc) |
| Kết quả `bench` | 3 lần, lấy trung bình, ghi file | 1 lần, in 4 dòng cuối của iperf3 |
| Tắt tunnel | `wg-down`, `ipsec-down` | Không có: chạy lại `setup` (tự xoá sạch rồi dựng lại) |
| Dữ liệu lưu ở | `lab-data/` | `lab-min/` |

### 10.2. Cách chạy

Mỗi thí nghiệm **bắt đầu bằng `setup`** để mạng sạch, không lẫn tunnel cũ:

```bash
# Thí nghiệm 1: không VPN
sudo bash lab_toi_gian.sh setup
sudo bash lab_toi_gian.sh plain
sudo bash lab_toi_gian.sh watch
sudo bash lab_toi_gian.sh bench

# Thí nghiệm 2: WireGuard
sudo bash lab_toi_gian.sh setup
sudo bash lab_toi_gian.sh wg
sudo bash lab_toi_gian.sh watch
sudo bash lab_toi_gian.sh bench

# Thí nghiệm 3: IPsec
sudo bash lab_toi_gian.sh setup
sudo bash lab_toi_gian.sh ipsec
sudo bash lab_toi_gian.sh watch
sudo bash lab_toi_gian.sh bench

sudo bash lab_toi_gian.sh clean      # xong thì xoá
```

> Không chạy xen kẽ `lab.sh` và `lab_toi_gian.sh`: chúng dùng chung tên namespace. Muốn đổi sang file kia thì chạy `clean` của file này trước.

### 10.3. Đọc file theo thứ tự nào?

File đã có chú thích tiếng Việt ở **từng dòng quan trọng**. Đọc theo thứ tự:

1. **Phần đầu**: sơ đồ mạng + 2 hàm nhỏ:
   - `run hostA ping ...` = "đứng ở máy hostA gõ lệnh ping".
   - `dat_ip gwA a-wan 203.0.113.1/24` = "gán IP cho card a-wan của gwA rồi bật card".
2. **`do_setup`** (mục 1a → 1e): tạo máy → nối cáp → gán IP → route → bật router. Xem lại §9.3 nếu cần giải thích kỹ hơn.
3. **`do_plain`**: 2 dòng `route add` trên inet.
4. **`do_wg`**: sinh khoá (3a) → cấu hình gwA (3b) → cấu hình gwB (3c, y hệt nhưng đổi vai) → thử (3d).
5. **`ipsec_conf` + `do_ipsec`**: file cấu hình (có chú thích từng khối) → chạy 2 charon (4b) → nạp config (4d) → bắt tay (4e) → thử (4f).
6. **`do_watch`, `do_bench`, `do_clean`**.
7. **Khối `case` cuối file**: chữ bạn gõ sau tên file (`setup`, `wg`, ...) được chuyển thành lời gọi hàm `do_setup`, `do_wg`, ...

### 10.4. Giải thích các điểm chính

**WireGuard: một lệnh `wg set` = cả file config**
```bash
run gwA wg set wg0 \
    private-key "$D/gwA.key" listen-port 51820 \
    peer "$(cat "$D/gwB.pub")" \
    endpoint 198.51.100.1:51820 \
    allowed-ips 10.2.0.0/24
```
Dấu `\` cuối dòng = "lệnh còn tiếp ở dòng dưới". `"$(cat "$D/gwB.pub")"` = lấy nội dung file public key của gwB đặt vào đây. So với file config trong `lab.sh`:

| Lệnh `wg set` | File config | Ý nghĩa |
|---|---|---|
| `private-key gwA.key` | `PrivateKey = ...` | Khoá bí mật của mình |
| `listen-port 51820` | `ListenPort = 51820` | Cổng UDP nhận gói |
| `peer <pubkey gwB>` | `[Peer]` + `PublicKey = ...` | Bên kia là ai |
| `endpoint 198.51.100.1:51820` | `Endpoint = ...` | Bên kia ở đâu |
| `allowed-ips 10.2.0.0/24` | `AllowedIPs = ...` | Mạng nằm sau bên kia |

Cả cấu hình WireGuard chỉ có **5 thông tin**. Đây là điểm mạnh nhất để so sánh với IPsec.

**IPsec: một hàm sinh config cho cả 2 bên**

`ipsec_conf` nhận 7 tham số và thay vào `$1`...`$7` trong file mẫu. Gọi 2 lần với tham số **đảo vai**:
```bash
#            file            IP mình       IP bên kia    LAN mình    LAN bên kia  ID mình  ID bên kia
ipsec_conf "$D/gwA.conf" 203.0.113.1  198.51.100.1 10.1.0.0/24 10.2.0.0/24 gwA.lab gwB.lab
ipsec_conf "$D/gwB.conf" 198.51.100.1 203.0.113.1  10.2.0.0/24 10.1.0.0/24 gwB.lab gwA.lab
```
Hai bên phải **khớp nhau**: "IP mình" của gwA là "IP bên kia" của gwB, thuật toán giống nhau, mật khẩu giống nhau. Sai một chỗ là bắt tay thất bại.

**Đọc kết quả `watch` (output thô của tcpdump)**

Mỗi gói có 2 dòng, chỉ cần nhìn 3 chỗ:
```
12:00:01.123 IP (tos 0x0, ttl 64, id 0, offset 0, flags [none], proto ESP (50), length 140)
    203.0.113.1 > 198.51.100.1: ESP(spi=0xc23a9a24,seq=0x1), length 120
                                       ▲
  proto ESP  = giao thức  ·  length 140 (dòng 1) = độ dài cả gói IP  ·  dòng 2 = nguồn > đích
```
Chú ý: lấy số `length` ở **dòng 1** (trong ngoặc). Số `length` ở dòng 2 là độ dài phần bên trong, không dùng để tính overhead.

Trong phần "SAU tunnel" của WireGuard/IPsec có thể thấy thêm vài gói handshake (UDP 500/4500 của IKE, hoặc gói bắt tay WireGuard dài 176 và 120 byte). Bỏ qua chúng, chỉ so các gói ping.

**Đọc kết quả `bench`**
```
[ ID] Interval           Transfer     Bitrate
[  5]   0.00-10.00  sec  3.11 GBytes  2671 Mbits/sec    sender
[  5]   0.00-10.00  sec  3.11 GBytes  2668 Mbits/sec    receiver
```
Lấy số ở dòng **receiver**. Đó là tốc độ bên nhận thực sự nhận được.

### 10.5. Cấu trúc file trong 1 hình

```
lab_toi_gian.sh
│
├─ run, dat_ip ............ 2 hàm viết tắt
├─ do_setup ............... 5 namespace + 4 cáp veth + 8 IP + 4 route + bật forwarding
├─ do_plain ............... inet học route 10.x  (không VPN)
├─ do_wg .................. genkey → wg0 + wg set + route  (×2 gateway)
├─ ipsec_conf, do_ipsec ... swanctl.conf → 2 charon → load → initiate
├─ do_watch ............... 2 tcpdump (LAN & Internet) + ping 84/1024 byte
├─ do_bench ............... iperf3 server (hostB) ← client (hostA)
├─ do_clean ............... kill + xoá namespace
└─ case "$1" .............. chữ bạn gõ → gọi hàm tương ứng
```
