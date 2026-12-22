"""Offline unit tests for VPN Lab report formulas, CSV parsers, and chart generation (Gate NG3)."""

from __future__ import annotations

import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path

REPORT_SCRIPT = Path(__file__).resolve().parent.parent / "scripts" / "70_report.py"
SPEC = importlib.util.spec_from_file_location("report_mod", REPORT_SCRIPT)
assert SPEC and SPEC.loader
report = importlib.util.module_from_spec(SPEC)
sys.modules["report_mod"] = report
SPEC.loader.exec_module(report)


def _write_fixture_csvs(res_dir: Path) -> None:
    (res_dir / "host_env.txt").write_text(
        "Kernel : 6.8.0\nvCPUs  : 4\nAES-NI : YES\n",
        encoding="utf-8",
    )
    (res_dir / "overhead.csv").write_text(
        "scenario,ping_payload,inner_ip_len,outer_ip_len,overhead_bytes,theoretical_overhead,efficiency_pct,plaintext_icmp_leaks\n"
        "baseline,56,84,84,0,0,100.00,6\n"
        "baseline,500,528,528,0,0,100.00,6\n"
        "baseline,996,1024,1024,0,0,100.00,6\n"
        "wg,56,84,156,72,72,53.85,0\n"
        "wg,500,528,588,60,60,89.80,0\n"
        "wg,996,1024,1084,60,60,94.46,0\n"
        "ipsec,56,84,140,56,56,60.00,0\n"
        "ipsec,500,528,584,56,56,90.41,0\n"
        "ipsec,996,1024,1080,56,56,94.81,0\n",
        encoding="utf-8",
    )
    (res_dir / "config_complexity.csv").write_text(
        "vpn,gateway,config_file,effective_lines,total_lines,runtime_daemons,kernel_objects\n"
        "wg,gwA,wg0.conf,9,11,0,wg0 interface + route\n"
        "ipsec,gwA,swanctl.conf,34,40,1 (charon),XFRM SPD + 2 SAD + table 220\n",
        encoding="utf-8",
    )
    (res_dir / "nat_summary.csv").write_text(
        "case_name,vpn,nat_active,transport_proto,dst_port,ping_success,inner_ip_len,outer_ip_len,overhead_bytes,conntrack_entries\n"
        "3A_wg_nat,wg,yes,udp,51820,yes,1024,1084,60,1\n"
        "3B_ipsec_natt,ipsec-esp,yes,udp-espinudp,4500,yes,1024,1088,64,2\n"
        "3C_ipsec_ah,ipsec-ah,yes,ah-proto-51,0,no,84,0,0,1\n",
        encoding="utf-8",
    )
    (res_dir / "mtu_sweep.csv").write_text(
        "scenario,payload_size,inner_ip_len,df_pass,icmp_frag_needed_mtu\n"
        "baseline,1472,1500,yes,\n"
        "wg,1472,1500,no,1420\n"
        "wg,1392,1420,yes,\n",
        encoding="utf-8",
    )
    (res_dir / "throughput_raw.csv").write_text(
        "label,streams,run,mbps,retransmits,cpu_sender_pct,rtt_avg_ms,rtt_mdev_ms\n"
        "baseline,1,1,18200.0,0,45.0,0.08,0.01\n"
        "baseline,1,2,18500.0,0,46.0,0.08,0.01\n"
        "baseline,4,1,24000.0,0,75.0,0.08,0.01\n"
        "wg,1,1,2450.0,0,52.0,0.22,0.03\n"
        "wg,1,2,2510.0,0,53.0,0.22,0.03\n"
        "wg,4,1,5120.0,0,88.0,0.22,0.03\n"
        "ipsec,1,1,3200.0,0,49.0,0.19,0.02\n"
        "ipsec,1,2,3150.0,0,48.0,0.19,0.02\n"
        "ipsec,4,1,4600.0,0,85.0,0.19,0.02\n"
        "ipsec-chacha20,1,1,1950.0,0,55.0,0.25,0.04\n",
        encoding="utf-8",
    )
    (res_dir / "wan_handshake.csv").write_text(
        "vpn,base_rtt_ms,run,handshake_ms,packets_before_data,theoretical_rtts\n"
        "wg,40.2,1,41.1,2,1\n"
        "wg,40.2,2,40.8,2,1\n"
        "ipsec,40.2,1,82.4,4,2\n"
        "ipsec,40.2,2,81.9,4,2\n",
        encoding="utf-8",
    )
    (res_dir / "wan_goodput.csv").write_text(
        "label,rate_mbps,delay_each_ms,loss_pct,run,goodput_mbps,retransmits,efficiency_pct\n"
        "baseline,100,20,0,1,95.8,0,95.8\n"
        "wg,100,20,0,1,91.7,0,91.7\n"
        "ipsec,100,20,0,1,92.2,0,92.2\n"
        "baseline,100,20,0.5,1,48.5,35,48.5\n"
        "wg,100,20,0.5,1,45.2,37,45.2\n"
        "ipsec,100,20,0.5,1,45.9,36,45.9\n",
        encoding="utf-8",
    )
    (res_dir / "security_dns.csv").write_text(
        "test_name,vpn,expected,observed,pass\n"
        "7A_stealth_scan,wg,0_replies,0_replies,yes\n"
        "7A_stealth_scan,ipsec,gt_0_replies,2_replies,yes\n"
        "7B_live_rekey_pfs,ipsec,spi_rotated_ping_ok,ping_yes,yes\n"
        "7D_dns_tunnelled,wg-tunnel,0_leaks,0_leaks,yes\n",
        encoding="utf-8",
    )


class TestOverheadMath(unittest.TestCase):
    """TC-20: Verify exact byte-level overhead & efficiency formulas."""

    def test_baseline_zero_overhead(self) -> None:
        for size in (84, 528, 1024, 1500):
            self.assertEqual(report.calc_theoretical_overhead("baseline", size), 0)

    def test_wireguard_padding_and_overhead(self) -> None:
        # 84 % 16 = 4 -> pad = 12 -> 60 + 12 = 72
        self.assertEqual(report.calc_theoretical_overhead("wg", 84), 72)
        # 528 % 16 = 0 -> pad = 0 -> 60
        self.assertEqual(report.calc_theoretical_overhead("wg", 528), 60)
        # 1024 % 16 = 0 -> pad = 0 -> 60
        self.assertEqual(report.calc_theoretical_overhead("wg", 1024), 60)
        # 1420 % 16 = 12 -> pad = 4 -> 64
        self.assertEqual(report.calc_theoretical_overhead("wg", 1420), 64)

    def test_ipsec_esp_aes_gcm_and_natt(self) -> None:
        # (84 + 2) % 4 = 2 -> pad = 2 -> 54 + 2 = 56
        self.assertEqual(report.calc_theoretical_overhead("ipsec", 84), 56)
        self.assertEqual(report.calc_theoretical_overhead("ipsec", 528), 56)
        self.assertEqual(report.calc_theoretical_overhead("ipsec", 1024), 56)
        # NAT-T adds exactly 8 bytes UDP header
        self.assertEqual(report.calc_theoretical_overhead("ipsec", 1024, nat_t=True), 64)
        # (86 + 2) % 4 = 0 -> pad = 0 -> 54
        self.assertEqual(report.calc_theoretical_overhead("ipsec", 86), 54)

    def test_efficiency_and_validation(self) -> None:
        self.assertEqual(report.calc_efficiency_pct(1024, 1084), 94.46)
        self.assertEqual(report.calc_efficiency_pct(1024, 1080), 94.81)
        with self.assertRaises(ValueError):
            report.calc_theoretical_overhead("unknown", 100)
        with self.assertRaises(ValueError):
            report.calc_theoretical_overhead("wg", 0)


class TestParsersAndReport(unittest.TestCase):
    """TC-21 & TC-22: Verify CSV parsers, graceful missing-file handling, and 4 PNG chart outputs."""

    def test_missing_files_do_not_crash(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            res_dir = Path(tmp)
            md = report.generate_summary_markdown(res_dir)
            self.assertIn("Chưa có dữ liệu", md)
            charts = report.generate_charts(res_dir, res_dir / "charts")
            self.assertEqual(charts, [])

    def test_parsers_and_four_charts_from_fixtures(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            res_dir = Path(tmp)
            _write_fixture_csvs(res_dir)

            rc = report.main(["--results-dir", str(res_dir), "--out-dir", str(res_dir)])
            self.assertEqual(rc, 0)

            summary_path = res_dir / "summary.md"
            self.assertTrue(summary_path.exists())
            md = summary_path.read_text(encoding="utf-8")
            self.assertIn("EXP-1", md)
            self.assertIn("EXP-3", md)
            self.assertIn("EXP-5B", md)
            self.assertIn("EXP-7", md)
            self.assertIn("ipsec-chacha20", md)

            expected_pngs = [
                "01_overhead_breakdown.png",
                "02_throughput_raw.png",
                "03_wan_handshake_rtt.png",
                "04_wan_goodput_efficiency.png",
            ]
            for name in expected_pngs:
                png = res_dir / "charts" / name
                self.assertTrue(png.exists(), f"Missing chart: {name}")
                data = png.read_bytes()
                self.assertGreater(len(data), 10_000, f"Chart unexpectedly small: {name}")
                self.assertTrue(data.startswith(b"\x89PNG\r\n\x1a\n"), f"Invalid PNG header: {name}")

    def test_handshake_ratio_computation(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            res_dir = Path(tmp)
            _write_fixture_csvs(res_dir)
            hs = {r["vpn"]: r for r in report.summarize_handshake(report.read_csv_rows(res_dir / "wan_handshake.csv"))}
            self.assertAlmostEqual(hs["wg"]["mean_ms"], 40.95, places=2)
            self.assertAlmostEqual(hs["ipsec"]["mean_ms"], 82.15, places=2)
            self.assertGreater(hs["ipsec"]["mean_ms"] / hs["wg"]["mean_ms"], 1.8)


if __name__ == "__main__":
    unittest.main()
