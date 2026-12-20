#!/usr/bin/env bash
# =====================================================================
#  lab_toi_gian.sh – BẢN TỐI GIẢN của lab VPN (để ĐỌC HIỂU và chiếu slide)
#
#  Chỉ giữ các lệnh cốt lõi: không kiểm tra lỗi, không in màu.
#  Bản đầy đủ, an toàn hơn để chạy thật là lab.sh.
#
#  Cách dùng (mỗi thí nghiệm bắt đầu bằng "setup" để mạng sạch):
#    sudo bash lab_toi_gian.sh setup              # dựng mạng
#    sudo bash lab_toi_gian.sh plain | wg | ipsec # chọn 1 trong 3 cách nối 2 LAN
#    sudo bash lab_toi_gian.sh watch              # xem gói trước/sau tunnel
#    sudo bash lab_toi_gian.sh bench              # đo tốc độ
#    sudo bash lab_toi_gian.sh clean              # xoá hết
#
#  Sơ đồ mạng:
#    hostA ---- gwA ======= inet (Internet) ======= gwB ---- hostB
#   10.1.0.2  10.1.0.1 | 203.0.113.1       198.51.100.1 | 10.2.0.1  10.2.0.2
#    (LAN A, IP riêng)     (IP public)       (IP public)     (LAN B, IP riêng)
# =====================================================================

# Thư mục lưu khoá, file cấu hình, file bắt gói: ./lab-min (cạnh file script)
D="$(dirname "$(realpath "$0")")/lab-min"
mkdir -p "$D"

# run <máy> <lệnh...> : chạy một lệnh BÊN TRONG "máy" (namespace) đó
# Ví dụ: run hostA ping 10.2.0.2  =  "đứng ở hostA gõ ping 10.2.0.2"
run() { ip netns exec "$@"; }

# dat_ip <máy> <card mạng> <IP/mask> : gán IP cho card rồi bật card lên
dat_ip() { ip -n "$1" addr add "$3" dev "$2"; ip -n "$1" link set "$2" up; }


# =====================================================================
# 1. SETUP – dựng 2 mạng LAN nối qua 1 "Internet" giả
# =====================================================================
do_setup() {
  do_clean 2>/dev/null                       # xoá lab cũ (nếu có) để làm lại từ đầu

  # 1a. Tạo 5 "máy". Mỗi namespace có card mạng, IP, bảng định tuyến riêng
  #     -> giống 5 máy tính độc lập, dù chỉ chạy trên 1 Ubuntu.
  for n in hostA gwA inet gwB hostB; do
    ip netns add $n                          # tạo máy
    ip -n $n link set lo up                  # bật card loopback (127.0.0.1)
    run $n sysctl -qw net.ipv4.conf.all.rp_filter=0   # tắt lọc chống giả mạo IP (tránh chặn nhầm gói từ tunnel)
  done

  # 1b. Nối dây. "veth" = sợi cáp ảo có 2 đầu, gói vào đầu này ra đầu kia.
  #     Đọc: tạo cáp, đầu <tên1> cắm vào <máy1>, đầu <tên2> cắm vào <máy2>
  ip link add a-eth0 netns hostA type veth peer name a-lan netns gwA   # hostA <-> gwA
  ip link add a-wan  netns gwA   type veth peer name i-a   netns inet  # gwA   <-> Internet
  ip link add b-wan  netns gwB   type veth peer name i-b   netns inet  # gwB   <-> Internet
  ip link add b-eth0 netns hostB type veth peer name b-lan netns gwB   # hostB <-> gwB

  # 1c. Gán IP cho từng đầu cáp (/24 = subnet mask 255.255.255.0)
  dat_ip hostA a-eth0 10.1.0.2/24            # LAN A (IP riêng)
  dat_ip gwA   a-lan  10.1.0.1/24
  dat_ip gwA   a-wan  203.0.113.1/24         # phía Internet của gwA (IP public)
  dat_ip inet  i-a    203.0.113.254/24
  dat_ip inet  i-b    198.51.100.254/24
  dat_ip gwB   b-wan  198.51.100.1/24        # phía Internet của gwB (IP public)
  dat_ip gwB   b-lan  10.2.0.1/24
  dat_ip hostB b-eth0 10.2.0.2/24            # LAN B (IP riêng)

  # 1d. Định tuyến. "default via X" = default gateway: không biết gửi đâu thì gửi cho X
  ip -n hostA route add default via 10.1.0.1         # hostA -> gwA
  ip -n hostB route add default via 10.2.0.1         # hostB -> gwB
  ip -n gwA   route add default via 203.0.113.254    # gwA   -> Internet
  ip -n gwB   route add default via 198.51.100.254   # gwB   -> Internet

  # 1e. Biến gwA, inet, gwB thành ROUTER: cho phép chuyển tiếp gói của người khác
  for n in gwA inet gwB; do run $n sysctl -qw net.ipv4.ip_forward=1; done

  # Lưu ý: inet KHÔNG có route tới 10.x (giống Internet thật không biết mạng riêng)
  echo "== gwA ping gwB (IP public)  -> phải THÔNG:"
  run gwA ping -c 1 198.51.100.1
  echo "== hostA ping hostB (IP riêng) -> phải KHÔNG thông (cần VPN):"
  run hostA ping -c 1 -W 1 10.2.0.2
}


# =====================================================================
# 2. KHÔNG VPN – để so sánh: dạy Internet đường tới 10.x, gói đi thẳng, không mã hoá
# =====================================================================
do_plain() {
  ip -n inet route add 10.1.0.0/24 via 203.0.113.1    # gói tới LAN A -> đưa cho gwA
  ip -n inet route add 10.2.0.0/24 via 198.51.100.1   # gói tới LAN B -> đưa cho gwB
  run hostA ping -c 3 10.2.0.2
}


# =====================================================================
# 3. WIREGUARD
# =====================================================================
do_wg() {
  # 3a. Mỗi gateway tự sinh 1 cặp khoá. Private giữ bí mật, public đưa cho bên kia.
  for gw in gwA gwB; do
    wg genkey 2>/dev/null > "$D/$gw.key"               # private key (ngẫu nhiên)
    wg pubkey < "$D/$gw.key" > "$D/$gw.pub"            # public key (tính từ private key)
  done

  # 3b. gwA: tạo card mạng ảo wg0 và khai báo "bên kia là ai"
  ip -n gwA link add wg0 type wireguard                # card mạng loại WireGuard (chạy trong kernel)
  run gwA wg set wg0 \
      private-key "$D/gwA.key" listen-port 51820 \
      peer "$(cat "$D/gwB.pub")" \
      endpoint 198.51.100.1:51820 \
      allowed-ips 10.2.0.0/24
  #   private-key : khoá bí mật của gwA
  #   listen-port : gwA nhận gói WireGuard ở cổng UDP 51820
  #   peer        : public key của gwB ("số điện thoại" của gwB)
  #   endpoint    : gwB ở đâu trên Internet
  #   allowed-ips : mạng nằm sau gwB. Gửi: gói tới 10.2.0.x thì mã hoá cho gwB.
  #                 Nhận: gói từ gwB mà IP nguồn ngoài 10.2.0.0/24 thì vứt (cryptokey routing)
  ip -n gwA link set wg0 up                            # bật card
  ip -n gwA route add 10.2.0.0/24 dev wg0              # gói tới LAN B -> đi vào wg0 để được mã hoá

  # 3c. gwB: y hệt, chỉ đổi vai (khoá của gwB, peer là gwA, mạng sau gwA là 10.1.0.0/24)
  ip -n gwB link add wg0 type wireguard
  run gwB wg set wg0 \
      private-key "$D/gwB.key" listen-port 51820 \
      peer "$(cat "$D/gwA.pub")" \
      endpoint 203.0.113.1:51820 \
      allowed-ips 10.1.0.0/24
  ip -n gwB link set wg0 up
  ip -n gwB route add 10.1.0.0/24 dev wg0

  # 3d. Thử. Gói ping đầu tiên tự kích hoạt bắt tay (handshake), không cần lệnh "kết nối".
  run hostA ping -c 3 10.2.0.2
  run gwA wg show                                      # xem "latest handshake", số byte đã gửi/nhận
}


# =====================================================================
# 4. IPSEC (strongSwan)
#   - charon : chương trình nói chuyện IKEv2 với bên kia (thoả thuận thuật toán, sinh khoá)
#   - kernel : nhận khoá từ charon, mã hoá ESP từng gói
#   - swanctl: công cụ ra lệnh cho charon
# =====================================================================

# ipsec_conf <file> <IP mình> <IP bên kia> <LAN mình> <LAN bên kia> <ID mình> <ID bên kia>
# Sinh file swanctl.conf. Mỗi $1..$7 được thay bằng tham số tương ứng.
ipsec_conf() {
cat > "$1" <<EOF
connections {
  # Kết nối IKE (tạo ra IKE SA), IKEv2, giữa 2 IP public
  site-to-site {
    version = 2
    local_addrs  = $2
    remote_addrs = $3
    # Thuật toán cho IKE: mã hoá AES-GCM 128, sinh khoá SHA-256, Diffie-Hellman ECP-256
    proposals = aes128gcm16-prfsha256-ecp256
    # Mình xác thực bằng mật khẩu chung (PSK), xưng tên là $6
    local {
      auth = psk
      id = $6
    }
    # Bên kia cũng dùng PSK và phải xưng đúng tên $7
    remote {
      auth = psk
      id = $7
    }
    children {
      # CHILD SA: dùng cho ESP, mã hoá dữ liệu thật
      lan-to-lan {
        # tunnel mode: bọc nguyên gói IP gốc vào gói IP mới
        mode = tunnel
        # Traffic selector: gói từ LAN mình tới LAN bên kia thì phải mã hoá
        local_ts  = $4
        remote_ts = $5
        # Thuật toán cho ESP
        esp_proposals = aes128gcm16-ecp256
      }
    }
  }
}
secrets {
  # Mật khẩu chung giữa gwA.lab và gwB.lab (thực tế phải dùng chuỗi ngẫu nhiên dài)
  ike-1 {
    id-1 = gwA.lab
    id-2 = gwB.lab
    secret = "matkhau-lab-123"
  }
}
EOF
}

do_ipsec() {
  # 4a. AppArmor (bảo vệ của Ubuntu) chặn strongSwan đọc file ngoài /etc -> chỉ cho cảnh báo
  aa-complain /usr/lib/ipsec/charon /usr/sbin/swanctl >/dev/null 2>&1

  # 4b. Chạy 1 charon cho mỗi gateway, BÊN TRONG namespace của gateway đó.
  #     charon luôn ghi file vào /run (charon.pid, charon.vici). 2 charon trên cùng máy sẽ giành nhau,
  #     nên mỗi charon được "tráo" /run thành thư mục riêng: /run/vpnlab-gwA, /run/vpnlab-gwB.
  for gw in gwA gwB; do
    mkdir -p /run/vpnlab-$gw
    setsid ip netns exec $gw sh -c "mount --bind /run/vpnlab-$gw /run; exec /usr/lib/ipsec/charon" \
      >/dev/null 2>&1 &                    # setsid ... & : chạy nền, tách khỏi terminal
  done
  sleep 3                                  # chờ 2 charon khởi động xong

  # 4c. Viết file cấu hình cho 2 bên (đối xứng: đổi chỗ "mình" và "bên kia")
  ipsec_conf "$D/gwA.conf" 203.0.113.1  198.51.100.1 10.1.0.0/24 10.2.0.0/24 gwA.lab gwB.lab
  ipsec_conf "$D/gwB.conf" 198.51.100.1 203.0.113.1  10.2.0.0/24 10.1.0.0/24 gwB.lab gwA.lab

  # 4d. Nạp cấu hình vào đúng charon của từng bên (--uri chỉ tới file vici của charon đó)
  swanctl --load-all --file "$D/gwA.conf" --uri unix:///run/vpnlab-gwA/charon.vici 2>/dev/null
  swanctl --load-all --file "$D/gwB.conf" --uri unix:///run/vpnlab-gwB/charon.vici 2>/dev/null

  # 4e. gwA chủ động bắt tay IKEv2 với gwB: 4 gói
  #     IKE_SA_INIT (2 gói): chọn thuật toán + trao đổi Diffie-Hellman -> có khoá chung
  #     IKE_AUTH    (2 gói): xác thực bằng PSK + tạo CHILD SA cho ESP
  swanctl --initiate --child lan-to-lan --uri unix:///run/vpnlab-gwA/charon.vici 2>/dev/null

  # 4f. Thử, và xem SA đã tạo (SPI, thuật toán, số gói đã mã hoá)
  run hostA ping -c 3 10.2.0.2
  swanctl --list-sas --uri unix:///run/vpnlab-gwA/charon.vici 2>/dev/null
}


# =====================================================================
# 5. WATCH – bắt gói TRƯỚC và SAU tunnel để thấy gói bị bọc thế nào
# =====================================================================
do_watch() {
  # 2 "máy nghe lén" chạy nền, mỗi cái tự tắt sau 6 giây (timeout 6):
  #   TRƯỚC tunnel: cổng a-lan của gwA (phía LAN, gói còn nguyên bản), chỉ lấy gói ping (icmp)
  #   SAU tunnel  : cổng i-a của Internet (gói đang chạy trên Internet), lấy mọi gói IPv4 (ip)
  #   -w file: ghi ra file .pcap (mở được bằng Wireshark);  -Z root: cho phép ghi file
  run gwA  timeout 6 tcpdump -Z root -n -i a-lan -w "$D/truoc.pcap" icmp 2>/dev/null &
  run inet timeout 6 tcpdump -Z root -n -i i-a   -w "$D/sau.pcap"   ip   2>/dev/null &
  sleep 1                                              # chờ tcpdump sẵn sàng

  # Gói nhỏ: 56 byte dữ liệu + 8 ICMP + 20 IP = 84 byte.  Gói lớn: 996 + 8 + 20 = 1024 byte
  run hostA ping -c 2 -s 56  10.2.0.2 >/dev/null
  run hostA ping -c 2 -s 996 10.2.0.2 >/dev/null
  wait                                                 # chờ 2 tcpdump tự tắt

  # Đọc lại 2 file. Mỗi gói in 2 dòng:
  #   dòng 1: "... proto XXX ..., length N)"  -> XXX = giao thức, N = độ dài cả gói IP
  #   dòng 2: "nguồn > đích"
  echo "======== TRƯỚC tunnel (trong LAN A) ========"
  tcpdump -n -v -r "$D/truoc.pcap" 2>/dev/null
  echo "======== SAU tunnel (trên Internet) ========"
  tcpdump -n -v -r "$D/sau.pcap"   2>/dev/null
}


# =====================================================================
# 6. BENCH – đo tốc độ bằng iperf3
# =====================================================================
do_bench() {
  run hostB iperf3 -s -D                               # hostB làm server, chạy nền (-D)
  sleep 1
  run hostA iperf3 -c 10.2.0.2 -t 10 | tail -4         # hostA làm client, gửi TCP 10 giây
  #   Xem dòng "receiver": số Mbits/sec bên nhận thực sự nhận được
  pkill iperf3                                         # tắt server
}


# =====================================================================
# 7. CLEAN – xoá hết: tắt mọi chương trình trong 5 máy rồi xoá máy (cáp veth mất theo)
# =====================================================================
do_clean() {
  for n in hostA gwA inet gwB hostB; do
    kill $(ip netns pids $n) 2>/dev/null               # tắt charon, iperf3... đang chạy trong máy n
    ip netns del $n 2>/dev/null
  done
  rm -rf /run/vpnlab-gwA /run/vpnlab-gwB
}


# =====================================================================
# Đọc lệnh bạn gõ ($1) và gọi đúng hàm
# =====================================================================
case "$1" in
  setup) do_setup ;;
  plain) do_plain ;;
  wg)    do_wg ;;
  ipsec) do_ipsec ;;
  watch) do_watch ;;
  bench) do_bench ;;
  clean) do_clean ;;
  *)     echo "Dùng: sudo bash $0 setup|plain|wg|ipsec|watch|bench|clean" ;;
esac
