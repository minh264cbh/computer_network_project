# Spec 03 — EXP-3 (Dynamic NAT/PAT Traversal) & EXP-4 (MTU, PMTUD & TCP MSS)

> **Bao phủ:** `FR-05`, `FR-06` | **Ánh xạ `kiến thức.md`:** Ch. 3 (MTU), Ch. 4 (Dynamic NAT/PAT, IP Fragmentation, ICMP), Lec. 8 (TCP SYN & MSS)

---

## 1. EXP-3 — Dynamic NAT / PAT Traversal (`60_exp_nat.sh`)

### 1.1. Bối cảnh mạng
Trong `kiến thức.md` (Ch. 4), **Dynamic NAT / PAT** ánh xạ cặp `Inside IP:Port ↔ Outside IP:Port` trong **NAT Table**. Cơ chế này tạo ra khác biệt lớn giữa các giao thức VPN:
- **WireGuard:** chạy trên **UDP (port 51820)** ⇒ có sẵn cặp `IP:Port`, đi qua NAT/PAT tự nhiên như mọi ứng dụng UDP khác; `PersistentKeepalive = 25` giữ entry không bị hết hạn trên NAT table.
- **IPsec ESP (IP protocol 50):** **không có số Port L4** (NAPT không biết ánh xạ nhiều client sau cùng 1 IP public) ⇒ IKEv2 phải dùng cơ chế **NAT Detection** trong `IKE_SA_INIT`, rồi tự động chuyển sang **NAT-T (RFC 3948)**: bọc ESP vào **UDP 4500 (`ESP-in-UDP`)**, làm tăng overhead thêm **+8 byte**.
- **IPsec AH (IP protocol 51):** tính giá trị xác thực **ICV bao phủ cả trường IP nguồn/đích trong outer IP header** ⇒ khi router NAT sửa IP nguồn (`192.168.100.2 → 203.0.113.1`), phía nhận tính lại ICV bị sai và **huỷ toàn bộ gói tin**.

### 1.2. Quy trình thực thi trong `60_exp_nat.sh`
1. Dựng Topology B (6 namespaces): `sudo ./00_setup.sh --nat`.
2. **Case 3A — WireGuard qua NAT:**
   - Xoá NAT table: `ip netns exec natA conntrack -F`.
   - Bật WireGuard (`20_wg_up.sh --no-init-ping`): `gwB` không khai báo `Endpoint` của `gwA`.
   - Bắt gói tại `natA` interface `nA-out` → `captures/nat_wg.pcap`.
   - Chạy `hostA ping -c 3 -s 996 10.2.0.2` (`inner = 1024B`).
   - Dump `ip netns exec natA conntrack -L` và `ip netns exec gwB wg show` (chứng minh `gwB` tự học Endpoint `203.0.113.1:<port>`).
   - Tắt WireGuard (`21_wg_down.sh`).
3. **Case 3B — IPsec ESP qua NAT (NAT-T tự động):**
   - Xoá NAT table: `ip netns exec natA conntrack -F`.
   - Bật IPsec (`30_ipsec_up.sh --profile esp-aes --no-init-ping`), bắt gói trên `nA-out` → `captures/nat_ipsec_natt.pcap`.
   - Chạy `swan gwA --initiate --child lan-to-lan` và `hostA ping -c 3 -s 996 10.2.0.2`.
   - Dump `conntrack -L` (thấy UDP `500` chuyển sang UDP `4500`), `ip -n gwA xfrm state` (xác nhận có `encap espinudp`), và kiểm tra `outer ip.len == 1088` (`+64B` = `+56B` ESP + `+8B` UDP NAT-T).
   - Tắt IPsec (`31_ipsec_down.sh`).
4. **Case 3C — IPsec AH qua NAT (Chứng minh thất bại):**
   - Xoá NAT table: `ip netns exec natA conntrack -F`.
   - Bật IPsec AH (`30_ipsec_up.sh --profile ah --no-init-ping`), bắt gói trên `nA-out` → `captures/nat_ipsec_ah.pcap`.
   - Khởi tạo tunnel (`swan gwA --initiate --child lan-to-lan || true`) và thử `hostA ping -c 3 -W 1 10.2.0.2`.
   - Ghi nhận: ping **THẤT BẠI** (`0 received`), kiểm tra `ip -n gwB -s xfrm state` / `nstat` hoặc log `charon-gwB.log` (IKEv2 từ chối/không hỗ trợ NAT-T với AH hoặc gói AH bị drop do sai ICV).
   - Tắt IPsec (`31_ipsec_down.sh`).
5. **Khôi phục:** Chạy lại `00_setup.sh` (Core 5-ns) ở cuối nếu cần hoặc thông báo trạng thái hiện tại.

### 1.3. Đầu ra bắt buộc
- `captures/nat_wg.pcap`, `captures/nat_ipsec_natt.pcap`, `captures/nat_ipsec_ah.pcap`.
- `results/nat_report.txt`: Lưu đầy đủ bảng `conntrack -L`, `wg show`, `ip xfrm state` (cờ `espinudp`), và bằng chứng AH thất bại.
- `results/nat_summary.csv` đúng schema `SPEC.md §4`:
  ```csv
  case_name,vpn,nat_active,transport_proto,dst_port,ping_success,inner_ip_len,outer_ip_len,overhead_bytes,conntrack_entries
  ```

---

## 2. EXP-4 — MTU, IP Fragmentation, PMTUD & TCP MSS Clamping (`61_exp_mtu.sh`)

### 2.1. Bối cảnh mạng
Ethernet chuẩn có **MTU = 1500 byte** (Ch. 3). Khi VPN thêm header (`+56..72B`), gói IP inner `1500B` không còn lọt vừa 1 khung Ethernet ngoài:
- Nếu bật cờ **DF (Don't Fragment)** (mặc định của Linux TCP), router/gateway phải huỷ gói và gửi ngược **ICMP Type 3 Code 4 (*Fragmentation Needed*, kèm trường *Next-Hop MTU*)** — đây là cơ chế **PMTUD (Path MTU Discovery)**.
- Nếu firewall trên đường đi chặn ICMP *Fragmentation Needed* ⇒ sinh ra lỗi kinh điển **"MTU Black Hole"**: `ping` gói nhỏ vẫn thông, bắt tay TCP 3 bước (`SYN`/`SYN-ACK`/`ACK`) vẫn thành công, nhưng ngay khi gửi segment dữ liệu đầy MTU (`1460B` payload) thì gói biến mất và TCP bị treo!
- Giải pháp chuẩn ở Gateway: **TCP MSS Clamping** — sửa option **MSS** ngay trong gói `TCP SYN` (Lec. 8) xuống bằng `PMTU - 40` để 2 host không bao giờ gửi segment vượt MTU tunnel.

### 2.2. Quy trình thực thi trong `61_exp_mtu.sh`
Chạy trên Core Topology (`00_setup.sh`):

#### Phần 4A — Quét Path MTU (`ping -M do`) & Bắt gói PMTUD
- Với từng chế độ `{baseline, wg, ipsec}`:
  - Bắt gói ICMP trên `gwA` interface `gA-lan` (với `wg` lưu vào `captures/mtu_pmtud_icmp.pcap`).
  - Quét `ping -c 2 -W 1 -M do -s <s> 10.2.0.2` với 4 mức:
    - `s = 1472` (`inner = 1500B`)
    - `s = 1420` (`inner = 1448B`)
    - `s = 1392` (`inner = 1420B`)
    - `s = 1372` (`inner = 1400B`)
  - Ghi từng dòng kết quả vào `results/mtu_sweep.csv`:
    `scenario,payload_size,inner_ip_len,df_pass,icmp_frag_needed_mtu`
  - **Kỳ vọng:**
    - `baseline`: cả 4 mức đều `PASS` (MTU `1500`).
    - `wg` (`wg0` MTU `1420`): `1500B` & `1448B` **FAIL** (trả về ICMP Type 3 Code 4 `mtu=1420`); `1420B` & `1400B` **PASS**.
    - `ipsec` (ESP AES-GCM overhead ~56B): `1500B` **FAIL** (hoặc PMTU `~1438–1444`); `1400B` **PASS**.

#### Phần 4B — Tái hiện "MTU Black Hole" & Khắc phục bằng TCP MSS Clamping
- Bật WireGuard (`20_wg_up.sh`), hạ tạm MTU link `gA-wan` / `i-a` xuống `1400` (hoặc giữ `wg0` MTU `1420` trong khi `hostA` `hA-eth0` vẫn MTU `1500` — sạch nhất là giữ `wg0` MTU `1420`, **xoá route PMTU cache** trên `hostA` bằng `ip -n hostA route flush cache`, và chặn ICMP *Fragmentation Needed* trên `gwA`):
  ```bash
  ip netns exec gwA iptables -A OUTPUT -o gA-lan -p icmp --icmp-type fragmentation-needed -j DROP
  ip netns exec gwA iptables -A FORWARD -o gA-lan -p icmp --icmp-type fragmentation-needed -j DROP
  ```
- **Bước 1 (Trước khi sửa — Black Hole active):**
  - Bắt gói `captures/mtu_tcp_blackhole.pcap` trên `gA-lan`.
  - Chứng minh `hostA ping -c 2 -s 56 10.2.0.2` **VẪN THÀNH CÔNG**.
  - Chạy `iperf3 -c 10.2.0.2 -t 5 --connect-timeout 3000` từ `hostA` tới `hostB`.
  - Quan sát: `TCP SYN` (MSS=`1460`) đi qua được, nhưng gói dữ liệu `1500B` (`DF=1`) bị drop âm thầm tại `gwA`, `iperf3` gửi lại liên tục (`retransmits` cao / throughput tụt về ≈ `0 Mbps`).
- **Bước 2 (Khắc phục — Bật TCP MSS Clamping trên `gwA`):**
  ```bash
  ip netns exec gwA iptables -t mangle -A FORWARD -o wg0 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
  ip netns exec gwA iptables -t mangle -A FORWARD -i wg0 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
  ```
  - Bắt gói `captures/mtu_tcp_mss_fixed.pcap` trên `gA-lan` và `wg0` (hoặc `gB-lan`).
  - Chạy lại `iperf3 -c 10.2.0.2 -t 5`.
  - Dùng `tshark` đọc `tcp.options.mss_val`: xác nhận gói `SYN` đi vào `gwA` mang `MSS = 1460`, sau khi qua `gwA` sang `hostB` đã bị clamp xuống **`MSS = 1380`** (`1420 - 40`), `iperf3` đạt tốc độ bình thường (`0` stall).
- **Dọn dẹp:** Xoá sạch toàn bộ `iptables` rules đã thêm trên `gwA` và flush route cache của `hostA`.

### 2.3. Đầu ra bắt buộc
- `captures/mtu_pmtud_icmp.pcap`, `captures/mtu_tcp_blackhole.pcap`, `captures/mtu_tcp_mss_fixed.pcap`.
- `results/mtu_sweep.csv` và `results/mtu_report.txt` (ghi rõ MSS trước/sau clamp, throughput & retransmits trước/sau sửa Black Hole).
