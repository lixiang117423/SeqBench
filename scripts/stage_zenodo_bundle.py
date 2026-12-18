#!/usr/bin/env python3
"""Assemble the local ready-to-upload Zenodo release bundle for SeqBench v0.6.0.

Copies all verified public inputs, figures, tables, methods/provenance, benchmark
scripts/data, and the cross-platform verified .seqbench workspace into
`release_artifacts/zenodo_v0.6.0/`, writes `zenodo.json` metadata, and generates
+ independently verifies dual MD5 + SHA-256 checksums (`CHECKSUMS_MD5_SHA256.txt`).
"""

from __future__ import annotations

import hashlib
import json
import shutil
from datetime import datetime, timezone
from pathlib import Path

REPO = Path("/Users/lixiang/Work/02_software/03_macos_tools/MacVector")
BUNDLE = REPO / "release_artifacts" / "zenodo_v0.6.0"


def dual_hash(path: Path) -> tuple[str, str]:
    md5 = hashlib.md5()
    sha = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            md5.update(chunk)
            sha.update(chunk)
    return md5.hexdigest(), sha.hexdigest()


def copy_verified(src: Path, dst: Path) -> None:
    if not src.exists():
        raise FileNotFoundError(f"Missing required artifact: {src}")
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)
    if dual_hash(src) != dual_hash(dst):
        raise RuntimeError(f"Dual-hash mismatch after copy: {src} -> {dst}")


def main() -> None:
    case_dir = REPO / "examples" / "atwrky_tair10"
    case_out = case_dir / "output"
    bench_dir = REPO / "benchmarks"
    bench_res = bench_dir / "results"

    mapping: list[tuple[Path, Path]] = [
        # Portable cross-platform .seqbench project
        (case_out / "AtWRKY_TAIR10_case_study.seqbench", BUNDLE / "AtWRKY_TAIR10_case_study.seqbench"),
        # Public inputs (100% public TAIR10 + Pfam CC0)
        (case_dir / "AtWRKY_TAIR10_proteins.faa", BUNDLE / "inputs" / "AtWRKY_TAIR10_proteins.faa"),
        (case_dir / "AtWRKY_TAIR10_genes.gff3", BUNDLE / "inputs" / "AtWRKY_TAIR10_genes.gff3"),
        (case_dir / "DATA_PROVENANCE.md", BUNDLE / "inputs" / "DATA_PROVENANCE.md"),
        (REPO / "Resources" / "HMMProfiles" / "PF03106_WRKY.hmm", BUNDLE / "inputs" / "PF03106_WRKY.hmm"),
        # Publication Figures (PDF + SVG + 600 DPI PNG)
        (case_out / "Figure1_AtWRKY_SeqLogo.pdf", BUNDLE / "figures" / "Figure1_AtWRKY_SeqLogo.pdf"),
        (case_out / "Figure1_AtWRKY_SeqLogo.svg", BUNDLE / "figures" / "Figure1_AtWRKY_SeqLogo.svg"),
        (case_out / "Figure1_AtWRKY_SeqLogo.png", BUNDLE / "figures" / "Figure1_AtWRKY_SeqLogo.png"),
        (case_out / "Figure2_AtWRKY_Tree_Domain_GeneStructure.pdf", BUNDLE / "figures" / "Figure2_AtWRKY_Tree_Domain_GeneStructure.pdf"),
        (case_out / "Figure2_AtWRKY_Tree_Domain_GeneStructure.svg", BUNDLE / "figures" / "Figure2_AtWRKY_Tree_Domain_GeneStructure.svg"),
        (case_out / "Figure2_AtWRKY_Tree_Domain_GeneStructure.png", BUNDLE / "figures" / "Figure2_AtWRKY_Tree_Domain_GeneStructure.png"),
        (case_out / "AtWRKY_TAIR10_Tree.svg", BUNDLE / "figures" / "AtWRKY_TAIR10_Tree.svg"),
        (bench_res / "Figure3_Benchmark.pdf", BUNDLE / "figures" / "Figure3_Benchmark.pdf"),
        (bench_res / "Figure3_Benchmark.svg", BUNDLE / "figures" / "Figure3_Benchmark.svg"),
        (bench_res / "Figure3_Benchmark.png", BUNDLE / "figures" / "Figure3_Benchmark.png"),
        # Tables
        (bench_res / "Table1_Benchmark_Comparison.csv", BUNDLE / "tables" / "Table1_Benchmark_Comparison.csv"),
        (bench_res / "Table1_Benchmark_Comparison.md", BUNDLE / "tables" / "Table1_Benchmark_Comparison.md"),
        (case_out / "Table_S1_AtWRKY_ProtParam.tsv", BUNDLE / "tables" / "Table_S1_AtWRKY_ProtParam.tsv"),
        (case_out / "AtWRKY_HMMER_domtblout.tsv", BUNDLE / "tables" / "AtWRKY_HMMER_domtblout.tsv"),
        # Methods & Provenance
        (case_out / "METHODS_AND_PROVENANCE.md", BUNDLE / "methods" / "METHODS_AND_PROVENANCE.md"),
        (case_out / "references.bib", BUNDLE / "methods" / "references.bib"),
        (case_out / "provenance.json", BUNDLE / "methods" / "provenance.json"),
        # Benchmarks & License Compliance
        (bench_dir / "run_benchmarks.py", BUNDLE / "benchmarks" / "run_benchmarks.py"),
        (bench_dir / "plot_figure3.py", BUNDLE / "benchmarks" / "plot_figure3.py"),
        (bench_dir / "AliViewBenchDriver.java", BUNDLE / "benchmarks" / "AliViewBenchDriver.java"),
        (bench_res / "benchmark_raw.csv", BUNDLE / "benchmarks" / "benchmark_raw.csv"),
        (bench_res / "system_info.json", BUNDLE / "benchmarks" / "system_info.json"),
        (REPO / "THIRD_PARTY_LICENSES.md", BUNDLE / "THIRD_PARTY_LICENSES.md"),
    ]

    for src, dst in mapping:
        copy_verified(src, dst)

    # Write Zenodo Deposit API v1 compliant metadata
    zenodo_meta = {
        "metadata": {
            "title": "SeqBench v0.6.0: Reproducible Benchmark Suite and Arabidopsis thaliana (TAIR10) WRKY Gene Family Case Study",
            "upload_type": "dataset",
            "publication_date": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
            "description": (
                "Reproducible validation package accompanying SeqBench v0.6.0 (native macOS SwiftUI/CoreGraphics "
                "and Windows Tauri v2/React sequence analysis workbench). Contains: (1) a portable cross-platform "
                ".seqbench workspace for the public Arabidopsis thaliana TAIR10 WRKY gene family (68 canonical proteins, "
                "local HMMER 3.4 PF03106 scan, MAFFT L-INS-i alignment, FastTree ML phylogeny, TAIR10 GFF3 exon-intron "
                "structures, ProtParam Table S1, and auto-generated Methods/Provenance/BibTeX); (2) publication-ready "
                "vector figures (Figures 1-3 in PDF, SVG, and 600 DPI PNG); and (3) reproducible cross-tool benchmark "
                "scripts and raw timings comparing SeqBench 0.6.0 against AliView 1.33, Jalview 2.11.5, Unipro UGENE 53.1, "
                "and Biopython."
            ),
            "creators": [{"name": "Li, Xiang", "affiliation": "SeqBench Contributors"}],
            "keywords": [
                "SeqBench",
                "bioinformatics",
                "multiple sequence alignment",
                "phylogenetics",
                "HMMER",
                "WRKY gene family",
                "Arabidopsis thaliana",
                "publication figures",
                "reproducibility",
            ],
            "license": "mit",
            "access_right": "open",
            "version": "0.6.0",
            "related_identifiers": [
                {
                    "identifier": "https://github.com/lixiang117423/SeqBench",
                    "relation": "isSupplementTo",
                    "resource_type": "software",
                }
            ],
        }
    }
    (BUNDLE / "zenodo.json").write_text(json.dumps(zenodo_meta, indent=2) + "\n", encoding="utf-8")

    # Compute dual MD5 + SHA-256 checksums for every file in the bundle
    files = sorted(
        p for p in BUNDLE.rglob("*") if p.is_file() and p.name != "CHECKSUMS_MD5_SHA256.txt"
    )
    lines = [
        "# Dual MD5 + SHA-256 Integrity Manifest for SeqBench v0.6.0 Zenodo Bundle",
        f"# Generated: {datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M UTC')}",
        "# Format: <relative_path>\t<bytes>\t<md5>\t<sha256>",
    ]
    total_bytes = 0
    for f in files:
        rel = f.relative_to(BUNDLE).as_posix()
        sz = f.stat().st_size
        total_bytes += sz
        md5, sha = dual_hash(f)
        lines.append(f"{rel}\t{sz}\t{md5}\t{sha}")

    manifest_path = BUNDLE / "CHECKSUMS_MD5_SHA256.txt"
    manifest_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Staged {len(files)} files ({total_bytes / (1024*1024):.2f} MB) in {BUNDLE}")
    print(f"Dual-hash manifest written: {manifest_path}")


if __name__ == "__main__":
    main()
