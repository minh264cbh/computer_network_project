#!/usr/bin/env bash
# EXP-6 (Bonus): Seamless Roaming Test — changing gwA WAN IP mid-stream (203.0.113.1 -> 203.0.113.2)
# Compares WireGuard automatic endpoint roaming vs IPsec without MOBIKE (--no-mobike)
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root
require_cmds ip ping wg swanctl python3

ensure_dirs
REPORT="$RES_DIR/roaming_report.txt"
: > "$REPORT"

switch_gwa_ip() {
  local old_ip=$1 new_ip=$2
  ip -n gwA addr del "$old_ip/24" dev gA-wan 2>/dev/null || true
  ip -n gwA addr add "$new_ip/24" dev gA-wan
  ip -n gwA route replace default via "$INET_A"
}

run_roam_probe() {
  local label=$1
  local logf="$LOG_DIR/roam_${label}_ping.log"
  : > "$logf"

  # 40 pings at 0.2s interval (~8 seconds total); switch WAN IP at t = 2s
  ip netns exec hostA ping -i 0.2 -c 40 -W 1 "$HOSTB_IP" > "$logf" 2>&1 &
  local ppid=$!
  sleep 2
  echo "  [$label] Switching gwA WAN IP: $GWA_WAN_CORE -> $GWA_WAN_ALT ..."
  switch_gwa_ip "$GWA_WAN_CORE" "$GWA_WAN_ALT"
  wait "$ppid" || true

  local summary
  summary="$(tail -n 3 "$logf")"
  echo "  [$label] Result: $(printf '%s' "$summary" | tr '\n' ' ')"

  {
    echo "======================================================================"
    echo "[EXP-6] ROAMING TEST: $label"
    echo "======================================================================"
    echo "IP change at t=2s: $GWA_WAN_CORE -> $GWA_WAN_ALT (40 pings @ 0.2s)"
    echo "--- Ping summary ---"
    printf '%s\n' "$summary"
    if [ "$label" = "wg" ]; then
      echo "--- gwB wg show (check updated endpoint = ${GWA_WAN_ALT}:51820) ---"
      ip netns exec gwB wg show
    else
      echo "--- gwB swanctl --list-sas (still bound to old IP ${GWA_WAN_CORE}) ---"
      swan gwB --list-sas || true
    fi
    echo ""
  } >> "$REPORT"
}

echo "=== [EXP-6] Roaming Test: WireGuard ==="
"$SCRIPT_DIR/00_setup.sh" --core >/dev/null
"$SCRIPT_DIR/20_wg_up.sh" >/dev/null
run_roam_probe wg
"$SCRIPT_DIR/21_wg_down.sh" >/dev/null

echo "=== [EXP-6] Roaming Test: IPsec (--no-mobike) ==="
"$SCRIPT_DIR/00_setup.sh" --core >/dev/null
"$SCRIPT_DIR/30_ipsec_up.sh" --profile esp-aes --no-mobike >/dev/null
run_roam_probe ipsec_no_mobike
"$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null

# Restore clean Core topology
"$SCRIPT_DIR/00_setup.sh" --core >/dev/null
echo "Saved roaming report: $REPORT"
