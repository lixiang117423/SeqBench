# Changelog

## v0.5.5 (2026-12-18 07:22)
- **Swapped & Dual-Collapsible Left/Right Sidebars (macOS + Windows)**: Moved the Inspector panel to the **left** sidebar (`NavigationSplitView` native Liquid Glass column on macOS, toggled via top-left sidebar button or `⌘⌥I`) and the File/Workspace Navigator (`SidebarView`) to the **right** sidebar (`.inspector` column inside `detail:` on macOS, toggled via top-right `sidebar.right` toolbar button, in-header collapse button, or `⌘⌥S`), with matching swapped left/right collapsible sidebars (`PanelLeft` / `PanelRight` / `PanelRightClose` / `PanelRightOpen`) in the Windows Tauri/React edition.
- **Duplicate File Import Fix & Bilingual Docs**: Fixed duplicate workspace/sequence creation when opening the same file via Finder or re-importing on macOS (`SeqBenchApp` single `Window` scene + cold-start URL buffering + 1s open-event debounce + `AppViewModel.openedFileSelections` canonical path deduplication that focuses existing entries instead of duplicating) with matching deduplication in Windows `useAppStore.ts`; added `#if compiler(>=6.2)` SDK guards in `GlassDesignSystem.swift` for `macos-15`/Xcode 16 CI compatibility; added complete Chinese `README_zh.md` cross-linked with `README.md`.

## v0.5.4 (2026-12-17 18:25)
- **GitHub Actions CI & Releases (`.github/workflows/release.yml`)**: Added unified cross-platform workflow building Windows x64 (`.exe` NSIS + `.msi` WiX via Tauri v2 on `windows-latest`) and macOS arm64 (`.dmg` with all 7 self-contained engines on `macos-15`), verifying bundled engines under stripped `env -i PATH=/usr/bin:/bin`, and publishing installers + `SHA256SUMS.txt` to GitHub Releases. Made `scripts/build_app.sh` and `scripts/build_dmg.sh` portable with automatic iterative Mach-O dylib relocation and `hdiutil` retry, and hardened `windows/scripts/fetch-win-engines.ps1` with retry & `GITHUB_TOKEN` auth.
- **macOS (7/7 Self-Contained Bundled Engines)**: Built native `arm64` **Kalign 4.0.0** and staged official universal **RAxML-NG 2.0.4** (both zero Homebrew dylib dependencies) into `Resources/Engines-arm64/` and bundled all 7 engines (`MAFFT`, `MUSCLE 5`, `Clustal Omega`, `Kalign 4`, `FastTree`, `IQ-TREE 3`, `RAxML-NG 2`) into `build/SeqBench.app` (36 MB) and `build/SeqBench-0.5.4.dmg` (16 MB), verified under stripped `env -i PATH=/usr/bin:/bin` and `codesign --verify --deep --strict`.
- **macOS Settings UI Fix**: Fixed duplicate `/opt/homebrew/bin/...` label above text fields in `SettingsView` using `.labelsHidden()` + `prompt:` and removed `(Optional)` tags now that all 7 engines are bundled.
- **Windows Edition (`windows/`, modeled on `pStash`)**: Added complete **Tauri v2 (Rust) + React 19 + TypeScript + Vite + Tailwind CSS v4 + Zustand** Windows desktop workbench under `windows/` (`packages/bio-core` + `apps/web` + `apps/desktop`), with full feature parity (FASTA/GenBank/Newick, 1/3-frame translation, ORFs, IUPAC search, MacVector Classic grid, vector SeqLogo Bits/Frequency/Dual Track, Pairwise Matrix, 10 MSA engines, 8 tree methods + 6 distance models, half-core default threads, Windows `CREATE_NO_WINDOW` process runner, `fetch-win-engines.ps1`, `build-windows.ps1`, and `.github/workflows/release-windows.yml`). Verified TypeScript typecheck, Vitest (6/6), Vite production build, and Tauri v2 `cargo check` with 0 errors.

## v0.5.3 (2026-12-17 17:53)
- Changed default auto thread count (`threadCount == 0`) from all CPU cores to **half of available logical cores** (`ToolPaths.defaultHalfThreadCount = max(1, activeProcessorCount / 2)`), dynamically resolved across MAFFT, MUSCLE 5, Clustal Omega, Kalign 3, FastTree, multi-core IQ-TREE, and RAxML-NG so heavy runs keep macOS responsive while still allowing explicit full-core selection.
- Updated Settings, RunAlignmentSheet, and RunTreeSheet labels to display the exact half-core default (e.g., `自动（默认半数：5 / 10 核）`) and rebuilt `SeqBench.app` + `SeqBench-0.5.3.dmg`.

## v0.5.2 (2026-12-17 17:34)
- Added configurable **Compute Threads** (`ToolPaths.threadCount`, `0` = Auto all cores or explicit core count up to `ProcessInfo.processInfo.activeProcessorCount`), persisted in **Settings (`⌘,`)** and overridable per run in **RunAlignmentSheet** and **RunTreeSheet**.
- Wired thread count cleanly into **MAFFT** (`--thread`), **MUSCLE 5** (`-threads` + `OMP_NUM_THREADS`), **Clustal Omega** (`--threads`, with automatic single-thread fallback when a non-OpenMP macOS binary is detected), **Kalign 3** (`-n`), **FastTree** (`OMP_NUM_THREADS`), multi-core **IQ-TREE** (`-T`), and **RAxML-NG** (`--threads`).
- Verified explicit `threads: 2` execution across real MAFFT, MUSCLE 5, Clustal Omega, and FastTree in `swift test` (23/23 passing) and packaged `SeqBench.app` + `SeqBench-0.5.2.dmg`.

## v0.5.1 (2026-12-17 17:28)
- Embedded all 5 core compiled alignment & phylogeny engines (**MAFFT 7.526**, **MUSCLE 5.3**, **Clustal Omega 1.2.4**, **FastTree 2.1.11**, **IQ-TREE 3.1.4**) plus their 2 relinked shared libraries (`libomp.dylib`, `libargtable2.0.dylib`) directly inside `SeqBench.app/Contents/Resources/Engines/` (`arm64`), making `SeqBench.app` (26 MB) and `SeqBench-0.5.1.dmg` (12 MB) self-contained on Apple Silicon Macs with zero Homebrew/Conda installation required.
- Updated `ToolDetector` and `ProcessRunner` to prioritize bundled engines inside `Contents/Resources/Engines/bin`, auto-inject `MAFFT_BINARIES` for bundled `mafft`, auto-migrate saved Homebrew/moved-bundle paths to the live embedded copy, and display `内置已就绪 / Bundled & Ready` badges in Settings and Welcome tooltips.
- Added automated `otool -L` zero-Homebrew dependency gate and Mach-O ad-hoc signing in `scripts/build_app.sh`; verified all 5 embedded binaries run cleanly under stripped `env -i PATH=/usr/bin:/bin`.

## v0.5.0 (2026-12-17 17:24)
- Expanded Multiple Sequence Alignment engines to 10 runnable algorithms: **MAFFT** (`Auto`, `L-INS-i`, `G-INS-i`, `E-INS-i`, `FFT-NS-2`), **MUSCLE 5** (`PPP -align`, `Super5 -super5`), **Clustal Omega** (auto-detected locally), pure-Swift **Built-in Progressive** (k-mer UPGMA + Gotoh affine-gap profile alignment with DNA transition/transversion and protein BLOSUM62 scoring, zero external dependency), and optional **Kalign 3**.
- Expanded Phylogenetic Tree methods to 8 algorithms and 6 distance models: pure-Swift **NJ**, **BioNJ** (Gascuel 1997 variance-weighted), **UPGMA** (ultrametric), **WPGMA** (McQuitty), and **Maximum Parsimony** (Fitch `UInt32` bitmask + site compression + stepwise addition + NNI + Bootstrap); distance models `p-distance`, `Jukes-Cantor (JC69)`, `Kimura 2-Parameter (K2P)`, `Tamura-Nei (TN93)`, `Poisson`, and `Kimura Protein`; external ML engines **FastTree** (with selectable GTR/JC/JTT/LG/WAG models), **IQ-TREE 2/3** (auto-detecting local `iqtree3` single-core safely without `-T AUTO` and gating `-B 1000` on ≥4 taxa), and optional **RAxML-NG**.
- Added publication-grade vector **Sequence Logo (SeqLogo)** consensus display (`SeqLogoRenderer` via CoreText `CTFontCreatePathForGlyph` + exact tight-ink `boundingBoxOfPath` scaling): supports **SeqLogo (Bits)** (gap-occupancy-weighted Shannon information content: 2.0 bits DNA/RNA, 4.32 bits Protein), **SeqLogo (Frequency %)**, **SeqLogo + Classic IUPAC Dual Track**, and **Classic IUPAC**, with 1-click toolbar switching, Inspector height slider (`36–96 pt`), pinned Y-axis in Continuous view, Dark/Light contrast colors, and pure vector PDF / High-DPI PNG export.
- Upgraded `ToolPaths` decoding with backward-compatible `decodeIfPresent` + auto-backfill so existing installations immediately pick up newly supported local binaries (`clustalo`, `iqtree3`).
- Expanded `SeqBenchCoreTests` to 22 passing unit and real external-tool integration tests.

## v0.4.2 (2026-12-17 17:09)
- Scaled up UI typography and controls across Sidebar headers/items/buttons, Alignment/Sequence/Tree/Matrix floating toolbars, top-right stats capsule, Welcome page drag-and-drop hint, and bottom engine readiness pill from 10–11 pt (`.small`/`.caption`) to Apple macOS standard 13–15 pt (`.regular`).
- Fixed the 3rd Welcome card (`载入示例数据`) collapsing inside SwiftUI `Menu` by switching it to a matching `WelcomeActionCard` with a `.popover` selector so all 3 cards align with identical geometry.

## v0.4.1 (2026-12-17 17:06)
- Fixed root cause of titlebar/sidebar misalignment and suppressed Liquid Glass chrome: SwiftPM previously linked the Mach-O binary with `LC_BUILD_VERSION sdk=14.0`, forcing macOS 27 into legacy pre-Liquid-Glass compatibility mode. `scripts/build_app.sh` now stamps the live macOS SDK (`27.0`) via `/usr/bin/vtool` and records `DTSDKName`/`DTSDKBuild` in `Info.plist`, unlocking native macOS 27 Liquid Glass sidebar and toolbar chrome.
- Added `.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)`, `window.titlebarSeparatorStyle = .none`, `window.titlebarAppearsTransparent = true`, and explicit `scrollView.borderType = .noBorder` to eliminate any overhanging titlebar slab or seam.

## v0.4.0 (2026-12-17 17:02)
- Overhauled UI to genuine Apple macOS **Liquid Glass** design (`GlassDesignSystem` using native `#available(macOS 26.0, *)` `.glassEffect(.regular, in: ...)` + `GlassEffectContainer` + `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)` with `.regularMaterial` fallback).
- Fixed sidebar-to-detail seam misalignment by removing edge-to-edge `.background(.bar)` strips, adopting `.windowStyle(.titleBar)` + `.windowToolbarStyle(.unified(showsTitle: false))`, and floating inset Liquid Glass tab/action capsules over scrollable content canvases.
- Redesigned Welcome screen with ambient gradient backdrop, custom vector `SeqBenchLogoView`, 3 interactive action cards, and a floating Liquid Glass engine-readiness pill.
- Fixed IQ-TREE 2 missing-tool alert UX: expanded `ToolDetector` to scan conda/miniforge/anaconda environments, clearly mark unavailable engines in `RunTreeSheet`, disable running missing binaries, and provide 1-click `brew install iqtree2` copy & Settings guidance.
- Added native macOS App Icon generator (`scripts/generate_icon.swift` → `Resources/AppIcon.icns` via `iconutil`) bundled into `SeqBench.app`.
- Added complete `UTImportedTypeDeclarations` & `CFBundleDocumentTypes` for FASTA / GenBank / Newick files and created drag-to-install DMG packaging script (`scripts/build_dmg.sh` → `build/SeqBench-0.4.0.dmg`) so SeqBench can be dragged into `/Applications` and set as the macOS default app.

## v0.3.0 (2026-12-17 16:54)
- Added full runtime multi-language support (`AppLanguage`, defaulting to **Simplified Chinese `zh-Hans`** with instant **English `en`** switching, persisted in `UserDefaults`, no app restart required).
- Added language selector in Settings (`⌘,`), macOS Menu Bar (`语言 / Language`), and a 1-click toolbar globe switcher (`中` / `EN`).
- Localized all workspaces (`AlignmentWorkspaceView`, `PairwiseMatrixView`, `SequenceWorkspaceView`, `TreeWorkspaceView`), `SidebarView`, `ContentView`, right inspectors, modal sheets, and core domain enums.
- Added `LocalizationTests` and updated `Info.plist` (`CFBundleDevelopmentRegion = zh_CN`, `CFBundleLocalizations = [zh_CN, en]`).

## v0.2.0 (2026-12-17 16:48)
- Redesigned multi-sequence workspace to match MacVector's single-window document workflow: importing/pasting ≥2 sequences or demo data opens directly in the **Editor** grid (unaligned sequences right-padded with `-` and inline one-click MAFFT/MUSCLE alignment banner).
- Added **MacVector Classic** bordered color-cell palette (`A` yellow, `T/U` red, `G` green, `C` blue, `-` light gray), red italic 10-bp ruler, middle-truncated sequence names, and **IUPAC degenerate `consensus` row** (colored when 100% conserved, white-background black-bordered IUPAC code when polymorphic or gapped).
- Added direct toolbar controls in `AlignmentWorkspaceView`: `Mode` (in-place DNA ↔ translated AA +1/+2/+3 view), `Add Seqs`, in-place `Align`, one-click `Phylogeny`, `Dots` match-masking toggle, `Line Wrap`, `Blocking` (0/3/10), `Auto` fit-to-window width & `Width` slider.
- Added in-window 4-tab layout (`Editor` | `Matrix` Pairwise % Identity & Diff heatmap with TSV/CSV export | `Tree` embedded phylogeny viewer | `Text` copyable Clustal W / FASTA).
- Added v0.2.0 unit tests (`AlignmentV2Tests`) covering IUPAC consensus, in-place codon alignment translation, pairwise matrix statistics, and unaligned workspace padding.

## v0.1.0 (2026-12-17 16:38)
- Initial native macOS SwiftUI + AppKit/CoreGraphics implementation of **SeqBench** (`SeqBenchCore` + `SeqBench`).
- Added FASTA & GenBank parsers, Clustal W / FASTA exporters, and synthetic DNA/protein demo datasets.
- Added 1/3/6-frame overlaid DNA translation (NCBI genetic code tables 1, 2, 5, 11), ORF finder, reverse complement, and IUPAC motif search.
- Added async local MAFFT (`--auto`, L-INS-i) and MUSCLE 5 (`-align`/`-output`) alignment runner with safe short-ID mapping and `~/tmp/seqbench/` scratch isolation.
- Added CoreGraphics Alignment Viewer supporting Wrapped block view (custom line length 20–300, 10-char grouping, end coordinates, Consensus & conservation bar), Continuous horizontal view (pinned names & ruler), Diff vs Consensus / Reference highlighting, and multi-page vector PDF / PNG export.
- Added built-in Swift Neighbor-Joining (p-distance / K2P / Poisson + deterministic Bootstrap), local FastTree & configurable IQ-TREE 2 runner, interactive Rectangular/Circular tree viewer (Midpoint Root, Outgroup Reroot, Ladderize), and Newick / SVG / PDF / PNG export.
- Added unit and real external-tool integration tests (`SeqBenchCoreTests`) and release `.app` packaging script (`scripts/build_app.sh`).
