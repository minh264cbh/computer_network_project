#!/usr/bin/env bash
# Toggle plaintext routing on 'inet' for Baseline comparison (Core topology only)
# Usage: sudo ./10_baseline.sh on|off
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root

ACTION="${1:-}"
case "$ACTION" in
  on)
    if [ "$(get_topo_mode)" != "core" ]; then
      echo "[ERROR] Baseline plaintext routing only applies to --core topology." >&2
      exit 1
    fi
    "$SCRIPT_DIR/21_wg_down.sh"    >/dev/null 2>&1 || true
    "$SCRIPT_DIR/31_ipsec_down.sh" >/dev/null 2>&1 || true
    ip -n inet route replace "$LAN_A" via "$GWA_WAN_CORE"
    ip -n inet route replace "$LAN_B" via "$GWB_WAN"
    echo "Baseline ON (plaintext routing via inet)"
    ;;
  off)
    if ns_exists inet; then
      ip -n inet route del "$LAN_A" 2>/dev/null || true
      ip -n inet route del "$LAN_B" 2>/dev/null || true
    fi
    echo "Baseline OFF"
    ;;
  *)
    echo "Usage: sudo $0 on|off" >&2
    exit 1
    ;;
esac
