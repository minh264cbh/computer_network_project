#!/usr/bin/env bash
# Tear down WireGuard tunnel on gwA and gwB
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root

for gw in gwA gwB; do
  if ns_exists "$gw"; then
    ip netns exec "$gw" wg-quick down "$CONF_DIR/wg/$gw/wg0.conf" >/dev/null 2>&1 \
      || ip -n "$gw" link del wg0 2>/dev/null || true
  fi
done
echo "WireGuard OFF"
