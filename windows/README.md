# SeqBench for Windows (Tauri v2 + React 19)

参考 [pStash](https://github.com/jameshyojaelee/pStash) 的 **Tauri v2 + React 19 + TypeScript + Vite + Tailwind CSS v4 + Zustand** 架构构建，与 macOS 原生 Swift/SwiftUI 版本共享完整功能口径（macOS 继续使用根目录原生 Swift 版本）。

## 核心功能
- **单序列分析**：FASTA / GenBank（多记录 + 特征）/ 裸序列导入、反向互补、1/3 框翻译（NCBI 密码子表 1/2/5/11）、ORF 检索、IUPAC 模体检索。
- **多序列比对（10 种算法）**：MAFFT（Auto / L-INS-i / G-INS-i / E-INS-i / FFT-NS-2）、MUSCLE 5（PPP / Super5）、Clustal Omega、Kalign 4、纯 TypeScript 内置渐进比对（k-mer UPGMA + Gotoh 仿射罚分 + BLOSUM62，零外部依赖）。
- **SeqLogo 矢量共识**：支持经典 IUPAC 方格、SeqLogo（信息量 Bits）、SeqLogo（相对频率 %）、SeqLogo + 经典双轨、隐藏及 PNG 导出。
- **系统发育建树（8 种方法 + 6 种距离模型）**：内置纯 TS `NJ` / `BioNJ` / `UPGMA` / `WPGMA` / `最大简约法 MP`（Fitch + NNI + Bootstrap）与外置/内嵌 `FastTree` / `IQ-TREE 2/3` / `RAxML-NG`，支持矩形/环形树、中点定根、外群重定根、阶梯排序与 Newick / SVG 导出。
- **线程数默认半数核心**：自动模式默认取当前机器逻辑核心数的一半，支持在设置与单次弹窗覆盖；Windows 子进程启用 `CREATE_NO_WINDOW` 无黑框闪烁。

## 在 Windows 10/11 上一键打包 `.exe` / `.msi`
前置环境：Node.js 22+、Rust (`rustup`)、Visual Studio C++ Build Tools (MSVC)。

```powershell
cd windows
powershell -ExecutionPolicy Bypass -File scripts/build-windows.ps1
```

安装包将生成于：
- `windows/apps/desktop/src-tauri/target/release/bundle/nsis/SeqBench_0.5.5_x64-setup.exe`
- `windows/apps/desktop/src-tauri/target/release/bundle/msi/SeqBench_0.5.5_x64_en-US.msi`

也可直接在 GitHub Actions 手动触发 `.github/workflows/release.yml` 云端构建并下载安装包（或前往 GitHub Releases 直接下载）。
