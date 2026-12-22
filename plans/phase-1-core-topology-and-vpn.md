# Phase 1: Core Topology (5-ns & 6-ns NAT) & VPN Tunnels

- **Prerequisite:** `Phase 0` (Spec & Harness Bootstrap) được người dùng phê duyệt.
- **Specs cần đọc:** [`docs/specs/01-topology-and-core-vpn.md`](../docs/specs/01-topology-and-core-vpn.md)
- **FR bao phủ:** `FR-01`, `FR-02`

## Atomic Steps
1. **P1.1 — `vpnlab/scripts/common.sh`:**
   - Khai báo toàn bộ hằng số đường dẫn, địa chỉ IP (Core + NAT), `STATE_FILE`, hàm `need_root`, `require_cmds`, `get_topo_mode`, `cap_start`, `cap_stop`, `swan`, `clear_wan_qdisc`.
2. **P1.2 — `00_setup.sh`, `10_baseline.sh`, `99_cleanup.sh`:**
   - `00_setup.sh` hỗ trợ `--core` (mặc định, 5 namespaces) và `--nat` (6 namespaces với `natA` chạy `iptables MASQUERADE`), kèm self-check ping cuối script.
   - `10_baseline.sh on|off` kiểm tra đang ở Core mode, thêm/xoá route `10.1.0.0/24` & `10.2.0.0/24` trên `inet`.
   - `99_cleanup.sh` dọn toàn bộ tiến trình con, 6 namespace và `/run/vpnlab*`.
3. **P1.3 — WireGuard (`20_wg_up.sh`, `21_wg_down.sh`):**
   - Hỗ trợ tự nhận diện `core` vs `nat` từ `$STATE_FILE`: ở `nat` mode đặt `PersistentKeepalive = 25` trên `gwA` và bỏ `Endpoint` trên `gwB`.
   - Hỗ trợ cờ `--no-init-ping` (phục vụ đo handshake sạch ở EXP-5B).
4. **P1.4 — IPsec strongSwan (`30_ipsec_up.sh`, `31_ipsec_down.sh`):**
   - Hỗ trợ `--profile <esp-aes|esp-chacha20|ah>`, `--no-mobike`, `--no-init-ping`.
   - Cách ly 2 tiến trình `charon` bằng bind-mount `/run/vpnlab-<gw>` lên `/run` + AppArmor complain fallback + tự nhận diện `nat` mode (`remote_addrs = %any` trên `gwB`).

## Kết Quả Để Review & Gates
- Chạy `NG1` (0 CRLF + `bash -n`) và `NG2` (`shellcheck` nếu có).
- Ghi kết quả vào `evidence/phase-1.md` (`NG1/NG2 PASS`, `NG4 Chưa chạy — chờ Phase 5 VM`) và cập nhật `CURRENT.md`.
