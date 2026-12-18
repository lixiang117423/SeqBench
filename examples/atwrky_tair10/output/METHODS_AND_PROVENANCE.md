# Methods & Reproducibility Provenance (Arabidopsis thaliana TAIR10 WRKY Case Study)

## Methods (English)

Sequence curation, domain identification, phylogenetic reconstruction, and publication figure generation were performed locally using SeqBench v0.6.0 (68 sequences in workspace "AtWRKY_TAIR10_case_study"). Multiple sequence alignment was performed with MAFFT (L-INS-i) (v7.526 (2024/Apr/26)) (Katoh & Standley, 2013) on 68 protein sequences, yielding 2264 aligned columns. Phylogenetic inference was conducted using FastTree (Approx. ML) (FastTree 2.1.11 Double precision (No SSE3), OpenMP (10 threads):) (Price et al., 2010) under the JTT+CAT model (ML phylogenetic tree (68 leaves)). Conserved protein domains were identified locally using HMMER (hmmsearch) (HMMER 3.4 (Aug 2023); http://hmmer.org/) (Eddy, 2011) against PF03106_WRKY.hmm (E-value ≤ 1.00e-05), detecting 80 WRKY domain hits across 68 proteins. Exon–intron gene structures were parsed from AtWRKY_TAIR10_genes.gff3 (68 gene models (119 transcripts), 1-based inclusive GFF3 coordinates normalized to 5'→3' strand orientation) and aligned to the phylogenetic tree leaves alongside conserved domain architectures to generate integrated vector figures.

## 方法描述（中文）

序列整理、保守结构域鉴定、系统发育重建及出版级矢量图绘制均在本地工作台 SeqBench v0.6.0 中完成（工作区“AtWRKY_TAIR10_case_study”，共 68 条序列）。多序列比对采用 MAFFT (L-INS-i)（v7.526 (2024/Apr/26)） (Katoh & Standley, 2013) 对 68 protein sequences 执行比对，获得 2264 aligned columns。系统发育树构建采用 FastTree (Approx. ML)（FastTree 2.1.11 Double precision (No SSE3), OpenMP (10 threads):） (Price et al., 2010)（模型：JTT+CAT）（ML phylogenetic tree (68 leaves)）。保守蛋白结构域鉴定采用本地 HMMER (hmmsearch)（HMMER 3.4 (Aug 2023); http://hmmer.org/） (Eddy, 2011) 基于 PF03106_WRKY.hmm（阈值：E-value ≤ 1.00e-05）进行扫描，共检出 80 WRKY domain hits across 68 proteins。外显子-内含子基因结构解析自 AtWRKY_TAIR10_genes.gff3（68 gene models (119 transcripts)，基于 GFF3 1-based 闭区间坐标统一标准化至 5'→3' 方向），并与进化树叶节点及保守结构域架构按行严格对齐生成三联矢量图。

## Analysis Provenance Table

| Timestamp (UTC) | Step | Tool | Version | Source | Parameters | Output |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-12-18T11:23:28Z | import | SeqBench FASTA Parser | 0.6.0 | Local/Bundled | source=AtWRKY_TAIR10_proteins.faa | 68 canonical protein sequences |
| 2026-12-18T11:23:28Z | gff3 | SeqBench GFF3 Parser | 0.6.0 | Local/Bundled | source=AtWRKY_TAIR10_genes.gff3 | 68 gene models (119 transcripts) |
| 2026-12-18T11:23:28Z | hmmer | HMMER (hmmsearch) | HMMER 3.4 (Aug 2023); http://hmmer.org/ | Local/Bundled | profiles=PF03106_WRKY.hmm; threads=5; threshold=E-value ≤ 1.00e-05 | 80 WRKY domain hits across 68 proteins |
| 2026-12-18T11:23:48Z | alignment | MAFFT (L-INS-i) | v7.526 (2024/Apr/26) | Local/Bundled | columns=2264; threads=5 | 2264 aligned columns |
| 2026-12-18T11:23:55Z | phylogeny | FastTree (Approx. ML) | FastTree 2.1.11 Double precision (No SSE3), OpenMP (10 threads): | Local/Bundled | model=JTT+CAT; rooting=Midpoint + Ladderized; threads=5 | ML phylogenetic tree (68 leaves) |
| 2026-12-18T11:23:55Z | protparam | SeqBench ProtParam Engine | 0.6.0 | Local/Bundled | formula=Bjellqvist pI + Guruprasad 1990 DIWV + Ikai Aliphatic + Kyte-Doolittle GRAVY | Table_S1_AtWRKY_ProtParam.tsv (68 rows) |