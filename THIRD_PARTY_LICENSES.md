# Third-Party Software & License Compliance (`SeqBench`)

`SeqBench` itself is licensed under the **MIT License**.

To provide zero-setup, offline-first multiple sequence alignment, phylogenetic reconstruction, and conserved domain search on desktop workstations, official `SeqBench` macOS (`.app`/`.dmg`) and Windows (`.exe`/`.msi`) distribution bundles include precompiled third-party bioinformatics command-line engines alongside runtime libraries.

---

## 1. Architectural Separation & Copyleft Compliance ("Mere Aggregation")

- **Strict Process Isolation**: `SeqBench` (Swift / AppKit / CoreGraphics on macOS; Rust / Tauri v2 / TypeScript / React on Windows) **never statically or dynamically links** against any GPL- or AGPL-licensed bioinformatics engine.
- Every bundled or external engine is executed strictly as an **independent child OS process** (`Foundation.Process` on macOS; `std::process::Command` with `CREATE_NO_WINDOW` on Windows) communicating exclusively through standard plain-text bioinformatics interchange files (FASTA, Newick, `--domtblout`, BLAST tabular/JSON) under the user's local scratch directory (`~/tmp/seqbench/`).
- Under GPLv2 Section 2, GPLv3 Section 5 ("Aggregate"), and AGPLv3 Section 5, distributing standalone unmodified binaries alongside `SeqBench` inside an installer archive constitutes **mere aggregation**, and does not impose copyleft licensing on `SeqBench`'s own MIT-licensed source code.
- **User Rights & Source Availability**: All bundled copyleft binaries are distributed **unmodified** from their official upstream releases (on macOS, only Apple Mach-O `@executable_path` dylib rpaths are relocated so binaries run without Homebrew). Complete corresponding source code is permanently available at the official upstream repositories listed below, and a copy of this `THIRD_PARTY_LICENSES.md` is embedded inside every macOS `SeqBench.app/Contents/Resources/` bundle and Windows installer resource directory.

---

## 2. Bundled & Supported Bioinformatics Engines

| Engine | Bundled Version (macOS arm64) | SPDX License | Copyright / Authors | Upstream Source Repository | Distribution Model |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **MAFFT** | `7.526` (2024/Apr/26) | `BSD-3-Clause` | Kazutaka Katoh, RIMD Osaka University | https://mafft.cbrc.jp/alignment/software/ | Bundled binary (macOS arm64); auto-detected external binary (Windows) |
| **MUSCLE 5** | `5.3` | `GPL-3.0-only` | Robert C. Edgar | https://github.com/rcedgar/muscle | Bundled binary (macOS arm64 & Windows x64) |
| **Clustal Omega** | `1.2.4` | `GPL-2.0-or-later` | Fabian Sievers, Desmond Higgins (UCD Dublin) | http://www.clustal.org/omega/ | Bundled binary (macOS arm64; best-effort Windows x64) |
| **Kalign** | `4.0.0` | `GPL-3.0-or-later` | Timo Lassmann | https://github.com/TimoLassmann/kalign | Bundled binary (macOS arm64); optional external binary (Windows) |
| **FastTree** | `2.1.11` (Double, OpenMP) | `GPL-2.0-or-later` | Morgan N. Price, Lawrence Berkeley National Lab | http://www.microbesonline.org/fasttree/ | Bundled binary (macOS arm64; best-effort Windows x64) |
| **IQ-TREE** | `3.1.4` | `GPL-2.0-only` | Bui Quang Minh, Robert Lanfear, et al. | https://github.com/iqtree/iqtree3 | Bundled binary (macOS arm64 & Windows x64) |
| **RAxML-NG** | `2.0.4` | `AGPL-3.0-only` | Alexey M. Kozlov, Alexandros Stamatakis (Exelixis Lab) | https://github.com/amkozlov/raxml-ng | Bundled binary (macOS arm64); auto-detected external binary (Windows) |
| **HMMER** (`hmmsearch`, `hmmscan`, `hmmpress`) | `3.4` (Aug 2023) | `BSD-3-Clause` | Sean R. Eddy, Howard Hughes Medical Institute | https://github.com/EddyRivasLab/hmmer | Bundled binary (macOS arm64); auto-detected external binary (Windows) |
| **NCBI BLAST+** (`blastn`, `blastp`, `blastx`, `tblastn`, `tblastx`, `makeblastdb`) | User-installed / Conda / NCBI official | `Public Domain` (US Gov Work) | National Center for Biotechnology Information (NCBI / NLM / NIH) | https://ftp.ncbi.nlm.nih.gov/blast/executables/blast+/ | Auto-detected local external binary (macOS & Windows) |

> **Note on RAxML-NG (`AGPL-3.0-only`)**: `SeqBench` is a local desktop application and does not expose RAxML-NG over a network service. Users who deploy modified RAxML-NG binaries over a network must comply with AGPL-3.0 Section 13.

---

## 3. Bundled Runtime Shared Libraries (macOS arm64)

Relocated into `SeqBench.app/Contents/Resources/Engines/lib/` strictly for the bundled CLI engines above:

| Library | Used By | SPDX License | Upstream Source |
| :--- | :--- | :--- | :--- |
| `libomp.dylib` (LLVM OpenMP) | FastTree, MUSCLE 5, Clustal Omega | `Apache-2.0 WITH LLVM-exception` | https://github.com/llvm/llvm-project |
| `libargtable2.0.dylib` | Clustal Omega | `LGPL-2.0-or-later` | https://argtable.sourceforge.net/ |

---

## 4. Bundled Public Example Profile HMMs

`Resources/HMMProfiles/` ships two lightweight, publicly released Pfam profile HMMs for out-of-the-box offline verification and gene-family demos:

| File | Pfam Accession | Domain | License | Source |
| :--- | :--- | :--- | :--- | :--- |
| `PF03106_WRKY.hmm` | `PF03106.21` | WRKY DNA-binding domain | `CC0-1.0` (Pfam / InterPro Public Domain Dedication) | https://www.ebi.ac.uk/interpro/entry/pfam/PF03106/ |
| `PF00931_NB-ARC.hmm` | `PF00931.30` | NB-ARC domain | `CC0-1.0` (Pfam / InterPro Public Domain Dedication) | https://www.ebi.ac.uk/interpro/entry/pfam/PF00931/ |

---

## 5. Opt-In External Web Services (Disabled by Default)

- **EMBL-EBI InterProScan 5 REST API** (`https://www.ebi.ac.uk/Tools/services/rest/iprscan5`): Disabled by default; requires explicit opt-in in Settings. Governed by EMBL-EBI Terms of Use (https://www.ebi.ac.uk/about/terms-of-use).
- **NCBI QBlast API** (`https://blast.ncbi.nlm.nih.gov/Blast.cgi`): Disabled by default; requires explicit opt-in in Settings. Governed by NCBI BLAST Usage Guidelines (https://blast.ncbi.nlm.nih.gov/doc/blast-help/developerinfo.html).

---

## 6. Application Framework & Frontend Dependencies

- **macOS (`Sources/SeqBench`, `Sources/SeqBenchCore`)**: Zero third-party SwiftPM dependencies; built exclusively on Apple system frameworks (`Foundation`, `SwiftUI`, `AppKit`, `CoreGraphics`, `CoreText`, `CryptoKit`, `UniformTypeIdentifiers`).
- **Windows (`windows/`)**:
  - `Tauri v2` (`MIT OR Apache-2.0`), `serde` / `serde_json` (`MIT OR Apache-2.0`), `tokio` (`MIT`), `dirs` (`MIT OR Apache-2.0`), `flate2` (`MIT OR Apache-2.0`), `ureq` (`MIT OR Apache-2.0`).
  - `React 19` (`MIT`), `Zustand` (`MIT`), `Lucide React` (`ISC`), `Tailwind CSS v4` (`MIT`), `Vite` (`MIT`), `Vitest` (`MIT`), `fflate` (`MIT`).

---

## 7. Distribution Checklist for Maintainers

1. Verify `THIRD_PARTY_LICENSES.md` is embedded in `SeqBench.app/Contents/Resources/` (`scripts/build_app.sh`) and `windows/apps/desktop/src-tauri/resources/` before releasing installers.
2. Verify all bundled macOS Mach-O binaries pass `otool -L` (zero `/opt/homebrew` or `/usr/local` dylib leaks) and `codesign --verify --deep --strict`.
3. Retain upstream source URLs and exact version tags in GitHub Release notes alongside `SHA256SUMS.txt`.
