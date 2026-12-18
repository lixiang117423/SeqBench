#!/usr/bin/env python3
"""Plot publication-grade Figure 3 (3-panel cross-tool performance benchmark).

Reads benchmarks/results/Table1_Benchmark_Comparison.csv and renders white-background
vector PDF, SVG, and 600 DPI PNG using the Okabe-Ito colorblind-safe palette.
"""

from __future__ import annotations

import csv
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

RESULTS_DIR = Path("/Users/lixiang/Work/02_software/03_macos_tools/MacVector/benchmarks/results")

DATASET_LABELS = [
    ("small_100x1000", "100×1k\n0.1 MB"),
    ("medium_1000x2000", "1k×2k\n2 MB"),
    ("large_10000x1000", "10k×1k\n10 MB"),
    ("xlarge_30000x2000", "30k×2k\n59 MB"),
]

TOOL_STYLES = {
    "SeqBench 0.6.0": ("#0072B2", "o", "-", 2.3),
    "AliView 1.33": ("#E69F00", "s", "--", 1.7),
    "UGENE 53.1": ("#009E73", "^", "-.", 1.7),
    "Jalview 2.11.5": ("#D55E00", "D", ":", 1.7),
    "Biopython (CLI)": ("#999999", "v", "--", 1.4),
}


def main() -> None:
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

    fig, axes = plt.subplots(1, 3, figsize=(21.5 / 2.54, 7.6 / 2.54), dpi=300)
    fig.patch.set_facecolor("white")

    # Panel A: Load Time (ms, log10)
    ax = axes[0]
    for tool, (color, marker, ls, lw) in TOOL_STYLES.items():
        ys = [lookup(ds, tool, "median_load_ms") for ds, _ in DATASET_LABELS]
        valid = [(xi, yi) for xi, yi in zip(x, ys) if yi is not None]
        if valid:
            ax.plot(
                [p[0] for p in valid], [p[1] for p in valid],
                color=color, marker=marker, linestyle=ls, linewidth=lw,
                markersize=5.2, label=tool,
            )
    ax.set_yscale("log")
    ax.set_xticks(x)
    ax.set_xticklabels(x_ticks, fontsize=7.2)
    ax.set_ylabel("Median Load Time (ms, log scale)", fontsize=8.0, fontweight="bold")
    ax.set_title("A  Load & Parse Speed", loc="left", fontsize=9.0, fontweight="bold", pad=8)
    ax.grid(axis="y", linestyle=":", alpha=0.45)
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.tick_params(labelsize=7.2)

    # Panel B: Peak RSS Memory (MB, log10)
    ax = axes[1]
    for tool, (color, marker, ls, lw) in TOOL_STYLES.items():
        ys = [lookup(ds, tool, "median_rss_mb") for ds, _ in DATASET_LABELS]
        valid = [(xi, yi) for xi, yi in zip(x, ys) if yi is not None]
        if valid:
            ax.plot(
                [p[0] for p in valid], [p[1] for p in valid],
                color=color, marker=marker, linestyle=ls, linewidth=lw,
                markersize=5.2, label=tool,
            )
    ax.set_yscale("log")
    ax.set_xticks(x)
    ax.set_xticklabels(x_ticks, fontsize=7.2)
    ax.set_ylabel("Peak Memory RSS (MB, log scale)", fontsize=8.0, fontweight="bold")
    ax.set_title("B  Peak Resident Memory", loc="left", fontsize=9.0, fontweight="bold", pad=8)
    ax.grid(axis="y", linestyle=":", alpha=0.45)
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.tick_params(labelsize=7.2)

    # Panel C: SeqBench Retina 2x Viewport Render Frame Time (ms)
    ax = axes[2]
    w_ms = [lookup(ds, "SeqBench 0.6.0", "median_frame_wrapped_ms") or 0.0 for ds, _ in DATASET_LABELS]
    c_ms = [lookup(ds, "SeqBench 0.6.0", "median_frame_continuous_ms") or 0.0 for ds, _ in DATASET_LABELS]
    bar_w = 0.34
    ax.bar(x - bar_w / 2, w_ms, width=bar_w, color="#0072B2", label="Wrapped View")
    ax.bar(x + bar_w / 2, c_ms, width=bar_w, color="#56B4E9", label="Continuous View")
    ax.axhline(16.67, color="#D55E00", linestyle="--", linewidth=1.1, label="60 FPS (16.7 ms)")
    ax.axhline(8.33, color="#009E73", linestyle=":", linewidth=1.1, label="120 FPS (8.3 ms)")
    ax.set_xticks(x)
    ax.set_xticklabels(x_ticks, fontsize=7.2)
    ax.set_ylabel("Retina 2x Frame Time (ms)", fontsize=8.0, fontweight="bold")
    ax.set_title("C  SeqBench Viewport", loc="left", fontsize=9.0, fontweight="bold", pad=8)
    ax.set_ylim(0, max(29.0, max(w_ms + c_ms) * 1.6))
    ax.grid(axis="y", linestyle=":", alpha=0.45)
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.tick_params(labelsize=7.2)
    ax.legend(
        fontsize=6.0, frameon=True, facecolor="white", framealpha=0.95,
        edgecolor="#E5E7EB", loc="upper right", ncol=2,
        handlelength=1.4, columnspacing=0.8, handletextpad=0.4, borderpad=0.35,
    )

    handles, labels = axes[0].get_legend_handles_labels()
    fig.legend(
        handles, labels,
        loc="lower center", ncol=5, frameon=False, fontsize=7.5,
        bbox_to_anchor=(0.50, 0.01),
    )

    fig.subplots_adjust(left=0.075, right=0.985, top=0.88, bottom=0.22, wspace=0.36)
    for ext in ("pdf", "svg"):
        fig.savefig(RESULTS_DIR / f"Figure3_Benchmark.{ext}", facecolor="white")
    fig.savefig(RESULTS_DIR / "Figure3_Benchmark.png", dpi=600, facecolor="white")
    plt.close(fig)
    print(f"Rendered Figure3_Benchmark.{{pdf,svg,png}} in {RESULTS_DIR}")


if __name__ == "__main__":
    main()
