import React, { useEffect, useState } from "react";
import { Loader2, PanelRightOpen, X } from "lucide-react";
import { useAppStore } from "./store/useAppStore";
import { t } from "./i18n/zhEn";
import { Sidebar } from "./components/Sidebar";
import { WelcomeView } from "./components/WelcomeView";
import { SequenceWorkspace } from "./components/SequenceWorkspace";
import { AlignmentWorkspace } from "./components/AlignmentWorkspace";
import { TreeWorkspace } from "./components/TreeWorkspace";
import { PasteFastaModal, RunAlignmentModal, RunTreeModal, SettingsModal } from "./components/Modals";
import { MethodsProvenanceModal } from "./components/MethodsProvenanceModal";
import { DataHealthModal } from "./components/DataHealthModal";

export const App: React.FC = () => {
  const {
    language,
    initHost,
    selection,
    sequences,
    alignments,
    trees,
    showFileSidebar,
    toggleFileSidebar,
    isRunningJob,
    jobTitle,
    alertMessage,
    dismissAlert,
    saveWorkspace,
    openWorkspace,
    autosaveWorkspace,
    loadAutoSavedWorkspace
  } = useAppStore();
  const [restored, setRestored] = useState(false);

  useEffect(() => {
    void initHost();
    void loadAutoSavedWorkspace().finally(() => setRestored(true));
  }, [initHost, loadAutoSavedWorkspace]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (!(e.ctrlKey || e.metaKey)) return;
      const key = e.key.toLowerCase();
      if (key === "s") {
        e.preventDefault();
        void saveWorkspace();
      } else if (key === "o") {
        e.preventDefault();
        void openWorkspace();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [saveWorkspace, openWorkspace]);

  useEffect(() => {
    if (!restored) return;
    const timer = setTimeout(() => void autosaveWorkspace(), 1500);
    return () => clearTimeout(timer);
  }, [restored, sequences, alignments, trees, autosaveWorkspace]);

  const activeSequence = selection.kind === "sequence" ? sequences.find((s) => s.id === selection.id) : undefined;
  const activeAlignment = selection.kind === "alignment" ? alignments.find((a) => a.id === selection.id) : undefined;
  const activeTree = selection.kind === "tree" ? trees.find((tr) => tr.id === selection.id) : undefined;

  return (
    <div className="h-screen w-screen flex overflow-hidden bg-white dark:bg-zinc-950 text-slate-900 dark:text-zinc-100">
      <main className="flex-1 min-w-0 relative">
        {activeAlignment ? (
          <AlignmentWorkspace alignment={activeAlignment} />
        ) : activeTree ? (
          <TreeWorkspace tree={activeTree} />
        ) : activeSequence ? (
          <SequenceWorkspace sequence={activeSequence} />
        ) : (
          <WelcomeView />
        )}

        {!showFileSidebar && !activeAlignment && !activeTree && !activeSequence && (
          <button
            onClick={toggleFileSidebar}
            className="fixed top-3.5 right-3.5 z-30 p-2 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white/90 dark:bg-zinc-900/90 shadow-sm hover:bg-slate-100 dark:hover:bg-zinc-800"
            title={t(language, "展开右侧文件栏", "Show Right File Sidebar")}
          >
            <PanelRightOpen className="w-4 h-4" />
          </button>
        )}

        {isRunningJob && (
          <div className="fixed bottom-5 right-5 z-40 fluent-panel rounded-xl px-4 py-3 shadow-xl flex items-center gap-2.5 text-xs">
            <Loader2 className="w-4 h-4 animate-spin text-blue-600" />
            <span className="font-medium">{jobTitle}</span>
          </div>
        )}

        {alertMessage && (
          <div className="fixed top-4 right-4 z-50 max-w-md bg-rose-600 text-white rounded-xl px-4 py-3 shadow-xl flex items-start gap-2.5 text-xs">
            <span className="flex-1">{alertMessage}</span>
            <button onClick={dismissAlert}><X className="w-4 h-4" /></button>
          </div>
        )}
      </main>

      {showFileSidebar && <Sidebar />}

      <PasteFastaModal />
      <RunAlignmentModal />
      <RunTreeModal />
      <SettingsModal />
      <MethodsProvenanceModal />
      <DataHealthModal />
    </div>
  );
};
