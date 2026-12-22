# Phase 4: Reporting (`70_report.py`), Unit Tests, Orchestrator, Demo & Theory Doc

- **Prerequisite:** `Phase 2` và `Phase 3` hoàn tất (`NG1`, `NG2` PASS).
- **Specs cần đọc:** [`docs/specs/05-reporting-demo-and-theory.md`](../docs/specs/05-reporting-demo-and-theory.md)
- **FR bao phủ:** `FR-09`, `FR-10`

## Atomic Steps
1. **P4.1 — `vpnlab/scripts/70_report.py`:**
   - Implement các hàm tính toán & tổng hợp thuần (`calc_theoretical_overhead`, `calc_efficiency_pct`, `summarize_throughput`, `summarize_handshake`).
   - Xuất `results/summary.md` (toàn bộ bảng Markdown chuẩn bị sẵn cho Slide, xử lý an toàn khi thiếu CSV tuỳ chọn).
   - Sinh 4 biểu đồ PNG ≥ 150 DPI (`matplotlib` backend `Agg`):
     - `01_overhead_breakdown.png`
     - `02_throughput_raw.png`
     - `03_wan_handshake_rtt.png`
     - `04_wan_goodput_efficiency.png`
2. **P4.2 — Offline Unit Test Suite (`vpnlab/tests/test_report.py`):**
   - Implement `TC-20` (overhead math mọi biên + NAT-T), `TC-21` (CSV parser đầy đủ & thiếu file), `TC-22` (chart generator với dữ liệu fixture sinh đủ 4 PNG hợp lệ + `summary.md`).
3. **P4.3 — `run_all.sh` & `demo.sh`:**
   - `run_all.sh` hỗ trợ `--quick`, `--with-chacha20`, `--with-bonus`, chạy trọn chuỗi từ đầu đến `70_report.py` + `99_cleanup.sh`.
   - `demo.sh` kịch bản tương tác 5–7 phút theo Spec 05 §3.
4. **P4.4 — `docs/theory_network.md`:**
   - Biên soạn tài liệu lý thuyết 8 mục tập trung vào Network Architecture + bảng 12 tiêu chí + 20 Q&A bảo vệ.

## Kết Quả Để Review & Gates
- Chạy `NG1` (0 CRLF + `bash -n`), `NG2` (`py_compile` + `shellcheck`), và **`NG3` (`python -m unittest discover -s vpnlab/tests -v` — 100% PASS ngay trên Windows)**.
- Ghi `evidence/phase-4.md` và cập nhật `CURRENT.md`.
