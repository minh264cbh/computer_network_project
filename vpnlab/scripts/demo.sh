#!/usr/bin/env bash
# Interactive Presentation Demo Script (5-7 minutes)
# Tip: Run `sudo ./run_all.sh` beforehand so summary tables & charts are ready for Step 6.
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root

pause() {
  echo
  echo "----------------------------------------------------------------------"
  read -rp ">>> $*  [Press Enter]" _
}

wan_watch() {
  timeout 6 ip netns exec inet tcpdump -nl -i i-a -c 4 2>/dev/null &
  local tp=$!
  sleep 0.5
  ip netns exec hostA ping -c 2 -W 1 "$HOSTB_IP" >/dev/null || true
  wait "$tp" 2>/dev/null || true
}

pause "B1 (45s). Setup 2 Site LANs + Simulated Internet (5 namespaces)"
"$SCRIPT_DIR/00_setup.sh" --core

pause "B2 (45s). Baseline (NO VPN): What does an eavesdropper on 'inet' see?"
"$SCRIPT_DIR/10_baseline.sh" on
wan_watch
"$SCRIPT_DIR/10_baseline.sh" off

pause "B3 (75s). WireGuard: Route-based L3 (wg0 POINTOPOINT,NOARP) + UDP 51820 on 'inet'"
"$SCRIPT_DIR/20_wg_up.sh"
echo "--- gwA Forwarding Table (ip route) ---"
ip -n gwA route
echo "--- gwA wg0 Link (NOARP, MTU 1420) ---"
ip -n gwA link show wg0
echo "--- Packets on Internet (inet i-a) ---"
wan_watch

pause "B4 (45s). Live PMTUD Proof on WireGuard: ping -M do -s 1472 (1500B > 1420B MTU)"
ip -n hostA route flush cache 2>/dev/null || true
ip netns exec hostA ping -c 2 -W 1 -M do -s 1472 "$HOSTB_IP" || true
"$SCRIPT_DIR/21_wg_down.sh"

pause "B5 (75s). IPsec (IKEv2 + ESP Tunnel AES-GCM): Policy-based XFRM SPD/SAD + ESP proto 50"
"$SCRIPT_DIR/30_ipsec_up.sh" --profile esp-aes
echo "--- Packets on Internet (inet i-a) ---"
wan_watch
"$SCRIPT_DIR/31_ipsec_down.sh"

pause "B6 (60s). Pre-computed Benchmarks & Network Upgrade Highlights (Overhead, NAT-T, WAN, Security)"
if [ -f "$RES_DIR/summary.md" ]; then
  cat "$RES_DIR/summary.md"
else
  echo "(summary.md not found yet — run 'sudo ./run_all.sh' before presenting)"
fi

pause "Done! Clean up namespaces?"
"$SCRIPT_DIR/99_cleanup.sh"
