import React, { useEffect, useState } from "react";
import {
  ALL_DISTANCE_MODELS,
  ALL_TREE_METHODS,
  AlignmentEngine,
  DistanceModel,
  FastTreeModel,
  RUNNABLE_ALIGNMENT_ENGINES,
  ToolPaths,
  TreeMethod,
  availableThreadChoices,
  defaultHalfThreads,
  isBuiltInTreeMethod,
  isNucleic,
  requiredToolForAlignment,
  requiredToolForTree,
  usesDistanceModel
} from "@seqbench/bio-core";
import { CheckCircle2, AlertTriangle, X } from "lucide-react";
import { useAppStore } from "../store/useAppStore";
import { distanceModelLabel, engineLabel, fastTreeModelLabel, t, treeMethodLabel } from "../i18n/zhEn";
import { DesktopToolPaths } from "../bridge/tauriBridge";

export const PasteFastaModal: React.FC = () => {
  const { language, showPasteModal, setShowPasteModal, importText } = useAppStore();
  const [name, setName] = useState("Pasted_Workspace");
  const [text, setText] = useState("");
  if (!showPasteModal) return null;

  return (
    <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
      <div className="bg-white dark:bg-zinc-900 border border-slate-200 dark:border-zinc-700 rounded-2xl w-full max-w-xl p-5 space-y-3 shadow-2xl">
        <div className="flex items-center justify-between">
          <h3 className="font-bold text-sm">{t(language, "粘贴序列或 Newick 树", "Paste Sequences or Newick Tree")}</h3>
          <button onClick={() => setShowPasteModal(false)}><X className="w-4 h-4" /></button>
        </div>
        <input
          value={name}
          onChange={(e) => setName(e.target.value)}
          className="w-full px-3 py-1.5 text-xs rounded-lg border border-slate-200 dark:border-zinc-700 bg-transparent"
          placeholder="Workspace Name"
        />
        <textarea
          rows={10}
          value={text}
          onChange={(e) => setText(e.target.value)}
          placeholder=">Seq1&#10;ATGGCTAGCTAG...&#10;>Seq2&#10;ATGGCTAGCTAA..."
          className="w-full p-3 text-xs font-mono rounded-lg border border-slate-200 dark:border-zinc-700 bg-slate-50 dark:bg-zinc-950"
        />
        <div className="flex justify-end gap-2">
          <button onClick={() => setShowPasteModal(false)} className="px-3 py-1.5 text-xs rounded-lg border border-slate-200 dark:border-zinc-700">
            {t(language, "取消", "Cancel")}
          </button>
          <button
            disabled={!text.trim()}
            onClick={() => {
              importText(text, name.trim() || "Pasted");
              setText("");
              setShowPasteModal(false);
            }}
            className="px-4 py-1.5 text-xs rounded-lg bg-blue-600 text-white font-medium disabled:opacity-40"
          >
            {t(language, "导入", "Import")}
          </button>
        </div>
      </div>
    </div>
  );
};

export const RunAlignmentModal: React.FC = () => {
  const { language, cpuCount, showAlignModal, setShowAlignModal, sequences, toolPaths, isToolAvailable, runAlignment } = useAppStore();
  const [name, setName] = useState("Alignment_1");
  const [engine, setEngine] = useState<AlignmentEngine>("builtInProgressive");
  const [threads, setThreads] = useState(0);
  const [selected, setSelected] = useState<Set<string>>(new Set());

  useEffect(() => {
    if (showAlignModal) {
      setSelected(new Set(sequences.map((s) => s.id)));
      setThreads(toolPaths.threadCount);
      setEngine(isToolAvailable("MAFFT") ? "mafftAuto" : "builtInProgressive");
    }
  }, [showAlignModal, sequences, toolPaths.threadCount, isToolAvailable]);

  if (!showAlignModal) return null;
  const half = defaultHalfThreads(cpuCount);
  const reqTool = requiredToolForAlignment(engine);
  const ready = !reqTool || isToolAvailable(reqTool);

  return (
    <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
      <div className="bg-white dark:bg-zinc-900 border border-slate-200 dark:border-zinc-700 rounded-2xl w-full max-w-lg p-5 space-y-3 shadow-2xl text-xs">
        <div className="flex items-center justify-between">
          <h3 className="font-bold text-sm">{t(language, "多序列比对设置", "Multiple Sequence Alignment")}</h3>
          <button onClick={() => setShowAlignModal(false)}><X className="w-4 h-4" /></button>
        </div>
        <div className="grid grid-cols-3 gap-2">
          <input value={name} onChange={(e) => setName(e.target.value)} className="col-span-3 px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-transparent" />
          <select value={engine} onChange={(e) => setEngine(e.target.value as AlignmentEngine)} className="col-span-2 px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
            {RUNNABLE_ALIGNMENT_ENGINES.map((eng) => {
              const req = requiredToolForAlignment(eng);
              const ok = !req || isToolAvailable(req);
              return (
                <option key={eng} value={eng}>
                  {engineLabel(eng, language)} {ok ? "" : t(language, "[未安装]", "[Not Installed]")}
                </option>
              );
            })}
          </select>
          <select value={threads} onChange={(e) => setThreads(Number(e.target.value))} disabled={engine === "builtInProgressive"} className="px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
            {availableThreadChoices(cpuCount).map((c) => (
              <option key={c} value={c}>
                {c === 0 ? t(language, `自动 (${half}核)`, `Auto (${half})`) : `${c} ${t(language, "线程", "T")}`}
              </option>
            ))}
          </select>
        </div>
        <div className="max-h-48 overflow-y-auto border border-slate-200 dark:border-zinc-800 rounded-lg p-2 space-y-1">
          {sequences.map((s) => (
            <label key={s.id} className="flex items-center gap-2">
              <input
                type="checkbox"
                checked={selected.has(s.id)}
                onChange={(e) => {
                  const next = new Set(selected);
                  if (e.target.checked) next.add(s.id);
                  else next.delete(s.id);
                  setSelected(next);
                }}
              />
              <span className="truncate flex-1">{s.name}</span>
              <span className="opacity-60 font-mono">{s.rawSequence.length}</span>
            </label>
          ))}
        </div>
        <div className="flex justify-end gap-2">
          <button onClick={() => setShowAlignModal(false)} className="px-3 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700">{t(language, "取消", "Cancel")}</button>
          <button
            disabled={selected.size < 2 || !ready}
            onClick={() => {
              void runAlignment({ sequenceIds: Array.from(selected), name, engine, threads });
              setShowAlignModal(false);
            }}
            className="px-4 py-1.5 rounded-lg bg-blue-600 text-white font-medium disabled:opacity-40"
          >
            {t(language, "开始比对", "Run Alignment")}
          </button>
        </div>
      </div>
    </div>
  );
};

export const RunTreeModal: React.FC = () => {
  const {
    language,
    cpuCount,
    showTreeModal,
    closeTreeModal,
    treeModalAlignmentId,
    alignments,
    toolPaths,
    isToolAvailable,
    runTree
  } = useAppStore();

  const [alignmentId, setAlignmentId] = useState("");
  const [name, setName] = useState("Tree_1");
  const [method, setMethod] = useState<TreeMethod>("bionj");
  const [distanceModel, setDistanceModel] = useState<DistanceModel>("kimura2P");
  const [fastTreeModel, setFastTreeModel] = useState<FastTreeModel>("auto");
  const [bootstrap, setBootstrap] = useState(100);
  const [threads, setThreads] = useState(0);

  useEffect(() => {
    if (showTreeModal) {
      const id = treeModalAlignmentId ?? alignments.at(-1)?.id ?? "";
      setAlignmentId(id);
      const aln = alignments.find((a) => a.id === id);
      if (aln) {
        setName(`${aln.name}_Tree`);
        setDistanceModel(isNucleic(aln.sequenceType) ? "kimura2P" : "poisson");
      }
      setThreads(toolPaths.threadCount);
    }
  }, [showTreeModal, treeModalAlignmentId, alignments, toolPaths.threadCount]);

  if (!showTreeModal) return null;
  const half = defaultHalfThreads(cpuCount);
  const reqTool = requiredToolForTree(method);
  const ready = !reqTool || isToolAvailable(reqTool);

  return (
    <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
      <div className="bg-white dark:bg-zinc-900 border border-slate-200 dark:border-zinc-700 rounded-2xl w-full max-w-lg p-5 space-y-3 shadow-2xl text-xs">
        <div className="flex items-center justify-between">
          <h3 className="font-bold text-sm">{t(language, "构建系统发育树", "Build Phylogenetic Tree")}</h3>
          <button onClick={closeTreeModal}><X className="w-4 h-4" /></button>
        </div>

        <div className="space-y-2.5">
          <label className="block space-y-1">
            <span>{t(language, "来源比对", "Source Alignment")}</span>
            <select value={alignmentId} onChange={(e) => setAlignmentId(e.target.value)} className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
              {alignments.map((a) => (
                <option key={a.id} value={a.id}>
                  {a.name} ({a.sequences.length} × {a.statistics.alignmentLength})
                </option>
              ))}
            </select>
          </label>

          <label className="block space-y-1">
            <span>{t(language, "树名称", "Tree Name")}</span>
            <input value={name} onChange={(e) => setName(e.target.value)} className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-transparent" />
          </label>

          <label className="block space-y-1">
            <span>{t(language, "建树方法", "Method")}</span>
            <select value={method} onChange={(e) => setMethod(e.target.value as TreeMethod)} className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
              {ALL_TREE_METHODS.map((m) => {
                const req = requiredToolForTree(m);
                const ok = !req || isToolAvailable(req);
                return (
                  <option key={m} value={m}>
                    {treeMethodLabel(m, language)} {ok ? "" : t(language, "[未安装]", "[Not Installed]")}
                  </option>
                );
              })}
            </select>
          </label>

          {usesDistanceModel(method) && (
            <label className="block space-y-1">
              <span>{t(language, "进化距离模型", "Distance Model")}</span>
              <select value={distanceModel} onChange={(e) => setDistanceModel(e.target.value as DistanceModel)} className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
                {ALL_DISTANCE_MODELS.map((dm) => (
                  <option key={dm} value={dm}>{distanceModelLabel(dm, language)}</option>
                ))}
              </select>
            </label>
          )}

          {method === "fastTree" && (
            <label className="block space-y-1">
              <span>{t(language, "FastTree 替代模型", "FastTree Model")}</span>
              <select value={fastTreeModel} onChange={(e) => setFastTreeModel(e.target.value as FastTreeModel)} className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
                {(["auto", "gtrCat", "jcCat", "jttCat", "lgCat", "wagCat"] as FastTreeModel[]).map((fm) => (
                  <option key={fm} value={fm}>{fastTreeModelLabel(fm, language)}</option>
                ))}
              </select>
            </label>
          )}

          {(isBuiltInTreeMethod(method) || method === "raxmlNG") && (
            <label className="block space-y-1">
              <span>{t(language, "自展检验 (Bootstrap)", "Bootstrap Replicates")}</span>
              <select value={bootstrap} onChange={(e) => setBootstrap(Number(e.target.value))} className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
                {[0, 50, 100, 200, 500].map((b) => (
                  <option key={b} value={b}>{b === 0 ? t(language, "不计算 (0)", "None (0)") : `${b}`}</option>
                ))}
              </select>
            </label>
          )}

          {!isBuiltInTreeMethod(method) && (
            <label className="block space-y-1">
              <span>{t(language, "计算线程数", "Threads")}</span>
              <select value={threads} onChange={(e) => setThreads(Number(e.target.value))} className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
                {availableThreadChoices(cpuCount).map((c) => (
                  <option key={c} value={c}>
                    {c === 0 ? t(language, `自动（默认半数：${half} / ${cpuCount} 核）`, `Auto (Half: ${half} / ${cpuCount})`) : `${c}`}
                  </option>
                ))}
              </select>
            </label>
          )}
        </div>

        <div className="flex justify-end gap-2 pt-2">
          <button onClick={closeTreeModal} className="px-3 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700">{t(language, "取消", "Cancel")}</button>
          <button
            disabled={!alignmentId || !ready}
            onClick={() => {
              void runTree({
                alignmentId,
                name,
                method,
                distanceModel,
                fastTreeModel,
                bootstrapReplicates: bootstrap,
                threads,
                stayInAlignmentTab: true
              });
              closeTreeModal();
            }}
            className="px-4 py-1.5 rounded-lg bg-blue-600 text-white font-medium disabled:opacity-40"
          >
            {t(language, "开始建树", "Build Tree")}
          </button>
        </div>
      </div>
    </div>
  );
};

export const SettingsModal: React.FC = () => {
  const {
    language,
    setLanguage,
    cpuCount,
    showSettings,
    setShowSettings,
    toolPaths,
    toolStatuses,
    setToolPaths,
    autoDetectTools,
    interProSettings,
    setInterProSettings,
    blastSettings,
    setBlastSettings
  } = useAppStore();
  const [draft, setDraft] = useState<DesktopToolPaths>(toolPaths);

  useEffect(() => {
    if (showSettings) setDraft(toolPaths);
  }, [showSettings, toolPaths]);

  if (!showSettings) return null;
  const half = defaultHalfThreads(cpuCount);

  const rows: { title: string; key: keyof Omit<DesktopToolPaths, "threadCount">; statusName: string }[] = [
    { title: "MAFFT", key: "mafftPath", statusName: "MAFFT" },
    { title: "MUSCLE 5", key: "musclePath", statusName: "MUSCLE" },
    { title: "Clustal Omega", key: "clustaloPath", statusName: "Clustal Omega" },
    { title: "Kalign 4", key: "kalignPath", statusName: "Kalign" },
    { title: "FastTree", key: "fastTreePath", statusName: "FastTree" },
    { title: "IQ-TREE (2 / 3)", key: "iqtreePath", statusName: "IQ-TREE" },
    { title: "RAxML-NG", key: "raxmlNGPath", statusName: "RAxML-NG" },
    { title: "BLAST+ (bin dir)", key: "blastBinDir", statusName: "BLAST+" },
    { title: "HMMER (bin dir)", key: "hmmerBinDir", statusName: "HMMER" }
  ];

  return (
    <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
      <div className="bg-white dark:bg-zinc-900 border border-slate-200 dark:border-zinc-700 rounded-2xl w-full max-w-2xl max-h-[85vh] flex flex-col shadow-2xl text-xs">
        <div className="px-5 py-3.5 border-b border-slate-200 dark:border-zinc-800 flex items-center justify-between">
          <h3 className="font-bold text-sm">{t(language, "设置与外部引擎（Windows）", "Settings & Engines (Windows)")}</h3>
          <button onClick={() => setShowSettings(false)}><X className="w-4 h-4" /></button>
        </div>

        <div className="p-5 overflow-y-auto space-y-4">
          <div className="grid grid-cols-2 gap-4">
            <label className="space-y-1">
              <div className="font-semibold">{t(language, "界面语言", "Language")}</div>
              <select value={language} onChange={(e) => setLanguage(e.target.value as "zh-Hans" | "en")} className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
                <option value="zh-Hans">简体中文</option>
                <option value="en">English</option>
              </select>
            </label>

            <label className="space-y-1">
              <div className="font-semibold">{t(language, "默认计算线程数", "Default Threads")}</div>
              <select
                value={draft.threadCount}
                onChange={(e) => setDraft({ ...draft, threadCount: Number(e.target.value) })}
                className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900"
              >
                {availableThreadChoices(cpuCount).map((c) => (
                  <option key={c} value={c}>
                    {c === 0
                      ? t(language, `自动（默认半数：${half} / ${cpuCount} 核）`, `Auto (Half: ${half} / ${cpuCount} Cores)`)
                      : `${c} ${t(language, "线程", "Threads")}`}
                  </option>
                ))}
              </select>
            </label>
          </div>

          <div className="space-y-2.5 border-t border-slate-200 dark:border-zinc-800 pt-3">
            <div className="font-semibold">{t(language, "内嵌与本机生信引擎路径", "Bundled & Local Engine Paths")}</div>
            {rows.map((r) => {
              const st = toolStatuses.find((s) => s.name === r.statusName);
              return (
                <div key={r.key} className="space-y-1">
                  <div className="flex items-center justify-between">
                    <span className="font-medium">{r.title}</span>
                    {st && (
                      <span className={`flex items-center gap-1 ${st.isAvailable ? "text-emerald-600" : "text-amber-600"}`}>
                        {st.isAvailable ? <CheckCircle2 className="w-3.5 h-3.5" /> : <AlertTriangle className="w-3.5 h-3.5" />}
                        {st.isAvailable
                          ? st.isBundled
                            ? t(language, "内置已就绪", "Bundled & Ready")
                            : t(language, "本机已就绪", "System Ready")
                          : t(language, "未检测到", "Not Found")}
                      </span>
                    )}
                  </div>
                  <input
                    value={draft[r.key]}
                    onChange={(e) => setDraft({ ...draft, [r.key]: e.target.value })}
                    placeholder="C:\Program Files\SeqBench\resources\engines\bin\..."
                    className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 font-mono text-[11px] bg-transparent"
                  />
                  {st && <div className="text-[11px] text-slate-500 truncate">{st.versionText}</div>}
                </div>
              );
            })}
          </div>

          <div className="space-y-2.5 border-t border-slate-200 dark:border-zinc-800 pt-3">
            <div className="font-semibold">{t(language, "在线服务（默认关闭，保护未发表序列）", "Online Services (Off by Default)")}</div>
            <label className="flex items-center justify-between py-1.5 px-3 rounded-lg bg-slate-50 dark:bg-zinc-800/60">
              <span>{t(language, "EBI InterProScan（提交蛋白序列）", "EBI InterProScan (submit protein)")}</span>
              <input
                type="checkbox"
                checked={interProSettings.isEnabled}
                onChange={(e) => setInterProSettings({ ...interProSettings, isEnabled: e.target.checked })}
              />
            </label>
            <label className="flex items-center justify-between py-1.5 px-3 rounded-lg bg-slate-50 dark:bg-zinc-800/60">
              <span>{t(language, "NCBI 在线 BLAST", "Online NCBI BLAST")}</span>
              <input
                type="checkbox"
                checked={blastSettings.isOnlineEnabled}
                onChange={(e) => setBlastSettings({ ...blastSettings, isOnlineEnabled: e.target.checked })}
              />
            </label>
          </div>
        </div>

        <div className="px-5 py-3 border-t border-slate-200 dark:border-zinc-800 flex justify-between">
          <button onClick={() => void autoDetectTools()} className="px-3 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700">
            {t(language, "自动检测路径", "Auto-Detect")}
          </button>
          <div className="flex gap-2">
            <button onClick={() => setShowSettings(false)} className="px-3 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700">
              {t(language, "关闭", "Close")}
            </button>
            <button
              onClick={() => {
                void setToolPaths(draft);
                setShowSettings(false);
              }}
              className="px-4 py-1.5 rounded-lg bg-blue-600 text-white font-medium"
            >
              {t(language, "保存并检测", "Save & Verify")}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
};
