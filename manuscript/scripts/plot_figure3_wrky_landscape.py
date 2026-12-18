#!/usr/bin/env python3
"""Render publication-grade Figure 3: AtWRKY Conserved SeqLogo & Physicochemical Landscape.

Conforms to iMeta / Bioinformatics double-column specifications (180 mm x 114 mm,
Type 42 PDF fonts, SVG, 600 DPI PNG, Okabe-Ito colorblind-safe palette):
  - Panel A: Conserved 58-aa WRKY domain SeqLogo (85 HMMER PF03106 domains across 72 proteins)
  - Panel B: Theoretical pI vs. Molecular Weight (kDa) across all 72 canonical AtWRKY proteins,
             stratified by HMMER domain architecture (Single-WRKY, Dual-WRKY Group I, and
             Chimeric NB-ARC + WRKY immune receptors AtWRKY16/19/52).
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

REPO_ROOT = Path(__file__).resolve().parents[2]
CASE_DIR = REPO_ROOT / "examples" / "atwrky_tair10"
CASE_OUT = CASE_DIR / "output"
FIG_DIR = REPO_ROOT / "manuscript" / "figures"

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


def extract_wrky_domains(seqs: dict[str, str], domtbl_tsv: Path, window: int = 58) -> tuple[list[str], int, dict[str, str]]:
    cores: list[str] = []
    matched_genes: set[str] = set()
    wrky_counts: Counter[str] = Counter()
    has_nbarc: set[str] = set()
    anchor_re = re.compile(r"W[RK][KRS][YF][GSAEDN][QKED][KQR]")

    with domtbl_tsv.open("r", encoding="utf-8") as fh:
        for row in csv.DictReader(fh, delimiter="\t"):
            seq_id = row["Sequence"]
            dom = row["DomainName"].upper()
            if "NB-ARC" in dom:
                has_nbarc.add(seq_id)
                continue
            if "WRKY" not in dom:
                continue
            wrky_counts[seq_id] += 1
            raw = seqs.get(seq_id, "")
            if not raw:
                continue
            env_from = max(1, int(float(row["EnvFrom"])))
            env_to = min(len(raw), int(float(row["EnvTo"])))
            pad_start = max(0, env_from - 6)
            pad_end = min(len(raw), env_to + 6)
            sub = raw[pad_start:pad_end]
            m = anchor_re.search(sub)
            start = max(0, pad_start + m.start() - 5) if m else max(0, env_from - 1)
            frag = raw[start : start + window]
            if len(frag) < window:
                frag += "-" * (window - len(frag))
            cores.append(frag)
            matched_genes.add(seq_id)

    arch: dict[str, str] = {}
    for seq_id in seqs:
        if seq_id in has_nbarc:
            arch[seq_id] = "Chimeric NB-ARC + WRKY"
        elif wrky_counts[seq_id] >= 2:
            arch[seq_id] = "Dual-WRKY (Group I)"
        else:
            arch[seq_id] = "Single-WRKY (Groups II/III)"
    return cores, len(matched_genes), arch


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
        entropy = -sum((c / n_valid) * math.log2(c / n_valid) for c in counts.values())
        total_bits = max(0.0, occ * (max_bits - entropy))
        stack = sorted(((aa, (c / n_valid) * total_bits) for aa, c in counts.items()), key=lambda kv: kv[1])
        cols.append(stack)
    return cols


def main() -> None:
    FIG_DIR.mkdir(parents=True, exist_ok=True)
    plt.rcParams.update({
        "font.family": "sans-serif",
        "font.sans-serif": ["Arial", "Helvetica", "DejaVu Sans"],
        "pdf.fonttype": 42,
        "ps.fonttype": 42,
        "svg.fonttype": "none",
        "axes.linewidth": 0.8,
    })

    seqs = read_fasta(CASE_DIR / "AtWRKY_TAIR10_proteins.faa")
    cores, n_genes, arch = extract_wrky_domains(seqs, CASE_OUT / "AtWRKY_HMMER_domtblout.tsv", window=58)
    cols = compute_logo_columns(cores)

    with (CASE_OUT / "Table_S1_AtWRKY_ProtParam.tsv").open("r", encoding="utf-8") as fh:
        prot_rows = list(csv.DictReader(fh, delimiter="\t"))

    fig, (ax_a, ax_b) = plt.subplots(
        2, 1,
        figsize=(18.0 / 2.54, 11.6 / 2.54),
        dpi=300,
        gridspec_kw={"height_ratios": [1.0, 1.15], "hspace": 0.42, "left": 0.085, "right": 0.975, "top": 0.94, "bottom": 0.085},
    )
    fig.patch.set_facecolor("white")

    # === Panel A: Conserved WRKY SeqLogo ===
    ax_a.set_facecolor("white")
    fp = FontProperties(family="sans-serif", weight="bold")
    for x, stack in enumerate(cols, start=1):
        y = 0.0
        for letter, height in stack:
            if height < 0.04:
                continue
            tp = TextPath((0, 0), letter, size=1.0, prop=fp)
            bb = tp.get_extents()
            trans = (
                Affine2D()
                .translate(-bb.xmin, -bb.ymin)
                .scale(0.88 / max(1e-6, bb.width), height / max(1e-6, bb.height))
                .translate(x - 0.44, y)
            )
            ax_a.add_patch(PathPatch(tp.transformed(trans), facecolor=AA_COLORS.get(letter, "#333333"), edgecolor="none"))
            y += height

    ax_a.axvspan(5.5, 12.5, color="#E69F00", alpha=0.12, zorder=0)
    ax_a.text(9.0, 4.42, "WRKYGQK heptapeptide", ha="center", va="bottom", fontsize=7.3, fontweight="bold", color="#B45309")
    ax_a.set_xlim(0.3, len(cols) + 0.7)
    ax_a.set_ylim(0, 4.82)
    ax_a.set_yticks([0, 1, 2, 3, 4])
    ax_a.set_xticks([1, 10, 20, 30, 40, 50, 58])
    ax_a.set_xlabel("Conserved WRKY Domain Core Position (aa)", fontsize=8.0, fontweight="bold")
    ax_a.set_ylabel("Information (bits)", fontsize=8.0, fontweight="bold")
    ax_a.set_title(
        rf"A   Conserved $\it{{Arabidopsis\ thaliana}}$ WRKY Domain Logo ({len(cores)} HMMER domains across {n_genes} canonical proteins)",
        fontsize=8.6, fontweight="bold", loc="left", pad=6,
    )
    ax_a.spines["top"].set_visible(False)
    ax_a.spines["right"].set_visible(False)
    ax_a.tick_params(labelsize=7.3)

    # === Panel B: ProtParam MW vs Theoretical pI Landscape ===
    ax_b.set_facecolor("white")
    styles = {
        "Single-WRKY (Groups II/III)": ("#0072B2", "o", 30, 0.80),
        "Dual-WRKY (Group I)": ("#E69F00", "s", 36, 0.90),
        "Chimeric NB-ARC + WRKY": ("#009E73", "D", 56, 0.98),
    }
    counts_by_group: Counter[str] = Counter()
    for grp, (col, mk, sz, alp) in styles.items():
        sub = [r for r in prot_rows if arch.get(r["Sequence_ID"]) == grp]
        counts_by_group[grp] = len(sub)
        xs = [float(r["Theoretical_pI"]) for r in sub]
        ys = [float(r["MW_kDa"]) for r in sub]
        ax_b.scatter(
            xs, ys, c=col, marker=mk, s=sz, alpha=alp,
            edgecolors="#FFFFFF", linewidths=0.5, zorder=4 if "Chimeric" in grp else 3,
            label=f"{grp} (n = {len(sub)})",
        )

    ax_b.axvline(7.0, color="#9CA3AF", linestyle="--", linewidth=0.9, zorder=1)
    ax_b.text(7.06, 224, "pI = 7.0", fontsize=6.6, color="#6B7280", va="top")

    # Callout labels for the 3 chimeric TIR-NBS-LRR-WRKY immune receptors + extremes
    callouts = {
        "AtWRKY19_AT4G12020.2": ("AtWRKY19 (210.3 kDa, 2×WRKY+NB-ARC)", (-162, -3)),
        "AtWRKY16_AT5G45050.1": ("AtWRKY16 / TTR1 (155.1 kDa)", (10, 5)),
        "AtWRKY52_AT5G45260.1": ("AtWRKY52 / RRS1 (145.6 kDa)", (10, -10)),
        "AtWRKY10_AT1G55600.1": ("AtWRKY10 (pI 4.25)", (8, 9)),
    }
    for r in prot_rows:
        sid = r["Sequence_ID"]
        if sid in callouts:
            lbl, offset = callouts[sid]
            ax_b.annotate(
                lbl,
                xy=(float(r["Theoretical_pI"]), float(r["MW_kDa"])),
                xytext=offset,
                textcoords="offset points",
                fontsize=6.6,
                fontweight="bold" if "NB-ARC" in arch.get(sid, "") else "normal",
                color="#065F46" if "NB-ARC" in arch.get(sid, "") else "#374151",
                arrowprops={"arrowstyle": "-", "color": "#6B7280", "lw": 0.6},
                zorder=5,
            )

    ax_b.set_xlim(3.9, 10.3)
    ax_b.set_ylim(0, 232)
    ax_b.set_xlabel("Theoretical Isoelectric Point (pI)", fontsize=8.0, fontweight="bold")
    ax_b.set_ylabel("Molecular Weight (kDa)", fontsize=8.0, fontweight="bold")
    ax_b.set_title(
        "B   Offline ExPASy ProtParam Physicochemical Landscape Stratified by HMMER Domain Architecture (n = 72)",
        fontsize=8.6, fontweight="bold", loc="left", pad=6,
    )
    ax_b.grid(axis="both", linestyle=":", alpha=0.40, color="#9CA3AF")
    ax_b.spines["top"].set_visible(False)
    ax_b.spines["right"].set_visible(False)
    ax_b.tick_params(labelsize=7.3)
    ax_b.legend(loc="upper right", fontsize=6.8, frameon=True, facecolor="white", edgecolor="#E5E7EB")

    # Compact summary annotation box
    ax_b.text(
        0.985, 0.56,
        "Length: 109–1,895 aa (median 322.5)\n"
        "MW: 12.95–210.32 kDa (median 35.68)\n"
        "GRAVY: −1.153 to −0.202 (100% hydrophilic)\n"
        "Instability Index ≥40: 67/72 (93.1%)",
        transform=ax_b.transAxes,
        ha="right", va="top", fontsize=6.4, color="#374151",
        bbox={"boxstyle": "round,pad=0.35", "facecolor": "#F9FAFB", "edgecolor": "#D1D5DB", "linewidth": 0.7},
    )

    for ext in ("pdf", "svg"):
        fig.savefig(FIG_DIR / f"Figure3_AtWRKY_SeqLogo_ProtParam.{ext}", facecolor="white")
    fig.savefig(FIG_DIR / "Figure3_AtWRKY_SeqLogo_ProtParam.png", dpi=600, facecolor="white")
    plt.close(fig)
    print(f"Rendered Figure3_AtWRKY_SeqLogo_ProtParam (counts={dict(counts_by_group)}) to {FIG_DIR}")


if __name__ == "__main__":
    main()
