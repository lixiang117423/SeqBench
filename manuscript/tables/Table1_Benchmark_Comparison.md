# Table 1. Cross-Tool Performance Benchmark & Feature Comparison

**Hardware**: Apple M4 (arm64), 24.0 GB RAM, macOS 27.3 · **Replicates**: 1 warmup (discarded) + 5 measured (median and IQR reported; uniform OS `/usr/bin/time -l` peak RSS; 100% sequence-count verified).

## Part A1. In-Process Parse/Load Time [ms, median (IQR)] and Peak Memory RSS (MB)

| Dataset | Size (MB) | SeqBench 0.6.1 | AliView 1.33 | Jalview 2.11.5 | Biopython (CLI) | UGENE 53.1* |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `small_100x1000` (100×1,000) | 0.10 | 2.3 (0.2) / 29.7 | 219.8 (46.8) / 72.1 | 483.8 (47.1) / 122.4 | 0.6 (0.0) / 46.9 | 1130.0 (130.0) / 86.1 |
| `medium_1000x2000` (1,000×2,000) | 1.95 | 32.2 (0.5) / 33.2 | 235.3 (14.5) / 80.1 | 480.2 (55.8) / 147.6 | 7.3 (0.4) / 49.6 | 2380.0 (110.0) / 118.1 |
| `large_10000x1000` (10,000×1,000) | 9.90 | 95.1 (4.0) / 54.5 | 350.3 (162.5) / 118.0 | 671.3 (266.4) / 213.6 | 45.8 (2.0) / 66.7 | 12970.0 (2330.0) / 158.5 |
| `xlarge_30000x2000` (30,000×2,000) | 58.62 | 478.2 (18.1) / 155.1 | 440.9 (76.5) / 270.1 | 1048.3 (123.4) / 488.9 | 221.7 (4.5) / 140.7 | 36350.0 (3130.0) / 319.2 |

## Part A2. Cold End-to-End Process Wall Time [ms, median (IQR)]

| Dataset | Size (MB) | SeqBench 0.6.1 | AliView 1.33 | Jalview 2.11.5 | Biopython (CLI) | UGENE 53.1* |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `small_100x1000` (100×1,000) | 0.10 | 50.0 (10.0) | 280.0 (70.0) | 970.0 (60.0) | 270.0 (30.0) | 1130.0 (130.0) |
| `medium_1000x2000` (1,000×2,000) | 1.95 | 90.0 (0.0) | 300.0 (10.0) | 970.0 (60.0) | 240.0 (30.0) | 2380.0 (110.0) |
| `large_10000x1000` (10,000×1,000) | 9.90 | 150.0 (10.0) | 470.0 (200.0) | 1230.0 (330.0) | 290.0 (20.0) | 12970.0 (2330.0) |
| `xlarge_30000x2000` (30,000×2,000) | 58.62 | 550.0 (20.0) | 570.0 (140.0) | 1630.0 (200.0) | 550.0 (100.0) | 36350.0 (3130.0) |

> \* *Note*: `UGENE 53.1` (`ugenecl --task=convert-seq`) has no parse-only CLI hook and runs under Rosetta x86_64 emulation on Apple Silicon; its timing reflects full CLI read+write wall time. `SeqBench 0.6.1`, `AliView 1.33`, `Jalview 2.11.5`, and `Biopython` report both in-process parse/model-load time (Part A1) and full OS cold-start process wall time (Part A2). SeqBench Retina 2× interactive viewport rendering stays at 1.6–4.6 ms/frame (>200 FPS, well below the 8.3 ms 120 FPS budget) across all scales.

## Part B. Feature & Publication-Readiness Matrix

| Capability | SeqBench 0.6.1 | AliView 1.33 | Jalview 2.11.5 | UGENE 53.1 | MEGA 11 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Native Apple Silicon + Windows Desktop | Yes (Swift + Tauri v2) | Java (JVM) | Java (JVM) | Qt/C++ (x86_64 mac) | Native/Wine |
| Bundled MSA + ML Phylogeny + HMMER | macOS: 10 bundled; Win: 4 bundled + auto-detect | MUSCLE only | Web/External | Plugins | Built-in ML/NJ |
| Local HMMER 3 + GFF3 Exon–Intron 3-Panel Vector Figure | **Yes (PDF/SVG/600 DPI PNG)** | No | No | Partial (separate) | No |
| ExPASy ProtParam + NEB Virtual Gel + PCR/RT-qPCR Primers | **Yes (Offline)** | No | No | Partial | No |
| Portable `.seqbench` Cross-Platform Project Archive | **Yes (macOS ↔ Win)** | No | `.jvp` | `.uprj` | `.meg` |
| One-Click Manuscript Methods + Provenance + BibTeX Export | **Yes (EN/ZH)** | No | No | No | Partial |
| License | MIT (Process-Isolated Engines) | GPL-3.0 | GPL-3.0 | GPL-2.0 | Proprietary Freeware |
