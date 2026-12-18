import React, { useMemo, useState } from "react";
import {
  GENETIC_CODES,
  GeneticCodeId,
  SequenceRecord,
  findORFs,
  formatFasta,
  isNucleic,
  reverseComplement,
  searchIUPACMotif,
  translateSequence
} from "@seqbench/bio-core";
import { Download, FlaskConical, PanelLeft, PanelRight, Repeat, Scissors, Search, X } from "lucide-react";
import { useAppStore } from "../store/useAppStore";
import { t } from "../i18n/zhEn";
import { saveTextDownload } from "../bridge/tauriBridge";
import { MolecularToolsView } from "./MolecularToolsView";

export const SequenceWorkspace: React.FC<{ sequence: SequenceRecord }> = ({ sequence }) => {
  const { language, showInspector, toggleInspector, showFileSidebar, toggleFileSidebar } = useAppStore();
  const [table, setTable] = useState<GeneticCodeId>(1);
  const [showRC, setShowRC] = useState(false);
  const [motif, setMotif] = useState("");
  const [frameMode, setFrameMode] = useState<0 | 1 | 3>(1);
  const [toolView, setToolView] = useState<"properties" | "cloning" | null>(null);

  const activeSeq = useMemo(
    () => (showRC && isNucleic(sequence.type) ? reverseComplement(sequence.rawSequence) : sequence.rawSequence),
    [sequence, showRC]
  );

  const orfs = useMemo(
    () => (isNucleic(sequence.type) ? findORFs(activeSeq, 15, table) : []),
    [activeSeq, sequence.type, table]
  );

  const motifHits = useMemo(
    () => (motif.trim().length >= 2 ? searchIUPACMotif(activeSeq, motif, isNucleic(sequence.type)) : []),
    [activeSeq, motif, sequence.type]
  );

  const gcPct = useMemo(() => {
    if (!isNucleic(sequence.type) || !activeSeq.length) return null;
    const gc = Array.from(activeSeq).filter((c) => c === "G" || c === "C").length;
    return ((gc / activeSeq.length) * 100).toFixed(1);
  }, [activeSeq, sequence.type]);

  const chunks = useMemo(() => {
    const out: { start: number; seq: string; frames: string[] }[] = [];
    const width = 60;
    for (let i = 0; i < activeSeq.length; i += width) {
      const slice = activeSeq.slice(i, i + width);
      const frames: string[] = [];
      if (isNucleic(sequence.type) && frameMode > 0) {
        const count = frameMode === 1 ? 1 : 3;
        for (let f = 1; f <= count; f++) {
          const aa = translateSequence(activeSeq, f as 1 | 2 | 3, table);
          const startAA = Math.floor(Math.max(0, i - (f - 1)) / 3);
          const endAA = Math.ceil(Math.max(0, i + width - (f - 1)) / 3);
          frames.push(aa.slice(startAA, endAA).split("").join("  "));
        }
      }
      out.push({ start: i + 1, seq: slice, frames });
    }
    return out;
  }, [activeSeq, frameMode, sequence.type, table]);

  if (toolView) {
    return (
      <div className="h-full flex flex-col">
        <div className="px-4 py-2 border-b border-slate-200/80 dark:border-zinc-800 flex items-center gap-2">
          <button onClick={() => setToolView(null)} className="px-2.5 py-1 text-xs rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1">
            <X className="w-3.5 h-3.5" /> {t(language, "返回编辑器", "Back to Editor")}
          </button>
          <span className="font-semibold text-sm">{sequence.name}</span>
        </div>
        <div className="flex-1 min-h-0">
          <MolecularToolsView sequence={sequence} initialTab={toolView === "properties" ? undefined : "restriction"} />
        </div>
      </div>
    );
  }

  return (
    <div className="h-full flex flex-col">
      <div className="px-4 py-2.5 border-b border-slate-200/80 dark:border-zinc-800 flex flex-wrap items-center gap-2 bg-white/80 dark:bg-zinc-900/80">
        {isNucleic(sequence.type) && (
          <button
            onClick={toggleInspector}
            className={`p-1.5 rounded-lg border text-xs ${
              showInspector ? "bg-blue-600/15 border-blue-500/40 text-blue-600" : "border-slate-200 dark:border-zinc-700"
            }`}
            title={t(language, "折叠 / 展开左侧检查器", "Toggle Left Inspector")}
          >
            <PanelLeft className="w-3.5 h-3.5" />
          </button>
        )}
        <div className="font-semibold text-sm mr-2">{sequence.name}</div>
        <span className="text-xs px-2 py-0.5 rounded-full bg-slate-100 dark:bg-zinc-800">
          {sequence.type.toUpperCase()} · {activeSeq.length} {isNucleic(sequence.type) ? "bp" : "aa"}
          {gcPct ? ` · GC ${gcPct}%` : ""}
        </span>

        {isNucleic(sequence.type) && (
          <>
            <button
              onClick={() => setShowRC(!showRC)}
              className={`px-2.5 py-1 text-xs rounded-lg border flex items-center gap-1 ${
                showRC ? "bg-blue-600 text-white border-blue-600" : "border-slate-200 dark:border-zinc-700"
              }`}
            >
              <Repeat className="w-3.5 h-3.5" />
              {t(language, "反向互补", "RevComp")}
            </button>
            <select
              value={frameMode}
              onChange={(e) => setFrameMode(Number(e.target.value) as 0 | 1 | 3)}
              className="text-xs px-2 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 bg-transparent"
            >
              <option value={0}>{t(language, "不显示翻译", "No Translation")}</option>
              <option value={1}>{t(language, "翻译 +1 框", "Frame +1")}</option>
              <option value={3}>{t(language, "翻译 3 框", "3 Frames")}</option>
            </select>
            <select
              value={table}
              onChange={(e) => setTable(Number(e.target.value) as GeneticCodeId)}
              className="text-xs px-2 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 bg-transparent"
            >
              {GENETIC_CODES.map((g) => (
                <option key={g.id} value={g.id}>
                  {language === "zh-Hans" ? g.nameZh : g.nameEn}
                </option>
              ))}
            </select>
          </>
        )}

        <div className="flex items-center gap-1 border border-slate-200 dark:border-zinc-700 rounded-lg px-2 py-1 ml-auto">
          <Search className="w-3.5 h-3.5 opacity-60" />
          <input
            value={motif}
            onChange={(e) => setMotif(e.target.value)}
            placeholder={t(language, "IUPAC 模体检索...", "IUPAC motif...")}
            className="text-xs bg-transparent outline-none w-36"
          />
          {motif.trim().length >= 2 && (
            <span className="text-[11px] text-blue-600 dark:text-blue-400 font-mono">{motifHits.length}</span>
          )}
        </div>

        <button
          onClick={() => void saveTextDownload(formatFasta([sequence]), `${sequence.name}.fasta`)}
          className="px-2.5 py-1 text-xs rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1 hover:bg-slate-100 dark:hover:bg-zinc-800"
        >
          <Download className="w-3.5 h-3.5" />
          FASTA
        </button>

        <button
          onClick={() => setToolView("properties")}
          className="px-2.5 py-1 text-xs rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1 hover:bg-slate-100 dark:hover:bg-zinc-800"
        >
          <FlaskConical className="w-3.5 h-3.5" />
          {t(language, "理化性质", "Properties")}
        </button>

        {isNucleic(sequence.type) && (
          <button
            onClick={() => setToolView("cloning")}
            className="px-2.5 py-1 text-xs rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1 hover:bg-slate-100 dark:hover:bg-zinc-800"
          >
            <Scissors className="w-3.5 h-3.5" />
            {t(language, "克隆工具", "Cloning")}
          </button>
        )}

        <button
          onClick={toggleFileSidebar}
          className={`ml-auto p-1.5 rounded-lg border text-xs ${
            showFileSidebar ? "bg-blue-600/15 border-blue-500/40 text-blue-600" : "border-slate-200 dark:border-zinc-700"
          }`}
          title={t(language, "折叠 / 展开右侧文件栏", "Toggle Right File Sidebar")}
        >
          <PanelRight className="w-3.5 h-3.5" />
        </button>
      </div>

      <div className="flex-1 overflow-auto p-5 flex gap-5">
        {showInspector && isNucleic(sequence.type) && (
          <div className="w-64 shrink-0 border-r border-slate-200 dark:border-zinc-800 pr-4 space-y-4 text-xs">
            <div>
              <div className="font-semibold mb-1.5">{t(language, `开放阅读框 ORFs (${orfs.length})`, `ORFs (${orfs.length})`)}</div>
              <div className="space-y-1 max-h-56 overflow-y-auto">
                {orfs.slice(0, 20).map((o) => (
                  <div key={o.id} className="p-1.5 rounded bg-slate-100 dark:bg-zinc-900 flex justify-between font-mono">
                    <span>
                      {o.strand === 1 ? "+" : "-"}
                      {o.frame} ({o.start}..{o.end})
                    </span>
                    <span className="font-semibold text-blue-600 dark:text-blue-400">{o.aaLength} aa</span>
                  </div>
                ))}
              </div>
            </div>
            {motifHits.length > 0 && (
              <div>
                <div className="font-semibold mb-1.5">{t(language, "模体命中", "Motif Hits")}</div>
                <div className="space-y-1 max-h-48 overflow-y-auto font-mono">
                  {motifHits.slice(0, 30).map((h, i) => (
                    <div key={i} className="p-1 rounded bg-amber-500/10 flex justify-between">
                      <span>{h.start}..{h.end} ({h.strand === 1 ? "+" : "-"})</span>
                      <span>{h.matched}</span>
                    </div>
                  ))}
                </div>
              </div>
            )}
          </div>
        )}

        <div className="flex-1 font-mono text-xs space-y-4">
          {chunks.map((c) => (
            <div key={c.start} className="space-y-0.5">
              <div className="flex gap-3">
                <span className="w-12 text-right text-red-600 dark:text-red-400 italic select-none">{c.start}</span>
                <span className="tracking-wider break-all font-semibold">{c.seq}</span>
              </div>
              {c.frames.map((f, idx) => (
                <div key={idx} className="flex gap-3 text-emerald-700 dark:text-emerald-400">
                  <span className="w-12 text-right opacity-60">+{idx + 1}</span>
                  <span className="tracking-wider">{f}</span>
                </div>
              ))}
            </div>
          ))}
        </div>
      </div>
    </div>
  );
};
