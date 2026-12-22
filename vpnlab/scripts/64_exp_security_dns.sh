#!/usr/bin/env bash
# EXP-7: Practical Security Mechanics & DNS Leak (Lec. 9 UDP 53)
#   7A: Stealth / Port-Scan resistance (WG UDP 51820 = 0 replies vs IPsec IKEv2 UDP 500)
#   7B: Live Rekey / PFS (swanctl --rekey rotates SPI without dropping connectivity)
#   7C: Anti-Spoofing ACL (AllowedIPs & SPD drop spoofed source IP 10.99.0.2)
#   7D: DNS Leak (UDP 53) — Split-Tunnel plaintext leak on inet vs Tunnelled DNS (0 leak)
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root
require_cmds ip iptables tcpdump tshark ping wg swanctl python3

ensure_dirs
REPORT="$RES_DIR/security_dns_report.txt"
CSV="$RES_DIR/security_dns.csv"
: > "$REPORT"
echo "test_name,vpn,expected,observed,pass" > "$CSV"

cleanup_sec_dns() {
  if ns_exists hostA; then
    ip -n hostA addr del 10.99.0.2/24 dev hA-eth0 2>/dev/null || true
  fi
  if ns_exists gwA; then
    ip netns exec gwA iptables -t nat -D POSTROUTING -o gA-wan -j MASQUERADE 2>/dev/null || true
  fi
  if ns_exists hostB; then
    for p in $(ip netns pids hostB 2>/dev/null || true); do
      if [ -r "/proc/$p/cmdline" ] && tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null | grep -q "dns_responder_lab"; then
        kill "$p" 2>/dev/null || true
      fi
    done
  fi
}
trap cleanup_sec_dns EXIT

"$SCRIPT_DIR/00_setup.sh" --core >/dev/null

# ------------------------------------------------------------------
# 7A: Stealth / Active Port-Scan Probe (inet -> gwB)
# ------------------------------------------------------------------
echo "=== [EXP-7A] Stealth / Port-Scan Resistance ==="
"$SCRIPT_DIR/20_wg_up.sh" >/dev/null
cap_start inet i-b "$CAP_DIR/sec_wg_stealth.pcap" "udp port 51820"
ip netns exec inet python3 - "$GWB_WAN" <<'PYEOF'
import os, socket, sys, time
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(0.5)
for _ in range(3):
    s.sendto(b"\x01\x00\x00\x00" + os.urandom(144), (sys.argv[1], 51820))
    time.sleep(0.15)
s.close()
PYEOF
cap_stop
WG_REPLIES="$(tshark -r "$CAP_DIR/sec_wg_stealth.pcap" -Y "ip.src == $GWB_WAN && udp.srcport == 51820" 2>/dev/null | wc -l | tr -d ' ')"
WG_STEALTH_PASS="no"; [ "$WG_REPLIES" -eq 0 ] && WG_STEALTH_PASS="yes"
echo "7A_stealth_scan,wg,0_replies,${WG_REPLIES}_replies,$WG_STEALTH_PASS" >> "$CSV"
echo "  [WG   UDP 51820] Unauthenticated probe replies from gwB = $WG_REPLIES (expected 0)"

# 7C (WG half) — Anti-Spoofing ACL test while WG is UP
echo "=== [EXP-7C-WG] Anti-Spoofing ACL (WireGuard AllowedIPs) ==="
ip -n hostA addr add 10.99.0.2/24 dev hA-eth0
if ip netns exec hostA ping -c 2 -W 1 -I 10.99.0.2 "$HOSTB_IP" >/dev/null 2>&1; then
  WG_SPOOF_BLOCKED="no"
else
  WG_SPOOF_BLOCKED="yes"
fi
ip -n hostA addr del 10.99.0.2/24 dev hA-eth0
echo "7C_antispoof_acl,wg,blocked,blocked_${WG_SPOOF_BLOCKED},$WG_SPOOF_BLOCKED" >> "$CSV"
echo "  [WG   Anti-Spoof] Spoofed 10.99.0.2 blocked = $WG_SPOOF_BLOCKED"

# ------------------------------------------------------------------
# 7D: DNS Leak (Lec. 9 — UDP Port 53) while WG is UP
# ------------------------------------------------------------------
echo "=== [EXP-7D] DNS Leak Check (Split-Tunnel vs. Tunnelled DNS, UDP 53) ==="
# Helper python snippet to send a valid RFC 1035 DNS A query for vpnlab.hust.test
send_dns_query() {
  local target_ip=$1
  ip netns exec hostA python3 - "$target_ip" <<'PYEOF'
import socket, struct, sys
txid = 0x1234
flags = 0x0100  # Standard query, RD=1
header = struct.pack("!HHHHHH", txid, flags, 1, 0, 0, 0)
qname = b"".join(bytes([len(p)]) + p.encode() for p in "vpnlab.hust.test".split(".")) + b"\x00"
query = header + qname + struct.pack("!HH", 1, 1)  # QTYPE=A, QCLASS=IN
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(0.5)
for _ in range(3):
    s.sendto(query, (sys.argv[1], 53))
s.close()
PYEOF
}

# 7D-1: Split-Tunnel DNS Leak (hostA queries external DNS 203.0.113.254:53 outside tunnel)
ip netns exec gwA iptables -t nat -A POSTROUTING -o gA-wan -j MASQUERADE
cap_start inet i-a "$CAP_DIR/sec_dns_leak.pcap" "udp port 53"
send_dns_query "$INET_A"
cap_stop
ip netns exec gwA iptables -t nat -D POSTROUTING -o gA-wan -j MASQUERADE 2>/dev/null || true

DNS_LEAK_CNT="$(tshark -r "$CAP_DIR/sec_dns_leak.pcap" -Y "dns" 2>/dev/null | wc -l | tr -d ' ')"
DNS_LEAK_OK="no"; [ "$DNS_LEAK_CNT" -gt 0 ] && DNS_LEAK_OK="yes"
echo "7D_dns_split_leak,wg-split,gt_0_leaks,${DNS_LEAK_CNT}_leaks,$DNS_LEAK_OK" >> "$CSV"
echo "  [DNS Split-Tunnel] Plaintext DNS queries visible on inet = $DNS_LEAK_CNT (expected > 0)"

# 7D-2: Tunnelled DNS (hostA queries internal DNS 10.2.0.2:53 inside WG tunnel)
ip netns exec hostB python3 -c '
import socket
# dns_responder_lab
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("0.0.0.0", 53))
s.settimeout(8)
try:
    for _ in range(10):
        data, addr = s.recvfrom(512)
        # echo minimal DNS response header (QR=1)
        resp = data[:2] + b"\x81\x80" + data[4:]
        s.sendto(resp, addr)
except Exception:
    pass
' >/dev/null 2>&1 &
sleep 0.5

cap_start inet i-a "$CAP_DIR/sec_dns_tunnel.pcap" "udp port 53 or udp port 51820"
send_dns_query "$HOSTB_IP"
cap_stop

DNS_TUN_LEAKS="$(tshark -r "$CAP_DIR/sec_dns_tunnel.pcap" -Y "dns" 2>/dev/null | wc -l | tr -d ' ')"
DNS_TUN_OK="no"; [ "$DNS_TUN_LEAKS" -eq 0 ] && DNS_TUN_OK="yes"
echo "7D_dns_tunnelled,wg-tunnel,0_leaks,${DNS_TUN_LEAKS}_leaks,$DNS_TUN_OK" >> "$CSV"
echo "  [DNS Over Tunnel ] Plaintext DNS queries visible on inet = $DNS_TUN_LEAKS (expected 0)"

"$SCRIPT_DIR/21_wg_down.sh" >/dev/null

# ------------------------------------------------------------------
# IPsec tests: 7A (IKEv2 probe), 7B (Live Rekey/PFS), 7C (SPD Anti-Spoof)
# ------------------------------------------------------------------
"$SCRIPT_DIR/30_ipsec_up.sh" --profile esp-aes >/dev/null

echo "=== [EXP-7A-IPsec] IKEv2 UDP 500 Active Probe ==="
cap_start inet i-b "$CAP_DIR/sec_ipsec_probe.pcap" "udp port 500"
ip netns exec inet python3 - "$GWB_WAN" <<'PYEOF'
import os, socket, struct, sys, time
# Minimal IKEv2 IKE_SA_INIT header (28 bytes) + empty/malformed SA payload to elicit IKEv2 Notify response
spi_i = os.urandom(8)
spi_r = b"\x00" * 8
# NextPayload=33(SA), Version=0x20(IKEv2), Exchange=34(IKE_SA_INIT), Flags=0x08(Initiator), MsgID=0, Length=36
hdr = spi_i + spi_r + struct.pack("!BBBBII", 33, 0x20, 34, 0x08, 0, 36)
bad_sa = struct.pack("!BBH", 0, 0, 8) + b"\x00\x00\x00\x00"
pkt = hdr + bad_sa
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(0.5)
for _ in range(2):
    s.sendto(pkt, (sys.argv[1], 500))
    time.sleep(0.2)
s.close()
PYEOF
cap_stop
IPSEC_REPLIES="$(tshark -r "$CAP_DIR/sec_ipsec_probe.pcap" -Y "ip.src == $GWB_WAN && udp.srcport == 500" 2>/dev/null | wc -l | tr -d ' ')"
IPSEC_PROBE_PASS="no"; [ "$IPSEC_REPLIES" -gt 0 ] && IPSEC_PROBE_PASS="yes"
echo "7A_stealth_scan,ipsec,gt_0_replies,${IPSEC_REPLIES}_replies,$IPSEC_PROBE_PASS" >> "$CSV"
echo "  [IPsec UDP 500  ] Unauthenticated probe replies from gwB = $IPSEC_REPLIES (expected > 0: non-stealth)"

echo "=== [EXP-7B] IPsec Live Rekey (PFS SPI rotation) ==="
SPI_BEFORE="$(ip -n gwA xfrm state | awk '/spi /{print $4}' | tr '\n' ' ' | xargs || true)"
swan gwA --rekey --child lan-to-lan >/dev/null
sleep 0.5
SPI_AFTER="$(ip -n gwA xfrm state | awk '/spi /{print $4}' | tr '\n' ' ' | xargs || true)"
REKEY_PING="no"
if ip netns exec hostA ping -c 3 -W 2 "$HOSTB_IP" >/dev/null 2>&1; then
  REKEY_PING="yes"
fi
REKEY_PASS="no"
if [ "$SPI_BEFORE" != "$SPI_AFTER" ] && [ "$REKEY_PING" = "yes" ]; then
  REKEY_PASS="yes"
fi
echo "7B_live_rekey_pfs,ipsec,spi_rotated_ping_ok,ping_${REKEY_PING},$REKEY_PASS" >> "$CSV"
echo "  [IPsec Rekey] SPI before=[$SPI_BEFORE] -> after=[$SPI_AFTER] | ping=$REKEY_PING"

echo "=== [EXP-7C-IPsec] Anti-Spoofing ACL (IPsec SPD Traffic Selector) ==="
ip -n hostA addr add 10.99.0.2/24 dev hA-eth0
if ip netns exec hostA ping -c 2 -W 1 -I 10.99.0.2 "$HOSTB_IP" >/dev/null 2>&1; then
  IPSEC_SPOOF_BLOCKED="no"
else
  IPSEC_SPOOF_BLOCKED="yes"
fi
ip -n hostA addr del 10.99.0.2/24 dev hA-eth0
echo "7C_antispoof_acl,ipsec,blocked,blocked_${IPSEC_SPOOF_BLOCKED},$IPSEC_SPOOF_BLOCKED" >> "$CSV"
echo "  [IPsec Anti-Spoof] Spoofed 10.99.0.2 blocked = $IPSEC_SPOOF_BLOCKED"

"$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null

{
  echo "======================================================================"
  echo "[EXP-7] PRACTICAL SECURITY MECHANICS & DNS LEAK REPORT"
  echo "======================================================================"
  echo "7A) Stealth / Port Scan:"
  echo "    - WireGuard (UDP 51820): $WG_REPLIES replies (expected 0 -> silent/stealth)"
  echo "    - IPsec IKEv2 (UDP 500): $IPSEC_REPLIES replies (expected > 0 -> responds to probes)"
  echo ""
  echo "7B) Live Rekey / PFS (IPsec swanctl --rekey):"
  echo "    - SPI before : $SPI_BEFORE"
  echo "    - SPI after  : $SPI_AFTER"
  echo "    - Connectivity after rekey: $REKEY_PING"
  echo ""
  echo "7C) Anti-Spoofing ACL (Spoofed source IP 10.99.0.2 -> 10.2.0.2):"
  echo "    - WireGuard AllowedIPs blocked : $WG_SPOOF_BLOCKED"
  echo "    - IPsec SPD Selector blocked   : $IPSEC_SPOOF_BLOCKED"
  echo ""
  echo "7D) DNS Leak (Lec. 9 — UDP Port 53 query for vpnlab.hust.test):"
  echo "    - Split-Tunnel (query to inet 203.0.113.254:53): $DNS_LEAK_CNT plaintext DNS packets on inet"
  echo "    - Tunnelled DNS (query to hostB 10.2.0.2:53)   : $DNS_TUN_LEAKS plaintext DNS packets on inet"
} > "$REPORT"

cat "$REPORT"
echo "Saved: $CSV and $REPORT"
