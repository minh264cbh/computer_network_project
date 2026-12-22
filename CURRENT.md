# VPN Lab (WireGuard vs. IPsec) — Current State Snapshot

- **Workspace:** `d:\2026.1\Computer_Networks\network project`
- **Current Phase:** **Phase 5 COMPLETE — Real VM Data & 4 Charts Ready for Presentation Slides**
- **Gate Status:**
  - `NG1`–`NG3`: **PASS** (LF, `bash -n`, `py_compile`, 7/7 unit tests)
  - `NG4`–`NG6`: **PASS** on Ubuntu 26.04 VM (`run_all.sh --with-bonus`, 4 PNG charts @ 180 DPI, 0 namespaces after cleanup)
- **Key Verified Results (`vpnlab/results/summary.md`):**
  - `EXP-1`: 0B overhead error (`+72/+60B` WG, `+56B` IPsec), 0 ICMP leaks
  - `EXP-3`: WG NAT `ping 4/4` (`rtt 1.87 ms`, `+60B`, `nat_wg.pcap` 7.2 KB, `conntrack [ASSURED]`), IPsec NAT-T UDP 4500 (`+64B`), IPsec AH fail
  - `EXP-4`: PMTUD ICMP `MTU 1420`, Black Hole `0.00 Mbps` → MSS Clamp (`1460→1380`) → `655.28 Mbps`
  - `EXP-5`: Handshake `42.46 ms` (1-RTT) vs `94.74 ms` (2-RTT); WAN 100Mbps `93.1 / 88.3 / 88.6 Mbps`
  - `EXP-6 & 7`: Roaming `2.5%` vs `75%` loss; Stealth `0` vs `2` replies; Live Rekey SPI rotated; DNS leak `3` vs `0`

## Next Action
1. Thiết kế & biên soạn **Slide thuyết trình** sử dụng số liệu thật trong `vpnlab/results/summary.md`, 4 biểu đồ PNG và ảnh Wireshark từ `vpnlab/captures/*.pcap`.
