# Spec 01 — Topology, Namespace Isolation & Core VPN Tunnels

> **Bao phủ:** `FR-01`, `FR-02` | **Tham chiếu SSOT:** `SPEC.md §2–§3`

---

## 1. Hợp Đồng `common.sh` (Shared Runtime Contract)

Mọi script trong `vpnlab/scripts/` đều `source "$(dirname "$0")/common.sh"`.

### 1.1. Biến đường dẫn & mạng chuẩn
| Biến | Giá trị chuẩn | Ghi chú |
| :--- | :--- | :--- |
| `LAB_DIR` | Thư mục `vpnlab/` | Tính tương đối từ `SCRIPT_DIR` |
| `CONF_DIR`, `CAP_DIR`, `RES_DIR`, `LOG_DIR` | `$LAB_DIR/{conf,captures,results,logs}` | Tự tạo bằng `mkdir -p` |
| `RUN_BASE` | `/run/vpnlab` | Chứa `/run/vpnlab-gwA`, `/run/vpnlab-gwB` |
| `STATE_FILE` | `/run/vpnlab/topology.mode` | Lưu `core` hoặc `nat` để script VPN tự nhận diện |
| `LAN_A` / `HOSTA_IP` / `GWA_LAN` | `10.1.0.0/24` / `10.1.0.2` / `10.1.0.1` | Site A LAN |
| `LAN_B` / `HOSTB_IP` / `GWB_LAN` | `10.2.0.0/24` / `10.2.0.2` / `10.2.0.1` | Site B LAN |
| `GWA_WAN_CORE` / `INET_A` | `203.0.113.1` / `203.0.113.254` | WAN Public A (Core mode) |
| `GWA_WAN_NAT` / `NATA_IN` / `NATA_OUT` | `192.168.100.2` / `192.168.100.1` / `203.0.113.1` | Nhánh sau NAT (NAT mode) |
| `GWB_WAN` / `INET_B` | `198.51.100.1` / `198.51.100.254` | WAN Public B (cố định) |
| `WG_TUN_A` / `WG_TUN_B` | `10.255.0.1/30` / `10.255.0.2/30` | Overlay IP cho interface `wg0` |

### 1.2. Hàm tiện ích bắt buộc
- `need_root`: kiểm tra `id -u == 0`, in thông báo rõ và `exit 1`.
- `require_cmds <cmd...>`: kiểm tra có đủ binary (`ip`, `wg`, `swanctl`, `tshark`, `iperf3`, `iptables`, `conntrack`, `tc`) trước khi chạy.
- `get_topo_mode`: đọc `$STATE_FILE`, mặc định `core`.
- `cap_start <ns> <iface> <pcap_file> [bpf_filter...]`: chạy `tcpdump -Z root -n -U -i <iface> -w <pcap_file>` trong `<ns>`, lưu PID vào `CAP_PIDS`, chờ `0.8s` để socket sẵn sàng.
- `cap_stop`: chờ `0.8s`, gửi `SIGTERM` cho đúng các PID trong `CAP_PIDS`, `wait`, đặt `chmod a+r` trên `.pcap`.
- `swan <gwA|gwB> <args...>`: gọi `swanctl "$@" --uri "unix://$RUN_BASE-$gw/charon.vici"`.
- `clear_wan_qdisc`: xoá sạch `tc qdisc del dev i-a root` và `i-b root` trên `inet` (idempotent).

---

## 2. Đặc Tả Topology (`00_setup.sh`, `10_baseline.sh`, `99_cleanup.sh`)

### 2.1. Core Mode (`sudo ./00_setup.sh` hoặc `--core`)
- Tạo 5 namespace: `hostA`, `gwA`, `inet`, `gwB`, `hostB`.
- Tắt `rp_filter=0` và `disable_ipv6=1` trên tất cả namespace (tránh gói RS/MLD làm nhiễu pcap).
- 4 cặp `veth`:
  - `hA-eth0` (`hostA`) ↔ `gA-lan` (`gwA`) — subnet `10.1.0.0/24`
  - `gA-wan` (`gwA`) ↔ `i-a` (`inet`) — subnet `203.0.113.0/24`
  - `gB-wan` (`gwB`) ↔ `i-b` (`inet`) — subnet `198.51.100.0/24`
  - `hB-eth0` (`hostB`) ↔ `gB-lan` (`gwB`) — subnet `10.2.0.0/24`
- Bật `net.ipv4.ip_forward=1` trên `gwA`, `inet`, `gwB`.
- Routing mặc định:
  - `hostA`: `default via 10.1.0.1`
  - `hostB`: `default via 10.2.0.1`
  - `gwA`: `default via 203.0.113.254`
  - `gwB`: `default via 198.51.100.254`
  - `inet`: **chỉ có connected routes** `203.0.113.0/24` và `198.51.100.0/24` (không biết `10.1/24`, `10.2/24`).
- Ghi `core` vào `$STATE_FILE`.
- Self-check cuối script:
  1. `gwA` ping `198.51.100.1` → **PHẢI PASS** (`exit 0`).
  2. `hostA` ping `10.2.0.2` → **PHẢI FAIL** (chứng minh cô lập mạng private).

### 2.2. NAT Mode (`sudo ./00_setup.sh --nat`)
- Tạo 6 namespace: `hostA`, `gwA`, `natA`, `inet`, `gwB`, `hostB`.
- 5 cặp `veth`:
  - `hA-eth0` (`hostA`) ↔ `gA-lan` (`gwA`) — `10.1.0.0/24`
  - `gA-wan` (`gwA`, `192.168.100.2/24`) ↔ `nA-in` (`natA`, `192.168.100.1/24`)
  - `nA-out` (`natA`, `203.0.113.1/24`) ↔ `i-a` (`inet`, `203.0.113.254/24`)
  - `gB-wan` (`gwB`, `198.51.100.1/24`) ↔ `i-b` (`inet`, `198.51.100.254/24`)
  - `hB-eth0` (`hostB`) ↔ `gB-lan` (`gwB`) — `10.2.0.0/24`
- Bật `ip_forward=1` trên `gwA`, `natA`, `inet`, `gwB`.
- Routing:
  - `gwA`: `default via 192.168.100.1`
  - `natA`: `default via 203.0.113.254` + NAT rule:
    `iptables -t nat -A POSTROUTING -o nA-out -j MASQUERADE`
- Ghi `nat` vào `$STATE_FILE`.
- Self-check cuối script:
  1. `gwA` ping `198.51.100.1` → **PHẢI PASS** (đi qua `natA` MASQUERADE).
  2. `inet` ping `192.168.100.2` → **PHẢI FAIL** (xác nhận `inet` không biết dải sau NAT).

### 2.3. `10_baseline.sh on|off`
- Chỉ áp dụng cho Core mode (nếu đang ở NAT mode thì báo lỗi thân thiện).
- `on`: thêm route trên `inet`: `10.1.0.0/24 via 203.0.113.1`, `10.2.0.0/24 via 198.51.100.1`.
- `off`: xoá 2 route trên (idempotent).

### 2.4. `99_cleanup.sh`
- Giết toàn bộ PID bên trong mọi namespace thuộc `{hostA, gwA, natA, inet, gwB, hostB}` (tránh kẹt `charon`, `iperf3`, `tcpdump`).
- Xoá tất cả các namespace trên.
- Xoá `/run/vpnlab` và `/run/vpnlab-gwA`, `/run/vpnlab-gwB`.

---

## 3. Đặc Tả WireGuard (`20_wg_up.sh`, `21_wg_down.sh`)

### 3.1. Quản lý khoá & cấu hình
- Sinh cặp khoá Curve25519 lưu tại `conf/wg/{gwA,gwB}.{key,pub}` với `umask 077` (chỉ sinh nếu chưa tồn tại).
- **Trong Core mode:** cả `gwA` và `gwB` đều khai báo `Endpoint` đối diện (`198.51.100.1:51820` và `203.0.113.1:51820`).
- **Trong NAT mode:**
  - `gwA` (sau NAT): khai báo `Endpoint = 198.51.100.1:51820` + `PersistentKeepalive = 25` (giữ sống bảng dịch NAT).
  - `gwB` (trụ sở HQ): **KHÔNG khai báo `Endpoint`** (chỉ có `PublicKey` và `AllowedIPs = 10.1.0.0/24, 10.255.0.1/32`) — minh hoạ khả năng tự học Endpoint NAT của WireGuard.
- Bật interface bằng `wg-quick up` trong từng namespace (tự gán MTU `1420` và tự chèn route vào `main` routing table).

### 3.2. Tự động cô lập & kiểm tra
- Trước khi bật: tự tắt `21_wg_down.sh`, `31_ipsec_down.sh`, `10_baseline.sh off`.
- Khi bật xong (nếu không truyền cờ `--no-init-ping`): bắt gói `captures/wg_handshake.pcap` trên `gA-wan` (`udp port 51820`) trong lúc `hostA` ping `-c 3 10.2.0.2`.

---

## 4. Đặc Tả IPsec strongSwan + XFRM (`30_ipsec_up.sh`, `31_ipsec_down.sh`)

### 4.1. Các Profile hỗ trợ (`--profile <name>`)
| Profile | Thuật toán IKE | Thuật toán Data Plane | Mục đích |
| :--- | :--- | :--- | :--- |
| `esp-aes` *(mặc định)* | `aes128gcm16-prfsha256-ecp256` | `esp_proposals = aes128gcm16-ecp256` | Chuẩn đối chứng chính (khớp `friend.md`, dùng AES-NI) |
| `esp-chacha20` | `chacha20poly1305-prfsha256-ecp256` | `esp_proposals = chacha20poly1305-ecp256` | So công bằng cùng thuật toán ChaCha20 với WireGuard |
| `ah` | `aes128gcm16-prfsha256-ecp256` | `ah_proposals = sha256-ecp256` | Dùng cho EXP-3C chứng minh AH gãy khi đi qua NAT |

### 4.2. Tham số tuỳ chọn bổ sung
- `--no-mobike`: đặt `mobike = no` trong `swanctl.conf` (dùng cho EXP-6 Roaming để minh hoạ hành vi không có MOBIKE).
- `--no-init-ping`: chỉ khởi động `charon` + nạp config, **không** chạy `initiate` hay `ping` (dùng cho EXP-5B đo thời gian handshake sạch dưới `tc netem`).

### 4.3. Cô lập 2 tiến trình `charon` & NAT mode
- Bind-mount `/run/vpnlab-<gw>` vào `/run` bên trong `ip netns exec <gw>` trước khi `exec "$CHARON"`.
- Tự động chuyển AppArmor profile của `charon` và `swanctl` sang `complain` nếu `aa-complain` tồn tại.
- Chờ tối đa `10s` (`50 × 0.2s`) cho socket `unix:///run/vpnlab-<gw>/charon.vici` xuất hiện; nếu fail thì in 30 dòng cuối `logs/charon-<gw>.log` và thoát lỗi.
- **Trong NAT mode:**
  - `gwA`: `local_addrs = 192.168.100.2`, `remote_addrs = 198.51.100.1`.
  - `gwB`: `local_addrs = 198.51.100.1`, `remote_addrs = %any` (chấp nhận kết nối từ IP sau NAT `203.0.113.1`).
  - strongSwan tự bật NAT-T (RFC 3948) khi `NAT_DETECTION_SOURCE_IP` không khớp.

### 4.4. `31_ipsec_down.sh`
- Giết `charon` qua file PID `/run/vpnlab-{gwA,gwB}/charon.pid` (fallback `pkill` trong namespace).
- Flush sạch `ip xfrm state`, `ip xfrm policy`, và `ip route flush table 220` trên cả `gwA` và `gwB`.
