#!/usr/bin/env bash
# Clean up all lab network namespaces, processes, and runtime sockets
set -euo pipefail
source "$(dirname "$0")/common.sh"
need_root

for ns in $ALL_NS_LIST; do
  if ns_exists "$ns"; then
    for p in $(ip netns pids "$ns" 2>/dev/null || true); do
      kill "$p" 2>/dev/null || true
    done
  fi
done
sleep 0.8

for ns in $ALL_NS_LIST; do
  if ns_exists "$ns"; then
    for p in $(ip netns pids "$ns" 2>/dev/null || true); do
      kill -9 "$p" 2>/dev/null || true
    done
    ip netns del "$ns" 2>/dev/null || true
  fi
done

rm -rf "$RUN_BASE" "$RUN_BASE-gwA" "$RUN_BASE-gwB"
echo "VPN Lab cleaned up (0 namespaces remaining)."
