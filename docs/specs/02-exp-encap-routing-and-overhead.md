# Spec 02 — EXP-1 (Encapsulation & Overhead) & EXP-2 (Routing & Forwarding)

> **Bao phủ:** `FR-03`, `FR-04` | **Ánh xạ `kiến thức.md`:** Ch. 1 (TCP/IP Layering), Ch. 3 (Framing/MTU), Ch. 4 (Routing & Forwarding Table)

---

## 1. EXP-1 — Encapsulation, Leak Check & Byte-Level Overhead

### 1.1. Công thức toán học chuẩn (IPv4, không NAT)

Với gói ICMP Echo inner kích thước payload $s$ byte:
$$L_{\text{inner}} = \text{IPv4}(20) + \text{ICMP}(8) + s = 28 + s$$

1. **Baseline (Plaintext):**
   $$L_{\text{outer}} = L_{\text{inner}}, \quad \text{Overhead} = 0$$
2. **WireGuard (UDP 51820, ChaCha20-Poly1305):**
   - Plaintext inner được pad lên **bội số của 16 byte**:
     $$\text{pad}_{\text{WG}} = (16 - (L_{\text{inner}} \bmod 16)) \bmod 16$$
   - Header + Tag cố định: $\text{Outer IP}(20) + \text{UDP}(8) + \text{WG hdr}(16) + \text{Poly1305 tag}(16) = 60\text{ byte}$.
   - Tổng kích thước outer IP:
     $$L_{\text{outer,WG}} = L_{\text{inner}} + 60 + \text{pad}_{\text{WG}}$$
3. **IPsec ESP Tunnel (AES-128-GCM-16, RFC 4106, không NAT-T):**
   - ESP trailer tối thiểu 2 byte (`PadLen` + `NextHdr`), phần `(inner + pad + 2)` căn lề **bội số 4 byte** (do AES-GCM là stream-like AEAD, không cần block padding 16B như AES-CBC):
     $$\text{pad}_{\text{ESP}} = (4 - ((L_{\text{inner}} + 2) \bmod 4)) \bmod 4$$
   - Thành phần cố định: $\text{Outer IP}(20) + \text{ESP hdr}(8) + \text{IV}(8) + \text{Trailer}(2) + \text{ICV}(16) = 54\text{ byte}$.
   - Tổng kích thước outer IP:
     $$L_{\text{outer,ESP}} = L_{\text{inner}} + 54 + \text{pad}_{\text{ESP}}$$
   - *(Khi đi qua NAT-T UDP 4500 ở EXP-3: cộng thêm chính xác `8 byte` UDP header → `62 + pad_ESP`.)*

### 1.2. Bảng giá trị đối chứng bắt buộc (`AC-03.2`)

| `ping -s` | `inner ip.len` | Baseline outer | WG outer (Overhead) | ESP AES-GCM outer (Overhead) | Hiệu suất WG / ESP |
| :---: | :---: | :---: | :---: | :---: | :---: |
| `56` | `84` | `84` (`+0`) | `156` (`+72` = 60 + 12 pad) | `140` (`+56` = 54 + 2 pad) | `53.8%` / `60.0%` |
| `500` | `528` | `528` (`+0`) | `588` (`+60` = 60 + 0 pad) | `584` (`+56` = 54 + 2 pad) | `89.8%` / `90.4%` |
| `996` | `1024` | `1024` (`+0`) | `1084` (`+60` = 60 + 0 pad) | `1080` (`+56` = 54 + 2 pad) | `94.5%` / `94.8%` |

> **Insight quan trọng cho Slide:** Với gói nhỏ (`84B`), WireGuard tốn overhead hơn IPsec AES-GCM (`72B` vs `56B`) vì quy tắc đệm bội `16 byte` (che kích thước gói) + `8 byte` UDP. Với gói lớn (`1024B`), chênh lệch chỉ còn `4 byte` (`0.3%` hiệu suất).

### 1.3. Đặc tả Script `40_capture.sh` & `41_analyze.sh`
- **`40_capture.sh <baseline|wg|ipsec>`:**
  - Chạy `cap_start` đồng thời trên `gwA`:
    - `gA-lan` → `captures/${name}_inner.pcap` (filter `icmp`)
    - `gA-wan` → `captures/${name}_outer.pcap` (không lọc ICMP để bắt đủ `udp`/`esp`/`icmp` và kiểm chứng leak)
  - Chạy lần lượt 3 lệnh `ip netns exec hostA ping -c 3 -s <s> $HOSTB_IP` với `s ∈ {56, 500, 996}`.
  - Ngoài ra lưu riêng 3 cặp pcap con theo kích thước hoặc trích trực tiếp từng nhóm `ip.len` trong `41_analyze.sh` (dùng **1 cặp pcap tổng** `${name}_{inner,outer}.pcap` cho gọn Wireshark, đồng thời tách rõ từng kích thước theo mode `ip.len` trong `41_analyze.sh`).
- **`41_analyze.sh`:**
  - Dùng `tshark -r <pcap> -T fields -e frame.protocols -e ip.len` lọc đúng gói dữ liệu:
    - `baseline`: filter `icmp`
    - `wg`: filter `wg.type == 4` (Transport Data — loại bỏ gói Handshake type 1/2 và keepalive empty length `32`)
    - `ipsec`: filter `esp`
  - Khớp 3 mức kích thước `inner ∈ {84, 528, 1024}` với 3 mức `outer` tăng dần tương ứng, tính:
    - `overhead_bytes = outer_ip_len - inner_ip_len`
    - `theoretical_overhead` (tính bằng công thức §1.1)
    - `efficiency_pct = round(inner_ip_len / outer_ip_len * 100, 2)`
    - `plaintext_icmp_leaks = count(tshark -Y "icmp" trên outer.pcap)`
  - Ghi file `results/overhead.csv` đúng schema `SPEC.md §4` và in bảng kiểm chứng PASS/FAIL (`overhead == theoretical` và `leaks == 0`).

---

## 2. EXP-2 — Routing & Forwarding Architecture (`42_routing_inspect.sh`)

### 2.1. Mục tiêu Network (Ch. 4 — Routing & Forwarding Table)
Chứng minh trực quan sự khác biệt giữa **2 mô hình kiến trúc VPN ở Layer 3**:
1. **Route-Based VPN (WireGuard):**
   - Tạo một virtual L3 network interface (`wg0`) có IP và MTU riêng (`1420`).
   - Quyết định đi vào tunnel thực hiện bằng **Forwarding Table chuẩn của IP** (`10.2.0.0/24 dev wg0 scope link`).
   - Sau khi gói rơi vào `wg0`, **Cryptokey Routing (`AllowedIPs`)** tra Longest-Prefix Match để chọn Peer + PublicKey (chiều đi) và lọc nguồn ACL (chiều về).
2. **Policy-Based VPN (IPsec strongSwan + Linux XFRM):**
   - Không có interface tunnel riêng trong `ip link`.
   - `ip route get 10.2.0.2` vẫn đi ra `dev gA-wan` (qua table `220` do strongSwan cài đặt với `src 10.1.0.1`).
   - Kernel Linux chặn gói tại hook **XFRM SPD (`ip xfrm policy`)** theo selector (`src 10.1.0.0/24 dst 10.2.0.0/24`), sau đó tra cứu **SAD (`ip xfrm state`)** lấy cặp `SA` một chiều (SPI, key, mode tunnel, thuật toán AEAD) để bọc ESP.

### 2.2. Dữ liệu thu thập bởi `42_routing_inspect.sh`
Script tự bật lần lượt WireGuard rồi IPsec (hoặc chạy trên trạng thái chỉ định) để xuất 2 file:

1. **`results/routing_comparison.txt`** (có phân mục rõ ràng bằng tiêu đề `=== ... ===`):
   - `[WIREGUARD]` `ip -n gwA link show wg0`
   - `[WIREGUARD]` `ip -n gwA route`
   - `[WIREGUARD]` `ip -n gwA route get 10.2.0.2`
   - `[WIREGUARD]` `ip netns exec gwA wg show`
   - `[IPSEC]` `ip -n gwA route` và `ip -n gwA route show table 220`
   - `[IPSEC]` `ip -n gwA route get 10.2.0.2`
   - `[IPSEC]` `ip -n gwA xfrm policy` (SPD)
   - `[IPSEC]` `ip -n gwA xfrm state` (SAD — tự động che giá trị key hex nếu cần hoặc giữ nguyên vì là lab local)
   - `[IPSEC]` `swan gwA --list-sas`
2. **`results/config_complexity.csv`**:
   - Header: `vpn,gateway,config_file,effective_lines,total_lines,runtime_daemons,kernel_objects`
   - `effective_lines`: `grep -cvE '^\s*(#|$)'` trên `conf/wg/gwA/wg0.conf` (~8 dòng) và `conf/ipsec/gwA/swanctl.conf` (~32–38 dòng).
   - `runtime_daemons`: `0` (WireGuard chạy hoàn toàn trong kernel) vs `1` (`charon` daemon).
   - `kernel_objects`: `wg0 interface + route` vs `XFRM SPD policies + 2 XFRM SAD states + table 220`.
