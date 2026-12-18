# SeqBench

[English](README.md) | 简体中文

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.25385266.svg)](https://doi.org/10.5281/zenodo.25385266)

本地优先、开箱即用的跨平台分子生物学序列分析工作台，提供 **macOS 原生版（Swift + SwiftUI + AppKit/CoreGraphics）** 与 **Windows 桌面版（Tauri v2 + React 19 + TypeScript）**，覆盖日常五大核心分子生物学分析流程：

1. **单序列查看与翻译（Sequence Viewer & Translation）**：支持 FASTA / GenBank 导入、1-based 坐标尺、GC% 统计、交互式区间选择、IUPAC 简并模体检索、GenBank 特征轨道；支持 1/3/6 框叠加 DNA 翻译（NCBI 密码子表 1/2/5/11）、起始/终止密码子高亮、ORF 查找、反向互补及蛋白导出。
2. **多序列比对（10 种算法）**：支持本地/内嵌 **MAFFT**（`Auto` / `L-INS-i` / `G-INS-i` / `E-INS-i` / `FFT-NS-2`）、**MUSCLE 5**（`PPP` / `Super5`）、**Clustal Omega**、**Kalign 4** 及纯内置渐进比对（k-mer UPGMA + Gotoh 仿射罚分 + BLOSUM62，零外部依赖），自动处理含空格/特殊符号序列名并实时输出 stderr 日志。
3. **MacVector 风格比对编辑器与 SeqLogo 矢量共识**：多序列文件打开即进入四标签工作区（`编辑器` | `矩阵` | `进化树` | `文本`），具备 MacVector Classic 经典四色边框碱基格（`A` 黄 / `T` 红 / `G` 绿 / `C` 蓝）、10 bp 坐标尺、序列名中间截断、**矢量 SeqLogo**（信息量 Bits / 相对频率 % / SeqLogo + 经典 IUPAC 双轨 / 经典 IUPAC）、原地 `DNA ↔ AA (+1/+2/+3)` 翻译、`Dots` 差异高亮、自动换行与分组（`0/3/10`）、两两相似度与差异矩阵（支持 TSV/CSV 导出），以及 FASTA / Clustal / 矢量 PDF / 高清 PNG 导出。
4. **系统发育树（8 种方法 + 6 种距离模型）**：内置纯代码实现的 `NJ`、`BioNJ`、`UPGMA`、`WPGMA`、`最大简约法（MP）`（Fitch + NNI + Bootstrap），支持 `p-distance` / `JC69` / `K2P` / `TN93` / `Poisson` / `Kimura Protein` 距离模型；同时集成 **FastTree**、**IQ-TREE 2/3** 与 **RAxML-NG 2**，支持矩形/环形布局、Phylogram/Cladogram 模式、中点定根、点击外群重定根、阶梯排序、支持率阈值过滤及 Newick / SVG / PDF / PNG 导出。
5. **基因家族出版级工作流、前置数据体检、湿实验加样方案与本地 MCP（v0.7.0，macOS & Windows 双端同步）**：内置 **HMMER 3.4**（macOS 端内嵌 `hmmsearch`/`hmmscan`/`hmmpress`，Windows 端自动检测本地安装，附公开 Pfam 示例模型 `PF03106`/`PF00931`）、**GFF3** 基因结构解析与**进化树 + 结构域 + 外显子-内含子三联矢量图**（PDF/SVG/600 DPI PNG）、**前置 FASTA/GFF3 脏数据体检与一键自愈网关**、离线 **ExPASy ProtParam**、**NEB 酶切与虚拟电泳胶**、**PCR/RT-qPCR 引物设计**及 **20/50 µL 湿实验加样方案导出**、**本地零幻觉 MCP Server**（`windows/packages/mcp-server/`，9 个确定性工具供 AI Agent 调用）、**本地 / 可选在线 BLAST**、**可选在线 EBI InterProScan**、跨端便携 `.seqbench` 工作区以及一键导出中英文 **Methods + 溯源表 + BibTeX + JSON**。
6. **线程自适应与中英文实时切换**：自动线程数默认使用本机逻辑核心数的一半（可在设置或单次运行弹窗覆盖）；默认简体中文界面，可通过设置（`⌘,`）、菜单栏或工具栏地球图标免重启实时切换至 English。

## 可复现性能基准、公开案例与第三方协议合规

- **跨工具性能基准（Figure 3 & Table 1）**：见 `benchmarks/run_benchmarks.py` 与 [benchmarks/results/Table1_Benchmark_Comparison.md](benchmarks/results/Table1_Benchmark_Comparison.md)。
- **公开植物基因家族端到端案例（Figure 1 & 2）**：拟南芥 *Arabidopsis thaliana* TAIR10 WRKY 家族（基于 100% 公开 Ensembl Plants Release 60 数据与内嵌 `hmmsearch` 鉴定全部 72 个规范基因，并叠加 `PF00931_NB-ARC.hmm` 双结构域注释）见 `examples/atwrky_tair10/`。
- **第三方开源协议与引用信息**：本项目源码采用 [MIT 许可证](LICENSE)，引用元数据见 [CITATION.cff](CITATION.cff)；全部计算引擎与依赖库的 SPDX 许可证及双端打包差异见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

## 下载安装（GitHub Releases）

前往 [GitHub Releases](https://github.com/lixiang117423/SeqBench/releases) 直接下载由 GitHub Actions 自动编译的预打包安装包（附 `SHA256SUMS.txt` 校验文件）：

- **macOS（Apple Silicon `arm64`，macOS 14+）**：`SeqBench-<version>.dmg`
  - 打开 DMG 后将 `SeqBench.app` 拖入 `/Applications` 即可使用。
  - **内置 10/10 零依赖计算引擎**：已直接内嵌 `MAFFT`、`MUSCLE 5`、`Clustal Omega`、`Kalign 4`、`FastTree`、`IQ-TREE 3`、`RAxML-NG 2`、`HMMER 3.4`（`hmmsearch`/`hmmscan`/`hmmpress`），无需安装 Homebrew 或 Conda。
  - **设为默认打开方式**：在 Finder 中右键任意 `.fasta` / `.fa` / `.fna` / `.gb` / `.nwk` 文件 → **显示简介（Get Info）** → **打开方式（Open with）** → 选择 **SeqBench** → 点击 **全部更改（Change All...）**。
- **Windows x64（Windows 10/11）**：`SeqBench_<version>_x64-setup.exe`（NSIS 安装程序）或 `SeqBench_<version>_x64_en-US.msi`（MSI 安装包）；内置 `MUSCLE 5`、`IQ-TREE 3`（及尽力打包的 `FastTree`/`Clustal Omega`），其余外部引擎（`MAFFT`/`RAxML-NG`/`HMMER`/`BLAST+`）支持本地自动检测，详情见 [windows/README.md](windows/README.md)。

## 从源码编译

### macOS 原生版（Swift / SwiftUI）

```bash
# 运行单元测试与外部工具集成测试
swift test

# 构建自包含 SeqBench.app（含 AppIcon.icns、10 个内嵌引擎与 UTI 关联）并生成拖拽安装 DMG
VERSION=0.7.0 bash scripts/build_dmg.sh

# 打开生成的 DMG
open build/SeqBench-0.7.0.dmg
```

### Windows 桌面版（Tauri v2 + React 19）

前置环境：Node.js 22+、Rust（`rustup`）、Visual Studio C++ Build Tools（MSVC）。

```powershell
cd windows
npm ci
npm run typecheck
npm test
powershell -ExecutionPolicy Bypass -File scripts/build-windows.ps1
```

## 常用快捷键（macOS）

- `⌘O`：打开 FASTA / GenBank / Newick 文件
- `⌘⇧V`：粘贴序列或 Newick 文本
- `⌘⇧A`：运行多序列比对
- `⌘⇧T`：构建系统发育树
- `⌘⌥I`：折叠 / 展开左侧检查器
- `⌘⌥S`：折叠 / 展开右侧文件栏
- `⌘,`：打开设置与外部工具路径
