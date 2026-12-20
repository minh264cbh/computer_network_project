#!/usr/bin/env bash
# =====================================================================
#  lab.sh – Lab VPN: WireGuard & IPsec (strongSwan) trên Linux namespaces
#
#  Cách dùng:   sudo bash lab.sh <lệnh>
#  Xem các lệnh: bash lab.sh help
#
#  Mạng được dựng:
#    hostA --- gwA ===== inet (Internet giả) ===== gwB --- hostB
#   10.1.0.2  10.1.0.1 | 203.0.113.1     198.51.100.1 | 10.2.0.1  10.2.0.2
# =====================================================================
set -uo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
DATA="$DIR/lab-data"                 # khoá, cấu hình, file bắt gói, kết quả
NAMESPACES="hostA gwA inet gwB hostB"

HOSTA=10.1.0.2   GWA_LAN=10.1.0.1   LAN_A=10.1.0.0/24
HOSTB=10.2.0.2   GWB_LAN=10.2.0.1   LAN_B=10.2.0.0/24
GWA_WAN=203.0.113.1    INET_A=203.0.113.254
GWB_WAN=198.51.100.1   INET_B=198.51.100.254

# ---------------------------------------------------------------- tiện ích
say()  { echo -e "\n\033[1;36m==> $*\033[0m"; }
ok()   { echo -e "\033[1;32m[OK]\033[0m $*"; }
warn() { echo -e "\033[1;33m[!]\033[0m $*"; }
fail() { echo -e "\033[1;31m[LỖI]\033[0m $*" >&2; exit 1; }
need_root() { [ "$(id -u)" -eq 0 ] || fail "Hãy chạy bằng sudo:  sudo bash lab.sh ${1:-}"; }
run()  { local ns=$1; shift; ip netns exec "$ns" "$@"; }     # chạy lệnh "trong máy" ns
pause(){ echo; read -rp $'\033[1;35m>>> '"$*"$' [Enter]\033[0m ' _; }
need_tool() {   # need_tool <lệnh> <gói apt>
  command -v "$1" >/dev/null 2>&1 || fail "Thiếu lệnh '$1'. Cài bằng:  sudo apt install -y $2"; }
lab_exists() { ip netns list 2>/dev/null | grep -qw gwA || fail "Chưa dựng mạng. Chạy: sudo bash lab.sh setup"; }

# =============================================================== 1. SETUP
cmd_setup() {
  cmd_clean >/dev/null 2>&1
  mkdir -p "$DATA"

  # Báo trước nếu thiếu công cụ (không dừng, chỉ nhắc)
  local miss=""
  for t in "tcpdump:tcpdump" "iperf3:iperf3" "wg:wireguard-tools" \
           "swanctl:strongswan-swanctl" "ping:iputils-ping"; do
    command -v "${t%%:*}" >/dev/null 2>&1 || miss="$miss ${t#*:}"
  done
  [ -z "$miss" ] || warn "Còn thiếu gói:$miss  -> cài: sudo apt install -y$miss"

  say "Tạo 5 'máy' (network namespace): $NAMESPACES"
  for ns in $NAMESPACES; do
    ip netns add "$ns"
    ip -n "$ns" link set lo up
    run "$ns" sysctl -qw net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1 \
                         net.ipv4.conf.all.rp_filter=0   net.ipv4.conf.default.rp_filter=0
  done

  say "Nối dây cáp ảo (veth) giữa các máy"
  ip link add a-eth0 netns hostA type veth peer name a-lan netns gwA    # hostA <-> gwA
  ip link add a-wan  netns gwA   type veth peer name i-a   netns inet   # gwA   <-> Internet
  ip link add b-wan  netns gwB   type veth peer name i-b   netns inet   # gwB   <-> Internet
  ip link add b-eth0 netns hostB type veth peer name b-lan netns gwB    # hostB <-> gwB

  say "Gán địa chỉ IP"
  setip() { ip -n "$1" addr add "$3" dev "$2"; ip -n "$1" link set "$2" up; }
  setip hostA a-eth0 $HOSTA/24
  setip gwA   a-lan  $GWA_LAN/24
  setip gwA   a-wan  $GWA_WAN/24
  setip inet  i-a    $INET_A/24
  setip inet  i-b    $INET_B/24
  setip gwB   b-wan  $GWB_WAN/24
  setip gwB   b-lan  $GWB_LAN/24
  setip hostB b-eth0 $HOSTB/24

  say "Định tuyến"
  ip -n hostA route add default via $GWA_LAN
  ip -n hostB route add default via $GWB_LAN
  ip -n gwA   route add default via $INET_A
  ip -n gwB   route add default via $INET_B
  for ns in gwA inet gwB; do run $ns sysctl -qw net.ipv4.ip_forward=1; done

  say "Kiểm tra"
  if run gwA ping -c1 -W1 $GWB_WAN >/dev/null; then ok "gwA -> gwB qua Internet (IP public): THÔNG"
  else fail "gwA không ping được gwB"; fi
  if run hostA ping -c1 -W1 $HOSTB >/dev/null; then warn "hostA ping được hostB – không đúng mong đợi"
  else ok "hostA -> hostB: KHÔNG THÔNG (đúng: Internet không biết đường tới mạng riêng 10.x)"; fi
}

# ======================================================= 2. KHÔNG VPN (plain)
cmd_plain() {
  lab_exists
  case "${1:-}" in
    on)  ip -n inet route replace $LAN_A via $GWA_WAN
         ip -n inet route replace $LAN_B via $GWB_WAN
         ok "Chế độ KHÔNG VPN: Internet chuyển thẳng gói 10.x (không mã hoá)";;
    off) ip -n inet route del $LAN_A 2>/dev/null
         ip -n inet route del $LAN_B 2>/dev/null
         ok "Đã tắt chế độ không VPN";;
    *)   fail "Cách dùng: sudo bash lab.sh plain on|off";;
  esac
}

# ============================================================ 3. WIREGUARD
wg_conf() {  # <gw> <peer> <ip_public_peer> <lan_peer>
  (umask 077; cat > "$DATA/wg/$1.conf" <<EOF
[Interface]
PrivateKey = $(cat "$DATA/wg/$1.key")
ListenPort = 51820

[Peer]
PublicKey  = $(cat "$DATA/wg/$2.pub")
Endpoint   = $3:51820
AllowedIPs = $4
EOF
  )
}
wg_iface() { # <gw> <lan_peer>
  ip -n "$1" link add wg0 type wireguard          # tạo card mạng ảo wg0
  run "$1" wg setconf wg0 "$DATA/wg/$1.conf"      # nạp khoá + peer
  ip -n "$1" link set wg0 up
  ip -n "$1" route add "$2" dev wg0               # "gói đi LAN bên kia thì đi qua wg0"
}
cmd_wg_up() {
  lab_exists
  need_tool wg wireguard-tools
  cmd_ipsec_down >/dev/null 2>&1; cmd_wg_down >/dev/null 2>&1; cmd_plain off >/dev/null
  mkdir -p "$DATA/wg"

  say "1) Tạo cặp khoá (private/public) cho mỗi gateway"
  for gw in gwA gwB; do
    [ -s "$DATA/wg/$gw.key" ] || (umask 077; wg genkey 2>/dev/null > "$DATA/wg/$gw.key")
    wg pubkey < "$DATA/wg/$gw.key" > "$DATA/wg/$gw.pub"
    echo "   Public key của $gw: $(cat "$DATA/wg/$gw.pub")"
  done

  say "2) Viết file cấu hình (mỗi bên ~7 dòng)"
  wg_conf gwA gwB $GWB_WAN $LAN_B
  wg_conf gwB gwA $GWA_WAN $LAN_A
  echo "   $DATA/wg/gwA.conf"; echo "   $DATA/wg/gwB.conf"

  say "3) Tạo card mạng wg0 trên gwA và gwB, thêm route"
  wg_iface gwA $LAN_B
  wg_iface gwB $LAN_A

  say "4) Thử: hostA ping hostB qua tunnel"
  if run hostA ping -c 3 -W 2 $HOSTB; then ok "WireGuard HOẠT ĐỘNG"; else fail "Ping không qua được tunnel"; fi
  echo; run gwA wg show
}
cmd_wg_down() {
  for gw in gwA gwB; do ip -n $gw link del wg0 2>/dev/null; done
  ok "Đã tắt WireGuard"
}

# ========================================================= 4. IPSEC (strongSwan)
find_charon() {
  for c in /usr/lib/ipsec/charon /usr/libexec/ipsec/charon; do [ -x "$c" ] && { echo "$c"; return 0; }; done
  fail "Không tìm thấy charon. Cài: sudo apt install strongswan strongswan-swanctl"
}
# swanctl in ra nhiều dòng nhiễu vô hại (plugin không có, thư mục chứng chỉ trống) -> lọc bỏ
swan() {
  local gw=$1; shift
  swanctl "$@" --uri "unix:///run/vpnlab-$gw/charon.vici" 2>&1 \
    | grep -Ev "^plugin '.*' failed to load|^opening directory '.*' failed"
  return "${PIPESTATUS[0]}"
}

swan_conf() { # <gw> <ip_minh> <ip_peer> <id_minh> <id_peer> <lan_minh> <lan_peer>
  (umask 077; cat > "$DATA/ipsec/$1/swanctl.conf" <<EOF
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
    secret = "$(cat "$DATA/ipsec/psk")"
  }
}
EOF
  )
}

# Mỗi gateway cần 1 tiến trình strongSwan (charon) riêng. Để 2 charon không giành nhau
# file /run/charon.pid, mỗi charon được cho một thư mục /run riêng (/run/vpnlab-gwX).
start_charon() { # <gw> <charon_path>
  local gw=$1 charon=$2 rundir="/run/vpnlab-$1"
  mkdir -p "$rundir"; rm -f "$rundir"/charon.*
  cat > "$DATA/ipsec/$gw/strongswan.conf" <<EOF
charon {
  load_modular = yes
  plugins {
    include /etc/strongswan.d/charon/*.conf
  }
  filelog {
    lablog {
      path = $DATA/ipsec/$gw/charon.log
      time_format = %T
      append = no
      default = 1
      ike = 2
      flush_line = yes
    }
  }
}
EOF
  STRONGSWAN_CONF="$DATA/ipsec/$gw/strongswan.conf" \
    setsid ip netns exec "$gw" sh -c "mount --bind '$rundir' /run && exec '$charon'" \
    >"$DATA/ipsec/$gw/charon.out" 2>&1 </dev/null &
  for _ in $(seq 50); do [ -S "$rundir/charon.vici" ] && return 0; sleep 0.2; done
  fail "charon của $gw không chạy. Xem: $DATA/ipsec/$gw/charon.out và charon.log"
}

cmd_ipsec_up() {
  lab_exists
  need_tool swanctl "strongswan strongswan-swanctl"
  cmd_wg_down >/dev/null 2>&1; cmd_ipsec_down >/dev/null 2>&1; cmd_plain off >/dev/null
  local charon; charon=$(find_charon) || exit 1
  # AppArmor của Ubuntu chặn charon đọc file ngoài /etc -> chuyển sang chế độ chỉ cảnh báo
  if command -v aa-complain >/dev/null; then
    aa-complain "$charon" >/dev/null 2>&1; aa-complain /usr/sbin/swanctl >/dev/null 2>&1
  fi
  mkdir -p "$DATA/ipsec/gwA" "$DATA/ipsec/gwB"
  [ -s "$DATA/ipsec/psk" ] || (umask 077; head -c 24 /dev/urandom | base64 > "$DATA/ipsec/psk")

  say "1) Viết file cấu hình swanctl.conf (mỗi bên ~35 dòng)"
  swan_conf gwA $GWA_WAN $GWB_WAN gwA.lab gwB.lab $LAN_A $LAN_B
  swan_conf gwB $GWB_WAN $GWA_WAN gwB.lab gwA.lab $LAN_B $LAN_A
  echo "   $DATA/ipsec/gwA/swanctl.conf"; echo "   $DATA/ipsec/gwB/swanctl.conf"

  say "2) Chạy strongSwan (charon) cho gwA và gwB"
  start_charon gwA "$charon"; start_charon gwB "$charon"; ok "2 tiến trình charon đang chạy"

  say "3) Nạp cấu hình vào charon"
  swan gwA --load-all --file "$DATA/ipsec/gwA/swanctl.conf" || fail "gwA nạp cấu hình lỗi"
  swan gwB --load-all --file "$DATA/ipsec/gwB/swanctl.conf" || fail "gwB nạp cấu hình lỗi"

  say "4) gwA bắt tay IKEv2 với gwB (tạo IKE SA + CHILD SA)"
  swan gwA --initiate --child lan-to-lan || fail "Bắt tay thất bại. Xem $DATA/ipsec/gwA/charon.log"

  say "5) Thử: hostA ping hostB qua tunnel"
  if run hostA ping -c 3 -W 2 $HOSTB; then ok "IPsec HOẠT ĐỘNG"; else fail "Ping không qua được tunnel"; fi
  echo; swan gwA --list-sas
}
cmd_ipsec_down() {
  for gw in gwA gwB; do
    [ -f /run/vpnlab-$gw/charon.pid ] && kill "$(cat /run/vpnlab-$gw/charon.pid)" 2>/dev/null
  done
  sleep 1
  for gw in gwA gwB; do
    ip -n $gw xfrm state flush 2>/dev/null; ip -n $gw xfrm policy flush 2>/dev/null
    ip -n $gw route flush table 220 2>/dev/null
  done
  ok "Đã tắt IPsec"
}

# ===================================================== 5. BẮT GÓI TRƯỚC / SAU TUNNEL
summary() { # in bảng: nguồn > đích, giao thức, độ dài gói IP
  printf "   %-36s %-8s %s\n" "Nguon > Dich" "Proto" "Do dai goi IP (byte)"
  tcpdump -n -v -r "$1" 2>/dev/null | awk '
    / IP \(/ {
      match($0, /proto [A-Za-z0-9]+/); proto = substr($0, RSTART+6, RLENGTH-6)
      match($0, /length [0-9]+\)/);    len   = substr($0, RSTART+7, RLENGTH-8)
      if ((getline nxt) > 0) { split(nxt, a, " "); sub(/:$/, "", a[3])
        printf "   %-36s %-8s %s\n", a[1] " > " a[3], proto, len }
    }'
}
cmd_watch() {
  lab_exists
  local name=${1:-test}
  local fin="$DATA/capture/${name}_truoc-tunnel.pcap" fout="$DATA/capture/${name}_sau-tunnel.pcap"
  mkdir -p "$DATA/capture"
  # Gọi thẳng "ip netns exec" (không qua hàm run) để $! đúng là PID của tcpdump.
  # -c 100: tự dừng sau 100 gói, phòng trường hợp không kill được.
  ip netns exec gwA  tcpdump -Z root -n -U -c 100 -i a-lan -w "$fin"  icmp    >/dev/null 2>&1 &
  local p1=$!
  ip netns exec inet tcpdump -Z root -n -U -c 100 -i i-a   -w "$fout" not arp >/dev/null 2>&1 &
  local p2=$!
  sleep 1
  echo "   hostA ping hostB: 2 gói nhỏ (-s 56) và 2 gói lớn (-s 996)..."
  run hostA ping -c 2 -W 2 -s 56  $HOSTB >/dev/null
  run hostA ping -c 2 -W 2 -s 996 $HOSTB >/dev/null
  sleep 1; kill $p1 $p2 2>/dev/null; wait $p1 $p2 2>/dev/null
  pkill -f "tcpdump .*$DATA/capture/" 2>/dev/null   # chắc chắn không còn tcpdump nào sót
  chmod a+r "$fin" "$fout" 2>/dev/null

  say "[$name] TRƯỚC tunnel: gói gốc trong LAN A (bắt tại gwA, cổng a-lan)"
  summary "$fin"
  say "[$name] SAU tunnel: gói thực sự chạy trên Internet (bắt tại inet, cổng i-a)"
  summary "$fout"
  echo; echo "   File pcap để mở bằng Wireshark:"; echo "   $fin"; echo "   $fout"
}

# ======================================================== 6. ĐO TỐC ĐỘ (iperf3)
cmd_bench() {
  lab_exists
  need_tool iperf3 iperf3
  local name=${1:-test} total=0 n=0 r
  for p in $(ip netns pids hostB); do kill "$p" 2>/dev/null; done
  run hostB iperf3 -s -D; sleep 1
  say "[$name] Đo tốc độ hostA -> hostB: 3 lần x 10 giây"
  for i in 1 2 3; do
    r=$(run hostA iperf3 -c $HOSTB -t 10 -f m 2>/dev/null | awk '/receiver/ {print $(NF-2)}')
    if [ -z "$r" ]; then warn "Lần $i đo lỗi (tunnel/chế độ plain có đang bật không?)"; continue; fi
    echo "   Lần $i: $r Mbit/s"
    total=$(awk -v t="$total" -v r="$r" 'BEGIN{print t+r}'); n=$((n+1))
  done
  [ "$n" -gt 0 ] || fail "Cả 3 lần đều lỗi -> không ghi kết quả. Kiểm tra: sudo bash lab.sh status"
  local avg rtt
  avg=$(awk -v t="$total" -v n="$n" 'BEGIN{printf "%.0f", t/n}')
  rtt=$(run hostA ping -c 5 -q $HOSTB | awk -F/ '/rtt/ {print $5}')
  ok "[$name] Trung bình: $avg Mbit/s | RTT: ${rtt:-?} ms"
  echo "$name | $avg Mbit/s | RTT ${rtt:-?} ms | $(date '+%F %T')" >> "$DATA/ket-qua.txt"
  echo "   (đã ghi vào $DATA/ket-qua.txt)"
}

# ================================================= 7. SO SÁNH ĐỘ PHỨC TẠP CẤU HÌNH
cmd_configs() {
  local wgf="$DATA/wg/gwA.conf" ipf="$DATA/ipsec/gwA/swanctl.conf"
  [ -f "$wgf" ] && [ -f "$ipf" ] || fail "Cần chạy wg-up và ipsec-up ít nhất 1 lần trước"
  say "Cấu hình WireGuard của gwA  ($(grep -cvE '^\s*$' "$wgf") dòng)"
  sed 's/\(PrivateKey *= *\).*/\1<bí mật>/' "$wgf"
  say "Cấu hình IPsec (strongSwan) của gwA  ($(grep -cvE '^\s*$' "$ipf") dòng)"
  sed 's/\(secret *= *\).*/\1<bí mật>/' "$ipf"
}

# ================================================================ 8. TRẠNG THÁI
cmd_status() {
  lab_exists
  say "Namespaces"; ip netns list
  if ip -n gwA link show wg0 >/dev/null 2>&1; then say "WireGuard trên gwA"; run gwA wg show; fi
  if [ -S /run/vpnlab-gwA/charon.vici ]; then
    say "IPsec trên gwA (SA do IKE tạo)"; swan gwA --list-sas
    say "SPD – policy trong kernel (ip xfrm policy)"; ip -n gwA xfrm policy
    say "SAD – SA trong kernel (ip xfrm state)";     ip -n gwA xfrm state
  fi
}

# ================================================================= 9. DỌN DẸP
cmd_clean() {
  for ns in $NAMESPACES; do
    for p in $(ip netns pids "$ns" 2>/dev/null); do kill "$p" 2>/dev/null; done
  done
  sleep 1
  for ns in $NAMESPACES; do ip netns del "$ns" 2>/dev/null; done
  rm -rf /run/vpnlab-gwA /run/vpnlab-gwB
  ok "Đã xoá toàn bộ mạng lab (khoá & kết quả trong $DATA vẫn giữ)"
}

# ============================================== 10. CHẠY TẤT CẢ / DEMO THUYẾT TRÌNH
cmd_all() {
  cmd_setup
  cmd_plain on;  cmd_watch khong-vpn; cmd_bench khong-vpn; cmd_plain off
  cmd_wg_up;     cmd_watch wireguard; cmd_bench wireguard
  cmd_ipsec_up;  cmd_watch ipsec;     cmd_bench ipsec
  cmd_configs
  say "KẾT QUẢ TỐC ĐỘ"; cat "$DATA/ket-qua.txt"
}
cmd_demo() {
  pause "B1. Dựng 2 mạng LAN + Internet giả lập";        cmd_setup
  pause "B2. Không VPN: kẻ nghe lén trên Internet thấy gì?"; cmd_plain on; cmd_watch khong-vpn; cmd_plain off
  pause "B3. Bật WireGuard";                              cmd_wg_up
  pause "B4. Bây giờ trên Internet thấy gì?";             cmd_watch wireguard
  pause "B5. Bật IPsec (strongSwan)";                     cmd_ipsec_up
  pause "B6. Bây giờ trên Internet thấy gì?";             cmd_watch ipsec
  pause "B7. Kết quả đo tốc độ (đã đo trước)"
  [ -f "$DATA/ket-qua.txt" ] && cat "$DATA/ket-qua.txt" || warn "Chưa có kết quả. Chạy 'all' trước buổi thuyết trình."
}

usage() {
  cat <<'EOF'
Cách dùng:  sudo bash lab.sh <lệnh>

  setup            Dựng mạng: hostA - gwA - inet(Internet) - gwB - hostB
  plain on|off     Bật/tắt chế độ KHÔNG VPN (để so sánh)
  wg-up | wg-down  Bật/tắt tunnel WireGuard
  ipsec-up | ipsec-down   Bật/tắt tunnel IPsec (strongSwan, IKEv2, ESP)
  watch <tên>      Bắt gói TRƯỚC và SAU tunnel, in độ dài gói (tính overhead)
  bench <tên>      Đo tốc độ bằng iperf3 (3 lần, lấy trung bình)
  configs          So sánh file cấu hình WireGuard và IPsec
  status           Xem trạng thái tunnel (wg show, SA, xfrm)
  clean            Xoá toàn bộ mạng lab
  all              Chạy TẤT CẢ các bước trên một lượt và in kết quả
  demo             Chạy từng bước, bấm Enter để qua bước (dùng khi thuyết trình)
EOF
}

case "${1:-help}" in
  setup)      need_root setup;      cmd_setup ;;
  plain)      need_root plain;      cmd_plain "${2:-}" ;;
  wg-up)      need_root wg-up;      cmd_wg_up ;;
  wg-down)    need_root wg-down;    cmd_wg_down ;;
  ipsec-up)   need_root ipsec-up;   cmd_ipsec_up ;;
  ipsec-down) need_root ipsec-down; cmd_ipsec_down ;;
  watch)      need_root watch;      cmd_watch "${2:-test}" ;;
  bench)      need_root bench;      cmd_bench "${2:-test}" ;;
  configs)    need_root configs;    cmd_configs ;;
  status)     need_root status;     cmd_status ;;
  clean)      need_root clean;      cmd_clean ;;
  all)        need_root all;        cmd_all ;;
  demo)       need_root demo;       cmd_demo ;;
  *)          usage ;;
esac
