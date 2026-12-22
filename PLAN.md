# VPN Lab (WireGuard vs. IPsec) — Master Execution Plan (`PLAN.md`)

> Kế hoạch phân rã theo **Strict Spec-Driven Development (5 Phase)**, có đồ thị phụ thuộc (DAG) rõ ràng, kế hoạch nguyên tử (`plans/phase-X.md`), và cổng kiểm chứng **Hard Harness (`NG1..NG6`)** bắt buộc trước khi sang Phase kế tiếp.

---

## 1. Dependency Graph (DAG)

```mermaid
flowchart TD
    P0["Phase 0: Spec & Harness Bootstrap (DONE)"] --> P1["Phase 1: Core Topology (5-ns & 6-ns NAT) & VPN Tunnels"]
    P1 --> P2["Phase 2: EXP-1 (Encap/Overhead), EXP-2 (Routing) & Raw Bench"]
    P1 --> P3["Phase 3: Network Upgrades — EXP-3 (NAT), EXP-4 (MTU/MSS), EXP-5 (WAN), EXP-6 (Roaming)"]
    P2 --> P4["Phase 4: Reporting/Charts (70_report.py), Unit Tests, Orchestrator, Demo & Theory Doc"]
    P3 --> P4
    P4 --> P5["Phase 5: Ubuntu VM Verification, Evidence Collection & Slide Handoff"]
```

> **Lưu ý song song:** Sau khi `Phase 1` xong nền tảng (`common.sh`, `00_setup.sh`, `20/21_wg`, `30/31_ipsec`), `Phase 2` và `Phase 3` có thể implement độc lập.

---

## 2. Tổng Quan Các Phase

| Phase | Plan chi tiết | FR bao phủ | Deliverables chính | Hard Harness Gates bắt buộc |
| :--- | :--- | :--- | :--- | :--- |
| **Phase 0** | *(Bootstrap)* | Toàn bộ Spec & Test Matrix | `AGENTS.md`, `SPEC.md`, `PLAN.md`, `CURRENT.md`, `docs/specs/*`, `docs/tests/test-matrix.md`, `plans/*`, `evidence/phase-0-bootstrap.md` | Review & Approve Spec từ user |
| **Phase 1** | [`phase-1-core-topology-and-vpn.md`](./plans/phase-1-core-topology-and-vpn.md) | `FR-01`, `FR-02` | `common.sh`, `00_setup.sh`, `10_baseline.sh`, `20/21_wg`, `30/31_ipsec`, `99_cleanup.sh` | `NG1`, `NG2` *(+ `NG4` khi có VM)* |
| **Phase 2** | [`phase-2-encap-routing-raw-bench.md`](./plans/phase-2-encap-routing-raw-bench.md) | `FR-03`, `FR-04`, `FR-07` (5A) | `40_capture.sh`, `41_analyze.sh`, `42_routing_inspect.sh`, `50_bench.sh` | `NG1`, `NG2` *(+ `NG4` khi có VM)* |
| **Phase 3** | [`phase-3-network-upgrades.md`](./plans/phase-3-network-upgrades.md) | `FR-05`, `FR-06`, `FR-07` (5B/5C), `FR-08` | `60_exp_nat.sh`, `61_exp_mtu.sh`, `62_exp_wan.sh`, `63_exp_roaming.sh` | `NG1`, `NG2` *(+ `NG5` khi có VM)* |
| **Phase 4** | [`phase-4-report-demo-and-theory.md`](./plans/phase-4-report-demo-and-theory.md) | `FR-09`, `FR-10` | `70_report.py`, `vpnlab/tests/*`, `run_all.sh`, `demo.sh`, `docs/theory_network.md` | `NG1`, `NG2`, `NG3` (100% PASS trên Windows/Linux) |
| **Phase 5** | [`phase-5-vm-verification-and-evidence.md`](./plans/phase-5-vm-verification-and-evidence.md) | Toàn bộ `FR-01..FR-10` | Chạy thật trên Ubuntu VM, thu thập `captures/`, `results/`, `charts/*.png`, `evidence/phase-5.md` | `NG4`, `NG5`, `NG6` (100% PASS trên Ubuntu VM) |

---

## 3. Definition of Done (Cho Mọi Phase)
1. Mọi atomic step trong `plans/phase-X-*.md` hoàn tất đúng contract trong `SPEC.md` và `docs/specs/*.md`.
2. Mọi file `.sh`/`.py` đảm bảo LF (`\n`), pass toàn bộ Hard Harness Gates khả dụng (`NG1..NG3` trên Windows, `NG4..NG6` trên Ubuntu VM).
3. Ghi kết quả chạy trung thực (`PASS` / `FAIL` / `Chưa chạy`) vào `evidence/phase-X.md` và cập nhật snapshot `CURRENT.md` (≤ 30 dòng).
