# Cover Letter (*iMeta*)

December 18, 2026

Dear Editors-in-Chief of *iMeta*,

I am pleased to submit the manuscript entitled **"SeqBench: A Local-First Native Desktop Workbench for High-Performance Sequence Analysis, Gene Family Visualization, and Reproducible Publication Provenance"** for consideration as a Research / Method Article in *iMeta*.

Despite rapid advances in individual bioinformatics algorithms, routine desktop workflows for sequence curation, multiple sequence alignment, phylogenetic reconstruction, conserved domain scanning, physicochemical profiling, and integrated gene-family figure generation remain fragmented across multiple CLI tools, web servers, and legacy JVM-based viewers. This fragmentation introduces installation barriers, substantial memory overhead on large datasets, privacy concerns for unpublished sequences, and loss of methodological provenance.

In this work, I present **SeqBench (v0.7.0)**, an MIT-licensed, local-first deterministic desktop workbench natively engineered in Swift/SwiftUI/CoreGraphics for Apple Silicon macOS and paired with a cross-platform Windows companion edition (Tauri v2/Rust/React) sharing compressed `.seqbench` project archives and a local zero-hallucination Model Context Protocol server (`seqbench-mcp`). Key contributions of this manuscript include:

1. **Native performance and memory efficiency:** Standardized 5-replicate benchmarks across 100 to 30,000 sequences (0.10–58.62 MB) demonstrate that SeqBench consumes 1.74×–3.15× less peak memory than AliView, Unipro UGENE, and Jalview at 58.62 MB while maintaining 2.0–4.7 ms/frame (>200 FPS) Retina 2× interactive viewport rendering.
2. **Zero-setup, process-isolated bioinformatics engine integration:** SeqBench bundles 10 self-contained local binaries on macOS (MAFFT, MUSCLE 5, Clustal Omega, Kalign 4, FastTree, IQ-TREE 3, RAxML-NG, and HMMER 3.4) under strict OS child-process isolation ("mere aggregation") alongside offline ExPASy ProtParam, NEB virtual agarose gel, and PCR/RT-qPCR primer design modules.
3. **End-to-end gene-family publication graphics, pre-import data health, wet-lab bench protocols, and AI-ready MCP interoperability:** Demonstrated on 100% public *Arabidopsis thaliana* TAIR10 data, SeqBench identifies all 72 canonical WRKY genes via local genome-wide `hmmsearch`, highlights all three chimeric TIR-NBS-LRR-WRKY immune receptors (`AtWRKY16/TTR1`, `AtWRKY19`, and `AtWRKY52/RRS1`) via dual-HMM scanning, exports editable 3-panel publication vector figures (PDF/SVG/600 DPI PNG) and 20/50 µL PCR/digest bench protocols, repairs dirty FASTA/GFF3 inputs before analysis, generates one-click English/Chinese Methods paragraphs with verified BibTeX citations, and exposes 9 deterministic zero-hallucination tools over local stdio MCP (`seqbench-mcp`).

This manuscript is original, has not been published previously, and is not under consideration elsewhere. All code, reproducible benchmark drivers, and public validation datasets are openly available under the MIT License at https://github.com/lixiang117423/SeqBench and permanently archived on Zenodo (https://doi.org/10.5281/zenodo.25385266). The author declares no competing interests.

Thank you for your time and consideration.

Sincerely,

**Xiang Li**
Independent Researcher
Yazhou Bay Science and Technology City, Sanya, Hainan, China
Email: lixiang117423@gmail.com
GitHub: https://github.com/lixiang117423/SeqBench
