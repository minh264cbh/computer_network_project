#!/usr/bin/env bash
# EXP-1: Capture inner (gA-lan) and outer (gA-wan) packets simultaneously across 3 ICMP payload sizes
# Usage: sudo ./40_capture.sh <baseline|wg|ipsec>
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root
require_cmds ip tcpdump ping

NAME="${1:-}"
case "$NAME" in
  baseline|wg|ipsec) ;;
  *)
    echo "Usage: sudo $0 <baseline|wg|ipsec>" >&2
    exit 1
    ;;
esac

ensure_dirs
# Inner: LAN side of gwA (plaintext before tunnel)
# Outer: Internet router 'inet' interface i-a (true wire view; avoids Linux XFRM
#        re-injecting decrypted inbound packets onto gwA's gA-wan AF_PACKET tap)
cap_start gwA  gA-lan "$CAP_DIR/${NAME}_inner.pcap" icmp
cap_start inet i-a    "$CAP_DIR/${NAME}_outer.pcap" not arp

for s in 56 500 996; do
  echo "== [$NAME] ping -c 3 -s $s (inner ip.len = $((s + 28)) bytes)"
  ip netns exec hostA ping -c 3 -W 2 -s "$s" "$HOSTB_IP" >/dev/null
done

cap_stop
echo "Saved: $CAP_DIR/${NAME}_inner.pcap and $CAP_DIR/${NAME}_outer.pcap"
