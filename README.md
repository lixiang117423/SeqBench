# SeqBench

English | [简体中文](README_zh.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.25385266.svg)](https://doi.org/10.5281/zenodo.25385266)

Local-first, high-performance cross-platform desktop workbench for molecular biology sequence analysis, gene family characterization, and publication-grade vector graphics — natively engineered for **macOS (Swift + SwiftUI + AppKit/CoreGraphics)** and **Windows (Tauri v2 + Rust + React 19 + TypeScript)**.

## Core Capabilities

1. **Sequence Viewer & Translation**: FASTA / GenBank / SnapGene (`.dna`/`.prot`/`.rna`) import, 1-based coordinate ruler, GC% & CpG island detection, interactive range selection, IUPAC motif search, 1/3/6-frame overlaid DNA translation (NCBI Genetic Code Tables 1, 2, 5, 11), ORF finder, and reverse complement.
2. **High-Performance Alignment Editor & Vector SeqLogo**: Viewport-locked CoreText rendering (>120 FPS Retina 2×), MacVector Classic color tiles, IUPAC degenerate consensus, publication-grade vector **SeqLogo** (Bits / Frequency % / Dual Track), in-place `DNA ↔ AA (+1/+2/+3)` translation, `Dots` variant spotlighting, `⌘F`/`Ctrl+F` name/row/motif search, Pairwise % Identity & Diff matrix, and FASTA / Clustal / PDF / PNG export.
3. **Multiple Sequence Alignment (10 Algorithms)**: MAFFT (`Auto`, `L-INS-i`, `G-INS-i`, `E-INS-i`, `FFT-NS-2`), MUSCLE 5 (`PPP`, `Super5`), Clustal Omega, Kalign 4, plus a zero-dependency built-in progressive aligner.
4. **Phylogenetic Reconstruction (8 Methods, 6 Distance Models)**: Built-in NJ, BioNJ, UPGMA, WPGMA, and Maximum Parsimony (Fitch + NNI + Bootstrap), plus FastTree, IQ-TREE 2/3, and RAxML-NG; Rectangular & Circular layouts, Midpoint & Outgroup rooting, Ladderize, and Newick / SVG / PDF / PNG export.
5. **Gene Family Publication Studio, Pre-Import Data Health, Bench Protocols & Local MCP (`v0.7.0`)**: Local **HMMER 3.4** (`hmmsearch`/`hmmscan`/`hmmpress` + bundled public Pfam examples `PF03106_WRKY.hmm` & `PF00931_NB-ARC.hmm`), **GFF3** 5'→3' strand-normalized exon–intron parser, aligned **3-Panel Publication Vector Figure** (`Phylogenetic Tree + Conserved Domains + Exon–Intron Structure` in PDF/SVG/600 DPI PNG), offline **ExPASy ProtParam**, **NEB Restriction Digest & Virtual Agarose Gel**, **PCR/RT-qPCR Primer Designer** with **20/50 µL Wet-Lab Bench Protocol Export**, **Pre-Import FASTA/GFF3 Data Health & Self-Healing Gateway**, **Local Zero-Hallucination MCP Server** (`windows/packages/mcp-server/`, 9 deterministic tools for AI agents), **Local & Opt-In NCBI BLAST**, **Opt-In EBI InterProScan 5**, cross-platform portable **`.seqbench`** workspaces, and 1-click **Methods & Provenance (EN/ZH + BibTeX + JSON)** export.
6. **Multi-Language UI**: Defaults to Simplified Chinese (`简体中文`) with instant live switching to English (`English`) via Settings (`⌘,`), Menu Bar, or toolbar globe button without restarting.

## Bundled vs. Auto-Detected Engines (macOS vs. Windows)

| Engine | macOS (`arm64` `.dmg`) | Windows (`x64` `.exe` / `.msi`) | License |
| :--- | :---: | :---: | :--- |
| **MAFFT 7.526** | Bundled | Auto-detected external | BSD-3-Clause |
| **MUSCLE 5.3** | Bundled | Bundled | GPL-3.0-only |
| **Clustal Omega 1.2.4** | Bundled | Bundled (best-effort) / Auto-detected | GPL-2.0-or-later |
| **Kalign 4.0.0** | Bundled | Auto-detected external | GPL-3.0-or-later |
| **FastTree 2.1.11** | Bundled | Bundled (best-effort) / Auto-detected | GPL-2.0-or-later |
| **IQ-TREE 3.1.4** | Bundled | Bundled | GPL-2.0-only |
| **RAxML-NG 2.0.4** | Bundled | Auto-detected external | AGPL-3.0-only |
| **HMMER 3.4** (`hmmsearch`/`hmmscan`/`hmmpress`) | Bundled (3 binaries) | Auto-detected external | BSD-3-Clause |
| **NCBI BLAST+** | Auto-detected external | Auto-detected external | Public Domain |

See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for the complete SPDX license audit and process-isolation compliance matrix.

## Reproducible Benchmarks & Public Case Study

All scripts resolve paths relative to the repository root (no hardcoded user paths):

- **Cross-Tool Benchmarks (`Figure 3` & `Table 1`)**:
  ```bash
  swift build -c release --product SeqBenchBench
  python3 benchmarks/run_benchmarks.py
  python3 benchmarks/plot_figure3.py
  ```
  Summary table: [benchmarks/results/Table1_Benchmark_Comparison.md](benchmarks/results/Table1_Benchmark_Comparison.md).
- **Public Plant Gene Family Case Study (`Figure 1` & `2`)**: *Arabidopsis thaliana* TAIR10 WRKY family (72 canonical genes identified via bundled `hmmsearch` against `PF03106_WRKY.hmm` on 100% public Ensembl Plants Release 60 data, plus dual-HMM `PF00931_NB-ARC.hmm` annotation) in `examples/atwrky_tair10/`.

## Downloads (GitHub Releases)

Pre-built installers for **macOS (Apple Silicon `.dmg`)** and **Windows x64 (`.exe` NSIS & `.msi`)** are built automatically via GitHub Actions (`.github/workflows/release.yml`) and published with `SHA256SUMS.txt` on [GitHub Releases](https://github.com/lixiang117423/SeqBench/releases).

## Build from Source

### macOS (`Swift / SwiftUI`)

```bash
swift test
VERSION=0.6.1 bash scripts/build_dmg.sh
open build/SeqBench-0.6.1.dmg
```

### Windows (`Tauri v2 + React 19`)

See [windows/README.md](windows/README.md) for local Windows packaging (`windows/scripts/build-windows.ps1`) producing `.exe` (NSIS) and `.msi` (WiX) installers.

## Shortcuts (macOS)

- `⌘O` Open FASTA / GenBank / SnapGene / Newick / `.seqbench` files
- `⌘⇧V` Paste sequences or Newick string
- `⌘F` / `Ctrl+F` Search sequence name, `#row`, or motif
- `⌘⇧A` Run Multiple Sequence Alignment
- `⌘⇧T` Build Phylogenetic Tree
- `⌘⌥I` Toggle left Inspector · `⌘⌥S` Toggle right File Sidebar · `⌘,` Settings

## License & Citation

`SeqBench` is released under the [MIT License](LICENSE). Third-party bundled CLI binaries remain under their respective upstream licenses ([THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)). Citation metadata is provided in [CITATION.cff](CITATION.cff).
