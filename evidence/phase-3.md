# Evidence — Phase 3: Network Upgrades (EXP-3 NAT, EXP-4 MTU/MSS, EXP-5 WAN, EXP-6 Roaming, EXP-7 Sec/DNS)

- **Date:** 2026-12-20
- **FRs:** `FR-05`, `FR-06`, `FR-07` (5B/5C), `FR-08`, `FR-11`
- **Deliverables:**
  - `vpnlab/scripts/60_exp_nat.sh` (6-ns NAT: 3A WG, 3B IPsec NAT-T UDP 4500 `+8B`, 3C IPsec AH fail + `conntrack -L`)
  - `vpnlab/scripts/61_exp_mtu.sh` (4A DF-bit sweep + ICMP Type 3 Code 4; 4B MTU Black Hole & `TCPMSS --clamp-mss-to-pmtu`)
  - `vpnlab/scripts/62_exp_wan.sh` (5B Handshake 1-RTT vs 2-RTT at RTT 40ms; 5C WAN 100 Mbps Goodput at `0%` & `0.5%` loss)
  - `vpnlab/scripts/63_exp_roaming.sh` (EXP-6 Bonus: WAN IP change `203.0.113.1 → .2`, WG auto-roam vs IPsec `--no-mobike`)
  - `vpnlab/scripts/64_exp_security_dns.sh` (EXP-7: Stealth scan `51820` vs `500`, Live Rekey SPI rotation, Anti-Spoof `10.99.0.2`, DNS Leak UDP 53)

## Gate Results
| Gate | Status | Details |
| :--- | :---: | :--- |
| `NG1` (LF & `bash -n`) | **PASS** | 0 CRLF bytes; all 5 Phase 3 `.sh` scripts passed `bash -n` |
| `NG2` (`shellcheck`) | `Chưa chạy` | `shellcheck` chưa cài trên Windows host |
| `NG5` (Ubuntu VM Network Upgrades Verify) | `Chưa chạy` | Cần Ubuntu VM (Phase 5) |
