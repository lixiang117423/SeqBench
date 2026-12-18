# Adaptation Guide: *Bioinformatics* (Application Note)

If submitting to ***Bioinformatics* (Application Note)** as the backup venue, condense `SeqBench_iMeta_Manuscript.md` to fit the strict **2–4 page (~1,300 words main text, 1–2 figures/tables)** Application Note ceiling:

1. **Structured Abstract (~150 words)**:
   - **Motivation**: Fragmentation, JVM memory overhead, and missing provenance in desktop sequence/gene-family workflows.
   - **Results**: SeqBench v0.6.1 native SwiftUI/CoreGraphics workbench (10 process-isolated bundled engines on macOS + Windows Tauri v2 companion), 1.74×–3.15× lower peak RSS than AliView/UGENE/Jalview at 58.62 MB, >200 FPS Retina 2× rendering, 72-gene *A. thaliana* WRKY end-to-end case study, and 1-click Methods/BibTeX provenance.
   - **Availability and implementation**: MIT-licensed source code and installers at https://github.com/lixiang117423/SeqBench (plus Zenodo DOI).
2. **Main Text Sections**:
   - **1 Introduction** (~250 words)
   - **2 Implementation and Features** (~450 words; cite **Figure 1** = condensed Architecture + 3-Panel WRKY showcase or keep **Figure 1** = Benchmark + **Figure 2** = 3-Panel WRKY, moving SeqLogo/ProtParam to Supplementary)
   - **3 Performance and Case Study** (~450 words; cite **Table 1** + **Figure 2**)
   - **4 Conclusion** (~100 words)
3. **Move to Supplementary Data**: Full Table S1/S2, Figure 1 Architecture, Figure 3 SeqLogo/ProtParam, extended Methods, and `AtWRKY_TAIR10_case_study.seqbench`.
