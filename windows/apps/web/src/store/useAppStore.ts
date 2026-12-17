import { create } from "zustand";
import {
  AlignmentEngine,
  AlignmentResult,
  DistanceModel,
  FastTreeModel,
  PhyloNode,
  SequenceRecord,
  ToolPaths,
  ToolStatus,
  TreeMethod,
  TreeResult,
  buildDistanceTree,
  buildMaximumParsimonyTree,
  createAlignmentResult,
  createUnalignedWorkspace,
  demoDNASequences,
  demoProteinSequences,
  isBuiltInTreeMethod,
  ladderize,
  loadSequencesFromText,
  midpointRoot,
  parseFasta,
  parseNewick,
  progressiveAlign,
  renameLeaves,
  rerootOutgroup,
  serializeNewick,
  uid
} from "@seqbench/bio-core";
import {
  detectHostTools,
  getHostCpuCount,
  probeHostTools,
  runExternalAlignment,
  runExternalTree
} from "../bridge/tauriBridge";
import { AppLanguage } from "../i18n/zhEn";

export type SelectionState =
  | { kind: "welcome" }
  | { kind: "sequence"; id: string }
  | { kind: "alignment"; id: string }
  | { kind: "tree"; id: string };

export type AlignmentTab = "editor" | "matrix" | "tree" | "text";

const TOOL_PATHS_KEY = "SeqBench.Win.ToolPaths.v1";
const LANG_KEY = "SeqBench.Win.Lang.v1";

function loadSavedPaths(): ToolPaths {
  const empty: ToolPaths = {
    mafftPath: "",
    musclePath: "",
    clustaloPath: "",
    kalignPath: "",
    fastTreePath: "",
    iqtreePath: "",
    raxmlNGPath: "",
    threadCount: 0
  };
  try {
    const raw = localStorage.getItem(TOOL_PATHS_KEY);
    if (!raw) return empty;
    return { ...empty, ...JSON.parse(raw) };
  } catch {
    return empty;
  }
}

interface AppState {
  language: AppLanguage;
  darkMode: boolean;
  cpuCount: number;
  sequences: SequenceRecord[];
  alignments: AlignmentResult[];
  trees: TreeResult[];
  selection: SelectionState;
  activeAlignmentTab: AlignmentTab;
  toolPaths: ToolPaths;
  toolStatuses: ToolStatus[];
  isRunningJob: boolean;
  jobTitle: string;
  alertMessage: string | null;
  showSettings: boolean;
  showPasteModal: boolean;
  showAlignModal: boolean;
  showTreeModal: boolean;
  showInspector: boolean;
  showFileSidebar: boolean;
  treeModalAlignmentId: string | null;

  initHost: () => Promise<void>;
  setLanguage: (lang: AppLanguage) => void;
  toggleDarkMode: () => void;
  toggleInspector: () => void;
  toggleFileSidebar: () => void;
  setSelection: (sel: SelectionState) => void;
  setActiveAlignmentTab: (tab: AlignmentTab) => void;
  setToolPaths: (paths: ToolPaths) => Promise<void>;
  autoDetectTools: () => Promise<void>;
  setShowSettings: (v: boolean) => void;
  setShowPasteModal: (v: boolean) => void;
  setShowAlignModal: (v: boolean) => void;
  openTreeModal: (alignmentId?: string) => void;
  closeTreeModal: () => void;
  dismissAlert: () => void;

  importText: (text: string, sourceName?: string) => void;
  loadDemo: (protein: boolean) => void;
  runAlignment: (params: {
    targetAlignmentId?: string;
    sequenceIds?: string[];
    name: string;
    engine: AlignmentEngine;
    threads?: number;
  }) => Promise<void>;
  runTree: (params: {
    alignmentId: string;
    name: string;
    method: TreeMethod;
    distanceModel: DistanceModel;
    fastTreeModel?: FastTreeModel;
    bootstrapReplicates: number;
    threads?: number;
    stayInAlignmentTab?: boolean;
  }) => Promise<void>;
  transformTree: (treeId: string, fn: (root: PhyloNode) => PhyloNode) => void;
  resetTree: (treeId: string) => void;
  isToolAvailable: (name: string) => boolean;
}

export const useAppStore = create<AppState>((set, get) => ({
  language: ((typeof localStorage !== "undefined" && localStorage.getItem(LANG_KEY)) as AppLanguage) || "zh-Hans",
  darkMode: false,
  cpuCount: typeof navigator !== "undefined" && navigator.hardwareConcurrency ? navigator.hardwareConcurrency : 8,
  sequences: [],
  alignments: [],
  trees: [],
  selection: { kind: "welcome" },
  activeAlignmentTab: "editor",
  toolPaths: loadSavedPaths(),
  toolStatuses: [],
  isRunningJob: false,
  jobTitle: "",
  alertMessage: null,
  showSettings: false,
  showPasteModal: false,
  showAlignModal: false,
  showTreeModal: false,
  showInspector: true,
  showFileSidebar: true,
  treeModalAlignmentId: null,

  initHost: async () => {
    const [cpus, detected] = await Promise.all([getHostCpuCount(), detectHostTools()]);
    const saved = get().toolPaths;
    const merged: ToolPaths = {
      mafftPath: saved.mafftPath || detected.mafftPath,
      musclePath: saved.musclePath || detected.musclePath,
      clustaloPath: saved.clustaloPath || detected.clustaloPath,
      kalignPath: saved.kalignPath || detected.kalignPath,
      fastTreePath: saved.fastTreePath || detected.fastTreePath,
      iqtreePath: saved.iqtreePath || detected.iqtreePath,
      raxmlNGPath: saved.raxmlNGPath || detected.raxmlNGPath,
      threadCount: saved.threadCount ?? 0
    };
    const statuses = await probeHostTools(merged);
    set({ cpuCount: cpus, toolPaths: merged, toolStatuses: statuses });
  },

  setLanguage: (lang) => {
    try { localStorage.setItem(LANG_KEY, lang); } catch { /* ignore */ }
    set({ language: lang });
  },

  toggleDarkMode: () => {
    const next = !get().darkMode;
    document.documentElement.classList.toggle("dark", next);
    set({ darkMode: next });
  },
  toggleInspector: () => set((s) => ({ showInspector: !s.showInspector })),
  toggleFileSidebar: () => set((s) => ({ showFileSidebar: !s.showFileSidebar })),

  setSelection: (selection) => set({ selection }),
  setActiveAlignmentTab: (activeAlignmentTab) => set({ activeAlignmentTab }),

  setToolPaths: async (paths) => {
    try { localStorage.setItem(TOOL_PATHS_KEY, JSON.stringify(paths)); } catch { /* ignore */ }
    const statuses = await probeHostTools(paths);
    set({ toolPaths: paths, toolStatuses: statuses });
  },

  autoDetectTools: async () => {
    const detected = await detectHostTools();
    const merged = { ...detected, threadCount: get().toolPaths.threadCount };
    await get().setToolPaths(merged);
  },

  setShowSettings: (showSettings) => set({ showSettings }),
  setShowPasteModal: (showPasteModal) => set({ showPasteModal }),
  setShowAlignModal: (showAlignModal) => set({ showAlignModal }),
  openTreeModal: (alignmentId) =>
    set({ showTreeModal: true, treeModalAlignmentId: alignmentId ?? get().alignments.at(-1)?.id ?? null }),
  closeTreeModal: () => set({ showTreeModal: false }),
  dismissAlert: () => set({ alertMessage: null }),

  importText: (text, sourceName = "Imported") => {
    const trimmed = text.trim();
    if (!trimmed) return;
    if (trimmed.startsWith("(") && trimmed.endsWith(";")) {
      try {
        const root = parseNewick(trimmed);
        const tree: TreeResult = {
          id: uid("tree"),
          name: sourceName,
          method: "fastTree",
          createdAt: new Date().toISOString(),
          root,
          originalRoot: root,
          newick: serializeNewick(root),
          commandLine: "Imported Newick",
          stderrLog: ""
        };
        set((s) => ({ trees: [...s.trees, tree], selection: { kind: "tree", id: tree.id } }));
        return;
      } catch (e) {
        set({ alertMessage: `Newick parse error: ${(e as Error).message}` });
        return;
      }
    }

    const recs = loadSequencesFromText(trimmed, sourceName);
    if (recs.length === 0) {
      set({ alertMessage: "No valid sequences found in input." });
      return;
    }
    set((s) => {
      if (sourceName !== "Imported" && recs.length >= 2) {
        const existing = s.alignments.find(
          (a) =>
            a.name === sourceName &&
            a.sequences.length === recs.length &&
            a.sequences.every(
              (seq, idx) =>
                seq.name === recs[idx].name && seq.rawSequence === recs[idx].rawSequence
            )
        );
        if (existing) {
          return {
            activeAlignmentTab: "editor",
            selection: { kind: "alignment", id: existing.id }
          };
        }
      }
      const sequences = [...s.sequences, ...recs];
      if (recs.length >= 2) {
        const ws = createUnalignedWorkspace(sourceName, recs);
        return {
          sequences,
          alignments: [...s.alignments, ws],
          activeAlignmentTab: "editor",
          selection: { kind: "alignment", id: ws.id }
        };
      }
      return { sequences, selection: { kind: "sequence", id: recs[0].id } };
    });
  },

  loadDemo: (protein) => {
    const recs = protein ? demoProteinSequences() : demoDNASequences();
    const ws = createUnalignedWorkspace(protein ? "Demo_NLR_Protein" : "Demo_WRKY_DNA", recs);
    set((s) => ({
      sequences: [...s.sequences, ...recs],
      alignments: [...s.alignments, ws],
      activeAlignmentTab: "editor",
      selection: { kind: "alignment", id: ws.id }
    }));
  },

  runAlignment: async ({ targetAlignmentId, sequenceIds, name, engine, threads }) => {
    const state = get();
    const targetAln = targetAlignmentId ? state.alignments.find((a) => a.id === targetAlignmentId) : undefined;
    const inputSeqs = targetAln
      ? targetAln.sequences
      : state.sequences.filter((s) => !sequenceIds || sequenceIds.includes(s.id));

    if (inputSeqs.length < 2) {
      set({ alertMessage: "At least 2 sequences are required for alignment." });
      return;
    }

    const seqType = inputSeqs[0].type;
    const useThreads = threads ?? state.toolPaths.threadCount;
    set({ isRunningJob: true, jobTitle: `Aligning ${inputSeqs.length} sequences (${engine})...` });

    try {
      let alignedSeqs: SequenceRecord[];
      let cmd = "";
      let stderrLog = "";

      if (engine === "builtInProgressive") {
        await new Promise((r) => setTimeout(r, 20));
        alignedSeqs = progressiveAlign(inputSeqs, seqType);
        cmd = "Built-in Progressive Aligner (k-mer UPGMA + Gotoh Affine-Gap)";
      } else {
        const resp = await runExternalAlignment({
          sequences: inputSeqs,
          sequenceType: seqType,
          engine,
          paths: state.toolPaths,
          threads: useThreads
        });
        const parsed = parseFasta(resp.alignedFasta);
        const byName = new Map(parsed.map((p) => [p.name, p.rawSequence]));
        alignedSeqs = inputSeqs.map((orig) => ({
          ...orig,
          rawSequence: byName.get(orig.name) ?? orig.rawSequence
        }));
        cmd = resp.commandLine;
        stderrLog = resp.stderrLog;
      }

      const result = createAlignmentResult({
        id: targetAln?.id,
        name: targetAln?.name ?? (name || `Alignment_${state.alignments.length + 1}`),
        engine,
        sequenceType: seqType,
        sequences: alignedSeqs,
        commandLine: cmd,
        stderrLog
      });

      set((s) => ({
        isRunningJob: false,
        alignments: targetAln
          ? s.alignments.map((a) => (a.id === targetAln.id ? result : a))
          : [...s.alignments, result],
        activeAlignmentTab: "editor",
        selection: { kind: "alignment", id: result.id }
      }));
    } catch (e) {
      set({ isRunningJob: false, alertMessage: (e as Error).message });
    }
  },

  runTree: async ({
    alignmentId,
    name,
    method,
    distanceModel,
    fastTreeModel = "auto",
    bootstrapReplicates,
    threads,
    stayInAlignmentTab = false
  }) => {
    const state = get();
    const aln = state.alignments.find((a) => a.id === alignmentId);
    if (!aln || aln.sequences.length < 3) {
      set({ alertMessage: "At least 3 aligned sequences are required to build a phylogenetic tree." });
      return;
    }

    const useThreads = threads ?? state.toolPaths.threadCount;
    set({ isRunningJob: true, jobTitle: `Building ${method} tree (${aln.sequences.length} taxa)...` });

    try {
      let root: PhyloNode;
      let originalRoot: PhyloNode;
      let cmd = "";
      let stderrLog = "";

      if (isBuiltInTreeMethod(method)) {
        await new Promise((r) => setTimeout(r, 20));
        root =
          method === "maximumParsimony"
            ? buildMaximumParsimonyTree(aln, bootstrapReplicates, 42)
            : buildDistanceTree(aln, method, distanceModel, bootstrapReplicates, 42);
        originalRoot = root;
        cmd = `Built-in ${method} (${distanceModel}, bootstrap=${bootstrapReplicates})`;
      } else {
        const resp = await runExternalTree({
          sequences: aln.sequences,
          sequenceType: aln.sequenceType,
          method,
          fastTreeModel,
          bootstrapReplicates,
          paths: state.toolPaths,
          threads: useThreads
        });
        const parsed = parseNewick(resp.newick);
        const nameMap: Record<string, string> = {};
        aln.sequences.forEach((s, i) => {
          nameMap[`TAX_${String(i + 1).padStart(4, "0")}`] = s.name;
        });
        originalRoot = renameLeaves(parsed, nameMap);
        root = ladderize(midpointRoot(originalRoot), false);
        cmd = resp.commandLine;
        stderrLog = resp.stderrLog;
      }

      const tree: TreeResult = {
        id: uid("tree"),
        name: name || `${aln.name}_${method}`,
        method,
        createdAt: new Date().toISOString(),
        sourceAlignmentId: aln.id,
        root,
        originalRoot,
        newick: serializeNewick(root),
        commandLine: cmd,
        stderrLog
      };

      set((s) => ({
        isRunningJob: false,
        trees: [...s.trees, tree],
        selection: stayInAlignmentTab ? { kind: "alignment", id: aln.id } : { kind: "tree", id: tree.id },
        activeAlignmentTab: stayInAlignmentTab ? "tree" : s.activeAlignmentTab
      }));
    } catch (e) {
      set({ isRunningJob: false, alertMessage: (e as Error).message });
    }
  },

  transformTree: (treeId, fn) => {
    set((s) => ({
      trees: s.trees.map((tr) => {
        if (tr.id !== treeId) return tr;
        const nextRoot = fn(tr.root);
        return { ...tr, root: nextRoot, newick: serializeNewick(nextRoot) };
      })
    }));
  },

  resetTree: (treeId) => {
    set((s) => ({
      trees: s.trees.map((tr) =>
        tr.id === treeId ? { ...tr, root: tr.originalRoot, newick: serializeNewick(tr.originalRoot) } : tr
      )
    }));
  },

  isToolAvailable: (name) => get().toolStatuses.some((st) => st.name === name && st.isAvailable)
}));

export { midpointRoot, rerootOutgroup, ladderize };
