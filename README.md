# SeqBench

English | [简体中文](README_zh.md)

Native macOS (Swift + SwiftUI + AppKit/CoreGraphics) sequence analysis workbench covering five core daily molecular biology workflows:

1. **Sequence Viewer**: FASTA / GenBank import, 1-based ruler, GC%, interactive range selection, IUPAC motif & coordinate search, GenBank feature track.
2. **Sequence Translation**: 1/3/6-frame overlaid DNA translation (NCBI Tables 1, 2, 5, 11), start/stop codon highlighting, ORF finder, reverse complement, protein export.
3. **Multiple Sequence Alignment**: Async execution of local MAFFT (`--auto`, L-INS-i) and MUSCLE 5 (`-align`/`-output`) with automatic safe ID sanitization/restoration and live stderr log.
4. **Alignment Editor (MacVector-style)**: Multi-sequence files open directly into a 4-tab workspace (`Editor` | `Matrix` | `Tree` | `Text`). Features MacVector Classic bordered color tiles (`A` yellow / `T` red / `G` green / `C` blue), red italic 10-bp ruler, middle-truncated sequence names, IUPAC degenerate `consensus` row (colored when 100% conserved, white-bordered IUPAC code when variable), in-place `Mode (DNA ↔ AA +1/+2/+3)` translation, `Dots` variant spotlighting, `Line Wrap` + `Auto` fit width + custom line length (`20–300`) + `Blocking` (`0/3/10`), Pairwise % Identity & Diff matrix, and FASTA / Clustal / vector PDF / PNG export.
5. **Phylogenetic Tree**: Built-in Swift Neighbor-Joining (p-distance / Kimura 2-Parameter / Poisson + Bootstrap) plus local FastTree and optional IQ-TREE 2; Rectangular & Circular layouts, Phylogram & Cladogram modes, Midpoint rooting, click-to-outgroup rerooting, Ladderize, support threshold filter, Newick / SVG / PDF / PNG export.
6. **Gene Family Publication Studio & Reproducibility (v0.6.0)**: Local bundled **HMMER 3.4** (`hmmsearch`/`hmmscan`/`hmmpress` + public Pfam examples `PF03106_WRKY.hmm` & `PF00931_NB-ARC.hmm`), **GFF3** exon–intron parser (5'→3' strand-normalized), combined **3-Panel Vector Figure** (`Tree + Conserved Domains + Exon–Intron` in PDF/SVG/600 DPI PNG), **ExPASy ProtParam**, **NEB Restriction Digest & Virtual Gel**, **PCR/RT-qPCR Primer Designer**, **Local & Opt-In NCBI BLAST**, **Opt-In EBI InterProScan**, cross-platform portable **`.seqbench`** workspaces, and 1-click **Methods & Provenance (EN/ZH + BibTeX + JSON)** export — synced across both macOS and Windows (`windows/`).
7. **Multi-Language UI**: Defaults to Simplified Chinese (`简体中文`), with instant live switching to English (`English`) via Settings (`⌘,`), Menu Bar, or the toolbar globe button without restarting.

## Reproducible Benchmarks, Case Study & License Compliance

- **Benchmarks (`Figure 3` & `Table 1`)**: Run `python3 benchmarks/run_benchmarks.py` and `python3 benchmarks/plot_figure3.py` (see [benchmarks/results/Table1_Benchmark_Comparison.md](benchmarks/results/Table1_Benchmark_Comparison.md)).
- **Public Plant Gene Family Case Study (`Figure 1` & `2`)**: *Arabidopsis thaliana* TAIR10 WRKY family (68 canonical genes, 100% public Ensembl Plants Release 60 data) in `examples/atwrky_tair10/`.
- **Third-Party Licenses**: See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for the complete SPDX license audit and process-isolation compliance matrix of all 10 bundled engines.

## Downloads (GitHub Releases)

Pre-built installers for both **macOS (Apple Silicon `.dmg`)** and **Windows x64 (`.exe` NSIS & `.msi`)** are built automatically via GitHub Actions (`.github/workflows/release.yml`) and published on [GitHub Releases](https://github.com/lixiang117423/SeqBench/releases).

## Build macOS DMG Installer & Set as Default App

```bash
# Build SeqBench.app (with AppIcon.icns, 10 bundled arm64 engines & UTI registration) and drag-to-install DMG
bash scripts/build_dmg.sh

# Open the DMG and drag SeqBench.app into Applications
open build/SeqBench-0.6.0.dmg
```

After dragging `SeqBench.app` into `/Applications`, right-click any `.fasta` / `.fa` / `.fna` / `.gb` / `.nwk` file in Finder → **Get Info (显示简介)** → **Open with (打开方式)** → choose **SeqBench** → **Change All... (全部更改)** to set it as your default app.

## Build Windows Desktop Edition (Tauri v2)

See [windows/README.md](windows/README.md) for local Windows packaging (`windows/scripts/build-windows.ps1`) producing `.exe` (NSIS) and `.msi` (WiX) installers.

## Run Tests

```bash
swift test
```

## Shortcuts
- `⌘O` Open FASTA / GenBank / Newick files
- `⌘⇧V` Paste sequences or Newick string
- `⌘⇧A` Run Multiple Sequence Alignment
- `⌘⇧T` Build Phylogenetic Tree
- `⌘⌥I` Toggle left Inspector
- `⌘⌥S` Toggle right File Sidebar
- `⌘,` Open external tool path Settings
