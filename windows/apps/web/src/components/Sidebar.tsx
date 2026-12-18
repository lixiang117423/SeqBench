import React, { useRef } from "react";
import {
  AlignLeft,
  ClipboardPaste,
  Dna,
  FileText,
  FolderOpen,
  GitBranch,
  Globe,
  Moon,
  PanelRightClose,
  Settings,
  ShieldCheck,
  Sparkles,
  Sun
} from "lucide-react";
import { useAppStore } from "../store/useAppStore";
import { t } from "../i18n/zhEn";

export const Sidebar: React.FC = () => {
  const fileInputRef = useRef<HTMLInputElement>(null);
  const {
    language,
    setLanguage,
    darkMode,
    toggleDarkMode,
    sequences,
    alignments,
    trees,
    selection,
    setSelection,
    importText,
    loadDemo,
    saveWorkspace,
    openWorkspace,
    importFile,
    setShowMethods,
    setShowDataHealth,
    setShowPasteModal,
    setShowSettings,
    toggleFileSidebar
  } = useAppStore();

  const handleFiles = async (files: FileList | null) => {
    if (!files) return;
    for (const file of Array.from(files)) {
      const ext = file.name.split(".").pop()?.toLowerCase() ?? "";
      if (["seqbench", "dna", "prot", "rna", "gff", "gff3"].includes(ext)) {
        await importFile(file);
        continue;
      }
      const text = await file.text();
      importText(text, file.name.replace(/\.[^.]+$/, ""));
    }
  };

  return (
    <aside className="w-64 shrink-0 border-l border-slate-200/80 dark:border-zinc-800 bg-slate-100/70 dark:bg-zinc-900/70 flex flex-col select-none">
      <div className="px-4 py-3.5 flex items-center justify-between border-b border-slate-200/70 dark:border-zinc-800">
        <button
          onClick={() => setSelection({ kind: "welcome" })}
          className="flex items-center gap-2 text-left hover:opacity-80"
        >
          <div className="w-7 h-7 rounded-lg bg-gradient-to-br from-blue-600 to-teal-500 text-white flex items-center justify-center shadow-sm">
            <Dna className="w-4 h-4" />
          </div>
          <div>
            <div className="text-sm font-bold tracking-tight">SeqBench</div>
            <div className="text-[10px] text-slate-500 dark:text-zinc-400">Windows v0.6.0</div>
          </div>
        </button>

        <div className="flex items-center gap-1">
          <button
            onClick={() => setLanguage(language === "zh-Hans" ? "en" : "zh-Hans")}
            className="px-2 py-1 rounded-md text-xs font-medium hover:bg-slate-200/70 dark:hover:bg-zinc-800 flex items-center gap-1"
            title={t(language, "切换中英文", "Switch Language")}
          >
            <Globe className="w-3.5 h-3.5" />
            {language === "zh-Hans" ? "中" : "EN"}
          </button>
          <button
            onClick={toggleDarkMode}
            className="p-1.5 rounded-md hover:bg-slate-200/70 dark:hover:bg-zinc-800"
            title={t(language, "切换深浅色", "Toggle Theme")}
          >
            {darkMode ? <Sun className="w-3.5 h-3.5" /> : <Moon className="w-3.5 h-3.5" />}
          </button>
          <button
            onClick={toggleFileSidebar}
            className="p-1.5 rounded-md hover:bg-slate-200/70 dark:hover:bg-zinc-800"
            title={t(language, "折叠右侧文件栏", "Collapse Right File Sidebar")}
          >
            <PanelRightClose className="w-3.5 h-3.5" />
          </button>
        </div>
      </div>

      <div className="p-2.5 grid grid-cols-2 gap-1.5 border-b border-slate-200/70 dark:border-zinc-800">
        <button
          onClick={() => fileInputRef.current?.click()}
          className="flex items-center justify-center gap-1.5 px-2.5 py-1.5 text-xs font-medium rounded-lg bg-blue-600 hover:bg-blue-700 text-white shadow-xs"
        >
          <FolderOpen className="w-3.5 h-3.5" />
          {t(language, "打开文件", "Open")}
        </button>
        <button
          onClick={() => setShowPasteModal(true)}
          className="flex items-center justify-center gap-1.5 px-2.5 py-1.5 text-xs font-medium rounded-lg bg-white dark:bg-zinc-800 border border-slate-200 dark:border-zinc-700 hover:bg-slate-50 dark:hover:bg-zinc-700"
        >
          <ClipboardPaste className="w-3.5 h-3.5" />
          {t(language, "粘贴序列", "Paste")}
        </button>
        <input
          ref={fileInputRef}
          type="file"
          multiple
          accept=".fa,.fasta,.fna,.faa,.fas,.aln,.gb,.gbk,.nwk,.newick,.tree,.treefile,.txt,.seqbench,.dna,.prot,.rna,.gff,.gff3"
          className="hidden"
          onChange={(e) => {
            void handleFiles(e.target.files);
            e.target.value = "";
          }}
        />
      </div>

      <div className="flex-1 overflow-y-auto px-2 py-2.5 space-y-4">
        <div>
          <div className="px-2 pb-1 text-[11px] font-semibold uppercase tracking-wider text-slate-500 dark:text-zinc-400">
            {t(language, `多序列工作区 (${alignments.length})`, `Alignments (${alignments.length})`)}
          </div>
          {alignments.map((aln) => {
            const active = selection.kind === "alignment" && selection.id === aln.id;
            return (
              <button
                key={aln.id}
                onClick={() => setSelection({ kind: "alignment", id: aln.id })}
                className={`w-full flex items-center gap-2 px-2.5 py-1.5 rounded-lg text-xs text-left transition ${
                  active
                    ? "bg-blue-600/15 text-blue-700 dark:text-blue-300 font-semibold"
                    : "hover:bg-slate-200/60 dark:hover:bg-zinc-800/80"
                }`}
              >
                <AlignLeft className="w-3.5 h-3.5 shrink-0 opacity-75" />
                <span className="truncate flex-1">{aln.name}</span>
                <span className="text-[10px] opacity-60">{aln.sequences.length}</span>
              </button>
            );
          })}
        </div>

        <div>
          <div className="px-2 pb-1 text-[11px] font-semibold uppercase tracking-wider text-slate-500 dark:text-zinc-400">
            {t(language, `系统发育树 (${trees.length})`, `Phylogenetic Trees (${trees.length})`)}
          </div>
          {trees.map((tr) => {
            const active = selection.kind === "tree" && selection.id === tr.id;
            return (
              <button
                key={tr.id}
                onClick={() => setSelection({ kind: "tree", id: tr.id })}
                className={`w-full flex items-center gap-2 px-2.5 py-1.5 rounded-lg text-xs text-left transition ${
                  active
                    ? "bg-emerald-600/15 text-emerald-700 dark:text-emerald-300 font-semibold"
                    : "hover:bg-slate-200/60 dark:hover:bg-zinc-800/80"
                }`}
              >
                <GitBranch className="w-3.5 h-3.5 shrink-0 opacity-75" />
                <span className="truncate flex-1">{tr.name}</span>
              </button>
            );
          })}
        </div>

        <div>
          <div className="px-2 pb-1 text-[11px] font-semibold uppercase tracking-wider text-slate-500 dark:text-zinc-400">
            {t(language, `单序列 (${sequences.length})`, `Sequences (${sequences.length})`)}
          </div>
          {sequences.slice(0, 60).map((seq) => {
            const active = selection.kind === "sequence" && selection.id === seq.id;
            return (
              <button
                key={seq.id}
                onClick={() => setSelection({ kind: "sequence", id: seq.id })}
                className={`w-full flex items-center gap-2 px-2.5 py-1 rounded-lg text-xs text-left transition ${
                  active
                    ? "bg-indigo-600/15 text-indigo-700 dark:text-indigo-300 font-semibold"
                    : "hover:bg-slate-200/60 dark:hover:bg-zinc-800/80"
                }`}
              >
                <Dna className="w-3 h-3 shrink-0 opacity-65" />
                <span className="truncate flex-1">{seq.name}</span>
                <span className="text-[10px] opacity-60">{seq.rawSequence.length}</span>
              </button>
            );
          })}
        </div>
      </div>

      <div className="p-2.5 border-t border-slate-200/70 dark:border-zinc-800 space-y-1.5">
        <div className="grid grid-cols-2 gap-1.5">
          <button
            onClick={() => void saveWorkspace()}
            className="flex items-center justify-center gap-1 px-1.5 py-1.5 text-[11px] font-medium rounded-lg bg-white dark:bg-zinc-800 border border-slate-200 dark:border-zinc-700 hover:bg-slate-50 dark:hover:bg-zinc-700"
          >
            <FolderOpen className="w-3 h-3" />
            {t(language, "保存", "Save")}
          </button>
          <button
            onClick={() => void openWorkspace()}
            className="flex items-center justify-center gap-1 px-1.5 py-1.5 text-[11px] font-medium rounded-lg bg-white dark:bg-zinc-800 border border-slate-200 dark:border-zinc-700 hover:bg-slate-50 dark:hover:bg-zinc-700"
          >
            <Dna className="w-3 h-3" />
            {t(language, "打开", "Open")}
          </button>
          <button
            onClick={() => setShowMethods(true)}
            className="flex items-center justify-center gap-1 px-1.5 py-1.5 text-[11px] font-medium rounded-lg bg-white dark:bg-zinc-800 border border-slate-200 dark:border-zinc-700 hover:bg-slate-50 dark:hover:bg-zinc-700"
          >
            <FileText className="w-3 h-3" />
            {t(language, "方法", "Methods")}
          </button>
          <button
            onClick={() => setShowDataHealth(true)}
            className="flex items-center justify-center gap-1 px-1.5 py-1.5 text-[11px] font-medium rounded-lg bg-emerald-500/10 text-emerald-700 dark:text-emerald-300 border border-emerald-500/30 hover:bg-emerald-500/20"
          >
            <ShieldCheck className="w-3 h-3" />
            {t(language, "数据体检", "Health")}
          </button>
        </div>
        <div className="flex gap-1.5">
          <button
            onClick={() => loadDemo(false)}
            className="flex-1 flex items-center justify-center gap-1 px-2 py-1.5 text-xs rounded-lg bg-white dark:bg-zinc-800 border border-slate-200 dark:border-zinc-700 hover:bg-slate-50 dark:hover:bg-zinc-700"
          >
            <Sparkles className="w-3 h-3 text-amber-500" />
            {t(language, "DNA 示例", "DNA Demo")}
          </button>
          <button
            onClick={() => loadDemo(true)}
            className="flex-1 flex items-center justify-center gap-1 px-2 py-1.5 text-xs rounded-lg bg-white dark:bg-zinc-800 border border-slate-200 dark:border-zinc-700 hover:bg-slate-50 dark:hover:bg-zinc-700"
          >
            <Sparkles className="w-3 h-3 text-purple-500" />
            {t(language, "蛋白示例", "Prot Demo")}
          </button>
        </div>
        <button
          onClick={() => setShowSettings(true)}
          className="w-full flex items-center justify-center gap-1.5 px-2.5 py-1.5 text-xs font-medium rounded-lg hover:bg-slate-200/70 dark:hover:bg-zinc-800"
        >
          <Settings className="w-3.5 h-3.5" />
          {t(language, "设置与引擎管理", "Settings & Engines")}
        </button>
      </div>
    </aside>
  );
};
