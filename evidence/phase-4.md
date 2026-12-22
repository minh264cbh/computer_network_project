# Evidence — Phase 4: Reporting (`70_report.py`), Unit Tests, Orchestrator, Demo & Full Theory Doc

- **Date:** 2026-12-20
- **FRs:** `FR-09`, `FR-10`
- **Deliverables:**
  - `vpnlab/scripts/70_report.py` (overhead/efficiency formulas, CSV summarizers, `summary.md`, 4 PNG charts @ 180 DPI)
  - `vpnlab/tests/test_report.py` (`TC-20`, `TC-21`, `TC-22`)
  - `vpnlab/scripts/run_all.sh` (E2E orchestrator supporting `--quick`, `--skip-chacha20`, `--with-bonus`, `--skip-sec-dns`)
  - `vpnlab/scripts/demo.sh` (5–7 min interactive presentation demo)
  - `docs/theory_network.md` (Full Crypto depth from `friend.md` + complete Computer Networks coverage Ch. 1 → Lec. 9 + 14-criteria table + 22 Q&A)

## Gate Results
| Gate | Status | Details |
| :--- | :---: | :--- |
| `NG1` (LF & `bash -n`) | **PASS** | 21/21 files (`.sh` + `.py`) = 0 CRLF; 19/19 `.sh` scripts PASS `bash -n` |
| `NG2` (`py_compile`) | **PASS** | `python -m py_compile vpnlab/scripts/70_report.py vpnlab/tests/test_report.py` exit=0 (`shellcheck`: Chưa chạy — không có trên Windows) |
| `NG3` (Offline Unit Tests) | **PASS** | `python -m unittest discover -s vpnlab/tests -v` → **7/7 tests OK (1.219s)**; verified `summary.md` + all 4 valid PNG charts (`01..04_*.png`) |
| `NG6` (Ubuntu VM E2E & Cleanup) | `Chưa chạy` | Cần Ubuntu VM (Phase 5) |
