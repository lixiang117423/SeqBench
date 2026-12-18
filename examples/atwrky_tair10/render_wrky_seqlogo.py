#!/usr/bin/env python3
"""Render publication-grade Figure 1: AtWRKY conserved WRKY domain SeqLogo.

Conforms to iMeta / Bioinformatics double-column specifications (180 mm width,
Type 42 PDF fonts, SVG, and 600 DPI PNG). Extracts every HMMER-identified PF03106
WRKY domain instance from `AtWRKY_HMMER_domtblout.tsv`, anchors on the WRKY
heptapeptide inside each domain envelope (capturing canonical WRKYGQK and variant
WRKYGKK / WRKYGEK / WKKYGQK motifs), and plots Shannon information content (bits).
"""

from __future__ import annotations

import csv
import math
import re
from collections import Counter
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.font_manager import FontProperties
from matplotlib.patches import PathPatch
from matplotlib.textpath import TextPath
from matplotlib.transforms import Affine2D

# Okabe-Ito colorblind-safe amino acid chemistry palette
AA_COLORS = {
    "R": "#0072B2", "K": "#0072B2", "H": "#56B4E9",
    "D": "#D55E00", "E": "#D55E00",
    "Q": "#009E73", "N": "#009E73", "S": "#009E73", "T": "#009E73",
    "C": "#CC79A7", "Y": "#009E73",
    "W": "#E69F00", "F": "#E69F00", "L": "#333333", "I": "#333333",
    "V": "#333333", "M": "#333333", "A": "#4D4D4D", "P": "#7A3F9D", "G": "#666666",
}


def read_fasta(path: Path) -> dict[str, str]:
    records: dict[str, str] = {}
    name = ""
    seq: list[str] = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith(">"):
            if name:
                records[name] = "".join(seq).replace("-", "")
            name = line[1:].split()[0]
            seq = []
        else:
            seq.append(line.strip())
    if name:
        records[name] = "".join(seq).replace("-", "")
    return records


def extract_wrky_domains(seqs: dict[str, str], domtbl_tsv: Path, window: int = 58) -> tuple[list[str], int]:
    """Extract anchored 58-aa WRKY domain cores from all HMMER PF03106 domain hits."""
    cores: list[str] = []
    matched_genes: set[str] = set()
    anchor_re = re.compile(r"W[RK][KRS][YF][GSAEDN][QKED][KQR]")

    with domtbl_tsv.open("r", encoding="utf-8") as fh:
        reader = csv.DictReader(fh, delimiter="\t")
        for row in reader:
            domain = (row.get("Domain") or row.get("HMM_Name") or "").upper()
            acc = (row.get("Accession") or row.get("HMM_Accession") or "").upper()
            if "WRKY" not in domain and "PF03106" not in acc:
                continue
            seq_id = row.get("Sequence") or row.get("Target") or ""
            raw = seqs.get(seq_id)
            if not raw:
                continue
            env_from = max(1, int(float(row.get("Env_From") or row.get("Ali_From") or row.get("Start") or 1)))
            env_to = min(len(raw), int(float(row.get("Env_To") or row.get("Ali_To") or row.get("End") or len(raw))))
            # Search within padded HMMER envelope so variant heptapeptides stay aligned
            pad_start = max(0, env_from - 6)
            pad_end = min(len(raw), env_to + 6)
            sub = raw[pad_start:pad_end]
            m = anchor_re.search(sub)
            if m:
                abs_anchor = pad_start + m.start()
                start = max(0, abs_anchor - 5)
            else:
                start = max(0, env_from - 1)
            frag = raw[start : start + window]
            if len(frag) < window:
                frag = frag + "-" * (window - len(frag))
            cores.append(frag)
            matched_genes.add(seq_id)

    return cores, len(matched_genes)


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
    plt.rcParams.update({
        "font.family": "sans-serif",
        "font.sans-serif": ["Arial", "Helvetica", "DejaVu Sans"],
        "pdf.fonttype": 42,
        "ps.fonttype": 42,
        "svg.fonttype": "none",
    })

    case_dir = Path(__file__).resolve().parent
    out_dir = case_dir / "output"
    seqs = read_fasta(case_dir / "AtWRKY_TAIR10_proteins.faa")
    domtbl = out_dir / "AtWRKY_HMMER_domtblout.tsv"
    cores, n_genes = extract_wrky_domains(seqs, domtbl, window=58)
    if not cores:
        raise RuntimeError(f"No WRKY domain cores extracted from {domtbl}")
    cols = compute_logo_columns(cores)

    # iMeta double-column width: 180 mm x 64 mm
    fig, ax = plt.subplots(figsize=(18.0 / 2.54, 6.4 / 2.54), dpi=300)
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

    ax.axvspan(5.5, 12.5, color="#E69F00", alpha=0.11, zorder=0)
    ax.text(9.0, 4.42, "WRKYGQK heptapeptide", ha="center", va="bottom", fontsize=7.5, fontweight="bold", color="#B45309")

    ax.set_xlim(0.3, len(cols) + 0.7)
    ax.set_ylim(0, 4.80)
    ax.set_yticks([0, 1, 2, 3, 4])
    ax.set_xticks([1, 10, 20, 30, 40, 50, 58])
    ax.set_xlabel("Conserved WRKY Domain Core Position (aa)", fontsize=8.5, fontweight="bold")
    ax.set_ylabel("Information (bits)", fontsize=8.5, fontweight="bold")
    ax.set_title(
        rf"$\it{{Arabidopsis\ thaliana}}$ (TAIR10) WRKY Domain Sequence Logo ({len(cores)} HMMER domains across {n_genes} canonical proteins)",
        fontsize=9.0,
        fontweight="bold",
        pad=9,
    )
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.tick_params(labelsize=7.5)

    plt.tight_layout()
    for ext in ("pdf", "svg"):
        fig.savefig(out_dir / f"Figure1_AtWRKY_SeqLogo.{ext}", facecolor="white")
    fig.savefig(out_dir / "Figure1_AtWRKY_SeqLogo.png", dpi=600, facecolor="white")
    plt.close(fig)
    print(f"Rendered Figure1_AtWRKY_SeqLogo ({len(cores)} domains across {n_genes} proteins, {len(cols)} aa).")


if __name__ == "__main__":
    main()
