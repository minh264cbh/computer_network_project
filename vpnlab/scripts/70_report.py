#!/usr/bin/env python3
"""Automated summary & slide-ready chart generator for VPN Lab (WireGuard vs. IPsec).

Reads CSV outputs in vpnlab/results/ and generates:
  - results/summary.md
  - results/charts/01_overhead_breakdown.png
  - results/charts/02_throughput_raw.png
  - results/charts/03_wan_handshake_rtt.png
  - results/charts/04_wan_goodput_efficiency.png
"""

from __future__ import annotations

import argparse
import csv
import statistics
from collections import defaultdict
from pathlib import Path
from typing import Any

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

PALETTE = {
    "baseline": "#93C5FD",       # Cool Ice Blue
    "wg": "#0284C7",             # Ocean Blue
    "ipsec": "#0D9488",          # Cool Teal
    "ipsec-esp": "#0D9488",
    "ipsec-chacha20": "#38BDF8", # Crisp Cyan
    "ipsec-natt": "#0369A1",     # Deep Sky Blue
}

LABELS_PRETTY = {
    "baseline": "Baseline (Plaintext)",
    "wg": "WireGuard (ChaCha20)",
    "ipsec": "IPsec (AES-128-GCM)",
    "ipsec-chacha20": "IPsec (ChaCha20)",
}


def calc_theoretical_overhead(protocol: str, inner_ip_len: int, nat_t: bool = False) -> int:
    """Return exact IPv4 tunnel overhead in bytes for a given inner IP packet length."""
    if inner_ip_len <= 0:
        raise ValueError("inner_ip_len must be positive")
    proto = protocol.lower().strip()
    if proto == "baseline":
        return 0
    if proto in ("wg", "wireguard"):
        # Outer IP(20) + UDP(8) + WG header(16) + Poly1305 tag(16) + 16-byte padding
        pad = (16 - (inner_ip_len % 16)) % 16
        return 60 + pad
    if proto in ("ipsec", "ipsec-esp", "esp-aes", "esp-chacha20", "ipsec-chacha20"):
        # Outer IP(20) + ESP hdr(8) + IV(8) + Trailer(2) + ICV(16) + 4-byte alignment pad
        pad = (4 - ((inner_ip_len + 2) % 4)) % 4
        return 54 + pad + (8 if nat_t else 0)
    raise ValueError(f"Unsupported protocol: {protocol}")


def calc_efficiency_pct(inner_len: int, outer_len: int) -> float:
    """Return packet encapsulation efficiency percentage (inner / outer * 100)."""
    if inner_len < 0 or outer_len <= 0:
        raise ValueError("Invalid packet lengths for efficiency calculation")
    return round((inner_len / outer_len) * 100.0, 2)


def read_csv_rows(path: Path) -> list[dict[str, str]]:
    """Safely read CSV rows; return empty list if file does not exist."""
    if not path.exists():
        return []
    with path.open("r", encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def summarize_throughput(rows: list[dict[str, str]]) -> list[dict[str, Any]]:
    """Group throughput_raw.csv rows by (label, streams) and compute mean/stdev."""
    groups: dict[tuple[str, int], list[dict[str, str]]] = defaultdict(list)
    for row in rows:
        try:
            key = (row["label"].strip(), int(row["streams"]))
            groups[key].append(row)
        except (KeyError, ValueError):
            continue

    summary: list[dict[str, Any]] = []
    for (label, streams), items in sorted(groups.items(), key=lambda x: (x[0][1], x[0][0])):
        mbps_vals = [float(r["mbps"]) for r in items]
        retr_vals = [int(float(r.get("retransmits", 0))) for r in items]
        cpu_vals = [float(r.get("cpu_sender_pct", 0.0)) for r in items]
        rtt_vals = [float(r.get("rtt_avg_ms", 0.0)) for r in items]
        mdev_vals = [float(r.get("rtt_mdev_ms", 0.0)) for r in items]
        summary.append(
            {
                "label": label,
                "streams": streams,
                "n": len(items),
                "mean_mbps": round(statistics.mean(mbps_vals), 2),
                "stdev_mbps": round(statistics.stdev(mbps_vals), 2) if len(mbps_vals) > 1 else 0.0,
                "mean_retrans": round(statistics.mean(retr_vals), 1),
                "mean_cpu": round(statistics.mean(cpu_vals), 1),
                "rtt_avg_ms": round(statistics.mean(rtt_vals), 3),
                "rtt_mdev_ms": round(statistics.mean(mdev_vals), 3),
            }
        )
    return summary


def summarize_handshake(rows: list[dict[str, str]]) -> list[dict[str, Any]]:
    """Group wan_handshake.csv rows by vpn and compute average handshake latency."""
    groups: dict[str, list[dict[str, str]]] = defaultdict(list)
    for row in rows:
        if "vpn" in row and "handshake_ms" in row:
            groups[row["vpn"].strip()].append(row)

    summary: list[dict[str, Any]] = []
    for vpn, items in sorted(groups.items()):
        ms_vals = [float(r["handshake_ms"]) for r in items]
        base_rtts = [float(r.get("base_rtt_ms", 40.0)) for r in items]
        pkts = [int(float(r.get("packets_before_data", 0))) for r in items]
        rtts = int(float(items[0].get("theoretical_rtts", 1)))
        summary.append(
            {
                "vpn": vpn,
                "base_rtt_ms": round(statistics.mean(base_rtts), 2),
                "n": len(items),
                "mean_ms": round(statistics.mean(ms_vals), 2),
                "stdev_ms": round(statistics.stdev(ms_vals), 2) if len(ms_vals) > 1 else 0.0,
                "packets_before_data": round(statistics.mean(pkts), 1),
                "theoretical_rtts": rtts,
            }
        )
    return summary


def summarize_wan_goodput(rows: list[dict[str, str]]) -> list[dict[str, Any]]:
    """Group wan_goodput.csv rows by (loss_pct, label)."""
    groups: dict[tuple[float, str], list[dict[str, str]]] = defaultdict(list)
    for row in rows:
        try:
            key = (float(row["loss_pct"]), row["label"].strip())
            groups[key].append(row)
        except (KeyError, ValueError):
            continue

    summary: list[dict[str, Any]] = []
    for (loss_pct, label), items in sorted(groups.items()):
        gp_vals = [float(r["goodput_mbps"]) for r in items]
        eff_vals = [float(r["efficiency_pct"]) for r in items]
        retr_vals = [int(float(r.get("retransmits", 0))) for r in items]
        rate = float(items[0].get("rate_mbps", 100.0))
        summary.append(
            {
                "label": label,
                "rate_mbps": rate,
                "loss_pct": loss_pct,
                "n": len(items),
                "mean_goodput": round(statistics.mean(gp_vals), 2),
                "stdev_goodput": round(statistics.stdev(gp_vals), 2) if len(gp_vals) > 1 else 0.0,
                "mean_efficiency": round(statistics.mean(eff_vals), 2),
                "mean_retrans": round(statistics.mean(retr_vals), 1),
            }
        )
    return summary


def generate_summary_markdown(results_dir: Path) -> str:
    """Compile all available CSV outputs into a slide-ready Markdown report."""
    lines: list[str] = [
        "# VPN Lab Results Summary (WireGuard vs. IPsec)",
        "",
        "> Tự động tổng hợp bởi `vpnlab/scripts/70_report.py`.",
        "",
    ]

    env_file = results_dir / "host_env.txt"
    if env_file.exists():
        lines.extend(["## 0. Môi trường thực nghiệm", "```text", env_file.read_text(encoding="utf-8").strip(), "```", ""])

    # 1. Overhead
    lines.append("## 1. EXP-1 — Encapsulation Overhead & Leak Check")
    ovh_rows = read_csv_rows(results_dir / "overhead.csv")
    if ovh_rows:
        lines.append("| Scenario | Inner IP (B) | Outer IP (B) | Overhead (B) | Theory (B) | Efficiency (%) | ICMP Leaks |")
        lines.append("| :--- | :---: | :---: | :---: | :---: | :---: | :---: |")
        for r in ovh_rows:
            lines.append(
                f"| `{r['scenario']}` | {r['inner_ip_len']} | {r['outer_ip_len']} | "
                f"+{r['overhead_bytes']} | +{r['theoretical_overhead']} | "
                f"{r['efficiency_pct']}% | {r['plaintext_icmp_leaks']} |"
            )
    else:
        lines.append("*(Chưa có dữ liệu `overhead.csv`)*")
    lines.append("")

    # 2. Config Complexity
    lines.append("## 2. EXP-2 — Routing Architecture & Config Complexity")
    cfg_rows = read_csv_rows(results_dir / "config_complexity.csv")
    if cfg_rows:
        lines.append("| VPN | Config File | Effective Lines | Total Lines | Runtime Daemons | Kernel Objects |")
        lines.append("| :--- | :--- | :---: | :---: | :---: | :--- |")
        for r in cfg_rows:
            lines.append(
                f"| `{r['vpn']}` | `{r['config_file']}` | {r['effective_lines']} | "
                f"{r['total_lines']} | {r['runtime_daemons']} | {r['kernel_objects']} |"
            )
    else:
        lines.append("*(Chưa có dữ liệu `config_complexity.csv`)*")
    lines.append("")

    # 3. NAT / PAT
    lines.append("## 3. EXP-3 — Dynamic NAT / PAT Traversal")
    nat_rows = read_csv_rows(results_dir / "nat_summary.csv")
    if nat_rows:
        lines.append("| Case | VPN | Transport | Dst Port | Ping | Inner (B) | Outer (B) | Overhead (B) | Conntrack |")
        lines.append("| :--- | :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: |")
        for r in nat_rows:
            lines.append(
                f"| `{r['case_name']}` | `{r['vpn']}` | `{r['transport_proto']}` | "
                f"{r['dst_port']} | **{r['ping_success']}** | {r['inner_ip_len']} | "
                f"{r['outer_ip_len']} | +{r['overhead_bytes']} | {r['conntrack_entries']} |"
            )
    else:
        lines.append("*(Chưa có dữ liệu `nat_summary.csv`)*")
    lines.append("")

    # 4. MTU Sweep
    lines.append("## 4. EXP-4 — Path MTU Discovery (DF-bit Sweep)")
    mtu_rows = read_csv_rows(results_dir / "mtu_sweep.csv")
    if mtu_rows:
        lines.append("| Scenario | Ping Payload (B) | Inner IP (B) | DF Pass | ICMP Frag-Needed MTU |")
        lines.append("| :--- | :---: | :---: | :---: | :---: |")
        for r in mtu_rows:
            mtu_hint = r["icmp_frag_needed_mtu"] or "—"
            lines.append(
                f"| `{r['scenario']}` | {r['payload_size']} | {r['inner_ip_len']} | "
                f"**{r['df_pass']}** | {mtu_hint} |"
            )
    else:
        lines.append("*(Chưa có dữ liệu `mtu_sweep.csv`)*")
    lines.append("")

    # 5A. Raw Throughput
    lines.append("## 5A. EXP-5A — Raw CPU-Bound Throughput & Processing Delay")
    raw_summary = summarize_throughput(read_csv_rows(results_dir / "throughput_raw.csv"))
    if raw_summary:
        lines.append("| Label | Streams | Runs | Avg Throughput (Mbps) | Stdev | Retrans | CPU (%) | RTT Avg ± mdev (ms) |")
        lines.append("| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |")
        for s in raw_summary:
            lines.append(
                f"| `{s['label']}` | P={s['streams']} | {s['n']} | **{s['mean_mbps']:.2f}** | "
                f"±{s['stdev_mbps']:.2f} | {s['mean_retrans']:.1f} | {s['mean_cpu']:.1f}% | "
                f"{s['rtt_avg_ms']:.3f} ± {s['rtt_mdev_ms']:.3f} |"
            )
    else:
        lines.append("*(Chưa có dữ liệu `throughput_raw.csv`)*")
    lines.append("")

    # 5B. WAN Handshake
    lines.append("## 5B. EXP-5B — Control-Plane Handshake Latency (1-RTT vs. 2-RTT)")
    hs_summary = summarize_handshake(read_csv_rows(results_dir / "wan_handshake.csv"))
    if hs_summary:
        lines.append("| VPN | Base RTT (ms) | Runs | Handshake Avg (ms) | Stdev | Msgs Before Data | Theory RTTs |")
        lines.append("| :--- | :---: | :---: | :---: | :---: | :---: | :---: |")
        for s in hs_summary:
            lines.append(
                f"| `{s['vpn']}` | {s['base_rtt_ms']:.2f} | {s['n']} | **{s['mean_ms']:.2f}** | "
                f"±{s['stdev_ms']:.2f} | {s['packets_before_data']:.0f} | {s['theoretical_rtts']}-RTT |"
            )
    else:
        lines.append("*(Chưa có dữ liệu `wan_handshake.csv`)*")
    lines.append("")

    # 5C. WAN Goodput
    lines.append("## 5C. EXP-5C — WAN Goodput vs. Link Bandwidth (100 Mbps, 40 ms RTT)")
    gp_summary = summarize_wan_goodput(read_csv_rows(results_dir / "wan_goodput.csv"))
    if gp_summary:
        lines.append("| Loss (%) | Label | Runs | Avg Goodput (Mbps) | Stdev | Efficiency (%) | Avg Retrans |")
        lines.append("| :---: | :--- | :---: | :---: | :---: | :---: | :---: |")
        for s in gp_summary:
            lines.append(
                f"| {s['loss_pct']:.1f}% | `{s['label']}` | {s['n']} | **{s['mean_goodput']:.2f}** | "
                f"±{s['stdev_goodput']:.2f} | {s['mean_efficiency']:.2f}% | {s['mean_retrans']:.1f} |"
            )
    else:
        lines.append("*(Chưa có dữ liệu `wan_goodput.csv`)*")
    lines.append("")

    # 7. Security & DNS Leak
    lines.append("## 6. EXP-7 — Security Mechanics (Stealth, Rekey/PFS, Anti-Spoof) & DNS Leak")
    sec_rows = read_csv_rows(results_dir / "security_dns.csv")
    if sec_rows:
        lines.append("| Test | VPN | Expected | Observed | Result |")
        lines.append("| :--- | :--- | :--- | :--- | :---: |")
        for r in sec_rows:
            lines.append(f"| `{r['test_name']}` | `{r['vpn']}` | `{r['expected']}` | `{r['observed']}` | **{r['pass']}** |")
    else:
        lines.append("*(Chưa có dữ liệu `security_dns.csv`)*")
    lines.append("")

    return "\n".join(lines)


def _style_ax(ax: plt.Axes, title: str, ylabel: str) -> None:
    ax.set_title(title, fontsize=12, fontweight="bold", pad=10, color="#0C4A6E")
    ax.set_ylabel(ylabel, fontsize=10, color="#0C4A6E")
    ax.tick_params(colors="#0C4A6E")
    ax.grid(axis="y", linestyle="--", alpha=0.45, color="#7DD3FC")
    ax.set_axisbelow(True)
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.spines["left"].set_color("#38BDF8")
    ax.spines["bottom"].set_color("#38BDF8")


def _chart_overhead(results_dir: Path, charts_dir: Path) -> Path | None:
    rows = read_csv_rows(results_dir / "overhead.csv")
    if not rows:
        return None
    by_size: dict[int, dict[str, int]] = defaultdict(dict)
    for r in rows:
        by_size[int(r["inner_ip_len"])][r["scenario"]] = int(r["overhead_bytes"])

    # Optionally include IPsec NAT-T (+8B) for 1024B packet if nat_summary.csv exists
    nat_rows = read_csv_rows(results_dir / "nat_summary.csv")
    natt_1024 = None
    for r in nat_rows:
        if r.get("case_name") == "3B_ipsec_natt" and int(r.get("overhead_bytes", 0)) > 0:
            natt_1024 = int(r["overhead_bytes"])

    sizes = sorted(by_size.keys())
    wg_vals = [by_size[s].get("wg", 0) for s in sizes]
    ipsec_vals = [by_size[s].get("ipsec", 0) for s in sizes]

    fig, ax = plt.subplots(figsize=(8.0, 4.8), dpi=180)
    x = list(range(len(sizes)))
    width = 0.28 if natt_1024 is not None else 0.34

    bars_wg = ax.bar([i - width / 2 for i in x], wg_vals, width, label="WireGuard (UDP 51820)", color=PALETTE["wg"])
    bars_ip = ax.bar([i + width / 2 for i in x], ipsec_vals, width, label="IPsec ESP (AES-GCM)", color=PALETTE["ipsec"])

    for bar in list(bars_wg) + list(bars_ip):
        h = bar.get_height()
        ax.text(bar.get_x() + bar.get_width() / 2, h + 1.5, f"+{int(h)}B", ha="center", va="bottom", fontsize=9, fontweight="bold")

    if natt_1024 is not None and 1024 in sizes:
        idx_1024 = sizes.index(1024)
        bar_nt = ax.bar(
            [idx_1024 + width * 1.5],
            [natt_1024],
            width,
            label="IPsec NAT-T (UDP 4500, +8B)",
            color=PALETTE["ipsec-natt"],
        )
        ax.text(
            bar_nt[0].get_x() + bar_nt[0].get_width() / 2,
            natt_1024 + 1.5,
            f"+{natt_1024}B",
            ha="center",
            va="bottom",
            fontsize=9,
            fontweight="bold",
        )

    ax.set_xticks(x)
    ax.set_xticklabels([f"Inner {s} B" for s in sizes], fontsize=10)
    ax.set_ylim(0, max(wg_vals + ipsec_vals + ([natt_1024] if natt_1024 else [0])) + 16)
    _style_ax(ax, "EXP-1 & EXP-3: Encapsulation Overhead by Packet Size (IPv4)", "Added Overhead (bytes)")
    ax.legend(frameon=False, loc="upper right")
    fig.tight_layout()

    out = charts_dir / "01_overhead_breakdown.png"
    fig.savefig(out, dpi=180)
    plt.close(fig)
    return out


def _chart_throughput_raw(results_dir: Path, charts_dir: Path) -> Path | None:
    summary = summarize_throughput(read_csv_rows(results_dir / "throughput_raw.csv"))
    if not summary:
        return None

    order = ["baseline", "wg", "ipsec", "ipsec-chacha20"]
    present_labels = [l for l in order if any(s["label"] == l for s in summary)]
    for s in summary:
        if s["label"] not in present_labels:
            present_labels.append(s["label"])

    streams_list = sorted({s["streams"] for s in summary})
    lookup = {(s["label"], s["streams"]): s for s in summary}

    fig, ax = plt.subplots(figsize=(8.0, 4.8), dpi=180)
    x = list(range(len(present_labels)))
    width = 0.35 if len(streams_list) > 1 else 0.5
    offsets = [-(width / 2), width / 2] if len(streams_list) == 2 else [0.0]

    for idx, st in enumerate(streams_list[:2]):
        means = [lookup.get((l, st), {}).get("mean_mbps", 0.0) for l in present_labels]
        stds = [lookup.get((l, st), {}).get("stdev_mbps", 0.0) for l in present_labels]
        colors = [PALETTE.get(l, "#0F766E") for l in present_labels]
        alpha = 0.92 if idx == 0 else 0.58
        hatch = "" if idx == 0 else "//"
        bars = ax.bar(
            [i + offsets[idx] for i in x],
            means,
            width,
            yerr=stds,
            capsize=4,
            color=colors,
            alpha=alpha,
            hatch=hatch,
            edgecolor="#1E293B",
            linewidth=0.6,
            label=f"P={st} stream(s)",
        )
        for bar, val in zip(bars, means):
            if val > 0:
                ax.text(
                    bar.get_x() + bar.get_width() / 2,
                    val + max(means) * 0.02,
                    f"{val:.0f}",
                    ha="center",
                    va="bottom",
                    fontsize=8.5,
                    fontweight="bold",
                )

    ax.set_xticks(x)
    ax.set_xticklabels([LABELS_PRETTY.get(l, l) for l in present_labels], fontsize=9.5)
    _style_ax(ax, "EXP-5A: Raw CPU-Bound TCP Throughput (Single-VM Namespaces)", "Throughput (Mbps)")
    ax.legend(frameon=False, loc="upper right")
    fig.tight_layout()

    out = charts_dir / "02_throughput_raw.png"
    fig.savefig(out, dpi=180)
    plt.close(fig)
    return out


def _chart_wan_handshake(results_dir: Path, charts_dir: Path) -> Path | None:
    summary = summarize_handshake(read_csv_rows(results_dir / "wan_handshake.csv"))
    if not summary:
        return None

    vpns = [s["vpn"] for s in summary]
    means = [s["mean_ms"] for s in summary]
    stds = [s["stdev_ms"] for s in summary]
    base_rtt = summary[0]["base_rtt_ms"]
    colors = [PALETTE.get(v, "#2563EB") for v in vpns]

    fig, ax = plt.subplots(figsize=(8.0, 4.8), dpi=180)
    x = list(range(len(vpns)))
    bars = ax.bar(x, means, width=0.45, yerr=stds, capsize=5, color=colors)

    ax.axhline(base_rtt, color="#0284C7", linestyle="--", linewidth=1.2, alpha=0.85, label=f"1-RTT Reference ({base_rtt:.0f} ms)")
    ax.axhline(base_rtt * 2, color="#0D9488", linestyle="--", linewidth=1.2, alpha=0.85, label=f"2-RTT Reference ({base_rtt * 2:.0f} ms)")

    for bar, s in zip(bars, summary):
        ax.text(
            bar.get_x() + bar.get_width() / 2,
            s["mean_ms"] + 2.5,
            f"{s['mean_ms']:.1f} ms\n({s['theoretical_rtts']}-RTT, {int(s['packets_before_data'])} msgs)",
            ha="center",
            va="bottom",
            fontsize=9,
            fontweight="bold",
        )

    ax.set_xticks(x)
    ax.set_xticklabels([LABELS_PRETTY.get(v, v) for v in vpns], fontsize=10)
    ax.set_ylim(0, max(means + [base_rtt * 2]) * 1.25)
    _style_ax(ax, f"EXP-5B: Tunnel Handshake Latency under WAN RTT ≈ {base_rtt:.0f} ms", "Setup Time (ms)")
    ax.legend(frameon=False, loc="upper left")
    fig.tight_layout()

    out = charts_dir / "03_wan_handshake_rtt.png"
    fig.savefig(out, dpi=180)
    plt.close(fig)
    return out


def _chart_wan_goodput(results_dir: Path, charts_dir: Path) -> Path | None:
    summary = summarize_wan_goodput(read_csv_rows(results_dir / "wan_goodput.csv"))
    if not summary:
        return None

    losses = sorted({s["loss_pct"] for s in summary})
    order = ["baseline", "wg", "ipsec"]
    labels = [l for l in order if any(s["label"] == l for s in summary)]
    lookup = {(s["loss_pct"], s["label"]): s for s in summary}
    rate = summary[0]["rate_mbps"]

    fig, ax = plt.subplots(figsize=(8.0, 4.8), dpi=180)
    x = list(range(len(losses)))
    width = 0.24
    offsets = [(idx - (len(labels) - 1) / 2) * width for idx in range(len(labels))]

    for idx, lbl in enumerate(labels):
        vals = [lookup.get((loss, lbl), {}).get("mean_goodput", 0.0) for loss in losses]
        stds = [lookup.get((loss, lbl), {}).get("stdev_goodput", 0.0) for loss in losses]
        bars = ax.bar(
            [i + offsets[idx] for i in x],
            vals,
            width,
            yerr=stds,
            capsize=4,
            label=LABELS_PRETTY.get(lbl, lbl),
            color=PALETTE.get(lbl, "#0F766E"),
        )
        for bar, v in zip(bars, vals):
            if v > 0:
                ax.text(
                    bar.get_x() + bar.get_width() / 2,
                    v + 1.5,
                    f"{v:.1f}",
                    ha="center",
                    va="bottom",
                    fontsize=8.5,
                    fontweight="bold",
                )

    ax.axhline(rate, color="#0369A1", linestyle=":", linewidth=1.3, label=f"Link Bandwidth ({rate:.0f} Mbps)")
    ax.set_xticks(x)
    ax.set_xticklabels([f"WAN Loss = {l:.1f}%" for l in losses], fontsize=10)
    ax.set_ylim(0, rate * 1.15)
    _style_ax(ax, f"EXP-5C: WAN Goodput vs. Link Bandwidth ({rate:.0f} Mbps, 40 ms RTT)", "TCP Goodput (Mbps)")
    ax.legend(frameon=False, loc="upper right")
    fig.tight_layout()

    out = charts_dir / "04_wan_goodput_efficiency.png"
    fig.savefig(out, dpi=180)
    plt.close(fig)
    return out


def generate_charts(results_dir: Path, charts_dir: Path) -> list[Path]:
    """Generate all available PNG charts and return list of created paths."""
    charts_dir.mkdir(parents=True, exist_ok=True)
    created: list[Path] = []
    for builder in (
        _chart_overhead,
        _chart_throughput_raw,
        _chart_wan_handshake,
        _chart_wan_goodput,
    ):
        path = builder(results_dir, charts_dir)
        if path is not None:
            created.append(path)
    return created


def main(argv: list[str] | None = None) -> int:
    default_results = Path(__file__).resolve().parent.parent / "results"
    parser = argparse.ArgumentParser(description="Generate VPN Lab Markdown summary & slide charts.")
    parser.add_argument("--results-dir", type=Path, default=default_results)
    parser.add_argument("--out-dir", type=Path, default=None)
    args = parser.parse_args(argv)

    results_dir: Path = args.results_dir
    out_dir: Path = args.out_dir or results_dir
    out_dir.mkdir(parents=True, exist_ok=True)

    summary_md = generate_summary_markdown(results_dir)
    summary_path = out_dir / "summary.md"
    summary_path.write_text(summary_md, encoding="utf-8")

    charts = generate_charts(results_dir, out_dir / "charts")
    print(f"Wrote summary: {summary_path}")
    for c in charts:
        print(f"Wrote chart  : {c}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
