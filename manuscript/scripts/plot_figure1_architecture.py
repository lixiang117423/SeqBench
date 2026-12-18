#!/usr/bin/env python3
"""Render publication-grade Figure 1: SeqBench Architecture & Local-First Workflow.

Conforms to iMeta / Bioinformatics double-column specifications:
  - Canvas width: 180 mm x 102 mm
  - White background, Okabe-Ito + slate academic palette
  - Type 42 editable PDF fonts, SVG, and 600 DPI PNG
"""

from __future__ import annotations

from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyArrowPatch, FancyBboxPatch

REPO_ROOT = Path(__file__).resolve().parents[2]
FIG_DIR = REPO_ROOT / "manuscript" / "figures"


def draw_box(
    ax: plt.Axes,
    x: float,
    y: float,
    w: float,
    h: float,
    title: str,
    body: str,
    fc: str,
    ec: str,
    title_color: str = "#111827",
    body_color: str = "#374151",
    title_size: float = 7.4,
    body_size: float = 6.3,
    lw: float = 1.0,
) -> None:
    box = FancyBboxPatch(
        (x, y),
        w,
        h,
        boxstyle="round,pad=0.004,rounding_size=0.014",
        facecolor=fc,
        edgecolor=ec,
        linewidth=lw,
        zorder=2,
    )
    ax.add_patch(box)
    ax.text(
        x + w / 2.0,
        y + h * 0.72,
        title,
        ha="center",
        va="center",
        fontsize=title_size,
        fontweight="bold",
        color=title_color,
        zorder=3,
    )
    ax.text(
        x + w / 2.0,
        y + h * 0.31,
        body,
        ha="center",
        va="center",
        fontsize=body_size,
        color=body_color,
        linespacing=1.28,
        zorder=3,
    )


def draw_arrow(ax: plt.Axes, x1: float, y1: float, x2: float, y2: float, color: str = "#4B5563") -> None:
    arr = FancyArrowPatch(
        (x1, y1),
        (x2, y2),
        arrowstyle="-|>,head_length=4.5,head_width=2.8",
        color=color,
        linewidth=1.15,
        zorder=4,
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

    # 180 mm x 102 mm double-column figure
    fig, ax = plt.subplots(figsize=(18.0 / 2.54, 10.2 / 2.54), dpi=300)
    fig.patch.set_facecolor("white")
    ax.set_facecolor("white")
    ax.set_xlim(0.0, 1.0)
    ax.set_ylim(0.0, 1.0)
    ax.axis("off")

    # Top Figure Title
    ax.text(
        0.50,
        0.968,
        "SeqBench v0.7.0: Local-First Deterministic Workbench (Human GUI + Agent MCP Dual-Mode)",
        ha="center",
        va="center",
        fontsize=9.2,
        fontweight="bold",
        color="#111827",
    )

    # Layer labels on the left margin
    layer_specs = [
        (0.845, "1. Inputs", "#0072B2"),
        (0.605, "2. Core &\nEngines", "#009E73"),
        (0.350, "3. Desktop\nModules", "#E69F00"),
        (0.110, "4. Outputs &\nProvenance", "#CC79A7"),
    ]
    for ly, ltxt, lcol in layer_specs:
        badge = FancyBboxPatch(
            (0.010, ly - 0.055),
            0.095,
            0.110,
            boxstyle="round,pad=0.008,rounding_size=0.014",
            facecolor=lcol,
            edgecolor="none",
            alpha=0.14,
            zorder=1,
        )
        ax.add_patch(badge)
        ax.text(
            0.0575,
            ly,
            ltxt,
            ha="center",
            va="center",
            fontsize=7.0,
            fontweight="bold",
            color=lcol,
            linespacing=1.18,
            zorder=2,
        )

    # === LAYER 1: Standardized Biological Inputs ===
    draw_box(
        ax, 0.125, 0.785, 0.275, 0.120,
        "Sequence & Construct Files",
        "FASTA (.fa/.faa/.fna) · GenBank (.gb)\nSnapGene Binary (.dna/.prot/.rna)",
        fc="#EFF6FF", ec="#0072B2", title_color="#005A8D",
    )
    draw_box(
        ax, 0.420, 0.785, 0.275, 0.120,
        "Genomic & Structural Annotations",
        "GFF3 Gene Models (.gff3/.gff3.gz)\nPfam / Custom Profile HMMs (.hmm)",
        fc="#EFF6FF", ec="#0072B2", title_color="#005A8D",
    )
    draw_box(
        ax, 0.715, 0.785, 0.270, 0.120,
        "Pre-Import Data Health Gateway",
        "Auto-Fix BOM/CRLF · Dup IDs · GTF→GFF3\nOrphan Parents · .1 Suffix · 1-Based Audit",
        fc="#EFF6FF", ec="#0072B2", title_color="#005A8D",
    )

    # === LAYER 2: Native Core + Process-Isolated Engines ===
    draw_box(
        ax, 0.125, 0.525, 0.275, 0.165,
        "Native Swift Core (macOS arm64)",
        "Zero-Copy UTF-8 mmap Parser\nL1 Cache-Tiled Alignment Stats\n120 FPS Viewport-Locked CoreText\nVirtual Right-Padding (>2M Cells)",
        fc="#ECFDF5", ec="#009E73", title_color="#065F46",
    )
    draw_box(
        ax, 0.420, 0.525, 0.275, 0.165,
        "Process-Isolated Local Engines",
        "MSA: MAFFT · MUSCLE 5 · ClustalO · Kalign\nTree: FastTree · IQ-TREE 3 · RAxML-NG\nDomains: HMMER 3.4 (×3) · Local BLAST+\nOS Child Process · MIT Mere Aggregation",
        fc="#ECFDF5", ec="#009E73", title_color="#065F46",
    )
    draw_box(
        ax, 0.715, 0.525, 0.270, 0.165,
        "Local Deterministic MCP & Win Core",
        "seqbench-mcp (9 Zero-Hallucination Tools)\nJSON-RPC 2.0 Stdio · Zero LLM API Keys\nWindows Companion (Tauri v2 / Rust):\nViewport-Locked Canvas · Opt-In Web APIs",
        fc="#F0FDF4", ec="#009E73", title_color="#065F46",
    )

    # === LAYER 3: Interactive Workbench Modules ===
    w3 = 0.200
    gap3 = 0.020
    x3_0 = 0.125
    draw_box(
        ax, x3_0, 0.275, w3, 0.150,
        "Alignment & SeqLogo",
        "MacVector Classic Grid\nVector SeqLogo (Bits/%)\nIn-Place DNA↔AA · Search\nPairwise Identity Matrix",
        fc="#FFFBEB", ec="#E69F00", title_color="#92400E",
    )
    draw_box(
        ax, x3_0 + (w3 + gap3) * 1, 0.275, w3, 0.150,
        "Phylogeny Studio",
        "NJ / BioNJ / UPGMA / MP\nFastTree / IQ-TREE / RAxML\nRectangular & Circular\nMidpoint / Outgroup Root",
        fc="#FFFBEB", ec="#E69F00", title_color="#92400E",
    )
    draw_box(
        ax, x3_0 + (w3 + gap3) * 2, 0.275, w3, 0.150,
        "Gene Family 3-Panel",
        "Tree + HMMER/InterPro\n+ 5'→3' GFF3 Exon–Intron\nRow-Aligned Tip Guides\nOkabe-Ito / NPG / Cell",
        fc="#FFFBEB", ec="#E69F00", title_color="#92400E",
    )
    draw_box(
        ax, x3_0 + (w3 + gap3) * 3, 0.275, w3, 0.150,
        "Cloning & Bench Protocols",
        "Offline ExPASy ProtParam\nGC% & CpG Island Scanner\n186 NEB Gel + 20/50 µL Mix\nSantaLucia PCR + Protocols",
        fc="#FFFBEB", ec="#E69F00", title_color="#92400E",
    )

    # === LAYER 4: Publication & Reproducibility Deliverables ===
    draw_box(
        ax, 0.125, 0.045, 0.275, 0.130,
        "Publication Vector Graphics",
        "Editable Vector PDF & SVG · 600 DPI PNG\nSeqLogo · Trees · 3-Panel Gene Family\nVirtual Gels · Hydropathy Profiles",
        fc="#FDF2F8", ec="#CC79A7", title_color="#831843",
    )
    draw_box(
        ax, 0.420, 0.045, 0.275, 0.130,
        "Structured Tables & Bench Recipes",
        "Batch ProtParam · HMMER / BLAST TSV\n20/50 µL PCR & Digest Pipetting Sheets\nGlycerol Star-Activity Safeguard Checks",
        fc="#FDF2F8", ec="#CC79A7", title_color="#831843",
    )
    draw_box(
        ax, 0.715, 0.045, 0.270, 0.130,
        "One-Click Reproducibility",
        "Portable .seqbench Archive (macOS↔Win)\nAuto Methods Text (EN/ZH) + BibTeX\nChronological JSON Provenance Log",
        fc="#FDF2F8", ec="#CC79A7", title_color="#831843",
    )

    # Vertical flow arrows between layers
    for xc in (0.262, 0.557, 0.850):
        draw_arrow(ax, xc, 0.782, xc, 0.696, color="#0072B2")
    for xc in (0.225, 0.445, 0.665, 0.885):
        draw_arrow(ax, xc, 0.522, xc, 0.431, color="#009E73")
    for xc in (0.262, 0.557, 0.850):
        draw_arrow(ax, xc, 0.272, xc, 0.181, color="#D97706")

    # Horizontal bidirectional data flow inside Layer 2
    draw_arrow(ax, 0.402, 0.608, 0.418, 0.608, color="#065F46")
    draw_arrow(ax, 0.697, 0.608, 0.713, 0.608, color="#065F46")

    plt.subplots_adjust(left=0.005, right=0.995, top=0.99, bottom=0.01)
    for ext in ("pdf", "svg"):
        fig.savefig(FIG_DIR / f"Figure1_Architecture_Workflow.{ext}", facecolor="white")
    fig.savefig(FIG_DIR / "Figure1_Architecture_Workflow.png", dpi=600, facecolor="white")
    plt.close(fig)
    print(f"Rendered Figure1_Architecture_Workflow (PDF/SVG/600 DPI PNG) to {FIG_DIR}")


if __name__ == "__main__":
    main()
