import React, { useEffect } from "react";
import { Loader2, X } from "lucide-react";
import { useAppStore } from "./store/useAppStore";
import { Sidebar } from "./components/Sidebar";
import { WelcomeView } from "./components/WelcomeView";
import { SequenceWorkspace } from "./components/SequenceWorkspace";
import { AlignmentWorkspace } from "./components/AlignmentWorkspace";
import { TreeWorkspace } from "./components/TreeWorkspace";
import { PasteFastaModal, RunAlignmentModal, RunTreeModal, SettingsModal } from "./components/Modals";

export const App: React.FC = () => {
  const {
    initHost,
    selection,
    sequences,
    alignments,
    trees,
    isRunningJob,
    jobTitle,
    alertMessage,
    dismissAlert
  } = useAppStore();

  useEffect(() => {
    void initHost();
  }, [initHost]);

  const activeSequence = selection.kind === "sequence" ? sequences.find((s) => s.id === selection.id) : undefined;
  const activeAlignment = selection.kind === "alignment" ? alignments.find((a) => a.id === selection.id) : undefined;
  const activeTree = selection.kind === "tree" ? trees.find((tr) => tr.id === selection.id) : undefined;

  return (
    <div className="h-screen w-screen flex overflow-hidden bg-white dark:bg-zinc-950 text-slate-900 dark:text-zinc-100">
      <Sidebar />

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

      <PasteFastaModal />
      <RunAlignmentModal />
      <RunTreeModal />
      <SettingsModal />
    </div>
  );
};
