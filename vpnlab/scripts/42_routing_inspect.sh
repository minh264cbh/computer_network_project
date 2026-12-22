#!/usr/bin/env bash
# EXP-2: Routing, Forwarding, ARP (NOARP vs L2), XFRM SPD/SAD & Config Complexity inspection
# Usage:
#   sudo ./42_routing_inspect.sh all     (brings up WG then IPsec automatically)
#   sudo ./42_routing_inspect.sh wg      (inspects currently active WireGuard)
#   sudo ./42_routing_inspect.sh ipsec   (inspects currently active IPsec)
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root
require_cmds ip wg swanctl

TARGET="${1:-all}"
ensure_dirs

REPORT="$RES_DIR/routing_comparison.txt"
CSV="$RES_DIR/config_complexity.csv"

ensure_csv_header() {
  if [ ! -f "$CSV" ]; then
    echo "vpn,gateway,config_file,effective_lines,total_lines,runtime_daemons,kernel_objects" > "$CSV"
  fi
}

upsert_csv_row() {
  local vpn=$1 gw=$2 cfg=$3 eff=$4 tot=$5 daemons=$6 objs=$7
  ensure_csv_header
  local tmp="$CSV.tmp"
  grep -v "^${vpn},${gw}," "$CSV" > "$tmp" || true
  echo "${vpn},${gw},${cfg},${eff},${tot},${daemons},${objs}" >> "$tmp"
  mv "$tmp" "$CSV"
}

inspect_wg() {
  ip netns exec hostA ping -c 2 -W 1 "$HOSTB_IP" >/dev/null 2>&1 || true
  local cfg="$CONF_DIR/wg/gwA/wg0.conf"
  local eff=0 tot=0
  if [ -f "$cfg" ]; then
    eff=$(grep -cvE '^\s*(#|$)' "$cfg" || true)
    tot=$(wc -l < "$cfg" | tr -d ' ')
  fi
  upsert_csv_row "wg" "gwA" "wg0.conf" "$eff" "$tot" "0" "wg0 interface (POINTOPOINT NOARP) + main route"

  {
    echo "======================================================================"
    echo "[EXP-2] WIREGUARD — ROUTE-BASED L3 VPN (gwA)"
    echo "======================================================================"
    echo "--- 1. hostA ARP / Neighbor Table (resolves gateway MAC only) ---"
    ip -n hostA neigh
    echo ""
    echo "--- 2. gwA Virtual Interface wg0 (note: POINTOPOINT,NOARP, MTU 1420) ---"
    ip -n gwA link show wg0
    echo ""
    echo "--- 3. gwA Main Forwarding Table (ip route) ---"
    ip -n gwA route
    echo ""
    echo "--- 4. Forwarding Lookup for hostB (ip route get $HOSTB_IP) ---"
    ip -n gwA route get "$HOSTB_IP"
    echo ""
    echo "--- 5. WireGuard Cryptokey Routing (wg show) ---"
    ip netns exec gwA wg show
    echo ""
    echo "--- 6. Config Complexity: $cfg (effective=$eff lines, total=$tot lines) ---"
    echo ""
  } >> "$REPORT"
}

inspect_ipsec() {
  ip netns exec hostA ping -c 2 -W 1 "$HOSTB_IP" >/dev/null 2>&1 || true
  local cfg="$CONF_DIR/ipsec/gwA/swanctl.conf"
  local eff=0 tot=0
  if [ -f "$cfg" ]; then
    eff=$(grep -cvE '^\s*(#|$)' "$cfg" || true)
    tot=$(wc -l < "$cfg" | tr -d ' ')
  fi
  upsert_csv_row "ipsec" "gwA" "swanctl.conf" "$eff" "$tot" "1 (charon)" "XFRM SPD policies + 2 XFRM SAD states + route table 220"

  {
    echo "======================================================================"
    echo "[EXP-2] IPSEC (STRONGSWAN + XFRM) — POLICY-BASED L3 VPN (gwA)"
    echo "======================================================================"
    echo "--- 1. hostA ARP / Neighbor Table ---"
    ip -n hostA neigh
    echo ""
    echo "--- 2. gwA Main Forwarding Table (no virtual tunnel interface) ---"
    ip -n gwA route
    echo ""
    echo "--- 3. gwA strongSwan Route Table 220 ---"
    ip -n gwA route show table 220 || true
    echo ""
    echo "--- 4. Forwarding Lookup for hostB (ip route get $HOSTB_IP) ---"
    ip -n gwA route get "$HOSTB_IP"
    echo ""
    echo "--- 5. XFRM Security Policy Database — SPD (ip xfrm policy) ---"
    ip -n gwA xfrm policy
    echo ""
    echo "--- 6. XFRM Security Association Database — SAD (ip xfrm state) ---"
    ip -n gwA xfrm state
    echo ""
    echo "--- 7. strongSwan Active SAs (swanctl --list-sas) ---"
    swan gwA --list-sas
    echo ""
    echo "--- 8. Config Complexity: $cfg (effective=$eff lines, total=$tot lines) ---"
    echo ""
  } >> "$REPORT"
}

case "$TARGET" in
  all)
    : > "$REPORT"
    "$SCRIPT_DIR/20_wg_up.sh" >/dev/null
    inspect_wg
    "$SCRIPT_DIR/21_wg_down.sh" >/dev/null
    "$SCRIPT_DIR/30_ipsec_up.sh" >/dev/null
    inspect_ipsec
    "$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null
    ;;
  wg)
    [ -f "$REPORT" ] || : > "$REPORT"
    inspect_wg
    ;;
  ipsec)
    [ -f "$REPORT" ] || : > "$REPORT"
    inspect_ipsec
    ;;
  *)
    echo "Usage: sudo $0 [all|wg|ipsec]" >&2
    exit 1
    ;;
esac

echo "Saved routing report: $REPORT"
echo "Saved config complexity CSV: $CSV"
