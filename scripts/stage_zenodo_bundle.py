#!/usr/bin/env python3
"""Assemble the local ready-to-upload Zenodo release bundle for SeqBench.

Copies all verified public inputs, figures, tables, methods/provenance, benchmark
scripts/data, license/citation files, and the cross-platform verified .seqbench
workspace into `release_artifacts/zenodo_v<version>/`, writes `zenodo.json`
metadata, and generates + verifies dual MD5 + SHA-256 checksums.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
from datetime import datetime, timezone
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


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
    parser = argparse.ArgumentParser(description="Stage SeqBench Zenodo validation bundle.")
    parser.add_argument("--version", default="0.7.0", help="Release version (default: 0.7.0)")
    args = parser.parse_args()
    version = args.version.lstrip("v")

    bundle = REPO / "release_artifacts" / f"zenodo_v{version}"
    case_dir = REPO / "examples" / "atwrky_tair10"
    case_out = case_dir / "output"
    bench_dir = REPO / "benchmarks"
    bench_res = bench_dir / "results"

    mapping: list[tuple[Path, Path]] = [
        # Portable cross-platform .seqbench project
        (case_out / "AtWRKY_TAIR10_case_study.seqbench", bundle / "AtWRKY_TAIR10_case_study.seqbench"),
        # Public inputs (100% public TAIR10 + Pfam CC0)
        (case_dir / "AtWRKY_TAIR10_proteins.faa", bundle / "inputs" / "AtWRKY_TAIR10_proteins.faa"),
        (case_dir / "AtWRKY_TAIR10_genes.gff3", bundle / "inputs" / "AtWRKY_TAIR10_genes.gff3"),
        (case_dir / "DATA_PROVENANCE.md", bundle / "inputs" / "DATA_PROVENANCE.md"),
        (REPO / "Resources" / "HMMProfiles" / "PF03106_WRKY.hmm", bundle / "inputs" / "PF03106_WRKY.hmm"),
        (REPO / "Resources" / "HMMProfiles" / "PF00931_NB-ARC.hmm", bundle / "inputs" / "PF00931_NB-ARC.hmm"),
        # Publication Figures (PDF + SVG + 600 DPI PNG)
        (case_out / "Figure1_AtWRKY_SeqLogo.pdf", bundle / "figures" / "Figure1_AtWRKY_SeqLogo.pdf"),
        (case_out / "Figure1_AtWRKY_SeqLogo.svg", bundle / "figures" / "Figure1_AtWRKY_SeqLogo.svg"),
        (case_out / "Figure1_AtWRKY_SeqLogo.png", bundle / "figures" / "Figure1_AtWRKY_SeqLogo.png"),
        (case_out / "Figure2_AtWRKY_Tree_Domain_GeneStructure.pdf", bundle / "figures" / "Figure2_AtWRKY_Tree_Domain_GeneStructure.pdf"),
        (case_out / "Figure2_AtWRKY_Tree_Domain_GeneStructure.svg", bundle / "figures" / "Figure2_AtWRKY_Tree_Domain_GeneStructure.svg"),
        (case_out / "Figure2_AtWRKY_Tree_Domain_GeneStructure.png", bundle / "figures" / "Figure2_AtWRKY_Tree_Domain_GeneStructure.png"),
        (case_out / "AtWRKY_TAIR10_Tree.svg", bundle / "figures" / "AtWRKY_TAIR10_Tree.svg"),
        (bench_res / "Figure3_Benchmark.pdf", bundle / "figures" / "Figure3_Benchmark.pdf"),
        (bench_res / "Figure3_Benchmark.svg", bundle / "figures" / "Figure3_Benchmark.svg"),
        (bench_res / "Figure3_Benchmark.png", bundle / "figures" / "Figure3_Benchmark.png"),
        (REPO / "manuscript" / "figures" / "Figure1_Architecture_Workflow.pdf", bundle / "figures" / "Figure1_Architecture_Workflow.pdf"),
        (REPO / "manuscript" / "figures" / "Figure1_Architecture_Workflow.svg", bundle / "figures" / "Figure1_Architecture_Workflow.svg"),
        (REPO / "manuscript" / "figures" / "Figure1_Architecture_Workflow.png", bundle / "figures" / "Figure1_Architecture_Workflow.png"),
        (REPO / "manuscript" / "figures" / "Graphical_Abstract.pdf", bundle / "figures" / "Graphical_Abstract.pdf"),
        (REPO / "manuscript" / "figures" / "Graphical_Abstract.svg", bundle / "figures" / "Graphical_Abstract.svg"),
        (REPO / "manuscript" / "figures" / "Graphical_Abstract.png", bundle / "figures" / "Graphical_Abstract.png"),
        # Tables
        (bench_res / "Table1_Benchmark_Comparison.csv", bundle / "tables" / "Table1_Benchmark_Comparison.csv"),
        (bench_res / "Table1_Benchmark_Comparison.md", bundle / "tables" / "Table1_Benchmark_Comparison.md"),
        (case_out / "Table_S1_AtWRKY_ProtParam.tsv", bundle / "tables" / "Table_S1_AtWRKY_ProtParam.tsv"),
        (case_out / "AtWRKY_HMMER_domtblout.tsv", bundle / "tables" / "AtWRKY_HMMER_domtblout.tsv"),
        # Methods & Provenance
        (case_out / "METHODS_AND_PROVENANCE.md", bundle / "methods" / "METHODS_AND_PROVENANCE.md"),
        (case_out / "references.bib", bundle / "methods" / "references.bib"),
        (case_out / "provenance.json", bundle / "methods" / "provenance.json"),
        # Benchmarks & License/Citation Compliance
        (bench_dir / "run_benchmarks.py", bundle / "benchmarks" / "run_benchmarks.py"),
        (bench_dir / "plot_figure3.py", bundle / "benchmarks" / "plot_figure3.py"),
        (bench_dir / "AliViewBenchDriver.java", bundle / "benchmarks" / "AliViewBenchDriver.java"),
        (bench_dir / "JalviewBenchDriver.java", bundle / "benchmarks" / "JalviewBenchDriver.java"),
        (bench_res / "benchmark_raw.csv", bundle / "benchmarks" / "benchmark_raw.csv"),
        (bench_res / "system_info.json", bundle / "benchmarks" / "system_info.json"),
        (REPO / "LICENSE", bundle / "LICENSE"),
        (REPO / "CITATION.cff", bundle / "CITATION.cff"),
        (REPO / "THIRD_PARTY_LICENSES.md", bundle / "THIRD_PARTY_LICENSES.md"),
        (REPO / "windows" / "packages" / "mcp-server" / "README.md", bundle / "mcp" / "README.md"),
    ]

    for src, dst in mapping:
        copy_verified(src, dst)

    zenodo_meta = {
        "metadata": {
            "title": f"SeqBench v{version}: Reproducible Benchmark Suite and Arabidopsis thaliana (TAIR10) WRKY Gene Family Case Study",
            "upload_type": "dataset",
            "publication_date": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
            "description": (
                f"Reproducible validation package accompanying SeqBench v{version} (native macOS SwiftUI/CoreGraphics "
                "and Windows Tauri v2/React local-first deterministic sequence analysis workbench with a pre-import "
                "FASTA/GFF3 Data Health Gateway, 20/50 uL PCR/NEB digest bench protocol export, and a local "
                "zero-hallucination stdio Model Context Protocol server seqbench-mcp). Contains: (1) a portable "
                "cross-platform .seqbench workspace for the public Arabidopsis thaliana TAIR10 WRKY gene family "
                "(all 72 canonical proteins identified via genome-wide local HMMER 3.4 PF03106 scan, dual-HMM "
                "PF03106+PF00931 NB-ARC domain annotation, MAFFT L-INS-i alignment, FastTree ML phylogeny, TAIR10 "
                "GFF3 exon-intron structures, ProtParam Table S1, and auto-generated Methods/Provenance/BibTeX); "
                "(2) publication-ready vector figures and Graphical Abstract (PDF, SVG, and 600 DPI PNG); and "
                "(3) reproducible 5-replicate cross-tool benchmark scripts and raw timings comparing SeqBench "
                "against AliView 1.33, Jalview 2.11.5.1, Unipro UGENE 53.1, and Biopython."
            ),
            "creators": [{"name": "Li, Xiang", "affiliation": "Independent Researcher, Yazhou Bay Science and Technology City, Sanya, Hainan, China"}],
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
            "version": version,
            "related_identifiers": [
                {
                    "identifier": "https://github.com/lixiang117423/SeqBench",
                    "relation": "isSupplementTo",
                    "resource_type": "software",
                }
            ],
        }
    }
    (bundle / "zenodo.json").write_text(json.dumps(zenodo_meta, indent=2) + "\n", encoding="utf-8")

    files = sorted(
        p for p in bundle.rglob("*") if p.is_file() and p.name != "CHECKSUMS_MD5_SHA256.txt"
    )
    lines = [
        f"# Dual MD5 + SHA-256 Integrity Manifest for SeqBench v{version} Zenodo Bundle",
        f"# Generated: {datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M UTC')}",
        "# Format: <relative_path>\t<bytes>\t<md5>\t<sha256>",
    ]
    total_bytes = 0
    for f in files:
        rel = f.relative_to(bundle).as_posix()
        sz = f.stat().st_size
        total_bytes += sz
        md5, sha = dual_hash(f)
        lines.append(f"{rel}\t{sz}\t{md5}\t{sha}")

    manifest_path = bundle / "CHECKSUMS_MD5_SHA256.txt"
    manifest_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Staged {len(files)} files ({total_bytes / (1024*1024):.2f} MB) in {bundle}")
    print(f"Dual-hash manifest written: {manifest_path}")


if __name__ == "__main__":
    main()
