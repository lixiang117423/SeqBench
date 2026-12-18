# SeqBench: A Local-First Native Desktop Workbench for High-Performance Sequence Analysis, Gene Family Visualization, and Reproducible Publication Provenance

**Running Title:** SeqBench: Local-First Sequence and Gene Family Workbench

**Author:** Xiang Li¹\*

**Affiliation:**
¹ Independent Researcher, Yazhou Bay Science and Technology City, Sanya, Hainan, China

**\*Correspondence:**
Xiang Li, Independent Researcher, Yazhou Bay Science and Technology City, Sanya, Hainan, China.
Repository and Issue Tracker: https://github.com/lixiang117423/SeqBench

---

## Highlights

- **Local-first native performance:** Built natively for Apple Silicon macOS (Swift/SwiftUI/CoreGraphics) with a zero-copy UTF-8 parser and viewport-locked CoreText renderer sustaining 2.0–4.7 ms Retina 2× frame times (>200 FPS) across 30,000-sequence alignments while consuming 1.74×–3.15× less peak memory than AliView, UGENE, and Jalview.
- **Zero-setup, process-isolated bioinformatics engine suite:** Bundles 10 self-contained local engines on macOS (`MAFFT`, `MUSCLE 5`, `Clustal Omega`, `Kalign 4`, `FastTree`, `IQ-TREE 3`, `RAxML-NG`, and `HMMER 3.4`) alongside offline ExPASy ProtParam, NEB restriction digest/virtual gel, PCR/RT-qPCR primer design, and opt-in online BLAST/InterProScan under strict OS process isolation and MIT licensing.
- **Publication-grade integrated gene-family graphics:** Combines phylogenetic trees, HMMER/InterPro conserved domain architectures, and 5'→3' strand-normalized GFF3 exon–intron gene structures into row-aligned editable vector figures (PDF/SVG/600 DPI PNG), demonstrated end-to-end on all 72 canonical *Arabidopsis thaliana* TAIR10 WRKY genes.
- **One-click reproducibility and cross-platform archiving:** Persists complete analytical sessions into portable compressed `.seqbench` archives (verified between macOS and a companion Windows Tauri v2 edition) and automatically generates bilingual (English/Chinese) Methods paragraphs, chronological provenance tables, JSON manifests, and verified BibTeX citations.

---

## Abstract

Routine molecular biology and comparative genomics studies—spanning sequence inspection, multiple sequence alignment (MSA), phylogenetic reconstruction, conserved domain scanning, physicochemical profiling, and integrated gene-family visualization—remain fragmented across disparate command-line tools, web servers, and legacy graphical applications. Existing desktop suites frequently rely on Java virtual machines or cross-architecture translation layers that incur substantial startup latency and memory overhead on large datasets, rarely integrate local HMMER domain scans with GFF3 exon–intron gene structures into editable publication vector figures, and seldom record complete analytical provenance. Here, we present **SeqBench** (v0.6.1), an open-source, local-first desktop workbench engineered natively in Swift/SwiftUI/CoreGraphics for Apple Silicon macOS and accompanied by a cross-platform Windows edition (Tauri v2/Rust/React) sharing portable `.seqbench` project archives. SeqBench bundles 10 self-contained, process-isolated bioinformatics binaries on macOS (MAFFT, MUSCLE 5, Clustal Omega, Kalign 4, FastTree, IQ-TREE 3, RAxML-NG, and HMMER 3.4), together with native offline engines for ExPASy ProtParam, CpG island scanning, 186 NEB restriction enzymes with virtual agarose gels, and SantaLucia/Owczarzy PCR/RT-qPCR primer design. Across standardized 5-replicate benchmarks (100×1,000 to 30,000×2,000 sequences; 0.10–58.62 MB), SeqBench achieved 2.3–478.2 ms in-process load times, 50.0–550.0 ms cold wall times, 29.7–155.1 MB peak resident memory (1.74× lower than AliView, 2.06× lower than UGENE, and 3.15× lower than Jalview at 58.62 MB), and constant 2.0–4.7 ms/frame Retina 2× viewport rendering. In a fully reproducible end-to-end case study on the public *Arabidopsis thaliana* TAIR10 proteome, SeqBench identified all 72 canonical WRKY transcription factors via genome-wide local `hmmsearch` (`PF03106`), highlighted all three chimeric TIR-NBS-LRR-WRKY immune receptors (`AtWRKY16/TTR1`, `AtWRKY19`, and `AtWRKY52/RRS1`) through dual-HMM scanning (`PF03106` + `PF00931`), and exported publication-ready vector figures, ProtParam tables, and provenance-backed Methods and BibTeX records. SeqBench is freely available under the MIT License at https://github.com/lixiang117423/SeqBench.

**Keywords:** SeqBench; multiple sequence alignment; phylogenetics; HMMER; WRKY gene family; publication vector graphics; computational reproducibility

---

## 1. Introduction

Daily molecular biology and plant or microbial gene-family analyses rely on a recurring chain of interactive operations: inspecting FASTA, GenBank, or SnapGene construct files; translating coding frames and designing PCR/RT-qPCR primers or restriction digests; computing multiple sequence alignments (MSAs) and maximum-likelihood (ML) phylogenetic trees; scanning conserved protein domains; parsing GFF3 exon–intron gene models; calculating protein physicochemical properties; and assembling multi-panel vector figures for publication. Despite decades of progress in individual command-line algorithms, bench scientists and bioinformaticians still routinely shuttle intermediate files across five or more disconnected tools—such as AliView [1], Jalview [2], Unipro UGENE [3], MEGA11 [4], TBtools-II [5], online ExPASy ProtParam and InterProScan portals, and commercial vector illustration editors—to complete a single gene-family characterization study.

This fragmentation creates three practical bottlenecks. First, **interactive performance and memory scalability** degrade on modern genome-scale gene families and pan-genome sequence collections. Java-based viewers such as AliView [1] and Jalview [2] incur JVM initialization overhead and substantial heap footprints on tens of thousands of sequences, while tools lacking native Apple Silicon builds (such as UGENE [3] under Rosetta x86_64 translation) suffer steep latency penalties on contemporary workstations. Second, **setup friction and offline privacy** hinder routine adoption: installing and configuring compatible binaries for MAFFT [7], MUSCLE 5 [8], Clustal Omega [9], Kalign [10], FastTree [11], IQ-TREE [12], RAxML-NG [13], and HMMER 3 [14] across Conda or Homebrew environments remains error-prone for non-specialist users, whereas uploading unpublished sequences to third-party web servers raises data-governance concerns. Third, **analytical provenance is rarely preserved**: once alignments, trees, domain scans, and gene structures are exported across separate programs, reconstructing exact tool versions, command parameters, E-value thresholds, and software citations for the manuscript Methods section becomes manual and error-prone.

To address these gaps, we developed **SeqBench** (v0.6.1), a local-first, open-source desktop sequence analysis workbench. SeqBench pairs a native Apple Silicon Swift/SwiftUI/CoreGraphics engine—featuring zero-copy UTF-8 memory-mapped parsing, L1 cache-tiled alignment statistics, and a viewport-locked >120 FPS CoreText canvas—with 10 pre-bundled, strictly process-isolated bioinformatics engines on macOS and a companion Windows desktop edition (Tauri v2/Rust/React) sharing a compressed cross-platform `.seqbench` project archive. Rather than stopping at sequence viewing, SeqBench closes the entire sequence-to-publication loop locally: users can move seamlessly from raw FASTA/GFF3/HMM inputs to aligned multi-panel vector figures (`Phylogenetic Tree + Conserved Domains + 5'→3' Exon–Intron Structure`), batch physicochemical tables, and one-click provenance-backed Methods paragraphs with verified BibTeX citations.

---

## 2. Results

### 2.1 Local-first architecture, process-isolated engines, and integrated molecular workbench

SeqBench is structured into four decoupled architectural layers connecting standardized biological inputs directly to publication-ready vector figures and reproducibility records (**Figure 1**). At the input layer, SeqBench natively parses FASTA (`.fa`/`.faa`/`.fna`), GenBank (`.gb`/`.gbk`), SnapGene binary constructs (`.dna`/`.prot`/`.rna`, including TLV-encoded topology, features, primers, and notes), 9-column GFF3 annotations (`.gff`/`.gff3`/`.gff3.gz`), Newick trees (`.nwk`/`.treefile`), Pfam or custom profile HMMs (`.hmm`), and portable `.seqbench` project archives.

At the core computation layer, SeqBench separates high-throughput UI rendering from external scientific algorithms via strict OS child-process isolation (`Foundation.Process` on macOS; `std::process::Command` with `CREATE_NO_WINDOW` on Windows). On macOS (`arm64`), SeqBench bundles 10 self-contained, zero-Homebrew-dependency binaries directly inside `SeqBench.app/Contents/Resources/Engines/`: **MAFFT 7.526** [7], **MUSCLE 5.3** [8], **Clustal Omega 1.2.4** [9], **Kalign 4.0.0** [10], **FastTree 2.1.11** (double precision, OpenMP) [11], **IQ-TREE 3.1.4** [12], **RAxML-NG 2.0.4** [13], and **HMMER 3.4** (`hmmsearch`, `hmmscan`, and `hmmpress`) [14], alongside two CC0-licensed public example Pfam profiles (`PF03106_WRKY.hmm` and `PF00931_NB-ARC.hmm`). All bundled executables pass automated `otool -L` zero-external-dylib verification and stripped-environment (`env -i PATH=/usr/bin:/bin`) smoke tests in continuous integration. Local **NCBI BLAST+** [16] is automatically detected when present, whereas online services—**EMBL-EBI InterProScan 5** [15] and **NCBI QBlast**—are strictly disabled by default and require explicit opt-in with a visible privacy notice, ensuring zero unintended transmission of unpublished sequences.

At the interactive workspace layer, SeqBench integrates four daily molecular biology studios in a unified window (**Figure 1**, **Table 1 Part B**): (i) a **MacVector-style Alignment & Vector SeqLogo Editor** supporting bordered IUPAC color tiles, real-time `DNA ↔ AA (+1/+2/+3)` in-place translation, `Dots` variant spotlighting, `⌘F`/`Ctrl+F` name/row/motif search, vector Shannon-bits and frequency SeqLogos, and pairwise identity/difference matrices; (ii) a **Phylogeny Studio** providing five built-in pure-code methods (NJ, BioNJ, UPGMA, WPGMA, and Fitch Maximum Parsimony with NNI and bootstrap) across six distance models (`p-distance`, JC69, K2P, TN93, Poisson, and Kimura Protein) plus external ML engines, with rectangular/circular layouts, midpoint/outgroup rerooting, and ladderization; (iii) a **Gene Family 3-Panel Figure Studio** aligning phylogenetic leaves row-by-row with HMMER/InterPro domains and 5'→3' strand-normalized GFF3 exon–intron models; and (iv) an offline **Molecular Cloning & Physicochemical Properties Suite** implementing ExPASy ProtParam (Bjellqvist pI, Guruprasad DIWV instability index [17], Ikai aliphatic index, and Kyte–Doolittle GRAVY hydropathy plots), Gardiner-Garden & Frommer CpG island detection [20], 186 curated NEB Type II/IIS restriction enzymes with multi-lane virtual agarose gels, and SantaLucia (1998) [18] / Owczarzy (2008) [19] salt-corrected PCR/RT-qPCR primer design.

### 2.2 Cross-tool performance, memory efficiency, and >200 FPS interactive rendering

To evaluate loading speed, memory footprint, and rendering responsiveness rigorously and without startup-bias artifacts, we benchmarked SeqBench v0.6.1 against three widely used desktop sequence tools—AliView 1.33 [1], Jalview 2.11.5.1 [2], and Unipro UGENE 53.1 [3]—plus Biopython (`Bio.SeqIO.parse`) [6] as a headless scripting baseline on an Apple M4 workstation (24 GB RAM, macOS 27.3). Each tool was tested across four standardized FASTA datasets spanning nearly three orders of magnitude in file size (`small_100x1000`, 0.10 MB; `medium_1000x2000`, 1.95 MB; `large_10000x1000`, 9.90 MB; and `xlarge_30000x2000`, 58.62 MB), using 1 discarded warmup run followed by 5 measured replicates, uniform OS-level peak resident set size (`peak_rss_mb` via `/usr/bin/time -l`), and strict verification that `parsed_sequences == expected` across all 100 measured runs (**Figure 2**, **Table 1 Part A1–A2**).

In in-process parse and alignment-model construction (**Figure 2A**, **Table 1 Part A1**), SeqBench loaded `small_100x1000` in **2.3 ms** (IQR 0.2 ms), `medium_1000x2000` in **32.2 ms** (IQR 0.5 ms), `large_10000x1000` in **95.1 ms** (IQR 4.0 ms), and `xlarge_30000x2000` in **478.2 ms** (IQR 18.1 ms). Across the 0.10–9.90 MB scales typical of gene-family and comparative alignments, SeqBench outperformed AliView by **3.7×–95.6×** (219.8–350.3 ms), Jalview by **7.1×–210.3×** (483.8–671.3 ms), and UGENE CLI conversion by **73.9×–491.3×** (1,130.0–12,970.0 ms). At the largest 58.62 MB scale (30,000 sequences × 2,000 columns = 60 million residues), SeqBench (478.2 ms) remained **2.19× faster** than Jalview (1,048.3 ms) and **76.0× faster** than UGENE (36,350.0 ms, reflecting full CLI write-out under Rosetta x86_64), while performing comparably to AliView's Java in-process loader (440.9 ms; SeqBench additionally computes L1-tiled column consensus and alignment statistics during load). Because Biopython parses records into lightweight Python objects without constructing a graphical alignment model or consensus matrix, its in-process parse time was faster (0.6–221.7 ms), whereas its cold end-to-end OS process wall time (**Table 1 Part A2**: 270.0–550.0 ms) remained slower than or equal to SeqBench (50.0–550.0 ms) due to Python interpreter startup.

Memory efficiency highlighted the sharpest advantage of SeqBench's native Swift architecture (**Figure 2B**, **Table 1 Part A1**). Across all four scales, SeqBench maintained the lowest peak RSS among all desktop applications: **29.7 MB** (0.10 MB), **33.2 MB** (1.95 MB), **54.5 MB** (9.90 MB), and **155.1 MB** (58.62 MB). At 58.62 MB, SeqBench used **1.74× less memory** than AliView (270.1 MB), **2.06× less** than UGENE (319.2 MB), and **3.15× less** than Jalview (488.9 MB). Crucially, SeqBench's viewport-locked CoreText renderer decoupled frame latency from total dataset size (**Figure 2C**): rendering a 1440×900 Retina 2× viewport required **2.0–2.5 ms/frame** in Wrapped mode (~400–500 FPS) and **3.6–4.7 ms/frame** in Continuous mode (~213–278 FPS) from 100 to 30,000 sequences—consistently staying well below both the 60 FPS (16.7 ms) and 120 FPS (8.3 ms) interactive display budgets.

### 2.3 End-to-end gene-family characterization: canonical *Arabidopsis thaliana* WRKY superfamily

To validate SeqBench on a realistic, 100% public biological workflow without any unpublished data, we executed a complete gene-family analysis of the *Arabidopsis thaliana* WRKY transcription factor superfamily [21] starting directly from the official Ensembl Plants Release 60 TAIR10 reference proteome and GFF3 annotation.

First, rather than relying on error-prone text or regular-expression filtering of annotation headers, SeqBench's bundled `hmmsearch` (`PF03106_WRKY.hmm`, `E-value ≤ 1e-5`) scanned the entire TAIR10 proteome and recovered all **72 canonical *AtWRKY* loci** (retaining the longest protein isoform per locus), including all five well-known members whose Ensembl primary symbols are historical mutant aliases (`ZAP1`/`AtWRKY1`, `TTR1`/`AtWRKY16`, `TTG2`/`AtWRKY44`, `RRS1`/`AtWRKY52`, and `ABO3`/`AtWRKY63`).

Second, we executed a simultaneous dual-HMM scan (`PF03106_WRKY.hmm` + `PF00931_NB-ARC.hmm`, `i-E value ≤ 1e-5`), MAFFT L-INS-i alignment (2,778 aligned columns), FastTree ML phylogenetic reconstruction (`JTT+CAT`, midpoint-rooted and ladderized), GFF3 gene-structure parsing (72/72 gene models, 129 transcripts), and batch offline ExPASy ProtParam profiling within a single SeqBench pipeline (**Table S1**, **Table S2**). Dual-HMM scanning detected **88 domain hits** across all 72 proteins (**85 WRKY** domains and **3 NB-ARC** domains). Across the 85 extracted WRKY domain cores, SeqBench's vector SeqLogo confirmed high conservation of the hallmark `WRKYGQK` heptapeptide and downstream C2H2/C2HC zinc-finger residues while capturing natural Group IIc variants (`WRKYGKK`) (**Figure 3A**).

Offline ProtParam analysis across all 72 canonical proteins (**Figure 3B**, **Table S1**) revealed lengths ranging from **109 aa** (`AtWRKY43`, 12.95 kDa) to **1,895 aa** (`AtWRKY19`, 210.32 kDa; median 322.5 aa and 35.68 kDa) and theoretical isoelectric points spanning **pI 4.25** (`AtWRKY10`) to **pI 9.80** (`AtWRKY17`; median pI 6.49). Consistent with the intrinsically disordered, nuclear nature of plant transcription factors, **67 of 72 proteins (93.1%)** exhibited instability indices ≥40 (range 28.84–77.46; only 5 classified as stable), and **all 72 proteins (100%)** yielded negative GRAVY values (−1.153 to −0.202), indicating uniformly hydrophilic profiles.

Integrating the FastTree phylogeny, dual-HMM domain coordinates, and 5'→3' strand-normalized GFF3 exon–intron architectures in SeqBench's 3-Panel Gene Family Figure Studio produced a single publication-ready vector figure (**Figure 4**). The aligned panels visually resolved both canonical Group I members carrying dual WRKY domains (**13 proteins**: `AtWRKY1`, `AtWRKY2`, `AtWRKY3`, `AtWRKY4`, `AtWRKY19`, `AtWRKY20`, `AtWRKY25`, `AtWRKY26`, `AtWRKY32`, `AtWRKY33`, `AtWRKY34`, `AtWRKY44`, and `AtWRKY58`) and all **three chimeric TIR-NBS-LRR-WRKY immune receptors** in *A. thaliana* (`AtWRKY19`, dual WRKY at residues 468–524 and 641–661 plus NB-ARC at 822–959, *i*-E = 1.9×10⁻¹⁶; `AtWRKY16/TTR1`, NB-ARC at 161–282, *i*-E = 1.3×10⁻¹⁵ plus C-terminal WRKY at 1,181–1,238; and `AtWRKY52/RRS1`, NB-ARC at 167–287, *i*-E = 2.5×10⁻¹⁴ plus C-terminal WRKY at 1,209–1,268). Notably, `AtWRKY16` and `AtWRKY52` clustered as a strongly supported sister pair (support = 100) sharing conserved multi-exon NLR-WRKY gene structures (**Figure 4**, Panels A–C).

### 2.4 Automated provenance tracking, license compliance, and portable project sharing

Every analytical step executed in SeqBench—file import, HMMER scanning, MSA, tree inference, GFF3 parsing, and ProtParam calculation—is automatically logged as a structured `ProvenanceEvent` containing UTC timestamps, cleaned software versions, exact parameters, input/output summaries, and literature citation keys. From any open workspace, SeqBench exports four synchronized reproducibility deliverables in one click: (i) publication-ready English and Simplified Chinese Methods paragraphs, (ii) a chronological Markdown provenance table, (iii) a machine-readable JSON manifest (`provenance.json`), and (iv) a verified BibTeX file (`references.bib`) covering only the engines actually invoked.

All sequences, alignments, trees, HMMER/InterPro/BLAST results, GFF3 structures, and provenance logs persist into a single compressed `.seqbench` file (`SQBW01\n` magic header + raw DEFLATE payload; 157 KB for the complete 72-gene *AtWRKY* project). Cross-platform binary round-trip tests confirmed that macOS-generated `.seqbench` archives decode identically in the Windows companion core (`@seqbench/bio-core` via `fflate`), preserving all 72 sequences, 88 HMMER hits, 72 GFF3 gene models, and 6 provenance events. Finally, because SeqBench invokes all third-party CLI engines strictly as independent OS child processes communicating over plain-text files, its own MIT-licensed source code maintains clean copyleft separation ("mere aggregation") from bundled GPL/AGPL engines, documented transparently in `THIRD_PARTY_LICENSES.md` embedded inside every installer.

---

## 3. Discussion

SeqBench occupies a distinct niche between lightweight alignment viewers, general-purpose Java/Qt bio-suites, and multi-module big-data platforms (**Table 1 Part B**). AliView [1] excels at fast inspection of large alignments but lacks built-in ML phylogeny orchestration beyond external commands, local HMMER/GFF3 3-panel graphics, molecular cloning tools, and provenance export. Jalview [2] offers rich protein structure and annotation capabilities, yet its JVM runtime incurred 3.15× higher peak memory and >2× slower parse latency than SeqBench on 30,000×2,000 alignments. Unipro UGENE [3] provides broad workflow coverage, but its Qt/C++ macOS distribution currently executes under Rosetta x86_64 emulation and requires separate views rather than an integrated 3-panel vector publisher. MEGA11 [4] remains a cornerstone for evolutionary genetics yet is closed-source freeware without native HMMER/GFF3 gene-structure visualization or automated BibTeX provenance export. TBtools-II [5] has transformed graphical bioinformatics—particularly in plant genomics—through an extensive Java ecosystem; SeqBench complements TBtools-II by prioritizing a lightweight, native Apple Silicon editing canvas (>200 FPS, zero JVM overhead), unified MacVector-style sequence/cloning ergonomics, MIT open-source transparency, and built-in Methods/BibTeX provenance generation.

Several limitations of the current v0.6.1 release should be noted transparently. First, while the native macOS (`arm64`) edition serves as our fully benchmarked reference implementation bundling 10 self-contained engines, the companion Windows (`x64`, Tauri v2/React) edition currently bundles four core engines (`MUSCLE 5`, `IQ-TREE 3`, and best-effort `FastTree` / `Clustal Omega`, auto-detecting external `MAFFT`, `RAxML-NG`, `HMMER`, and `BLAST+`), and its WebView2 alignment canvas still requires viewport-locked virtualization (matching the macOS CoreText architecture) to prevent browser canvas height limits on ultra-long (>50 kb) unaligned datasets. Completing viewport-locked canvas virtualization and real-machine Windows benchmarking is our immediate engineering priority for the next minor release. Second, SeqBench is designed for interactive desktop gene-family and molecular biology studies (up to tens of thousands of sequences) rather than cluster-scale metagenomic assembly or whole-genome alignment, which remain better served by HPC pipelines. Third, while SeqBench integrates tree, domain, and exon–intron tracks into a 3-panel vector figure, adding a fourth optional track for gene expression heatmaps or promoter *cis*-regulatory elements—and extending native desktop packaging to Linux—represents a natural direction for future community-driven releases.

---

## 4. Conclusion

SeqBench v0.6.1 demonstrates that a local-first, native desktop architecture can unite >200 FPS interactive sequence editing, low-memory scaling, zero-setup process-isolated MSA/phylogeny/HMMER execution, offline molecular cloning utilities, publication-grade 3-panel vector graphics, and one-click Methods/BibTeX provenance in a single MIT-licensed workbench. By eliminating tool-switching friction and automating methodological record-keeping, SeqBench lowers technical barriers for reproducible gene-family and molecular biology research.

---

## 5. Methods

### 5.1 Software architecture and native rendering engine
The reference macOS edition of SeqBench (v0.6.1) is implemented in Swift 6 using SwiftUI, AppKit, CoreGraphics, and CoreText with zero third-party SwiftPM dependencies. FASTA files are parsed via a single-pass `UInt8` state machine over memory-mapped buffers (`Data(contentsOf:options:.mappedIfSafe)`). Alignment consensus and column statistics use 256-column L1 cache-tiled `UInt8` histograms with O(1) 4-bit IUPAC lookup tables and lazy on-demand `ColumnLogoProfile` calculation. Unaligned workspaces exceeding 2 million cells employ virtual right-padding to avoid materializing trailing gap characters in memory. `AlignmentCanvasView` uses a viewport-locked dual-layer backing store with exact 2D row/column culling, a 128-entry pre-resolved `CGColor` table, and batched `CTFontDrawGlyphs` rendering. The companion Windows desktop edition (`windows/`) is implemented in Tauri v2 (Rust backend) + React 19 / TypeScript (`@seqbench/bio-core`) sharing identical analytical formulas and binary `.seqbench` archive encoding (`fflate` raw DEFLATE).

### 5.2 Process-isolated engine orchestration and licensing
Every external bioinformatics engine is executed asynchronously as a standalone OS child process (`Foundation.Process` on macOS; `std::process::Command` with `CREATE_NO_WINDOW` on Windows) over plain-text exchange files inside a user-scoped scratch directory (`~/tmp/seqbench/`). By default, multi-threaded engines allocate half of available logical CPU cores (`max(1, activeProcessorCount / 2)`), configurable in Settings or per run. On macOS, `scripts/build_app.sh` relocates non-system shared libraries (`libomp.dylib`, `libargtable2.0.dylib`) via `install_name_tool` into `Contents/Resources/Engines/lib/`, verifies zero `/opt/homebrew` or `/usr/local` references via `otool -L`, and signs the bundle. Automated GitHub Actions workflows (`.github/workflows/release.yml`) build, smoke-test all 10 bundled macOS binaries under `env -i PATH=/usr/bin:/bin`, compile Windows `.exe`/`.msi` installers, and publish `SHA256SUMS.txt`.

### 5.3 Cross-tool benchmark protocol
Reproducible benchmarks (`benchmarks/run_benchmarks.py`) were executed on an Apple M4 Mac (arm64, 24.0 GB RAM, macOS 27.3) across four deterministic synthetic FASTA datasets (seed = 42, ~3% per-sequence substitution rate): `small_100x1000` (100 protein sequences × 1,000 aa, 0.10 MB), `medium_1000x2000` (1,000 DNA sequences × 2,000 bp, 1.95 MB), `large_10000x1000` (10,000 DNA sequences × 1,000 bp, 9.90 MB), and `xlarge_30000x2000` (30,000 DNA sequences × 2,000 bp, 58.62 MB). To ensure fair apples-to-apples measurement, in-process load timing (`load_ms`) was captured inside each tool's native parser (`SeqBenchBench --bench` for SeqBench 0.6.1; `AliViewBenchDriver.java` calling `AlignmentFactory.createNewAlignment` for AliView 1.33; `JalviewBenchDriver.java` compiled with `--release 8` and executed on Jalview 2.11.5.1's bundled JRE 8 calling `FormatAdapter.readFile`; and `time.perf_counter()` around `list(SeqIO.parse(...))` for Biopython), while cold end-to-end process wall time (`process_wall_ms`) and peak RSS (`peak_rss_mb`) were measured uniformly via `/usr/bin/time -l` across all five tools. Because Unipro UGENE 53.1 (`ugenecl --task=convert-seq`) provides no parse-only CLI hook and runs under Rosetta x86_64 emulation, its full CLI read+write wall time is reported and footnoted explicitly. Every tool completed 1 discarded warmup run plus 5 measured replicates (median and IQR reported), with strict verification that parsed sequence counts matched expected dataset counts (100/100 verified).

### 5.4 *Arabidopsis thaliana* TAIR10 WRKY case study protocol
Public reference proteome (`Arabidopsis_thaliana.TAIR10.pep.all.fa.gz`) and GFF3 annotation (`Arabidopsis_thaliana.TAIR10.60.gff3.gz`) files were retrieved from Ensembl Plants Release 60 (`examples/atwrky_tair10/fetch_public_tair10_wrky.py`). Genome-wide domain identification used SeqBench's bundled `hmmsearch` (HMMER 3.4) against Pfam `PF03106.21` (`WRKY`, `E-value ≤ 1e-5`), recovering all 72 unique canonical loci (retaining the longest protein isoform per gene). End-to-end execution via `SeqBenchBench --case-study` ran dual-HMM domain scanning (`PF03106_WRKY.hmm` + `PF00931_NB-ARC.hmm`, `i-E value ≤ 1e-5`, 5 threads), MAFFT v7.526 `L-INS-i` alignment, FastTree 2.1.11 (`JTT+CAT`, midpoint-rooted and ladderized), 5'→3' strand-normalized GFF3 exon–intron parsing, batch ExPASy ProtParam profiling, 3-panel vector figure rendering (`Figure 4`), portable `.seqbench` serialization, and automated Methods/Provenance/BibTeX export. Sequence Logo (`Figure 3A`) and ProtParam landscape (`Figure 3B`) plots were generated directly from the HMMER and ProtParam TSV outputs using `manuscript/scripts/plot_figure3_wrky_landscape.py` at 180 mm double-column width with Type 42 PDF font embedding and 600 DPI PNG export.

### 5.5 Portable archive and provenance specification
SeqBench workspaces serialize `WorkspaceSnapshot` JSON payloads compressed with raw DEFLATE (`zlib` / `fflate`) prefixed by the 7-byte header `SQBW01\n`. `MethodsProvenanceGenerator` sanitizes raw CLI version strings (stripping embedded URLs, trailing punctuation, and hardware thread banners), maps invoked engines to verified BibTeX records, and renders synchronized English/Chinese Methods text, Markdown tables, and ISO-8601 JSON manifests.

---

## Author Contributions

**Xiang Li:** Conceptualization, Methodology, Software, Validation, Formal analysis, Investigation, Data curation, Visualization, Writing – original draft, Writing – review & editing.

## Acknowledgments

The author thanks the developers and maintainers of MAFFT, MUSCLE 5, Clustal Omega, Kalign, FastTree, IQ-TREE, RAxML-NG, HMMER, NCBI BLAST+, EMBL-EBI InterProScan, Pfam, and Ensembl Plants for providing open-access bioinformatics engines and public reference genomic resources.

## Conflict of Interest

The author declares no competing interests.

## Data and Code Availability

All source code, automated test suites, benchmark drivers, and figure generation scripts are openly available under the MIT License on GitHub (https://github.com/lixiang117423/SeqBench; v0.6.1 release). The complete reproducible validation package—including the 100% public *Arabidopsis thaliana* TAIR10 WRKY input files, dual-HMM outputs, 5-replicate benchmark raw CSVs, vector Figures 1–4, Tables 1 and S1–S2, auto-generated Methods/BibTeX files, and the cross-platform `.seqbench` project archive with dual MD5 and SHA-256 checksums—is staged in `release_artifacts/zenodo_v0.6.1/` and prepared for archival deposition on Zenodo upon publication.

## Ethics Statement

This study uses exclusively publicly available reference genome sequences (*Arabidopsis thaliana* TAIR10, Ensembl Plants Release 60) and synthetic benchmark datasets; no human participants, vertebrate animals, or unpublished private datasets were involved.

---

## References

1. Larsson, A. (2014). AliView: a fast and lightweight alignment viewer and editor for large datasets. *Bioinformatics*, **30**(22), 3276–3278. https://doi.org/10.1093/bioinformatics/btu531
2. Waterhouse, A. M., Procter, J. B., Martin, D. M. A., Clamp, M., & Barton, G. J. (2009). Jalview Version 2—a multiple sequence alignment editor and analysis workbench. *Bioinformatics*, **25**(9), 1189–1191. https://doi.org/10.1093/bioinformatics/btp033
3. Okonechnikov, K., Golosova, O., Fursov, M., & the UGENE team. (2012). Unipro UGENE: a unified bioinformatics toolkit. *Bioinformatics*, **28**(8), 1166–1167. https://doi.org/10.1093/bioinformatics/bts091
4. Tamura, K., Stecher, G., & Kumar, S. (2021). MEGA11: Molecular Evolutionary Genetics Analysis Version 11. *Molecular Biology and Evolution*, **38**(7), 3022–3027. https://doi.org/10.1093/molbev/msab120
5. Chen, C., Wu, Y., Li, J., Wang, X., Zeng, Z., Xu, J., Liu, Y., Feng, J., Chen, H., He, Y., & Xia, R. (2023). TBtools-II: A "one for all, all for one" bioinformatics platform for biological big-data mining. *Molecular Plant*, **16**(11), 1733–1742. https://doi.org/10.1016/j.molp.2023.09.010
6. Cock, P. J. A., Antao, T., Chang, J. T., Chapman, B. A., Cox, C. J., Dalke, A., Friedberg, I., Hamelryck, T., Kauff, F., Wilczynski, B., & de Hoon, M. J. L. (2009). Biopython: freely available Python tools for computational molecular biology and bioinformatics. *Bioinformatics*, **25**(11), 1422–1423. https://doi.org/10.1093/bioinformatics/btp163
7. Katoh, K., & Standley, D. M. (2013). MAFFT Multiple Sequence Alignment Software Version 7: Improvements in Performance and Usability. *Molecular Biology and Evolution*, **30**(4), 772–780. https://doi.org/10.1093/molbev/mst010
8. Edgar, R. C. (2022). Muscle5: High-accuracy alignment ensembles enable unbiased assessments of sequence homology and phylogeny. *Nature Communications*, **13**, 6968. https://doi.org/10.1038/s41467-022-34630-w
9. Sievers, F., Wilm, A., Dineen, D., Gibson, T. J., Karplus, K., Li, W., Lopez, R., McWilliam, H., Remmert, M., Söding, J., Thompson, J. D., & Higgins, D. G. (2011). Fast, scalable generation of high-quality protein multiple sequence alignments using Clustal Omega. *Molecular Systems Biology*, **7**, 539. https://doi.org/10.1038/msb.2011.75
10. Lassmann, T. (2020). Kalign 3: multiple sequence alignment of large datasets. *Bioinformatics*, **36**(6), 1928–1929. https://doi.org/10.1093/bioinformatics/btz795
11. Price, M. N., Dehal, P. S., & Arkin, A. P. (2010). FastTree 2 – Approximately Maximum-Likelihood Trees for Large Alignments. *PLoS ONE*, **5**(3), e9490. https://doi.org/10.1371/journal.pone.0009490
12. Minh, B. Q., Schmidt, H. A., Chernomor, O., Schrempf, D., Woodhams, M. D., von Haeseler, A., & Lanfear, R. (2020). IQ-TREE 2: New Models and Efficient Methods for Phylogenetic Inference in the Genomic Era. *Molecular Biology and Evolution*, **37**(5), 1530–1534. https://doi.org/10.1093/molbev/msaa015
13. Kozlov, A. M., Darriba, D., Flouri, T., Morel, B., & Stamatakis, A. (2019). RAxML-NG: a fast, scalable and user-friendly tool for maximum likelihood phylogenetic inference. *Bioinformatics*, **35**(21), 4453–4455. https://doi.org/10.1093/bioinformatics/btz305
14. Eddy, S. R. (2011). Accelerated Profile HMM Searches. *PLoS Computational Biology*, **7**(10), e1002195. https://doi.org/10.1371/journal.pcbi.1002195
15. Jones, P., Binns, D., Chang, H.-Y., Fraser, M., Li, W., McAnulla, C., McWilliam, H., Maslen, J., Mitchell, A., Nuka, G., Pesseat, S., Quinn, A. F., Sangrador-Vegas, A., Scheremetjew, M., Yong, S.-Y., Lopez, R., & Hunter, S. (2014). InterProScan 5: genome-scale protein function classification. *Bioinformatics*, **30**(9), 1236–1240. https://doi.org/10.1093/bioinformatics/btu031
16. Camacho, C., Coulouris, G., Avagyan, V., Ma, N., Papadopoulos, J., Bealer, K., & Madden, T. L. (2009). BLAST+: architecture and applications. *BMC Bioinformatics*, **10**, 421. https://doi.org/10.1186/1471-2105-10-421
17. Guruprasad, K., Reddy, B. V. B., & Pandit, M. W. (1990). Correlation between stability of a protein and its dipeptide composition: a novel approach for predicting in vivo stability of a protein from its primary sequence. *Protein Engineering*, **4**(2), 155–161. https://doi.org/10.1093/protein/4.2.155
18. SantaLucia, J. (1998). A unified view of polymer, dumbbell, and oligonucleotide DNA nearest-neighbor thermodynamics. *Proceedings of the National Academy of Sciences of the United States of America*, **95**(4), 1460–1465. https://doi.org/10.1073/pnas.95.4.1460
19. Owczarzy, R., Moreira, B. G., You, Y., Behlke, M. A., & Walder, J. A. (2008). Predicting stability of DNA duplexes in solutions containing magnesium and monovalent cations. *Biochemistry*, **47**(19), 5336–5353. https://doi.org/10.1021/bi702363u
20. Gardiner-Garden, M., & Frommer, M. (1987). CpG islands in vertebrate genomes. *Journal of Molecular Biology*, **196**(2), 261–282. https://doi.org/10.1016/0022-2836(87)90689-9
21. Eulgem, T., Rushton, P. J., Robatzek, S., & Somssich, I. E. (2000). The WRKY superfamily of plant transcription factors. *Trends in Plant Science*, **5**(5), 199–206. https://doi.org/10.1016/S1360-1385(00)01600-9

---

## Figure Legends

**Figure 1. Local-first architecture and sequence-to-publication workflow of SeqBench v0.6.1.**
Overview of the four decoupled software layers: (1) standardized biological inputs (FASTA, GenBank, SnapGene binary `.dna`/`.prot`/`.rna`, GFF3, profile HMMs, Newick trees, and `.seqbench` archives); (2) native Apple Silicon Swift/CoreGraphics core paired with 10 strictly process-isolated local bioinformatics engines (MIT mere aggregation), opt-in offline-by-default EBI/NCBI web services, and the shared Windows Tauri v2 companion core (`@seqbench/bio-core`); (3) four integrated interactive studios (Alignment & Vector SeqLogo, Phylogeny, 3-Panel Gene Family Figure, and Molecular Cloning/Properties); and (4) publication-ready editable vector graphics (PDF/SVG/600 DPI PNG), structured TSV/CSV tables, portable `.seqbench` archives, and one-click bilingual Methods/Provenance/BibTeX exports.

**Figure 2. Cross-tool performance, memory efficiency, and Retina 2× viewport responsiveness.**
Benchmarks were conducted on an Apple M4 workstation (24 GB RAM, macOS 27.3) across four standardized FASTA datasets (100×1k to 30,000×2k; 0.10–58.62 MB) with 1 discarded warmup run and 5 measured replicates (points show medians; error bars show IQR/2; 100/100 runs sequence-count verified). **(A)** In-process parse and model-load time (ms, log scale). UGENE 53.1\* reflects full CLI read+write wall time under Rosetta x86_64 emulation. **(B)** Uniform OS-measured peak resident set size (RSS, MB, log scale via `/usr/bin/time -l`), showing SeqBench consuming 1.74×–3.15× less peak memory than AliView, UGENE, and Jalview at 58.62 MB. **(C)** SeqBench Retina 2× (1440×900) interactive viewport rendering time in Wrapped (2.0–2.5 ms) and Continuous (3.6–4.7 ms) modes relative to 60 FPS (16.7 ms) and 120 FPS (8.3 ms) frame budgets.

**Figure 3. Conserved WRKY domain sequence logo and physicochemical landscape of the 72 canonical *Arabidopsis thaliana* (TAIR10) WRKY proteins.**
**(A)** Vector Shannon information-content sequence logo (bits) computed across all 85 HMMER-identified `PF03106` WRKY domain instances (58-aa core) across the 72 canonical proteins, highlighting the conserved `WRKYGQK` heptapeptide and downstream zinc-finger residues. **(B)** Offline ExPASy ProtParam landscape plotting theoretical isoelectric point (pI) against molecular weight (kDa), stratified by dual-HMM domain architecture into Single-WRKY (Groups II/III, *n* = 57), Dual-WRKY (Group I, *n* = 12), and Chimeric NB-ARC + WRKY immune receptors (*n* = 3: `AtWRKY16/TTR1`, `AtWRKY19`, and `AtWRKY52/RRS1`).

**Figure 4. Integrated 3-panel publication vector figure of the 72 canonical *Arabidopsis thaliana* TAIR10 WRKY gene family generated directly by SeqBench.**
**(A)** Midpoint-rooted, ladderized FastTree maximum-likelihood phylogeny (`JTT+CAT`) built from a 2,778-column MAFFT L-INS-i protein alignment, with white-haloed node support values (≥50%) and dotted tip alignment guides. **(B)** Local dual-HMM (`PF03106_WRKY.hmm` and `PF00931_NB-ARC.hmm`, *i*-E ≤ 10⁻⁵) conserved domain architectures drawn to amino-acid scale, visually resolving all 13 dual-WRKY Group I members and all three chimeric TIR-NBS-LRR-WRKY immune receptors (`AtWRKY16`, `AtWRKY19`, and `AtWRKY52`). **(C)** Strand-normalized (5'→3') exon–intron and UTR gene structures parsed directly from Ensembl Plants Release 60 TAIR10 GFF3 annotations.

---

## Table 1. Cross-Tool Quantitative Performance Benchmark and Feature Comparison

**Part A1. In-Process Parse/Load Time [ms, median (IQR)] and Peak Memory RSS (MB)** (Apple M4, 24 GB RAM, macOS 27.3; 1 warmup + 5 replicates; uniform `/usr/bin/time -l` peak RSS)

| Dataset | Size (MB) | SeqBench 0.6.1 | AliView 1.33 | Jalview 2.11.5 | Biopython (CLI) | UGENE 53.1\* |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `small_100x1000` (100×1,000) | 0.10 | 2.3 (0.2) / 29.7 | 219.8 (46.8) / 72.1 | 483.8 (47.1) / 122.4 | 0.6 (0.0) / 46.9 | 1,130.0 (130.0) / 86.1 |
| `medium_1000x2000` (1,000×2,000) | 1.95 | 32.2 (0.5) / 33.2 | 235.3 (14.5) / 80.1 | 480.2 (55.8) / 147.6 | 7.3 (0.4) / 49.6 | 2,380.0 (110.0) / 118.1 |
| `large_10000x1000` (10,000×1,000) | 9.90 | 95.1 (4.0) / 54.5 | 350.3 (162.5) / 118.0 | 671.3 (266.4) / 213.6 | 45.8 (2.0) / 66.7 | 12,970.0 (2,330.0) / 158.5 |
| `xlarge_30000x2000` (30,000×2,000) | 58.62 | 478.2 (18.1) / 155.1 | 440.9 (76.5) / 270.1 | 1,048.3 (123.4) / 488.9 | 221.7 (4.5) / 140.7 | 36,350.0 (3,130.0) / 319.2 |

**Part A2. Cold End-to-End OS Process Wall Time [ms, median (IQR)]**

| Dataset | Size (MB) | SeqBench 0.6.1 | AliView 1.33 | Jalview 2.11.5 | Biopython (CLI) | UGENE 53.1\* |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `small_100x1000` (100×1,000) | 0.10 | 50.0 (10.0) | 280.0 (70.0) | 970.0 (60.0) | 270.0 (30.0) | 1,130.0 (130.0) |
| `medium_1000x2000` (1,000×2,000) | 1.95 | 90.0 (0.0) | 300.0 (10.0) | 970.0 (60.0) | 240.0 (30.0) | 2,380.0 (110.0) |
| `large_10000x1000` (10,000×1,000) | 9.90 | 150.0 (10.0) | 470.0 (200.0) | 1,230.0 (330.0) | 290.0 (20.0) | 12,970.0 (2,330.0) |
| `xlarge_30000x2000` (30,000×2,000) | 58.62 | 550.0 (20.0) | 570.0 (140.0) | 1,630.0 (200.0) | 550.0 (100.0) | 36,350.0 (3,130.0) |

*\*Note: `UGENE 53.1` (`ugenecl --task=convert-seq`) lacks a parse-only CLI hook and executes under Rosetta x86_64 emulation on Apple Silicon; values reflect full CLI read+write wall time.*

**Part B. Feature and Publication-Readiness Matrix**

| Capability | SeqBench 0.6.1 | AliView 1.33 | Jalview 2.11.5 | UGENE 53.1 | MEGA11 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Native Apple Silicon + Windows Desktop | Yes (Swift + Tauri v2) | Java (JVM) | Java (JVM) | Qt/C++ (x86_64 mac) | Native/Wine |
| Bundled MSA + ML Phylogeny + HMMER | macOS: 10 bundled; Win: 4 bundled + auto-detect | MUSCLE only | Web/External | Plugins | Built-in ML/NJ |
| Local HMMER 3 + GFF3 Exon–Intron 3-Panel Vector Figure | Yes (PDF/SVG/600 DPI PNG) | No | No | Partial (separate) | No |
| Offline ExPASy ProtParam + NEB Virtual Gel + PCR/RT-qPCR Primers | Yes (Offline) | No | No | Partial | No |
| Portable Cross-Platform Project Archive | Yes (`.seqbench`, macOS ↔ Win) | No | `.jvp` | `.uprj` | `.meg` |
| One-Click Manuscript Methods + Provenance + BibTeX Export | Yes (EN/ZH) | No | No | No | Partial |
| Source License | MIT (Process-Isolated Engines) | GPL-3.0 | GPL-3.0 | GPL-2.0 | Proprietary Freeware |

---

## Supplementary Material

- **Table S1 (`manuscript/tables/Table_S1_AtWRKY_ProtParam.tsv`):** Complete offline ExPASy ProtParam physicochemical properties for all 72 canonical *Arabidopsis thaliana* TAIR10 WRKY proteins.
- **Table S2 (`manuscript/tables/Table_S2_AtWRKY_HMMER_Domains.tsv`):** Complete local HMMER 3.4 (`hmmsearch`) domain coordinates, scores, and *i*-E values across all 88 hits (`PF03106_WRKY` and `PF00931_NB-ARC`).
- **File S1 (`release_artifacts/zenodo_v0.6.1/AtWRKY_TAIR10_case_study.seqbench`):** Portable cross-platform SeqBench project archive containing all 72 sequences, MAFFT L-INS-i alignment, FastTree phylogeny, dual-HMM domain hits, GFF3 gene structures, and automated provenance log.
