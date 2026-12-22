# Spec 04 — EXP-5 (Raw CPU vs. WAN Benchmark & Handshake RTT) & EXP-6 (Roaming)

> **Bao phủ:** `FR-07`, `FR-08` | **Ánh xạ `kiến thức.md`:** Ch. 1 (Delay, Bandwidth vs. Throughput), Lec. 8 (TCP Congestion Control)

---

## 1. EXP-5A — Raw CPU-Bound Throughput (`50_bench.sh`)

### 1.1. Mục đích
Đo giới hạn năng lực xử lý crypto/packet trong Linux kernel của VM khi không bị nút cổ chai băng thông mạng (kế thừa `friend.md`, bổ sung ghi thông số phần cứng & hỗ trợ thêm `ipsec-chacha20`).

### 1.2. Đặc tả chạy & tham số
- Cách gọi: `RUNS=3 DUR=10 STREAMS=1 sudo -E ./50_bench.sh <baseline|wg|ipsec|ipsec-chacha20>`
- Tiền điều kiện: tự gọi `clear_wan_qdisc` (đảm bảo không còn `tc` trên `inet`).
- Tự khởi động `iperf3 -s -D` sạch trong `hostB`.
- Đo RTT nền bằng `ping -c 10 -i 0.2 -q 10.2.0.2`.
- Chạy `RUNS` lượt `iperf3 -c 10.2.0.2 -t $DUR -P $STREAMS -J`, lưu raw JSON tại `results/raw/${label}_P${STREAMS}_run${i}.json`.
- Trích xuất vào `results/throughput_raw.csv`:
  ```csv
  label,streams,run,mbps,retransmits,cpu_sender_pct,rtt_avg_ms
  ```
- Ghi kèm file `results/host_env.txt`: kernel version (`uname -r`), số CPU (`nproc`), model CPU, cờ `aes` (AES-NI có/không), phiên bản `wg` và `strongSwan` — phục vụ giải thích số liệu trên slide.

---

## 2. EXP-5B — Control-Plane Handshake Latency (`1-RTT` vs. `2-RTT`)

### 2.1. Mục đích
Chứng minh trực tiếp sự khác biệt về độ trễ thiết lập đường hầm trên mạng WAN có độ trễ thực:
- **WireGuard (Noise IK):** chỉ cần **1-RTT (2 bản tin)** (`Type 1 Initiation` → `Type 2 Response` → `Type 4 Transport Data`).
- **IPsec (IKEv2, RFC 7296):** cần **2-RTT (4 bản tin)** (`IKE_SA_INIT` req/resp → `IKE_AUTH` req/resp → `ESP Data`).

### 2.2. Thiết lập `tc` trên `inet`
Gắn độ trễ đối xứng trên 2 interface hướng ra của `inet`:
```bash
ip netns exec inet tc qdisc replace dev i-a root netem delay 20ms limit 2000
ip netns exec inet tc qdisc replace dev i-b root netem delay 20ms limit 2000
```
- `gwA → gwB` đi ra `i-b` chịu `20 ms`; `gwB → gwA` đi ra `i-a` chịu `20 ms` ⇒ **Base RTT = 40 ms** (kiểm chứng bằng `gwA ping -c 5 198.51.100.1` xác nhận `avg ≈ 40 ms`).

### 2.3. Cách đo chính xác bằng `tshark` (chạy `RUNS = 3` lượt cho mỗi VPN)
1. **WireGuard:**
   - Bật `20_wg_up.sh --no-init-ping` (chưa có handshake nào).
   - Bắt gói `captures/wan_wg_handshake_run${i}.pcap` trên `gA-wan` (`udp port 51820`).
   - Gửi `hostA ping -c 2 10.2.0.2` (kích hoạt handshake tự động khi có gói tin đầu tiên).
   - Dùng `tshark` lấy timestamp `frame.time_relative`:
     - $t_0$: gói đầu tiên có `wg.type == 1` (Handshake Initiation).
     - $t_1$: gói đầu tiên có `wg.type == 4` (Transport Data).
     - $\text{handshake\_ms} = (t_1 - t_0) \times 1000$, `packets_before_data` = số gói `wg.type in {1, 2}` trước $t_1$ (kỳ vọng = `2`).
   - Tắt WG (`21_wg_down.sh`) trước lượt tiếp theo để xoá sạch phiên.
2. **IPsec IKEv2:**
   - Bật `30_ipsec_up.sh --profile esp-aes --no-init-ping`.
   - Bắt gói `captures/wan_ipsec_handshake_run${i}.pcap` trên `gA-wan` (`udp port 500 or udp port 4500 or esp`).
   - Kích hoạt kết nối và gửi ngay ping (`swan gwA --initiate --child lan-to-lan` + `hostA ping -c 2 10.2.0.2`, hoặc tận dụng `start_action = trap` bằng chính lệnh `hostA ping -c 3 10.2.0.2` để `charon` tự khởi tạo IKE khi gói đầu chạm SPD!).
     - *Lưu ý thiết kế:* Với `start_action = trap`, ngay khi `hostA ping` gửi gói đầu, kernel gửi `XFRM_MSG_ACQUIRE` cho `charon` → đo $t_0$ từ gói `isakmp` đầu tiên đến gói `isakmp` thứ 4 hoàn tất `IKE_AUTH` (hoặc gói `esp` đầu tiên nếu đo với `initiate` rồi ping). Để đo **thuần thời gian thiết lập tunnel (Control Plane)** không bị dính khoảng nghỉ `1s` giữa 2 lần ping ICMP:
       - Đo **2 mốc rõ ràng**: $t_{\text{ike\_init}}$ (gói `isakmp` #1) đến $t_{\text{ike\_auth\_done}}$ (gói `isakmp` #4 — thời điểm cả IKE SA và CHILD_SA đã sẵn sàng) + gửi ping ngay lập tức (`ping -i 0.01 -c 50` chạy nền trong lúc initiate hoặc đo $t_{\text{auth\_resp}} - t_{\text{init}}$).
       - **Quy ước nhất quán cho cả 2 giao thức:**
         - WireGuard: $t_{\text{resp}} - t_{\text{init}}$ (gói `wg.type == 2` trừ `wg.type == 1`) ≈ **40 ms (1-RTT)**, cộng thêm xác nhận gói `wg.type == 4` đến ngay sau đó `< 2 ms`.
         - IPsec IKEv2: $t_{\text{ike4}} - t_{\text{ike1}}$ (gói `isakmp` #4 trừ `isakmp` #1) ≈ **80 ms (2-RTT)**, cộng xác nhận `esp` chạy ngay sau đó.
   - Ghi vào `results/wan_handshake.csv`:
     ```csv
     vpn,base_rtt_ms,run,handshake_ms,packets_before_data,theoretical_rtts
     ```

---

## 3. EXP-5C — WAN Goodput vs. Link Bandwidth (`100 Mbps`, `RTT = 40 ms`)

### 3.1. Cấu hình `tc` chuẩn tránh artificial tail-drop
Trên cả `i-a` và `i-b` của namespace `inet`:
```bash
# BDP = 100 Mbps * 0.04s = 500 KB -> burst 256kb, limit 2MB (2000 packets)
tc qdisc replace dev i-a root handle 1: tbf rate 100mbit burst 256kbit limit 2mb
tc qdisc add     dev i-a parent 1:1 handle 10: netem delay 20ms loss ${LOSS}% limit 2000
```
*(Áp dụng tương tự cho `i-b` — lưu ý với `loss = 0.5%`, chỉ đặt loss trên 1 chiều hoặc `0.25%` mỗi chiều để tổng round-trip loss đúng `~0.5%`; ghi rõ trong `wan_goodput.csv`.)*

### 3.2. Hiệu suất lý thuyết trên đường truyền `100 Mbps` (TCP IPv4)
Với 1 frame Ethernet đầy kích thước chuẩn (chưa tính Preamble/IFG L1):
- **Baseline (MTU `1500`):** TCP payload `1460B` trên Ethernet frame `1514B` ⇒ hiệu suất lý thuyết $\approx 96.4\%$ (~`96.4 Mbps`).
- **WireGuard (MTU `1420`):** TCP payload `1380B` trên outer IP `1484B` (`1420 + 4 pad + 60`) + `14B` Eth = `1498B` ⇒ hiệu suất lý thuyết $\approx 92.1\%$ (~`92.1 Mbps`).
- **IPsec ESP AES-GCM (PMTU `~1444`):** TCP payload `~1400B` trên outer Eth `~1514B` ⇒ hiệu suất lý thuyết $\approx 92.5\%$ (~`92.5 Mbps`).

### 3.3. Kịch bản chạy trong `62_exp_wan.sh`
- Chạy `iperf3 -c 10.2.0.2 -t 10 -P 1 -J` (`RUNS = 3`) cho `{baseline, wg, ipsec}` ở 2 mức:
  1. **WAN sạch (`loss = 0%`)** — chứng minh tỷ lệ **Goodput / Link Bandwidth** giảm ~4% khớp công thức overhead.
  2. **WAN có mất gói (`loss = 0.5%`)** — quan sát TCP Congestion Control (cubic) giảm cửa sổ tắc nghẽn và số `retransmits`.
- Ghi vào `results/wan_goodput.csv`:
  ```csv
  label,rate_mbps,delay_each_ms,loss_pct,run,goodput_mbps,retransmits,efficiency_pct
  ```
- Luôn gọi `clear_wan_qdisc` khi kết thúc (`trap clear_wan_qdisc EXIT`).

---

## 4. EXP-6 (Bonus / P2) — Roaming Test (`63_exp_roaming.sh`)

### 4.1. Quy trình
1. Dựng Core Topology (`00_setup.sh`).
2. **WireGuard Roaming:**
   - Bật `20_wg_up.sh`.
   - Chạy nền `hostA ping -i 0.2 -c 40 10.2.0.2` (tổng 8 giây) ghi log theo timestamp.
   - Sau 2 giây, đổi IP WAN của `gwA` từ `203.0.113.1/24` sang `203.0.113.2/24` (giữ default route `via 203.0.113.254`).
   - Đọc `wg show` trên `gwB`: xác nhận `endpoint` tự đổi sang `203.0.113.2:51820`; đếm số gói rớt và thời gian gián đoạn (`downtime_sec`).
3. **IPsec Roaming (không MOBIKE):**
   - Khôi phục IP `203.0.113.1/24`, bật `30_ipsec_up.sh --profile esp-aes --no-mobike`.
   - Lặp lại đúng thao tác đổi IP `203.0.113.1 → 203.0.113.2` ở giây thứ 2.
   - Ghi nhận số gói rớt liên tục sau thời điểm đổi IP (tunnel đứt hẳn do SA gắn chặt IP cũ `203.0.113.1`).
4. **Đầu ra:** `results/roaming_report.txt` (tóm tắt số gói gửi/nhận, downtime, Endpoint mới trên `gwB`).

---

## 5. EXP-7 — Security Mechanics & DNS Leak (`64_exp_security_dns.sh`)

> **Bao phủ:** `FR-11` | **Ánh xạ:** `kiến thức.md` Lec. 9 (DNS Port 53) + `friend.md` (Stealth, PFS/Rekey, Cryptokey Routing ACL)

1. **Test 7A — Stealth / Active Port Scan:**
   - Từ `inet`, gửi gói UDP thăm dò (`probe`) tới `198.51.100.1:51820` khi bật WireGuard và gói IKEv2 probe tới `198.51.100.1:500` khi bật IPsec, bắt gói trên `i-b`.
   - Kiểm chứng: WireGuard trả `0` gói phản hồi (im lặng tuyệt đối); IPsec `charon` xử lý/ghi nhận trên UDP 500.
2. **Test 7B — Live Rekey / PFS (IPsec `swanctl --rekey`):**
   - Khi IPsec đang hoạt động, lưu cặp SPI ban đầu từ `ip -n gwA xfrm state`, gọi `swan gwA --rekey --child lan-to-lan`, xác nhận cặp SPI mới khác SPI cũ và `hostA → hostB` ping vẫn thành công.
3. **Test 7C — Anti-Spoofing ACL (`AllowedIPs` vs `SPD`):**
   - Gán tạm IP phụ `10.99.0.2/24` trên `hostA` (không thuộc `10.1.0.0/24`) và gửi `ping -I 10.99.0.2 10.2.0.2` → xác nhận cả WireGuard (`AllowedIPs`) và IPsec (`SPD` Traffic Selector) đều chặn (`0` gói lọt tới `hostB`), rồi gỡ IP phụ.
4. **Test 7D — DNS Leak (Split-Tunnel vs. Tunnelled DNS, UDP Port 53):**
   - Dùng `python3` gửi gói DNS Standard Query hợp lệ (`A` record cho `vpnlab.hust.test`) tới UDP port `53`:
     - **Split-Tunnel Leak:** `hostA` gửi DNS query tới `203.0.113.254:53` (`inet`, với route tạm hoặc NAT) → bắt trên `i-a` thấy `> 0` gói `dns` plaintext lộ tên miền!
     - **Encrypted DNS qua VPN Tunnel:** `hostA` gửi DNS query tới internal DNS `10.2.0.2:53` (`hostB` listener UDP 53) qua WG/IPsec → bắt trên `i-a` thấy `0` gói `dns` plaintext!
5. **Đầu ra:** `captures/sec_{wg_stealth,ipsec_probe,dns_leak,dns_tunnel}.pcap`, `results/security_dns_report.txt`, `results/security_dns.csv`.
