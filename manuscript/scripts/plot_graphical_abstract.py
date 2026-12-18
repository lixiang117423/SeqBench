#!/usr/bin/env python3
"""Render publication-grade iMeta Graphical Abstract for SeqBench.

Conforms to iMeta double-column / Graphical Abstract specifications:
  - Canvas size: 180 mm x 100 mm (landscape 9:5)
  - White background, Okabe-Ito colorblind-safe palette
  - Type 42 editable PDF fonts, SVG, and 600 DPI PNG
  - Embeds verified 5-replicate M4 benchmark data & AtWRKY 3-panel miniature
"""

from __future__ import annotations

from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyArrowPatch, FancyBboxPatch, Rectangle

REPO_ROOT = Path(__file__).resolve().parents[2]
FIG_DIR = REPO_ROOT / "manuscript" / "figures"

# Okabe-Ito + slate academic palette
BLUE = "#0072B2"
TEAL = "#009E73"
AMBER = "#E69F00"
VERMILION = "#D55E00"
PURPLE = "#CC79A7"
SLATE_900 = "#111827"
SLATE_700 = "#374151"
SLATE_500 = "#6B7280"
SLATE_300 = "#D1D5DB"
SLATE_100 = "#F3F4F6"


def draw_panel_card(
    ax: plt.Axes,
    x: float,
    y: float,
    w: float,
    h: float,
    step_num: str,
    title: str,
    accent: str,
    bg: str = "#FFFFFF",
) -> None:
    card = FancyBboxPatch(
        (x, y),
        w,
        h,
        boxstyle="round,pad=0.002,rounding_size=0.016",
        facecolor=bg,
        edgecolor=accent,
        linewidth=1.15,
        zorder=1,
    )
    ax.add_patch(card)

    # Header band
    header_h = 0.072
    header = FancyBboxPatch(
        (x, y + h - header_h),
        w,
        header_h,
        boxstyle="round,pad=0.002,rounding_size=0.014",
        facecolor=accent,
        edgecolor="none",
        zorder=2,
    )
    ax.add_patch(header)
    # Square off bottom corners of header band
    ax.add_patch(
        Rectangle(
            (x - 0.002, y + h - header_h - 0.002),
            w + 0.004,
            0.018,
            facecolor=accent,
            edgecolor="none",
            zorder=2,
        )
    )
    ax.text(
        x + 0.014,
        y + h - header_h / 2.0,
        f"{step_num}  {title}",
        ha="left",
        va="center",
        fontsize=7.3,
        fontweight="bold",
        color="#FFFFFF",
        zorder=3,
    )


def draw_chip(
    ax: plt.Axes,
    x: float,
    y: float,
    w: float,
    h: float,
    label: str,
    fc: str,
    ec: str,
    tc: str,
    fontsize: float = 5.9,
    bold: bool = True,
) -> None:
    box = FancyBboxPatch(
        (x, y),
        w,
        h,
        boxstyle="round,pad=0.002,rounding_size=0.010",
        facecolor=fc,
        edgecolor=ec,
        linewidth=0.85,
        zorder=3,
    )
    ax.add_patch(box)
    ax.text(
        x + w / 2.0,
        y + h / 2.0,
        label,
        ha="center",
        va="center",
        fontsize=fontsize,
        fontweight="bold" if bold else "normal",
        color=tc,
        linespacing=1.18,
        zorder=4,
    )


def draw_arrow(
    ax: plt.Axes,
    x1: float,
    y1: float,
    x2: float,
    y2: float,
    color: str = SLATE_700,
    lw: float = 1.6,
    head_len: float = 5.5,
    head_w: float = 3.6,
) -> None:
    arr = FancyArrowPatch(
        (x1, y1),
        (x2, y2),
        arrowstyle=f"-|>,head_length={head_len},head_width={head_w}",
        color=color,
        linewidth=lw,
        zorder=5,
    )
    ax.add_patch(arr)


def main() -> None:
    FIG_DIR.mkdir(parents=True, exist_ok=True)
    plt.rcParams.update({
        "font.family": "sans-serif",
        "font.sans-serif": ["Arial", "Helvetica", "DejaVu Sans"],
        "pdf.fonttype": 42,
        "ps.fonttype": 42,
        "svg.fonttype": "none",
    })

    # 180 mm x 100 mm landscape Graphical Abstract
    fig = plt.figure(figsize=(18.0 / 2.54, 10.0 / 2.54), dpi=300)
    fig.patch.set_facecolor("white")

    # Full-canvas background axis
    ax = fig.add_axes([0.0, 0.0, 1.0, 1.0])
    ax.set_facecolor("white")
    ax.set_xlim(0.0, 1.0)
    ax.set_ylim(0.0, 1.0)
    ax.axis("off")

    # ==================== TOP BANNER ====================
    banner = FancyBboxPatch(
        (0.015, 0.865),
        0.970,
        0.115,
        boxstyle="round,pad=0.002,rounding_size=0.014",
        facecolor="#F8FAFC",
        edgecolor="#CBD5E1",
        linewidth=0.9,
        zorder=1,
    )
    ax.add_patch(banner)
    # Left accent bar on banner
    ax.add_patch(Rectangle((0.015, 0.865), 0.008, 0.115, facecolor=BLUE, edgecolor="none", zorder=2))

    ax.text(
        0.505,
        0.942,
        "SeqBench: Local-First Native Workbench from Raw Sequences to Reproducible Publications",
        ha="center",
        va="center",
        fontsize=9.3,
        fontweight="bold",
        color=SLATE_900,
        zorder=3,
    )
    ax.text(
        0.505,
        0.893,
        "MIT Open Source  ·  Swift macOS + Tauri Windows  ·  10 Local Engines  ·  Zero-Hallucination MCP (9 Tools)  ·  Data Health Gateway",
        ha="center",
        va="center",
        fontsize=6.15,
        color=SLATE_700,
        zorder=3,
    )

    # ==================== 3-COLUMN LAYOUT ====================
    y_bot = 0.028
    h_card = 0.808
    w1, w2, w3 = 0.296, 0.312, 0.320
    x1 = 0.015
    x2 = x1 + w1 + 0.021
    x3 = x2 + w2 + 0.021

    # Connecting arrows between columns
    draw_arrow(ax, x1 + w1 + 0.003, 0.45, x2 - 0.003, 0.45, color=BLUE, lw=2.0)
    draw_arrow(ax, x2 + w2 + 0.003, 0.45, x3 - 0.003, 0.45, color=TEAL, lw=2.0)

    # ---------- COLUMN 1: UNIFIED LOCAL-FIRST CORE ----------
    draw_panel_card(ax, x1, y_bot, w1, h_card, "1", "Unified Local-First Core", BLUE, bg="#FFFFFF")

    # Input chips (2x2 grid)
    ax.text(x1 + 0.014, 0.735, "Standardized Inputs", ha="left", va="center", fontsize=6.4, fontweight="bold", color=BLUE, zorder=3)
    cw = (w1 - 0.038) / 2.0
    ch = 0.068
    draw_chip(ax, x1 + 0.014, 0.646, cw, ch, "FASTA / GenBank\nSnapGene Binary", "#EFF6FF", "#93C5FD", "#1E3A8A", fontsize=5.7)
    draw_chip(ax, x1 + 0.024 + cw, 0.646, cw, ch, "GFF3 Gene Models\n(.gff3 / .gff3.gz)", "#EFF6FF", "#93C5FD", "#1E3A8A", fontsize=5.7)
    draw_chip(ax, x1 + 0.014, 0.566, cw, ch, "Pfam / Custom\nProfile HMM (.hmm)", "#EFF6FF", "#93C5FD", "#1E3A8A", fontsize=5.7)
    draw_chip(ax, x1 + 0.024 + cw, 0.566, cw, ch, "Newick Trees &\n.seqbench Archive", "#EFF6FF", "#93C5FD", "#1E3A8A", fontsize=5.7)

    # Down arrow into engine core
    draw_arrow(ax, x1 + w1 / 2.0, 0.560, x1 + w1 / 2.0, 0.515, color=BLUE, lw=1.4, head_len=4.5, head_w=3.0)

    # Core engine box
    core_box = FancyBboxPatch(
        (x1 + 0.014, 0.218),
        w1 - 0.028,
        0.288,
        boxstyle="round,pad=0.002,rounding_size=0.012",
        facecolor="#F0FDF4",
        edgecolor=TEAL,
        linewidth=1.0,
        zorder=2,
    )
    ax.add_patch(core_box)
    ax.text(
        x1 + w1 / 2.0,
        0.483,
        "10 Process-Isolated Local Engines",
        ha="center",
        va="center",
        fontsize=6.5,
        fontweight="bold",
        color="#065F46",
        zorder=3,
    )

    engine_rows = [
        ("MSA (4)", "MAFFT · MUSCLE 5 · ClustalO · Kalign", 0.432),
        ("Tree (3)", "FastTree · IQ-TREE 3 · RAxML-NG", 0.376),
        ("HMM (3)", "HMMER 3.4 (hmmsearch/scan/press)", 0.320),
        ("Offline", "ProtParam · 186 NEB Gel · PCR Design", 0.264),
    ]
    for tag, desc, ry in engine_rows:
        draw_chip(ax, x1 + 0.020, ry - 0.019, 0.058, 0.038, tag, "#D1FAE5", TEAL, "#065F46", fontsize=5.3)
        ax.text(x1 + 0.084, ry, desc, ha="left", va="center", fontsize=5.15, color=SLATE_900, zorder=4)

    # Privacy + Architecture bottom badges
    draw_chip(
        ax,
        x1 + 0.014,
        0.125,
        w1 - 0.028,
        0.068,
        "Pre-Import Data Health & GFF3/FASTA Auto-Repair\nZero-Hallucination Local MCP Server (9 Tools)",
        "#F8FAFC",
        "#94A3B8",
        SLATE_900,
        fontsize=5.4,
        bold=False,
    )
    draw_chip(
        ax,
        x1 + 0.014,
        0.048,
        w1 - 0.028,
        0.056,
        "Offline-by-Default Privacy  (Opt-In EBI / NCBI)",
        "#FEF3C7",
        AMBER,
        "#92400E",
        fontsize=5.8,
        bold=True,
    )

    # ---------- COLUMN 2: NATIVE SPEED & MEMORY ADVANTAGE ----------
    draw_panel_card(ax, x2, y_bot, w2, h_card, "2", "Native Speed & Memory", TEAL, bg="#FFFFFF")

    # Top mini-chart: Peak RSS at 58.62 MB (30,000 x 2,000)
    ax.text(
        x2 + w2 / 2.0,
        0.736,
        "Peak Memory at 30,000 × 2,000 (58.62 MB)",
        ha="center",
        va="center",
        fontsize=6.4,
        fontweight="bold",
        color=SLATE_900,
        zorder=3,
    )
    ax.text(
        x2 + w2 / 2.0,
        0.706,
        "Apple M4 · 5 Replicates · OS /usr/bin/time -l",
        ha="center",
        va="center",
        fontsize=5.3,
        color=SLATE_500,
        zorder=3,
    )

    ax_mem = fig.add_axes([x2 + 0.068, 0.478, w2 - 0.088, 0.205])
    ax_mem.set_facecolor("#FFFFFF")
    tools = ["Jalview", "UGENE", "AliView", "SeqBench"]
    rss_vals = [488.9, 319.2, 270.1, 155.1]
    colors = ["#CBD5E1", "#CBD5E1", "#94A3B8", BLUE]
    ratios = ["3.15×", "2.06×", "1.74×", "1.0× (Best)"]
    y_pos = [0, 1, 2, 3]
    bars = ax_mem.barh(y_pos, rss_vals, height=0.58, color=colors, edgecolor="none", zorder=3)
    ax_mem.set_yticks(y_pos)
    ax_mem.set_yticklabels(tools, fontsize=5.7, fontweight="bold", color=SLATE_900)
    ax_mem.set_xlim(0, 720)
    ax_mem.set_xticks([0, 200, 400, 600])
    ax_mem.set_xlabel("Peak RSS (MB)", fontsize=5.5, color=SLATE_700, labelpad=2)
    ax_mem.tick_params(axis="x", labelsize=5.2, colors=SLATE_700, length=2.5, pad=1.5)
    ax_mem.tick_params(axis="y", length=0, pad=3)
    ax_mem.xaxis.grid(True, linestyle=":", linewidth=0.5, color=SLATE_300, zorder=0)
    for spine in ("top", "right"):
        ax_mem.spines[spine].set_visible(False)
    for spine in ("left", "bottom"):
        ax_mem.spines[spine].set_color(SLATE_300)
        ax_mem.spines[spine].set_linewidth(0.7)

    for idx, (bar, val, rat) in enumerate(zip(bars, rss_vals, ratios)):
        lbl_col = BLUE if idx == 3 else SLATE_700
        fw = "bold" if idx == 3 else "normal"
        ax_mem.text(
            val + 10,
            bar.get_y() + bar.get_height() / 2.0,
            f"{val:.1f} ({rat})" if idx < 3 else f"{val:.1f} MB",
            ha="left",
            va="center",
            fontsize=5.2,
            fontweight=fw,
            color=lbl_col,
        )

    # Highlight pill between charts
    draw_chip(
        ax,
        x2 + 0.016,
        0.362,
        w2 - 0.032,
        0.044,
        "1.74×–3.15× Lower Peak RAM  ·  2.3–478 ms Load",
        "#ECFDF5",
        TEAL,
        "#065F46",
        fontsize=5.55,
        bold=True,
    )

    # Bottom mini-chart: Retina 2x Interactive Frame Time
    ax.text(
        x2 + w2 / 2.0,
        0.330,
        "Retina 2× Viewport Latency (100–30k Seqs)",
        ha="center",
        va="center",
        fontsize=6.2,
        fontweight="bold",
        color=SLATE_900,
        zorder=3,
    )

    ax_fps = fig.add_axes([x2 + 0.088, 0.088, w2 - 0.106, 0.214])
    ax_fps.set_facecolor("#FFFFFF")
    modes = ["Continuous\n(213–278 FPS)", "Wrapped\n(400–500 FPS)"]
    min_ms = [3.6, 2.0]
    max_ms = [4.7, 2.5]
    bar_cols = [AMBER, TEAL]

    ax_fps.barh([0, 1], max_ms, height=0.48, color=bar_cols, alpha=0.88, zorder=3)
    ax_fps.axvline(8.33, color=VERMILION, linestyle="--", linewidth=1.0, zorder=4)
    ax_fps.text(8.55, 1.32, "120 FPS\n(8.3 ms)", ha="left", va="top", fontsize=5.0, fontweight="bold", color=VERMILION)
    ax_fps.set_yticks([0, 1])
    ax_fps.set_yticklabels(modes, fontsize=5.0, fontweight="bold", color=SLATE_900)
    ax_fps.set_xlim(0, 11.8)
    ax_fps.set_ylim(-0.5, 1.55)
    ax_fps.set_xlabel("Frame Time (ms/frame; lower is better)", fontsize=5.3, color=SLATE_700, labelpad=2)
    ax_fps.tick_params(axis="x", labelsize=5.1, colors=SLATE_700, length=2.5, pad=1.5)
    ax_fps.tick_params(axis="y", length=0, pad=3)
    ax_fps.xaxis.grid(True, linestyle=":", linewidth=0.5, color=SLATE_300, zorder=0)
    for spine in ("top", "right"):
        ax_fps.spines[spine].set_visible(False)
    for spine in ("left", "bottom"):
        ax_fps.spines[spine].set_color(SLATE_300)
        ax_fps.spines[spine].set_linewidth(0.7)

    for idx, (lo, hi) in enumerate(zip(min_ms, max_ms)):
        ax_fps.text(
            hi + 0.22,
            idx,
            f"{lo:.1f}–{hi:.1f} ms",
            ha="left",
            va="center",
            fontsize=5.2,
            fontweight="bold",
            color=SLATE_900,
        )

    # ---------- COLUMN 3: PUBLICATION FIGURES & PROVENANCE ----------
    draw_panel_card(ax, x3, y_bot, w3, h_card, "3", "Publication Graphics & Provenance", PURPLE, bg="#FFFFFF")

    ax.text(
        x3 + w3 / 2.0,
        0.736,
        r"End-to-End Case Study: $\mathit{Arabidopsis}$ TAIR10 WRKY",
        ha="center",
        va="center",
        fontsize=6.2,
        fontweight="bold",
        color=SLATE_900,
        zorder=3,
    )
    ax.text(
        x3 + w3 / 2.0,
        0.706,
        "72 Canonical Genes · 85 WRKY + 3 NB-ARC Hits",
        ha="center",
        va="center",
        fontsize=5.4,
        color=SLATE_500,
        zorder=3,
    )

    # Miniature 3-panel Gene Family schematic box
    schem_x = x3 + 0.014
    schem_y = 0.340
    schem_w = w3 - 0.028
    schem_h = 0.344
    ax.add_patch(
        FancyBboxPatch(
            (schem_x, schem_y),
            schem_w,
            schem_h,
            boxstyle="round,pad=0.002,rounding_size=0.010",
            facecolor="#FAFAFA",
            edgecolor="#E5E7EB",
            linewidth=0.85,
            zorder=2,
        )
    )

    # Column sub-headers inside 3-panel schematic
    sub_y = schem_y + schem_h - 0.024
    ax.text(schem_x + 0.046, sub_y, "A. Tree", ha="center", va="center", fontsize=5.4, fontweight="bold", color=SLATE_700, zorder=3)
    ax.text(schem_x + 0.146, sub_y, "B. Dual-HMM", ha="center", va="center", fontsize=5.4, fontweight="bold", color=SLATE_700, zorder=3)
    ax.text(schem_x + 0.244, sub_y, "C. 5'→3' GFF3", ha="center", va="center", fontsize=5.4, fontweight="bold", color=SLATE_700, zorder=3)

    # 5 representative rows (Group I dual-WRKY, Group II/III single-WRKY, and the 3 chimeric NLR-WRKY)
    row_ys = [0.618, 0.562, 0.506, 0.450, 0.394]
    row_labels = ["AtWRKY33", "AtWRKY40", "AtWRKY19*", "AtWRKY16*", "AtWRKY52*"]
    is_chimeric = [False, False, True, True, True]

    # Draw simplified tree branches on the left of schematic
    tx0 = schem_x + 0.010
    tx1 = schem_x + 0.026
    tx2 = schem_x + 0.044
    tx3 = schem_x + 0.060
    # Root trunk connecting upper clade (rows 0-1) and lower chimeric clade (rows 2-4)
    ax.plot([tx0, tx0], [0.590, 0.450], color=SLATE_700, lw=0.85, zorder=3)
    ax.plot([tx0, tx1], [0.590, 0.590], color=SLATE_700, lw=0.85, zorder=3)
    ax.plot([tx1, tx1], [row_ys[0], row_ys[1]], color=SLATE_700, lw=0.85, zorder=3)
    ax.plot([tx1, tx3], [row_ys[0], row_ys[0]], color=SLATE_700, lw=0.85, zorder=3)
    ax.plot([tx1, tx3], [row_ys[1], row_ys[1]], color=SLATE_700, lw=0.85, zorder=3)

    ax.plot([tx0, tx1], [0.450, 0.450], color=VERMILION, lw=0.95, zorder=3)
    ax.plot([tx1, tx1], [row_ys[2], 0.422], color=VERMILION, lw=0.95, zorder=3)
    ax.plot([tx1, tx3], [row_ys[2], row_ys[2]], color=VERMILION, lw=0.95, zorder=3)
    ax.plot([tx1, tx2], [0.422, 0.422], color=VERMILION, lw=0.95, zorder=3)
    ax.plot([tx2, tx2], [row_ys[3], row_ys[4]], color=VERMILION, lw=0.95, zorder=3)
    ax.plot([tx2, tx3], [row_ys[3], row_ys[3]], color=VERMILION, lw=0.95, zorder=3)
    ax.plot([tx2, tx3], [row_ys[4], row_ys[4]], color=VERMILION, lw=0.95, zorder=3)
    ax.text(tx2 - 0.002, 0.426, "100", ha="right", va="bottom", fontsize=4.6, fontweight="bold", color=VERMILION, zorder=4)

    # Row labels + domain bars + exon-intron tracks
    dom_x0 = schem_x + 0.112
    dom_w = 0.072
    gff_x0 = schem_x + 0.200
    gff_w = 0.080

    # Domain definitions: list of (start_frac, end_frac, color)
    domains = [
        [(0.28, 0.46, BLUE), (0.64, 0.82, BLUE)],                       # AtWRKY33 (Dual WRKY)
        [(0.45, 0.65, BLUE)],                                           # AtWRKY40 (Single WRKY)
        [(0.24, 0.36, BLUE), (0.40, 0.50, BLUE), (0.58, 0.80, VERMILION)],  # AtWRKY19 (Dual WRKY + NB-ARC)
        [(0.14, 0.36, VERMILION), (0.76, 0.92, BLUE)],                  # AtWRKY16/TTR1
        [(0.16, 0.38, VERMILION), (0.78, 0.94, BLUE)],                  # AtWRKY52/RRS1
    ]
    # Exon definitions: list of (start_frac, end_frac)
    exons = [
        [(0.06, 0.22), (0.30, 0.52), (0.62, 0.78), (0.84, 0.94)],
        [(0.10, 0.35), (0.48, 0.72), (0.80, 0.92)],
        [(0.04, 0.16), (0.22, 0.38), (0.46, 0.62), (0.70, 0.82), (0.88, 0.96)],
        [(0.05, 0.18), (0.25, 0.44), (0.52, 0.66), (0.74, 0.85), (0.90, 0.97)],
        [(0.05, 0.19), (0.26, 0.45), (0.53, 0.67), (0.75, 0.86), (0.90, 0.97)],
    ]

    for ry, lbl, chim, doms, exs in zip(row_ys, row_labels, is_chimeric, domains, exons):
        ax.text(
            tx3 + 0.003,
            ry,
            lbl,
            ha="left",
            va="center",
            fontsize=4.7,
            fontweight="bold" if chim else "normal",
            color=VERMILION if chim else SLATE_900,
            zorder=4,
        )
        # Protein backbone
        ax.plot([dom_x0, dom_x0 + dom_w], [ry, ry], color="#9CA3AF", lw=1.0, zorder=3)
        for s_f, e_f, dcol in doms:
            ax.add_patch(
                FancyBboxPatch(
                    (dom_x0 + s_f * dom_w, ry - 0.011),
                    (e_f - s_f) * dom_w,
                    0.022,
                    boxstyle="round,pad=0.001,rounding_size=0.004",
                    facecolor=dcol,
                    edgecolor="none",
                    zorder=4,
                )
            )
        # Gene backbone + exons
        ax.plot([gff_x0, gff_x0 + gff_w], [ry, ry], color="#9CA3AF", lw=0.8, zorder=3)
        for s_f, e_f in exs:
            ax.add_patch(
                Rectangle(
                    (gff_x0 + s_f * gff_w, ry - 0.009),
                    (e_f - s_f) * gff_w,
                    0.018,
                    facecolor=TEAL if not chim else AMBER,
                    edgecolor="none",
                    zorder=4,
                )
            )

    # Mini legend at bottom of schematic
    leg_y = schem_y + 0.018
    ax.add_patch(Rectangle((schem_x + 0.014, leg_y - 0.007), 0.014, 0.014, facecolor=BLUE, edgecolor="none", zorder=4))
    ax.text(schem_x + 0.032, leg_y, "WRKY", ha="left", va="center", fontsize=4.8, color=SLATE_700, zorder=4)
    ax.add_patch(Rectangle((schem_x + 0.078, leg_y - 0.007), 0.014, 0.014, facecolor=VERMILION, edgecolor="none", zorder=4))
    ax.text(schem_x + 0.096, leg_y, "NB-ARC (*Chimeric NLR-WRKY)", ha="left", va="center", fontsize=4.8, color=VERMILION, fontweight="bold", zorder=4)

    # WRKYGQK motif highlight strip
    draw_chip(
        ax,
        x3 + 0.014,
        0.264,
        w3 - 0.028,
        0.056,
        "Vector SeqLogo: Conserved WRKYGQK + C2H2/C2HC\nProtParam: 109–1,895 aa · pI 4.25–9.80 · 100% Hydrophilic",
        "#FDF2F8",
        PURPLE,
        "#831843",
        fontsize=5.35,
        bold=False,
    )

    # Bottom deliverables strip (3 stacked pills)
    draw_chip(
        ax,
        x3 + 0.014,
        0.190,
        w3 - 0.028,
        0.054,
        "Vector PDF/SVG + 600 DPI PNG + PCR/Digest Protocols",
        "#F8FAFC",
        "#94A3B8",
        SLATE_900,
        fontsize=5.3,
        bold=True,
    )
    draw_chip(
        ax,
        x3 + 0.014,
        0.119,
        w3 - 0.028,
        0.054,
        "Portable .seqbench (macOS ↔ Windows Verified)",
        "#EFF6FF",
        BLUE,
        "#1E3A8A",
        fontsize=5.35,
        bold=True,
    )
    draw_chip(
        ax,
        x3 + 0.014,
        0.048,
        w3 - 0.028,
        0.054,
        "1-Click Provenance: Methods (EN/ZH) + BibTeX + JSON",
        "#ECFDF5",
        TEAL,
        "#065F46",
        fontsize=5.55,
        bold=True,
    )

    for ext in ("pdf", "svg"):
        fig.savefig(FIG_DIR / f"Graphical_Abstract.{ext}", facecolor="white")
    fig.savefig(FIG_DIR / "Graphical_Abstract.png", dpi=600, facecolor="white")
    plt.close(fig)
    print(f"Rendered Graphical_Abstract (PDF/SVG/600 DPI PNG) to {FIG_DIR}")


if __name__ == "__main__":
    main()
