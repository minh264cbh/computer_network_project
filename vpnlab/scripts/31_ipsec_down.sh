#!/usr/bin/env bash
# Tear down IPsec strongSwan daemons and flush kernel XFRM state/policy
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root

for gw in gwA gwB; do
  pidf="$RUN_BASE-$gw/charon.pid"
  if [ -f "$pidf" ]; then
    kill "$(cat "$pidf")" 2>/dev/null || true
  fi
done
sleep 0.8

for gw in gwA gwB; do
  if ns_exists "$gw"; then
    # Fallback kill any lingering charon in namespace
    for p in $(ip netns pids "$gw" 2>/dev/null || true); do
      if [ -r "/proc/$p/comm" ] && grep -qx "charon" "/proc/$p/comm" 2>/dev/null; then
        kill -9 "$p" 2>/dev/null || true
      fi
    done
    ip -n "$gw" xfrm state flush  2>/dev/null || true
    ip -n "$gw" xfrm policy flush 2>/dev/null || true
    ip -n "$gw" route flush table 220 2>/dev/null || true
  fi
  rm -f "$RUN_BASE-$gw"/charon.* 2>/dev/null || true
done
echo "IPsec OFF"
