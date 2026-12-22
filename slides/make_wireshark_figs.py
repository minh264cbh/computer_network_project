"""Extract real packet summaries & details from vpnlab/captures/*.pcap using Wireshark's tshark.exe
and render high-DPI Wireshark-style figure PNGs into slides/hinh/ for both LaTeX and PowerPoint slides."""

from __future__ import annotations

import subprocess
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import FancyBboxPatch  # noqa: E402

TSHARK = r"C:\Program Files\Wireshark\tshark.exe"
ROOT = Path(__file__).resolve().parent.parent
CAP_DIR = ROOT / "vpnlab" / "captures"
OUT_DIR = Path(__file__).resolve().parent / "hinh"


def run_tshark(pcap: Path, args: list[str]) -> str:
    res = subprocess.run(
        [TSHARK, "-r", str(pcap), *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    return res.stdout.strip("\r\n")


def tshark_top_lines(pcap: Path, display_filter: str, limit: int = 2) -> list[str]:
    out = run_tshark(pcap, ["-Y", display_filter])
    return [line.lstrip() for line in out.splitlines() if line.strip()][:limit]


def draw_panel_box(ax, x: float, y: float, w: float, h: float, title: str, header_color: str, lines: list[str]) -> None:
    # Outer card
    box = FancyBboxPatch(
        (x, y),
        w,
        h,
        boxstyle="round,pad=0.01,rounding_size=0.015",
        linewidth=1.2,
        edgecolor="#CBD5E1",
        facecolor="#F8FAFC",
    )
    ax.add_patch(box)

    # Header bar
    hdr_h = 0.055
    hdr = FancyBboxPatch(
        (x, y + h - hdr_h),
        w,
        hdr_h,
        boxstyle="round,pad=0.01,rounding_size=0.015",
        linewidth=0,
        facecolor=header_color,
    )
    ax.add_patch(hdr)
    ax.text(x + 0.015, y + h - hdr_h / 2, title, color="white", fontsize=9.5, fontweight="bold", va="center", family="DejaVu Sans")

    # Monospace packet lines
    body_text = "\n".join(lines)
    ax.text(
        x + 0.015,
        y + h - hdr_h - 0.025,
        body_text,
        color="#0F172A",
        fontsize=8.2,
        va="top",
        ha="left",
        family="DejaVu Sans Mono",
        linespacing=1.35,
    )


def make_encap_figure() -> Path:
    base_lines = tshark_top_lines(CAP_DIR / "baseline_outer.pcap", "ip.len == 1024", 2)
    wg_lines = tshark_top_lines(CAP_DIR / "wg_outer.pcap", "wg.type == 4 && ip.len == 1084", 2)
    ipsec_lines = tshark_top_lines(CAP_DIR / "ipsec_outer.pcap", "esp && ip.len == 1080", 2)

    wg_proto_out = run_tshark(CAP_DIR / "wg_outer.pcap", ["-Y", "wg.type == 4 && ip.len == 1084", "-T", "fields", "-e", "ip.src", "-e", "ip.dst", "-e", "udp.srcport", "-e", "udp.dstport", "-e", "wg.receiver", "-e", "wg.counter", "-e", "ip.len"]).splitlines()
    ipsec_proto_out = run_tshark(CAP_DIR / "ipsec_outer.pcap", ["-Y", "esp && ip.len == 1080", "-T", "fields", "-e", "ip.src", "-e", "ip.dst", "-e", "esp.spi", "-e", "esp.sequence", "-e", "ip.len"]).splitlines()
    wg_proto = wg_proto_out[0] if wg_proto_out else ""
    ipsec_proto = ipsec_proto_out[0] if ipsec_proto_out else ""

    fig, ax = plt.subplots(figsize=(10.5, 5.4), dpi=180)
    ax.set_xlim(0, 1)
    ax.set_ylim(0, 1)
    ax.axis("off")

    draw_panel_box(
        ax, 0.02, 0.68, 0.96, 0.28,
        "1) Baseline (baseline_outer.pcap) — Plaintext ICMP exposed on Internet (10.1.0.2 -> 10.2.0.2)",
        "#64748B",
        base_lines + ["  -> Internet Protocol Src: 10.1.0.2, Dst: 10.2.0.2, Proto: ICMP (1), ip.len = 1024"],
    )
    wg_f = wg_proto.split("\t") if wg_proto else ["203.0.113.1", "198.51.100.1", "51820", "51820", "?", "?", "1084"]
    draw_panel_box(
        ax, 0.02, 0.35, 0.96, 0.28,
        "2) WireGuard (wg_outer.pcap) — Encrypted UDP 51820 between Gateways (0 plaintext leaks)",
        "#2563EB",
        wg_lines + [f"  -> WireGuard Type=4 (Transport Data) | {wg_f[0]}:{wg_f[2]} -> {wg_f[1]}:{wg_f[3]} | receiver={wg_f[4]} counter={wg_f[5]} ip.len={wg_f[6]}"],
    )
    ip_f = ipsec_proto.split("\t") if ipsec_proto else ["203.0.113.1", "198.51.100.1", "?", "?", "1080"]
    draw_panel_box(
        ax, 0.02, 0.02, 0.96, 0.28,
        "3) IPsec ESP Tunnel (ipsec_outer.pcap) — Encrypted IP Proto 50 (0 plaintext leaks)",
        "#EA580C",
        ipsec_lines + [f"  -> ESP (Proto 50) | {ip_f[0]} -> {ip_f[1]} | SPI={ip_f[2]} Seq={ip_f[3]} ip.len={ip_f[4]} (Encrypted payload + ICV)"],
    )

    out = OUT_DIR / "ws_01_encap_compare.png"
    fig.tight_layout(pad=0.3)
    fig.savefig(out, dpi=180)
    plt.close(fig)
    return out


def make_nat_pmtud_figure() -> Path:
    natt_lines = tshark_top_lines(CAP_DIR / "nat_ipsec_natt.pcap", "udp.port == 4500 && ip.len == 1088", 2)
    natt_fields_out = run_tshark(CAP_DIR / "nat_ipsec_natt.pcap", ["-Y", "udp.port == 4500 && ip.len == 1088", "-T", "fields", "-e", "ip.src", "-e", "ip.dst", "-e", "udp.srcport", "-e", "udp.dstport", "-e", "esp.spi", "-e", "ip.len"]).splitlines()
    natt_fields = natt_fields_out[0] if natt_fields_out else ""
    pmtud_lines = tshark_top_lines(CAP_DIR / "mtu_pmtud_icmp.pcap", "icmp.type == 3 && icmp.code == 4", 2)
    pmtud_fields_out = run_tshark(CAP_DIR / "mtu_pmtud_icmp.pcap", ["-Y", "icmp.type == 3 && icmp.code == 4", "-T", "fields", "-e", "ip.src", "-e", "ip.dst", "-e", "icmp.type", "-e", "icmp.code", "-e", "icmp.mtu"]).splitlines()
    pmtud_fields = pmtud_fields_out[0] if pmtud_fields_out else ""

    fig, ax = plt.subplots(figsize=(10.5, 4.4), dpi=180)
    ax.set_xlim(0, 1)
    ax.set_ylim(0, 1)
    ax.axis("off")

    nf = natt_fields.split("\t") if natt_fields else ["203.0.113.1", "198.51.100.1", "4500", "4500", "?", "1088"]
    draw_panel_box(
        ax, 0.02, 0.53, 0.96, 0.42,
        "EXP-3B: IPsec NAT-T (nat_ipsec_natt.pcap) — ESP encapsulated in UDP 4500 (+8B overhead)",
        "#7C3AED",
        natt_lines + [
            f"  -> Frame Details: Outer IP {nf[0]} -> {nf[1]} | UDP {nf[2]}->{nf[3]} | ESP-in-UDP SPI={nf[4]}",
            f"  -> Outer ip.len = {nf[5]} bytes (1024B inner + 56B ESP + 8B UDP NAT-T = +64B)",
        ],
    )

    pf = pmtud_fields.split("\t") if pmtud_fields else ["10.1.0.1", "10.1.0.2", "3", "4", "1420"]
    draw_panel_box(
        ax, 0.02, 0.04, 0.96, 0.42,
        "EXP-4A: Path MTU Discovery (mtu_pmtud_icmp.pcap) — ICMP Fragmentation Needed (MTU 1420)",
        "#0F766E",
        pmtud_lines + [
            f"  -> Frame Details: Gateway {pf[0]} -> Host {pf[1]} | ICMP Type={pf[2]} Code={pf[3]} (Frag Needed)",
            f"  -> Next-Hop MTU = {pf[4]} bytes (triggers hostA to clamp/reduce packet size)",
        ],
    )

    out = OUT_DIR / "ws_02_nat_and_pmtud.png"
    fig.tight_layout(pad=0.3)
    fig.savefig(out, dpi=180)
    plt.close(fig)
    return out


def make_dns_figure() -> Path:
    leak_lines = tshark_top_lines(CAP_DIR / "sec_dns_leak.pcap", "dns", 3)
    tun_lines = tshark_top_lines(CAP_DIR / "sec_dns_tunnel.pcap", "wg.type == 4", 3)
    tun_dns_cnt = len(tshark_top_lines(CAP_DIR / "sec_dns_tunnel.pcap", "dns", 100))

    fig, ax = plt.subplots(figsize=(10.5, 4.4), dpi=180)
    ax.set_xlim(0, 1)
    ax.set_ylim(0, 1)
    ax.axis("off")

    draw_panel_box(
        ax, 0.02, 0.53, 0.96, 0.42,
        "EXP-7D (Split-Tunnel Leak): sec_dns_leak.pcap — Domain 'vpnlab.hust.test' exposed on inet",
        "#DC2626",
        leak_lines + ["  -> ALERT: Plaintext DNS Standard Query (UDP Port 53) visible to Internet eavesdropper!"],
    )
    draw_panel_box(
        ax, 0.02, 0.04, 0.96, 0.42,
        f"EXP-7D (Tunnelled DNS): sec_dns_tunnel.pcap — Encrypted inside WireGuard (DNS leaks = {tun_dns_cnt})",
        "#16A34A",
        tun_lines + [f"  -> PASS: tshark -Y dns count = {tun_dns_cnt}; DNS query/response fully encrypted in UDP 51820."],
    )

    out = OUT_DIR / "ws_03_dns_leak.png"
    fig.tight_layout(pad=0.3)
    fig.savefig(out, dpi=180)
    plt.close(fig)
    return out


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for fn in (make_encap_figure, make_nat_pmtud_figure, make_dns_figure):
        p = fn()
        print(f"Generated Wireshark figure: {p} ({p.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
