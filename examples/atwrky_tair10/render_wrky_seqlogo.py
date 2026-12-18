#!/usr/bin/env python3
"""Render publication-grade Figure 1: AtWRKY conserved WRKYGQK + C2H2/C2HC domain SeqLogo.

Extracts the aligned WRKY domain core from AtWRKY_TAIR10_MAFFT_LINSi.faa (finding the
highest-occupancy WRKYGQK anchor column) and renders vector PDF, SVG, and 600 DPI PNG
using Shannon information content (bits, max log2(20)=4.32) with Okabe-Ito amino-acid
chemistry palette.
"""

from __future__ import annotations

import math
from collections import Counter
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.font_manager import FontProperties
from matplotlib.textpath import TextPath
from matplotlib.patches import PathPatch
from matplotlib.transforms import Affine2D

# Okabe-Ito colorblind-safe amino acid chemistry palette
AA_COLORS = {
    # Basic (R, K, H) -> Blue
    "R": "#0072B2", "K": "#0072B2", "H": "#56B4E9",
    # Acidic (D, E) -> Vermilion
    "D": "#D55E00", "E": "#D55E00",
    # Polar uncharged (Q, N, S, T, Y, C) -> Bluish green / Purple
    "Q": "#009E73", "N": "#009E73", "S": "#009E73", "T": "#009E73",
    "C": "#CC79A7", "Y": "#009E73",
    # Hydrophobic / Aromatic (W, F, L, I, V, M, A, P, G) -> Amber / Charcoal
    "W": "#E69F00", "F": "#E69F00", "L": "#333333", "I": "#333333",
    "V": "#333333", "M": "#333333", "A": "#4D4D4D", "P": "#7A3F9D", "G": "#666666",
}


def read_fasta(path: Path) -> list[tuple[str, str]]:
    records: list[tuple[str, str]] = []
    name = ""
    seq: list[str] = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith(">"):
            if name:
                records.append((name, "".join(seq)))
            name = line[1:].split()[0]
            seq = []
        else:
            seq.append(line.strip())
    if name:
        records.append((name, "".join(seq)))
    return records


def extract_wrky_core(records: list[tuple[str, str]], window: int = 58) -> list[str]:
    """Find each sequence's primary WRKYGQK/WRKYGKK domain and extract a clean ungapped 58-aa core."""
    import re

    cores: list[str] = []
    for _, raw in records:
        s = raw.replace("-", "")
        m = re.search(r"WRKY[GSA][QK][KQR]", s)
        if not m:
            continue
        start = max(0, m.start() - 5)
        frag = s[start : start + window]
        if len(frag) < window:
            frag = frag + "-" * (window - len(frag))
        cores.append(frag)
    return cores


def compute_logo_columns(seqs: list[str]) -> list[list[tuple[str, float]]]:
    n_seq = len(seqs)
    width = len(seqs[0])
    max_bits = math.log2(20.0)
    cols: list[list[tuple[str, float]]] = []
    for col in range(width):
        aa_list = [s[col] for s in seqs if s[col] != "-" and s[col] in AA_COLORS]
        n_valid = len(aa_list)
        if n_valid == 0:
            cols.append([])
            continue
        occ = n_valid / n_seq
        counts = Counter(aa_list)
        entropy = 0.0
        for c in counts.values():
            p = c / n_valid
            entropy -= p * math.log2(p)
        total_bits = max(0.0, occ * (max_bits - entropy))
        stack = [(aa, (c / n_valid) * total_bits) for aa, c in counts.items()]
        stack.sort(key=lambda kv: kv[1])
        cols.append(stack)
    return cols


def main() -> None:
    out_dir = Path("/Users/lixiang/Work/02_software/03_macos_tools/MacVector/examples/atwrky_tair10/output")
    msa_path = out_dir / "AtWRKY_TAIR10_MAFFT_LINSi.faa"
    records = read_fasta(msa_path)
    cores = extract_wrky_core(records, window=58)
    cols = compute_logo_columns(cores)

    fig, ax = plt.subplots(figsize=(17.5 / 2.54, 6.2 / 2.54), dpi=300)
    fig.patch.set_facecolor("white")
    ax.set_facecolor("white")

    fp = FontProperties(family="sans-serif", weight="bold")
    for x, stack in enumerate(cols, start=1):
        y = 0.0
        for letter, height in stack:
            if height < 0.04:
                continue
            tp = TextPath((0, 0), letter, size=1.0, prop=fp)
            bb = tp.get_extents()
            sx = 0.88 / max(1e-6, bb.width)
            sy = height / max(1e-6, bb.height)
            trans = (
                Affine2D()
                .translate(-bb.xmin, -bb.ymin)
                .scale(sx, sy)
                .translate(x - 0.44, y)
            )
            patch = PathPatch(
                tp.transformed(trans),
                facecolor=AA_COLORS.get(letter, "#333333"),
                edgecolor="none",
            )
            ax.add_patch(patch)
            y += height

    # Highlight canonical WRKYGQK motif (positions 6..12)
    ax.axvspan(5.5, 12.5, color="#E69F00", alpha=0.10, zorder=0)
    ax.text(9.0, 4.46, "WRKYGQK heptapeptide", ha="center", va="bottom", fontsize=7.5, fontweight="bold", color="#B45309")

    ax.set_xlim(0.3, len(cols) + 0.7)
    ax.set_ylim(0, 4.75)
    ax.set_yticks([0, 1, 2, 3, 4])
    ax.set_xticks([1, 10, 20, 30, 40, 50, 58])
    ax.set_xlabel("Conserved WRKY Domain Core Position (aa)", fontsize=8.5, fontweight="bold")
    ax.set_ylabel("Information (bits)", fontsize=8.5, fontweight="bold")
    ax.set_title(
        rf"$\it{{Arabidopsis\ thaliana}}$ (TAIR10) WRKY Domain Sequence Logo ($n = {len(cores)}$ sequences)",
        fontsize=9.5,
        fontweight="bold",
        pad=10,
    )
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.tick_params(labelsize=7.5)

    plt.tight_layout()
    for ext in ("pdf", "svg"):
        fig.savefig(out_dir / f"Figure1_AtWRKY_SeqLogo.{ext}", facecolor="white")
    fig.savefig(out_dir / "Figure1_AtWRKY_SeqLogo.png", dpi=600, facecolor="white")
    plt.close(fig)
    print(f"Rendered Figure1_AtWRKY_SeqLogo (n={len(cores)} WRKY cores, {len(cols)} aa).")


if __name__ == "__main__":
    main()
