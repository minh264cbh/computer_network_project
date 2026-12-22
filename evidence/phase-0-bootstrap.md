# Evidence — Phase 0: Spec & Harness Bootstrap

- **Date:** 2026-12-20
- **Scope:** Thiết lập đầy đủ bộ khung **Strict Spec-Driven Development (SDD)** tham chiếu cấu trúc dự án `SpineGuard`, áp dụng cho project **VPN Lab (WireGuard vs. IPsec — Network-Centric Edition)**.

## 1. Deliverables Đã Tạo

| Nhóm | File | Vai trò | Trạng thái |
| :--- | :--- | :--- | :---: |
| **Root Harness** | `AGENTS.md` | Startup Protocol, Non-Negotiable Invariants, Gates `NG1..NG6`, Circuit Breaker | DONE |
| **Root Harness** | `CURRENT.md` | Snapshot trạng thái ≤ 30 dòng | DONE |
| **Root SSOT** | `SPEC.md` | Single Source of Truth (`FR-01..FR-10`, `AC`, CSV Schemas, Out of Scope, Decision Log, Defect Log) | DONE |
| **Master Plan** | `PLAN.md` | DAG phụ thuộc & bảng 5 Phase + Definition of Done | DONE |
| **Domain Specs** | `docs/specs/01-topology-and-core-vpn.md` | Topology 5-ns/6-ns NAT, IP Plan, `common.sh`, WG & strongSwan XFRM | DONE |
| **Domain Specs** | `docs/specs/02-exp-encap-routing-and-overhead.md` | EXP-1 Overhead/Leak Check (công thức byte-by-byte) & EXP-2 Routing/Forwarding | DONE |
| **Domain Specs** | `docs/specs/03-exp-nat-and-mtu.md` | EXP-3 Dynamic NAT/PAT (WG vs NAT-T vs AH) & EXP-4 MTU/PMTUD/TCP MSS Clamping | DONE |
| **Domain Specs** | `docs/specs/04-exp-wan-benchmark-and-roaming.md` | EXP-5 Raw CPU vs WAN 100Mbps/40ms Handshake (1-RTT vs 2-RTT) & EXP-6 Roaming | DONE |
| **Domain Specs** | `docs/specs/05-reporting-demo-and-theory.md` | `70_report.py` (4 PNG charts), `run_all.sh`, `demo.sh`, `docs/theory_network.md` | DONE |
| **QA Matrix** | `docs/tests/test-matrix.md` | Ma trận truy vết `FR ↔ AC ↔ Phase ↔ TC-01..TC-24 ↔ NG1..NG6` | DONE |
| **Phase Plans** | `plans/phase-1..5-*.md` | 5 file kế hoạch nguyên tử (atomic steps) | DONE |

## 2. Gate Status (Phase 0)

| Gate | Trạng thái | Ghi chú |
| :--- | :---: | :--- |
| `NG1` (Shell & LF Check) | `Chưa chạy` | Chưa tạo code `.sh` (bắt đầu ở Phase 1) |
| `NG2` (Static Lint) | `Chưa chạy` | Chưa tạo code `.sh`/`.py` (bắt đầu ở Phase 1) |
| `NG3` (Offline Unit Tests) | `Chưa chạy` | Triển khai ở Phase 4 (`vpnlab/tests/`) |
| `NG4..NG6` (Ubuntu VM Runtime) | `Chưa chạy` | Thực thi trên Ubuntu VM ở Phase 5 |

## 3. Next Action
Chờ người dùng review toàn bộ bộ Spec ở Phase 0 và xác nhận triển khai **Phase 1**.
