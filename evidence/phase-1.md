# Evidence — Phase 1: Core Topology (5-ns & 6-ns NAT) & VPN Tunnels

- **Date:** 2026-12-20
- **FRs:** `FR-01`, `FR-02`
- **Deliverables:**
  - `vpnlab/scripts/common.sh`
  - `vpnlab/scripts/00_setup.sh` (`--core` 5-ns & `--nat` 6-ns with `natA` `MASQUERADE`)
  - `vpnlab/scripts/10_baseline.sh`
  - `vpnlab/scripts/20_wg_up.sh`, `vpnlab/scripts/21_wg_down.sh`
  - `vpnlab/scripts/30_ipsec_up.sh` (`--profile esp-aes|esp-chacha20|ah`, `--no-mobike`, `--no-init-ping`), `vpnlab/scripts/31_ipsec_down.sh`
  - `vpnlab/scripts/99_cleanup.sh`

## Gate Results
| Gate | Status | Details |
| :--- | :---: | :--- |
| `NG1` (LF & `bash -n`) | **PASS** | 0 CRLF bytes; all 8 Phase 1 `.sh` scripts passed `bash -n` via Git Bash |
| `NG2` (`shellcheck`) | `Chưa chạy` | `shellcheck` chưa cài trên Windows host (chạy bổ sung trên Ubuntu VM ở Phase 5) |
| `NG4` (Ubuntu VM Core Verify) | `Chưa chạy` | Cần Ubuntu VM có Linux namespaces, WireGuard, strongSwan (Phase 5) |
