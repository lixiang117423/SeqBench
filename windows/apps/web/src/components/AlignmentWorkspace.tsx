import React, { useEffect, useMemo, useRef, useState } from "react";
import {
  AlignmentColorScheme,
  AlignmentEngine,
  AlignmentResult,
  ConsensusDisplayStyle,
  GENETIC_CODES,
  GeneticCodeId,
  RUNNABLE_ALIGNMENT_ENGINES,
  formatClustal,
  formatFasta,
  isNucleic,
  requiredToolForAlignment,
  translateAlignmentInPlace
} from "@seqbench/bio-core";
import { AlignLeft, Download, FileText, FlaskConical, GitBranch, Grid3x3, Network, PanelLeft, PanelRight, Rocket, Scissors, Shapes, Table2 } from "lucide-react";
import { useAppStore } from "../store/useAppStore";
import { colorSchemeLabel, consensusStyleLabel, engineLabel, t } from "../i18n/zhEn";
import { AlignmentCanvas, AlignmentCanvasConfig, AlignmentCanvasHandle } from "./AlignmentCanvas";
import { PairwiseMatrixView } from "./PairwiseMatrixView";
import { TreeWorkspace } from "./TreeWorkspace";
import { BlastView } from "./BlastView";
import { DomainsView } from "./DomainsView";
import { GeneFamilyFigureView } from "./GeneFamilyFigureView";
import { MolecularToolsView } from "./MolecularToolsView";
import { saveDataUrlDownload, saveTextDownload } from "../bridge/tauriBridge";

const CONSENSUS_STYLES: ConsensusDisplayStyle[] = [
  "classicIUPAC",
  "seqLogoBits",
  "seqLogoFrequency",
  "seqLogoAndClassic",
  "hidden"
];

const COLOR_SCHEMES: AlignmentColorScheme[] = [
  "macVectorClassic",
  "diffConsensus",
  "diffReference",
  "bioChemistry",
  "monochrome"
];

export const AlignmentWorkspace: React.FC<{ alignment: AlignmentResult }> = ({ alignment }) => {
  const {
    language,
    darkMode,
    activeAlignmentTab,
    setActiveAlignmentTab,
    trees,
    isRunningJob,
    runAlignment,
    runTree,
    openTreeModal,
    isToolAvailable,
    showInspector,
    toggleInspector,
    showFileSidebar,
    toggleFileSidebar
  } = useAppStore();

  const canvasRef = useRef<AlignmentCanvasHandle>(null);
  const [translateFrame, setTranslateFrame] = useState<0 | 1 | 2 | 3>(0);
  const [geneticCode, setGeneticCode] = useState<GeneticCodeId>(1);
  const [textFormat, setTextFormat] = useState<"clustal" | "fasta">("clustal");
  const [config, setConfig] = useState<Omit<AlignmentCanvasConfig, "darkMode">>(() => ({
    wrapped: alignment.sequences.length <= 100,
    lineLength: 70,
    blockingSize: 0,
    colorScheme: "macVectorClassic",
    referenceRowIndex: 0,
    useDotsForMatches: false,
    showCellBorders: true,
    showRuler: true,
    consensusStyle: "seqLogoAndClassic",
    seqLogoHeight: 54,
    showIUPACConsensus: true,
    fontSize: 12.5
  }));
  const [toolSeqId, setToolSeqId] = useState("");

  // 与 macOS 端一致：超过 100 条序列时默认自动切换为横向连续模式
  useEffect(() => {
    setConfig((prev) => ({
      ...prev,
      wrapped: alignment.sequences.length <= 100
    }));
  }, [alignment.id, alignment.sequences.length]);

  const activeAlignment = useMemo(() => {
    if (!isNucleic(alignment.sequenceType) || translateFrame === 0) return alignment;
    return translateAlignmentInPlace(alignment, translateFrame, geneticCode);
  }, [alignment, translateFrame, geneticCode]);

  const linkedTree = useMemo(
    () => [...trees].reverse().find((tr) => tr.sourceAlignmentId === alignment.id) ?? null,
    [trees, alignment.id]
  );

  const toolSeq = alignment.sequences.find((s) => s.id === toolSeqId) ?? alignment.sequences[0];

  const exportText = useMemo(() => {
    if (activeAlignmentTab !== "text") return "";
    return textFormat === "clustal"
      ? formatClustal(activeAlignment, config.lineLength)
      : formatFasta(activeAlignment.sequences, config.lineLength);
  }, [activeAlignmentTab, activeAlignment, textFormat, config.lineLength]);

  const runnableForMenu = RUNNABLE_ALIGNMENT_ENGINES.filter((eng) => {
    const req = requiredToolForAlignment(eng);
    return !req || isToolAvailable(req);
  });

  return (
    <div className="h-full flex flex-col">
      {/* 顶部标签页与统计胶囊 */}
      <div className="px-3.5 pt-2.5 pb-2 space-y-2 border-b border-slate-200/80 dark:border-zinc-800 bg-slate-50/70 dark:bg-zinc-900/60">
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <button
              onClick={toggleInspector}
              className={`p-1.5 rounded-lg border text-xs ${
                showInspector ? "bg-blue-600/15 border-blue-500/40 text-blue-600" : "border-slate-200 dark:border-zinc-700"
              }`}
              title={t(language, "折叠 / 展开左侧检查器", "Toggle Left Inspector")}
            >
              <PanelLeft className="w-3.5 h-3.5" />
            </button>

            <div className="fluent-panel rounded-full p-0.5 flex items-center gap-0.5">
            {(
              [
                ["editor", t(language, "编辑器", "Editor"), Grid3x3],
                ["matrix", t(language, "相似度矩阵", "Matrix"), Table2],
                ["tree", t(language, "进化树", "Tree"), GitBranch],
                ["text", t(language, "纯文本", "Text"), FileText],
                ["geneFamily", t(language, "基因家族", "Gene Family"), Network],
                ["domains", t(language, "结构域", "Domains"), Shapes],
                ["blast", "BLAST", Rocket],
                ["properties", t(language, "理化性质", "Properties"), FlaskConical],
                ["cloning", t(language, "克隆工具", "Cloning"), Scissors]
              ] as const
            ).map(([tab, label, Icon]) => {
              const active = activeAlignmentTab === tab;
              return (
                <button
                  key={tab}
                  onClick={() => setActiveAlignmentTab(tab)}
                  className={`px-3 py-1 rounded-full text-xs font-medium flex items-center gap-1.5 transition ${
                    active
                      ? "bg-blue-600/15 text-blue-700 dark:text-blue-300 font-semibold"
                      : "hover:bg-slate-200/60 dark:hover:bg-zinc-800"
                  }`}
                >
                  <Icon className="w-3.5 h-3.5" />
                  {label}
                  {tab === "tree" && linkedTree && <span className="w-1.5 h-1.5 rounded-full bg-emerald-500" />}
                </button>
              );
            })}
            </div>
          </div>

          <div className="flex items-center gap-2">
            <div className="fluent-panel rounded-full px-3 py-1 text-xs font-mono text-slate-600 dark:text-zinc-300">
              {activeAlignment.sequences.length} seqs × {activeAlignment.statistics.alignmentLength} cols ·{" "}
              {t(language, "保守", "Cons")} {activeAlignment.statistics.identityPercentage.toFixed(1)}%
            </div>
            <button
              onClick={toggleFileSidebar}
              className={`p-1.5 rounded-lg border text-xs ${
                showFileSidebar ? "bg-blue-600/15 border-blue-500/40 text-blue-600" : "border-slate-200 dark:border-zinc-700"
              }`}
              title={t(language, "折叠 / 展开右侧文件栏", "Toggle Right File Sidebar")}
            >
              <PanelRight className="w-3.5 h-3.5" />
            </button>
          </div>
        </div>

        {/* 快捷操作栏（仅编辑器标签） */}
        {activeAlignmentTab === "editor" && (
          <div className="flex flex-wrap items-center gap-1.5 text-xs">
            {isNucleic(alignment.sequenceType) && (
              <select
                value={translateFrame}
                onChange={(e) => setTranslateFrame(Number(e.target.value) as 0 | 1 | 2 | 3)}
                className="px-2 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900"
              >
                <option value={0}>DNA / RNA</option>
                <option value={1}>{t(language, "蛋白 +1 框", "AA +1")}</option>
                <option value={2}>{t(language, "蛋白 +2 框", "AA +2")}</option>
                <option value={3}>{t(language, "蛋白 +3 框", "AA +3")}</option>
              </select>
            )}

            <select
              disabled={isRunningJob || alignment.sequences.length < 2}
              value=""
              onChange={(e) => {
                if (!e.target.value) return;
                void runAlignment({
                  targetAlignmentId: alignment.id,
                  name: alignment.name,
                  engine: e.target.value as AlignmentEngine
                });
              }}
              className="px-2 py-1 rounded-lg border border-blue-500/40 bg-blue-600/10 text-blue-700 dark:text-blue-300 font-medium"
            >
              <option value="">{t(language, "⚡ 原地比对...", "⚡ Align in Place...")}</option>
              {runnableForMenu.map((eng) => (
                <option key={eng} value={eng}>
                  {engineLabel(eng, language)}
                </option>
              ))}
            </select>

            <button
              disabled={isRunningJob || alignment.sequences.length < 3}
              onClick={() => openTreeModal(alignment.id)}
              className="px-2.5 py-1 rounded-lg border border-emerald-500/40 bg-emerald-600/10 text-emerald-700 dark:text-emerald-300 font-medium flex items-center gap-1 hover:bg-emerald-600/20 disabled:opacity-40"
            >
              <GitBranch className="w-3.5 h-3.5" />
              {t(language, "建树...", "Build Tree...")}
            </button>

            <select
              value={config.consensusStyle}
              onChange={(e) => setConfig({ ...config, consensusStyle: e.target.value as ConsensusDisplayStyle })}
              className="px-2 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900"
            >
              {CONSENSUS_STYLES.map((st) => (
                <option key={st} value={st}>
                  {consensusStyleLabel(st, language)}
                </option>
              ))}
            </select>

            <select
              value={config.colorScheme}
              onChange={(e) => setConfig({ ...config, colorScheme: e.target.value as AlignmentColorScheme })}
              className="px-2 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900"
            >
              {COLOR_SCHEMES.map((sc) => (
                <option key={sc} value={sc}>
                  {colorSchemeLabel(sc, language)}
                </option>
              ))}
            </select>

            <button
              onClick={() => setConfig({ ...config, useDotsForMatches: !config.useDotsForMatches })}
              className={`px-2 py-1 rounded-lg border ${
                config.useDotsForMatches ? "bg-blue-600 text-white border-blue-600" : "border-slate-200 dark:border-zinc-700"
              }`}
            >
              {t(language, "点号 (.)", "Dots")}
            </button>

            <button
              onClick={() => setConfig({ ...config, wrapped: !config.wrapped })}
              className={`px-2 py-1 rounded-lg border ${
                config.wrapped ? "bg-blue-600 text-white border-blue-600" : "border-slate-200 dark:border-zinc-700"
              }`}
            >
              {t(language, "换行", "Wrap")}
            </button>

            <button
              onClick={() => {
                const png = canvasRef.current?.exportPNGDataUrl();
                if (png) void saveDataUrlDownload(png, `${alignment.name}.png`);
              }}
              className="ml-auto px-2.5 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1 hover:bg-slate-100 dark:hover:bg-zinc-800"
            >
              <Download className="w-3.5 h-3.5" /> PNG
            </button>
          </div>
        )}

        {alignment.engine === "unaligned" && activeAlignmentTab === "editor" && (
          <div className="px-3 py-1.5 rounded-xl bg-amber-500/10 border border-amber-500/30 flex items-center justify-between text-xs">
            <span>{t(language, "当前序列尚未比对（已右补 '-' 预览），点击右侧一键运行比对。", "Sequences are unaligned (right-padded). Click to align.")}</span>
            <div className="flex gap-1.5">
              {isToolAvailable("MAFFT") && (
                <button
                  onClick={() => void runAlignment({ targetAlignmentId: alignment.id, name: alignment.name, engine: "mafftAuto" })}
                  className="px-2.5 py-1 rounded-lg bg-blue-600 text-white font-medium flex items-center gap-1"
                >
                  <AlignLeft className="w-3 h-3" /> MAFFT
                </button>
              )}
              <button
                onClick={() => void runAlignment({ targetAlignmentId: alignment.id, name: alignment.name, engine: "builtInProgressive" })}
                className="px-2.5 py-1 rounded-lg bg-white dark:bg-zinc-800 border border-slate-300 dark:border-zinc-700 font-medium"
              >
                {t(language, "内置渐进比对", "Built-in Align")}
              </button>
            </div>
          </div>
        )}
      </div>

      {/* 左侧可折叠检查器 + 中央主画布 */}
      <div className="flex-1 flex min-h-0">
        {showInspector && activeAlignmentTab === "editor" && (
          <aside className="w-64 shrink-0 border-r border-slate-200/80 dark:border-zinc-800 bg-slate-50/70 dark:bg-zinc-900/60 p-3.5 overflow-y-auto space-y-4 text-xs">
            <div className="space-y-2">
              <div className="font-semibold text-slate-500 uppercase text-[11px]">{t(language, "排版与换行", "Layout")}</div>
              {config.wrapped && (
                <label className="block space-y-1">
                  <div className="flex justify-between">
                    <span>{t(language, "每行列数", "Line Length")}</span>
                    <span className="font-mono">{config.lineLength}</span>
                  </div>
                  <input
                    type="range"
                    min={20}
                    max={180}
                    step={5}
                    value={config.lineLength}
                    onChange={(e) => setConfig({ ...config, lineLength: Number(e.target.value) })}
                    className="w-full"
                  />
                </label>
              )}
              <label className="block space-y-1">
                <span>{t(language, "分组留白", "Blocking")}</span>
                <select
                  value={config.blockingSize}
                  onChange={(e) => setConfig({ ...config, blockingSize: Number(e.target.value) as 0 | 3 | 10 })}
                  className="w-full px-2 py-1 rounded border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900"
                >
                  <option value={0}>{t(language, "无（紧贴网格）", "None")}</option>
                  <option value={3}>{t(language, "每 3 位（密码子）", "3 (Codons)")}</option>
                  <option value={10}>{t(language, "每 10 位", "10 Residues")}</option>
                </select>
              </label>
              <label className="flex items-center justify-between">
                <span>{t(language, "网格细边框", "Cell Borders")}</span>
                <input
                  type="checkbox"
                  checked={config.showCellBorders}
                  onChange={(e) => setConfig({ ...config, showCellBorders: e.target.checked })}
                />
              </label>
              <label className="flex items-center justify-between">
                <span>{t(language, "红色斜体标尺", "Red Italic Ruler")}</span>
                <input
                  type="checkbox"
                  checked={config.showRuler}
                  onChange={(e) => setConfig({ ...config, showRuler: e.target.checked })}
                />
              </label>
            </div>

            <div className="space-y-2 border-t border-slate-200 dark:border-zinc-800 pt-3">
              <div className="font-semibold text-slate-500 uppercase text-[11px]">{t(language, "共识与 SeqLogo", "Consensus & SeqLogo")}</div>
              <label className="block space-y-1">
                <span>{t(language, "SeqLogo 高度", "SeqLogo Height")} ({config.seqLogoHeight}px)</span>
                <input
                  type="range"
                  min={36}
                  max={96}
                  step={4}
                  value={config.seqLogoHeight}
                  onChange={(e) => setConfig({ ...config, seqLogoHeight: Number(e.target.value) })}
                  className="w-full"
                />
              </label>
              {isNucleic(activeAlignment.sequenceType) && (
                <label className="flex items-center justify-between">
                  <span>{t(language, "IUPAC 简并码", "IUPAC Codes")}</span>
                  <input
                    type="checkbox"
                    checked={config.showIUPACConsensus}
                    onChange={(e) => setConfig({ ...config, showIUPACConsensus: e.target.checked })}
                  />
                </label>
              )}
              <label className="block space-y-1">
                <span>{t(language, "字号", "Font Size")} ({config.fontSize}px)</span>
                <input
                  type="range"
                  min={9}
                  max={18}
                  step={0.5}
                  value={config.fontSize}
                  onChange={(e) => setConfig({ ...config, fontSize: Number(e.target.value) })}
                  className="w-full"
                />
              </label>
            </div>

            {isNucleic(alignment.sequenceType) && (
              <div className="space-y-2 border-t border-slate-200 dark:border-zinc-800 pt-3">
                <div className="font-semibold text-slate-500 uppercase text-[11px]">{t(language, "遗传密码子表", "Genetic Code")}</div>
                <select
                  value={geneticCode}
                  onChange={(e) => setGeneticCode(Number(e.target.value) as GeneticCodeId)}
                  className="w-full px-2 py-1 rounded border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900"
                >
                  {GENETIC_CODES.map((g) => (
                    <option key={g.id} value={g.id}>
                      {language === "zh-Hans" ? g.nameZh : g.nameEn}
                    </option>
                  ))}
                </select>
              </div>
            )}

            <div className="space-y-1 border-t border-slate-200 dark:border-zinc-800 pt-3 text-[11px] text-slate-500">
              <div>{t(language, "引擎：", "Engine: ")}{engineLabel(alignment.engine, language)}</div>
              <div>{t(language, "完全保守列：", "Identical: ")}{activeAlignment.statistics.identicalColumns}</div>
              <div>{t(language, "变异列数：", "Variable: ")}{activeAlignment.statistics.variableColumns}</div>
            </div>
          </aside>
        )}

        <div className="flex-1 min-w-0">
          {activeAlignmentTab === "editor" && (
            <AlignmentCanvas ref={canvasRef} alignment={activeAlignment} config={{ ...config, darkMode }} />
          )}
          {activeAlignmentTab === "matrix" && <PairwiseMatrixView alignment={activeAlignment} />}
          {activeAlignmentTab === "tree" &&
            (linkedTree ? (
              <TreeWorkspace tree={linkedTree} />
            ) : (
              <div className="h-full flex flex-col items-center justify-center gap-3 text-center p-8">
                <GitBranch className="w-10 h-10 text-slate-400" />
                <div className="font-semibold text-sm">{t(language, "尚未构建系统发育树", "No Phylogenetic Tree Built Yet")}</div>
                <div className="flex gap-2">
                  <button
                    disabled={alignment.sequences.length < 3}
                    onClick={() =>
                      void runTree({
                        alignmentId: alignment.id,
                        name: `${alignment.name}_BioNJ`,
                        method: "bionj",
                        distanceModel: isNucleic(alignment.sequenceType) ? "kimura2P" : "poisson",
                        bootstrapReplicates: 100,
                        stayInAlignmentTab: true
                      })
                    }
                    className="px-3.5 py-1.5 rounded-lg bg-blue-600 text-white text-xs font-medium"
                  >
                    {t(language, "快速 BioNJ 树 (100 自展)", "Quick BioNJ (100 BS)")}
                  </button>
                  <button
                    disabled={alignment.sequences.length < 3}
                    onClick={() => openTreeModal(alignment.id)}
                    className="px-3.5 py-1.5 rounded-lg border border-slate-300 dark:border-zinc-700 text-xs font-medium"
                  >
                    {t(language, "更多建树方法...", "More Tree Methods...")}
                  </button>
                </div>
              </div>
            ))}
          {activeAlignmentTab === "text" && (
            <div className="h-full flex flex-col p-4 gap-2">
              <div className="flex items-center gap-2">
                <button
                  onClick={() => setTextFormat("clustal")}
                  className={`px-3 py-1 text-xs rounded-lg border ${textFormat === "clustal" ? "bg-blue-600 text-white border-blue-600" : "border-slate-200 dark:border-zinc-700"}`}
                >
                  Clustal W (.aln)
                </button>
                <button
                  onClick={() => setTextFormat("fasta")}
                  className={`px-3 py-1 text-xs rounded-lg border ${textFormat === "fasta" ? "bg-blue-600 text-white border-blue-600" : "border-slate-200 dark:border-zinc-700"}`}
                >
                  FASTA (.fasta)
                </button>
                <button
                  onClick={() => void saveTextDownload(exportText, `${alignment.name}.${textFormat === "clustal" ? "aln" : "fasta"}`)}
                  className="ml-auto px-3 py-1 text-xs rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1"
                >
                  <Download className="w-3.5 h-3.5" /> {t(language, "保存文件", "Save File")}
                </button>
              </div>
              <pre className="flex-1 overflow-auto p-3 rounded-xl bg-white dark:bg-zinc-900 border border-slate-200 dark:border-zinc-800 text-xs font-mono">
                {exportText}
              </pre>
            </div>
          )}
          {activeAlignmentTab === "geneFamily" && <GeneFamilyFigureView alignment={activeAlignment} />}
          {activeAlignmentTab === "domains" && <DomainsView alignment={activeAlignment} />}
          {activeAlignmentTab === "blast" && <BlastView alignment={activeAlignment} />}
          {(activeAlignmentTab === "properties" || activeAlignmentTab === "cloning") && toolSeq && (
            <div className="h-full flex flex-col min-h-0">
              <div className="px-4 py-1.5 border-b border-slate-200/80 dark:border-zinc-800 flex items-center gap-2 text-xs">
                <span className="text-slate-500">{t(language, "序列", "Sequence")}</span>
                <select value={toolSeq.id} onChange={(e) => setToolSeqId(e.target.value)} className="px-2 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900 max-w-80">
                  {alignment.sequences.map((s) => (
                    <option key={s.id} value={s.id}>{s.name}</option>
                  ))}
                </select>
              </div>
              <div className="flex-1 min-h-0">
                <MolecularToolsView sequence={toolSeq} initialTab={activeAlignmentTab === "properties" ? undefined : "restriction"} />
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
