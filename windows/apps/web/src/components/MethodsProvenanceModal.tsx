import React, { useMemo, useState } from "react";
import { Copy, Download, X } from "lucide-react";
import { generateMethodsProvenance } from "@seqbench/bio-core";
import { useAppStore } from "../store/useAppStore";
import { t } from "../i18n/zhEn";
import { saveTextDownload } from "../bridge/tauriBridge";

type Tab = "en" | "zh" | "table" | "bib" | "json";

export const MethodsProvenanceModal: React.FC = () => {
  const { language, showMethods, setShowMethods, provenanceEvents, sequences, alignments } = useAppStore();
  const [tab, setTab] = useState<Tab>("en");

  const bundle = useMemo(() => {
    const workspaceName =
      alignments.find((a) => sequences.length > 0)?.name ?? "SeqBench Workspace";
    return generateMethodsProvenance(
      { workspaceName, sequenceCount: sequences.length, events: provenanceEvents },
      "0.6.0"
    );
  }, [provenanceEvents, sequences, alignments]);

  if (!showMethods) return null;

  const tabs: Array<[Tab, string]> = [
    ["en", "Methods EN"],
    ["zh", "Methods ZH"],
    ["table", t(language, "溯源表", "Provenance Table")],
    ["bib", "BibTeX"],
    ["json", "JSON"]
  ];

  const content: Record<Tab, string> = {
    en: bundle.methodsParagraphEN,
    zh: bundle.methodsParagraphZH,
    table: bundle.provenanceMarkdownTable,
    bib: bundle.bibtex,
    json: bundle.manifestJSON
  };

  const download = () => {
    const name = tab === "en" ? "Methods_EN.md" : tab === "zh" ? "Methods_ZH.md" : tab === "table" ? "Provenance.md" : tab === "bib" ? "Citations.bib" : "Provenance.json";
    void saveTextDownload(content[tab], name, tab === "bib" || tab === "json" ? "text/plain;charset=utf-8" : "text/markdown;charset=utf-8");
  };

  return (
    <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
      <div className="bg-white dark:bg-zinc-900 border border-slate-200 dark:border-zinc-700 rounded-2xl w-full max-w-3xl max-h-[85vh] flex flex-col shadow-2xl">
        <div className="px-5 py-3.5 border-b border-slate-200 dark:border-zinc-800 flex items-center justify-between">
          <h3 className="font-bold text-sm">{t(language, "方法与溯源（可投稿）", "Methods & Provenance (Submission-Ready)")}</h3>
          <button onClick={() => setShowMethods(false)}><X className="w-4 h-4" /></button>
        </div>
        <div className="px-4 pt-3 flex items-center gap-1 border-b border-slate-200 dark:border-zinc-800">
          {tabs.map(([key, label]) => (
            <button
              key={key}
              onClick={() => setTab(key)}
              className={`px-3 py-1.5 rounded-t-lg text-xs font-medium border-b-2 ${
                tab === key
                  ? "border-blue-600 text-blue-700 dark:text-blue-300 bg-blue-600/5"
                  : "border-transparent hover:bg-slate-100 dark:hover:bg-zinc-800"
              }`}
            >
              {label}
            </button>
          ))}
          <div className="ml-auto flex items-center gap-1.5 pb-1.5">
            <button
              onClick={() => void navigator.clipboard?.writeText(content[tab])}
              className="px-2.5 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 text-xs flex items-center gap-1 hover:bg-slate-100 dark:hover:bg-zinc-800"
            >
              <Copy className="w-3.5 h-3.5" /> {t(language, "复制", "Copy")}
            </button>
            <button
              onClick={download}
              className="px-2.5 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 text-xs flex items-center gap-1 hover:bg-slate-100 dark:hover:bg-zinc-800"
            >
              <Download className="w-3.5 h-3.5" /> {t(language, "保存", "Save")}
            </button>
          </div>
        </div>
        <div className="flex-1 overflow-auto p-4">
          <pre className="whitespace-pre-wrap text-xs font-mono leading-relaxed text-slate-800 dark:text-zinc-200">
            {content[tab] || t(language, "暂无内容", "No content yet")}
          </pre>
        </div>
      </div>
    </div>
  );
};
