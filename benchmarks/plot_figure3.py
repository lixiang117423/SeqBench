#!/usr/bin/env python3
"""Plot publication-grade Figure 3 (3-panel cross-tool performance benchmark).

Conforms to iMeta / Bioinformatics double-column figure specifications:
  - Canvas width: 180 mm (18.0 cm) x 68 mm (6.8 cm)
  - Type 42 editable PDF fonts, SVG, and 600 DPI PNG
  - Okabe-Ito colorblind-safe palette, white background, clean integer log ticks
  - Zero axis/panel label collisions, median markers with IQR error bars
"""

from __future__ import annotations

import csv
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import FixedFormatter, FixedLocator, NullLocator
import numpy as np

RESULTS_DIR = Path(__file__).resolve().parent / "results"

DATASET_LABELS = [
    ("small_100x1000", "100×1k\n0.1 MB"),
    ("medium_1000x2000", "1k×2k\n2 MB"),
    ("large_10000x1000", "10k×1k\n10 MB"),
    ("xlarge_30000x2000", "30k×2k\n59 MB"),
]

TOOL_STYLES = {
    "SeqBench 0.6.1": ("#0072B2", "o", "-", 2.2, "SeqBench 0.6.1"),
    "AliView 1.33": ("#E69F00", "s", "--", 1.6, "AliView 1.33"),
    "Jalview 2.11.5": ("#D55E00", "D", ":", 1.6, "Jalview 2.11.5"),
    "Biopython (CLI)": ("#777777", "v", "--", 1.4, "Biopython (CLI)"),
    "UGENE 53.1": ("#009E73", "^", "-.", 1.6, "UGENE 53.1*"),
}


def main() -> None:
    plt.rcParams.update({
        "font.family": "sans-serif",
        "font.sans-serif": ["Arial", "Helvetica", "DejaVu Sans"],
        "pdf.fonttype": 42,
        "ps.fonttype": 42,
        "svg.fonttype": "none",
        "axes.linewidth": 0.8,
        "xtick.major.width": 0.75,
        "ytick.major.width": 0.75,
    })

    csv_path = RESULTS_DIR / "Table1_Benchmark_Comparison.csv"
    rows = list(csv.DictReader(csv_path.open(encoding="utf-8")))

    def lookup(dataset: str, tool: str, col: str) -> float | None:
        for r in rows:
            if r["dataset"] == dataset and r["tool"] == tool:
                v = r.get(col, "")
                return float(v) if v not in ("", "None", None) else None
        return None

    x = np.arange(len(DATASET_LABELS))
    x_ticks = [lbl for _, lbl in DATASET_LABELS]

    # iMeta double-column width: 180 mm x 70 mm
    fig, axes = plt.subplots(
        1, 3,
        figsize=(18.0 / 2.54, 7.0 / 2.54),
        dpi=300,
        gridspec_kw={"wspace": 0.38, "left": 0.08, "right": 0.985, "top": 0.85, "bottom": 0.25},
    )
    fig.patch.set_facecolor("white")

    # Panel A: In-Process Parse/Load Time (ms, log10)
    ax = axes[0]
    for tool, (color, marker, ls, lw, label) in TOOL_STYLES.items():
        ys = [lookup(ds, tool, "median_load_ms") for ds, _ in DATASET_LABELS]
        iqrs = [lookup(ds, tool, "iqr_load_ms") or 0.0 for ds, _ in DATASET_LABELS]
        valid = [(xi, yi, iq / 2.0) for xi, yi, iq in zip(x, ys, iqrs) if yi is not None]
        if valid:
            vx, vy, ve = zip(*valid)
            ax.errorbar(
                vx, vy, yerr=ve, color=color, marker=marker, linestyle=ls,
                linewidth=lw, markersize=4.8, capsize=2.0, elinewidth=0.9, label=label,
            )
    ax.set_yscale("log")
    ax.set_ylim(0.35, 80000.0)
    ax.yaxis.set_major_locator(FixedLocator([1, 10, 100, 1000, 10000]))
    ax.yaxis.set_major_formatter(FixedFormatter(["1", "10", "100", "1,000", "10,000"]))
    ax.yaxis.set_minor_locator(NullLocator())
    ax.set_xticks(x)
    ax.set_xticklabels(x_ticks, fontsize=7.0)
    ax.set_ylabel("In-Process Load Time (ms)", fontsize=8.0, fontweight="bold")
    ax.set_title("A   Parse & Load Speed", fontsize=8.8, fontweight="bold", loc="left", pad=7)
    ax.grid(axis="y", linestyle=":", alpha=0.45, color="#9CA3AF")
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.tick_params(axis="y", labelsize=7.2)

    # Panel B: Peak Resident Memory RSS (MB, log10)
    ax = axes[1]
    max_rss = 100.0
    for tool, (color, marker, ls, lw, label) in TOOL_STYLES.items():
        ys = [lookup(ds, tool, "median_rss_mb") for ds, _ in DATASET_LABELS]
        iqrs = [lookup(ds, tool, "iqr_rss_mb") or 0.0 for ds, _ in DATASET_LABELS]
        valid = [(xi, yi, iq / 2.0) for xi, yi, iq in zip(x, ys, iqrs) if yi is not None]
        if valid:
            vx, vy, ve = zip(*valid)
            max_rss = max(max_rss, max(vy))
            ax.errorbar(
                vx, vy, yerr=ve, color=color, marker=marker, linestyle=ls,
                linewidth=lw, markersize=4.8, capsize=2.0, elinewidth=0.9, label=label,
            )
    ax.set_yscale("log")
    rss_ticks = [20, 50, 100, 200, 500, 1000] if max_rss > 450 else [20, 50, 100, 200, 500]
    ax.set_ylim(20.0, max(550.0, max_rss * 1.45))
    ax.yaxis.set_major_locator(FixedLocator(rss_ticks))
    ax.yaxis.set_major_formatter(FixedFormatter([f"{t:,}" for t in rss_ticks]))
    ax.yaxis.set_minor_locator(NullLocator())
    ax.set_xticks(x)
    ax.set_xticklabels(x_ticks, fontsize=7.0)
    ax.set_ylabel("Peak Memory RSS (MB)", fontsize=8.0, fontweight="bold")
    ax.set_title("B   Peak Resident Memory", fontsize=8.8, fontweight="bold", loc="left", pad=7)
    ax.grid(axis="y", linestyle=":", alpha=0.45, color="#9CA3AF")
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.tick_params(axis="y", labelsize=7.2)

    # Panel C: SeqBench Retina 2x Interactive Viewport Frame Time (ms)
    ax = axes[2]
    wrapped = [lookup(ds, "SeqBench 0.6.1", "median_frame_wrapped_ms") or 0.0 for ds, _ in DATASET_LABELS]
    cont = [lookup(ds, "SeqBench 0.6.1", "median_frame_continuous_ms") or 0.0 for ds, _ in DATASET_LABELS]
    w = 0.34
    b1 = ax.bar(x - w / 2, wrapped, width=w, color="#0072B2", label="Wrapped View")
    b2 = ax.bar(x + w / 2, cont, width=w, color="#56B4E9", label="Continuous View")
    for bars in (b1, b2):
        for bar in bars:
            h = bar.get_height()
            if h > 0:
                ax.text(
                    bar.get_x() + bar.get_width() / 2.0, h + 0.35, f"{h:.1f}",
                    ha="center", va="bottom", fontsize=5.8, color="#374151",
                )
    ax.axhline(16.67, color="#D55E00", linestyle="--", linewidth=1.1, label="60 FPS (16.7 ms)")
    ax.axhline(8.33, color="#009E73", linestyle=":", linewidth=1.1, label="120 FPS (8.3 ms)")
    ax.set_ylim(0, 26)
    ax.set_yticks([0, 5, 10, 15, 20, 25])
    ax.set_xticks(x)
    ax.set_xticklabels(x_ticks, fontsize=7.0)
    ax.set_ylabel("Retina 2× Frame Time (ms)", fontsize=8.0, fontweight="bold")
    ax.set_title("C   SeqBench Viewport", fontsize=8.8, fontweight="bold", loc="left", pad=7)
    ax.grid(axis="y", linestyle=":", alpha=0.45, color="#9CA3AF")
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.tick_params(axis="y", labelsize=7.2)
    ax.legend(fontsize=6.0, frameon=True, facecolor="white", edgecolor="#E5E7EB", loc="upper right", ncol=1)

    # Shared bottom legend for Panels A & B
    handles, labels = axes[0].get_legend_handles_labels()
    fig.legend(
        handles, labels,
        loc="lower center", ncol=5, frameon=False,
        fontsize=7.3, bbox_to_anchor=(0.45, 0.015), columnspacing=1.2, handletextpad=0.4,
    )

    for ext in ("pdf", "svg"):
        fig.savefig(RESULTS_DIR / f"Figure3_Benchmark.{ext}", facecolor="white")
    fig.savefig(RESULTS_DIR / "Figure3_Benchmark.png", dpi=600, facecolor="white")
    plt.close(fig)
    print(f"Rendered Figure3_Benchmark (PDF/SVG/600 DPI PNG) to {RESULTS_DIR}")


if __name__ == "__main__":
    main()
