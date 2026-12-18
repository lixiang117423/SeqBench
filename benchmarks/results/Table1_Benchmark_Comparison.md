# Table 1. Cross-Tool Performance Benchmark & Feature Comparison

**Hardware**: Apple M4 (arm64), 24.0 GB RAM, macOS 27.3 · **Replicates**: 3 (median reported; `/usr/bin/time -l` peak RSS).

## Part A. Quantitative Load Time (ms) and Peak Memory RSS (MB)

| Dataset | Size (MB) | SeqBench 0.6.0 (ms / MB) | AliView 1.33 (ms / MB) | UGENE 53.1 (ms / MB) | Jalview 2.11.5 (ms / MB) | Biopython CLI (ms / MB) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `small_100x1000` (100×1,000) | 0.10 | 2.0 / 29.5 | 205.9 / 72.2 | 1110.0 / 84.5 | 2610.0 / 126.8 | 240.0 / 40.2 |
| `medium_1000x2000` (1,000×2,000) | 1.95 | 33.4 / 33.1 | 241.2 / 81.0 | 2320.0 / 97.3 | 2590.0 / 127.0 | 220.0 / 42.6 |
| `large_10000x1000` (10,000×1,000) | 9.90 | 88.7 / 54.4 | 288.3 / 118.3 | 12960.0 / 161.8 | 2610.0 / 127.0 | 270.0 / 60.3 |
| `xlarge_30000x2000` (30,000×2,000) | 58.62 | 473.2 / 155.1 | 438.4 / 270.6 | 39870.0 / 319.6 | 2630.0 / 126.7 | 570.0 / 135.6 |

## Part B. Feature & Publication-Readiness Matrix

| Capability | SeqBench 0.6.0 | AliView 1.33 | Jalview 2.11.5 | UGENE 53.1 | MEGA 11 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Native Apple Silicon + Windows Desktop | Yes (Swift + Tauri) | Java (JVM) | Java (JVM) | Qt/C++ (x86_64 mac) | Native/Wine |
| Zero-Setup Bundled MSA + ML Phylogeny + HMMER | Yes (10 binaries) | MUSCLE only | Web/External | Plugins | Built-in ML/NJ |
| Local HMMER 3 + GFF3 Exon–Intron 3-Panel Vector Figure | **Yes (PDF/SVG/PNG)** | No | No | Partial (separate) | No |
| ExPASy ProtParam + NEB Virtual Gel + PCR/RT-qPCR Primers | **Yes (Offline)** | No | No | Partial | No |
| Portable `.seqbench` Cross-Platform Project Archive | **Yes (macOS ↔ Win)** | No | `.jvp` | `.uprj` | `.meg` |
| One-Click Manuscript Methods + Provenance + BibTeX Export | **Yes** | No | No | No | Partial |
| License | MIT (Process-Isolated Engines) | GPL-3.0 | GPL-3.0 | GPL-2.0 | Proprietary Freeware |
