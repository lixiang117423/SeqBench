import React, { useRef } from "react";
import { ClipboardPaste, Dna, FolderOpen, Sparkles } from "lucide-react";
import { useAppStore } from "../store/useAppStore";
import { t } from "../i18n/zhEn";

export const WelcomeView: React.FC = () => {
  const fileRef = useRef<HTMLInputElement>(null);
  const { language, toolStatuses, importText, loadDemo, setShowPasteModal } = useAppStore();

  const onDrop = async (e: React.DragEvent) => {
    e.preventDefault();
    for (const file of Array.from(e.dataTransfer.files)) {
      const text = await file.text();
      importText(text, file.name.replace(/\.[^.]+$/, ""));
    }
  };

  return (
    <div
      onDragOver={(e) => e.preventDefault()}
      onDrop={(e) => void onDrop(e)}
      className="h-full flex flex-col items-center justify-between p-10 bg-gradient-to-br from-blue-50/70 via-white to-teal-50/60 dark:from-zinc-950 dark:via-zinc-950 dark:to-slate-900/60"
    >
      <div />
      <div className="max-w-3xl w-full text-center space-y-6">
        <div className="inline-flex items-center justify-center w-16 h-16 rounded-2xl bg-gradient-to-br from-blue-600 to-teal-500 text-white shadow-lg">
          <Dna className="w-9 h-9" />
        </div>
        <div className="space-y-2">
          <h1 className="text-3xl font-bold tracking-tight">SeqBench for Windows</h1>
          <p className="text-sm text-slate-600 dark:text-zinc-400">
            {t(
              language,
              "本地优先的多序列比对（10 种算法）、SeqLogo 矢量共识与系统发育建树（8 种方法）工作台",
              "Local-first Multiple Sequence Alignment (10 engines), Vector SeqLogo Consensus, and Phylogeny Workbench (8 methods)"
            )}
          </p>
        </div>

        <div className="grid grid-cols-3 gap-4 text-left pt-2">
          <button
            onClick={() => fileRef.current?.click()}
            className="fluent-panel rounded-2xl p-5 hover:scale-[1.01] transition shadow-sm"
          >
            <div className="w-10 h-10 rounded-xl bg-blue-500/15 text-blue-600 dark:text-blue-400 flex items-center justify-center mb-3">
              <FolderOpen className="w-5 h-5" />
            </div>
            <div className="font-semibold text-sm">{t(language, "打开序列 / 树文件", "Open Sequence / Tree")}</div>
            <div className="text-xs text-slate-500 dark:text-zinc-400 mt-1">
              FASTA / GenBank / Newick (.fa, .gb, .nwk)
            </div>
          </button>

          <button
            onClick={() => setShowPasteModal(true)}
            className="fluent-panel rounded-2xl p-5 hover:scale-[1.01] transition shadow-sm"
          >
            <div className="w-10 h-10 rounded-xl bg-teal-500/15 text-teal-600 dark:text-teal-400 flex items-center justify-center mb-3">
              <ClipboardPaste className="w-5 h-5" />
            </div>
            <div className="font-semibold text-sm">{t(language, "粘贴原始序列", "Paste Sequences")}</div>
            <div className="text-xs text-slate-500 dark:text-zinc-400 mt-1">
              {t(language, "支持直接粘贴 FASTA / GenBank / 裸序列", "Paste FASTA, GenBank, or raw sequences")}
            </div>
          </button>

          <button
            onClick={() => loadDemo(false)}
            className="fluent-panel rounded-2xl p-5 hover:scale-[1.01] transition shadow-sm"
          >
            <div className="w-10 h-10 rounded-xl bg-amber-500/15 text-amber-600 dark:text-amber-400 flex items-center justify-center mb-3">
              <Sparkles className="w-5 h-5" />
            </div>
            <div className="font-semibold text-sm">{t(language, "载入合成 DNA 示例", "Load Synthetic DNA Demo")}</div>
            <div className="text-xs text-slate-500 dark:text-zinc-400 mt-1">
              {t(language, "8 条 WRKY 同源序列，一键体验比对/SeqLogo/建树", "8 WRKY homologs ready for alignment, SeqLogo & trees")}
            </div>
          </button>
        </div>

        <p className="text-xs text-slate-500 dark:text-zinc-400">
          {t(language, "也可将 .fasta、.fa、.gb、.nwk 文件直接拖入窗口打开", "Or drag and drop .fasta, .fa, .gb, or .nwk files anywhere here")}
        </p>

        <input
          ref={fileRef}
          type="file"
          multiple
          className="hidden"
          onChange={async (e) => {
            if (!e.target.files) return;
            for (const f of Array.from(e.target.files)) {
              importText(await f.text(), f.name.replace(/\.[^.]+$/, ""));
            }
            e.target.value = "";
          }}
        />
      </div>

      <div className="fluent-panel rounded-full px-4 py-2 flex flex-wrap items-center justify-center gap-3 text-xs shadow-xs">
        <span className="flex items-center gap-1.5 font-medium">
          <span className="w-2 h-2 rounded-full bg-emerald-500" />
          {t(language, "内置算法", "Built-in")}
        </span>
        {toolStatuses.map((st) => (
          <span key={st.name} className="flex items-center gap-1.5" title={st.versionText}>
            <span className={`w-2 h-2 rounded-full ${st.isAvailable ? "bg-emerald-500" : "bg-slate-400/50"}`} />
            <span className={st.isAvailable ? "font-medium" : "text-slate-400 dark:text-zinc-500"}>{st.name}</span>
          </span>
        ))}
      </div>
    </div>
  );
};
