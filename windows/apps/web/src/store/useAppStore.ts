import { create } from "zustand";
import {
  AlignmentEngine,
  AlignmentResult,
  BlastReport,
  BlastSettings,
  BlastProgram,
  DistanceModel,
  FastTreeModel,
  GFF3ParseResult,
  HMMERReport,
  HMMERMode,
  InterProSettings,
  InterProWorkspaceReport,
  PhyloNode,
  ProvenanceEvent,
  SequenceRecord,
  ToolPaths,
  ToolStatus,
  TreeMethod,
  TreeResult,
  WorkspaceSnapshot,
  buildDistanceTree,
  buildMaximumParsimonyTree,
  createAlignmentResult,
  createUnalignedWorkspace,
  decodeWorkspace,
  defaultInterProSettings,
  demoDNASequences,
  demoProteinSequences,
  emptyWorkspaceSnapshot,
  encodeWorkspace,
  isBuiltInTreeMethod,
  ladderize,
  loadSequencesFromText,
  makeProvenanceEvent,
  midpointRoot,
  parseBlastJSON2,
  parseBlastOutfmt6,
  parseFasta,
  parseGFF3,
  parseHMMERDomtblout,
  parseNewick,
  parseSnapGene,
  progressiveAlign,
  renameLeaves,
  rerootOutgroup,
  serializeNewick,
  uid
} from "@seqbench/bio-core";
import {
  DesktopToolPaths,
  detectHostTools,
  getHostCpuCount,
  loadAutosaveWorkspace,
  openWorkspaceFile,
  probeHostTools,
  runLocalBlast,
  runLocalHmmer,
  runExternalAlignment,
  runExternalTree,
  autosaveWorkspace,
  saveWorkspaceFile
} from "../bridge/tauriBridge";
import { AppLanguage } from "../i18n/zhEn";

export type SelectionState =
  | { kind: "welcome" }
  | { kind: "sequence"; id: string }
  | { kind: "alignment"; id: string }
  | { kind: "tree"; id: string };

export type AlignmentTab = "editor" | "matrix" | "tree" | "text" | "geneFamily" | "properties" | "cloning" | "domains" | "blast";

const TOOL_PATHS_KEY = "SeqBench.Win.ToolPaths.v1";
const LANG_KEY = "SeqBench.Win.Lang.v1";

function loadSavedPaths(): DesktopToolPaths {
  const empty: DesktopToolPaths = {
    mafftPath: "",
    musclePath: "",
    clustaloPath: "",
    kalignPath: "",
    fastTreePath: "",
    iqtreePath: "",
    raxmlNGPath: "",
    blastBinDir: "",
    hmmerBinDir: "",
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

function buildSnapshot(s: AppState): WorkspaceSnapshot {
  const sel = s.selection;
  const selId = sel.kind === "alignment" ? sel.id : "";
  const workspaceName = selId
    ? s.alignments.find((a) => a.id === selId)?.name ?? "SeqBench Workspace"
    : "SeqBench Workspace";
  return {
    schemaVersion: 2,
    savedAt: new Date().toISOString(),
    workspaceName,
    sequences: s.sequences,
    alignments: s.alignments as unknown[],
    trees: s.trees as unknown[],
    hmmerReportsByAlignment: s.hmmerReportsByAlignment,
    interProReportsByAlignment: s.interProReportsByAlignment,
    blastReportsByAlignment: s.blastReportsByAlignment,
    geneStructuresByAlignment: s.gff3ByAlignment,
    provenanceEvents: s.provenanceEvents,
    selection: s.selection,
    activeAlignmentTabRaw: s.activeAlignmentTab
  };
}

function applySnapshot(snapshot: WorkspaceSnapshot): void {
  const alignments = (snapshot.alignments ?? []) as unknown as AlignmentResult[];
  const trees = (snapshot.trees ?? []) as unknown as TreeResult[];
  const selection = (snapshot.selection as SelectionState | undefined) ?? { kind: "welcome" };
  const rawTab = snapshot.activeAlignmentTabRaw as AlignmentTab | undefined;
  const validTabs: AlignmentTab[] = ["editor", "matrix", "tree", "text", "geneFamily", "properties", "cloning", "domains", "blast"];
  const activeAlignmentTab: AlignmentTab = rawTab && validTabs.includes(rawTab) ? rawTab : "editor";
  useAppStore.setState({
    sequences: snapshot.sequences ?? [],
    alignments,
    trees,
    hmmerReportsByAlignment: (snapshot.hmmerReportsByAlignment as Record<string, HMMERReport>) ?? {},
    interProReportsByAlignment: (snapshot.interProReportsByAlignment as Record<string, InterProWorkspaceReport>) ?? {},
    blastReportsByAlignment: (snapshot.blastReportsByAlignment as Record<string, BlastReport>) ?? {},
    gff3ByAlignment: (snapshot.geneStructuresByAlignment as Record<string, GFF3ParseResult>) ?? {},
    provenanceEvents: (snapshot.provenanceEvents as ProvenanceEvent[]) ?? [],
    selection,
    activeAlignmentTab
  });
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
  toolPaths: DesktopToolPaths;
  toolStatuses: ToolStatus[];
  hmmerReportsByAlignment: Record<string, HMMERReport>;
  interProReportsByAlignment: Record<string, InterProWorkspaceReport>;
  blastReportsByAlignment: Record<string, BlastReport>;
  gff3ByAlignment: Record<string, GFF3ParseResult>;
  provenanceEvents: ProvenanceEvent[];
  interProSettings: InterProSettings;
  blastSettings: BlastSettings;
  isRunningJob: boolean;
  jobTitle: string;
  alertMessage: string | null;
  showSettings: boolean;
  showPasteModal: boolean;
  showAlignModal: boolean;
  showTreeModal: boolean;
  showInspector: boolean;
  showFileSidebar: boolean;
  showMethods: boolean;
  showDataHealth: boolean;
  treeModalAlignmentId: string | null;

  initHost: () => Promise<void>;
  setLanguage: (lang: AppLanguage) => void;
  toggleDarkMode: () => void;
  toggleInspector: () => void;
  toggleFileSidebar: () => void;
  setSelection: (sel: SelectionState) => void;
  setActiveAlignmentTab: (tab: AlignmentTab) => void;
  setToolPaths: (paths: DesktopToolPaths) => Promise<void>;
  autoDetectTools: () => Promise<void>;
  setShowSettings: (v: boolean) => void;
  setShowMethods: (v: boolean) => void;
  setShowDataHealth: (v: boolean) => void;
  setInterProSettings: (s: InterProSettings) => void;
  setBlastSettings: (s: BlastSettings) => void;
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
  runLocalBlast: (params: {
    alignmentId: string;
    program: string;
    databasePath: string;
    isFastaSubject: boolean;
    outfmt: number;
  }) => Promise<void>;
  runLocalHmmer: (params: {
    alignmentId: string;
    mode: string;
    hmmProfilePaths: string[];
    thresholdMode: string;
    evalue: number;
  }) => Promise<void>;
  loadGff3ForAlignment: (alignmentId: string, text: string, sourceName?: string) => void;
  setInterProReport: (alignmentId: string, report: InterProWorkspaceReport) => void;
  recordProvenance: (ev: ProvenanceEvent) => void;
  saveWorkspace: () => Promise<void>;
  openWorkspace: () => Promise<void>;
  loadAutoSavedWorkspace: () => Promise<void>;
  autosaveWorkspace: () => Promise<void>;
  importFile: (file: File) => Promise<void>;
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
  hmmerReportsByAlignment: {},
  interProReportsByAlignment: {},
  blastReportsByAlignment: {},
  gff3ByAlignment: {},
  provenanceEvents: [],
  interProSettings: defaultInterProSettings(),
  blastSettings: { isOnlineEnabled: false, email: "", savedLocalDatabases: [] },
  selection: { kind: "welcome" },
  activeAlignmentTab: "editor",
  toolPaths: loadSavedPaths(),
  toolStatuses: [],
  isRunningJob: false,
  jobTitle: "",
  alertMessage: null,
  showSettings: false,
  showMethods: false,
  showDataHealth: false,
  showPasteModal: false,
  showAlignModal: false,
  showTreeModal: false,
  showInspector: true,
  showFileSidebar: true,
  treeModalAlignmentId: null,

  initHost: async () => {
    const [cpus, detected] = await Promise.all([getHostCpuCount(), detectHostTools()]);
    const saved = get().toolPaths;
    const merged: DesktopToolPaths = {
      mafftPath: saved.mafftPath || detected.mafftPath,
      musclePath: saved.musclePath || detected.musclePath,
      clustaloPath: saved.clustaloPath || detected.clustaloPath,
      kalignPath: saved.kalignPath || detected.kalignPath,
      fastTreePath: saved.fastTreePath || detected.fastTreePath,
      iqtreePath: saved.iqtreePath || detected.iqtreePath,
      raxmlNGPath: saved.raxmlNGPath || detected.raxmlNGPath,
      blastBinDir: saved.blastBinDir || detected.blastBinDir,
      hmmerBinDir: saved.hmmerBinDir || detected.hmmerBinDir,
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
  setShowMethods: (showMethods) => set({ showMethods }),
  setShowDataHealth: (showDataHealth) => set({ showDataHealth }),
  setInterProSettings: (interProSettings) => {
    try { localStorage.setItem("SeqBench.Win.InterProSettings.v1", JSON.stringify(interProSettings)); } catch { /* ignore */ }
    set({ interProSettings });
  },
  setBlastSettings: (blastSettings) => {
    try { localStorage.setItem("SeqBench.Win.BlastSettings.v1", JSON.stringify(blastSettings)); } catch { /* ignore */ }
    set({ blastSettings });
  },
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

  runLocalBlast: async ({ alignmentId, program, databasePath, isFastaSubject, outfmt }) => {
    const state = get();
    const aln = state.alignments.find((a) => a.id === alignmentId);
    if (!aln || aln.sequences.length === 0) {
      set({ alertMessage: "No sequences available for BLAST." });
      return;
    }
    set({ isRunningJob: true, jobTitle: `Running ${program}...` });
    try {
      const resp = await runLocalBlast({
        sequences: aln.sequences,
        program,
        databasePath,
        isFastaSubject,
        blastBinDir: state.toolPaths.blastBinDir,
        threads: state.toolPaths.threadCount,
        outfmt
      });
      const queries = outfmt === 6
        ? parseBlastOutfmt6(resp.stdout, program as BlastProgram, databasePath || "Local", aln.sequences[0]?.rawSequence.replace(/-/g, "").length || 1)
        : parseBlastJSON2(resp.stdout, program as BlastProgram, databasePath || "Local", false);
      const report: BlastReport = {
        id: uid("blast"),
        title: `${aln.name} vs ${databasePath || "Local"}`,
        program: program as BlastProgram,
        mode: isFastaSubject ? "local_sequences" : "local_database",
        databaseLabel: databasePath || "Local",
        createdAt: new Date().toISOString(),
        queries,
        localSubjectFASTA: {}
      };
      set((s) => ({
        isRunningJob: false,
        blastReportsByAlignment: { ...s.blastReportsByAlignment, [alignmentId]: report },
        provenanceEvents: [
          ...s.provenanceEvents,
          makeProvenanceEvent("blast", program, "BLAST+", `${aln.sequences.length} queries`, `${queries.reduce((n, q) => n + q.hits.length, 0)} hits`, ["blastplus"], { db: databasePath })
        ]
      }));
    } catch (e) {
      set({ isRunningJob: false, alertMessage: (e as Error).message });
    }
  },

  runLocalHmmer: async ({ alignmentId, mode, hmmProfilePaths, thresholdMode, evalue }) => {
    const state = get();
    const aln = state.alignments.find((a) => a.id === alignmentId);
    if (!aln || aln.sequences.length === 0) {
      set({ alertMessage: "No sequences available for HMMER." });
      return;
    }
    set({ isRunningJob: true, jobTitle: `Running ${mode}...` });
    try {
      const resp = await runLocalHmmer({
        mode,
        sequences: aln.sequences,
        hmmProfilePaths,
        thresholdMode,
        domainIevalueCutoff: evalue,
        hmmerBinDir: state.toolPaths.hmmerBinDir,
        threads: state.toolPaths.threadCount
      });
      const idToRecord: Record<string, SequenceRecord> = {};
      aln.sequences.forEach((seq, i) => {
        idToRecord[`seq_${i}`] = seq;
      });
      const hits = parseHMMERDomtblout(resp.domtblout, mode as HMMERMode, idToRecord, thresholdMode === "evalue" ? evalue : undefined);
      const report: HMMERReport = {
        id: uid("hmmer"),
        createdAt: new Date().toISOString(),
        mode: mode as HMMERMode,
        hmmerVersion: resp.hmmerVersion,
        hmmProfileNames: hmmProfilePaths.map((p) => p.split(/[\\/]/).pop() ?? p),
        thresholdSummary: thresholdMode === "evalue" ? `E <= ${evalue}` : `--${thresholdMode}`,
        hits,
        sequenceLengths: {},
        commandLineSummary: resp.commandLine
      };
      set((s) => ({
        isRunningJob: false,
        hmmerReportsByAlignment: { ...s.hmmerReportsByAlignment, [alignmentId]: report },
        provenanceEvents: [
          ...s.provenanceEvents,
          makeProvenanceEvent("hmmer", `HMMER (${mode})`, resp.hmmerVersion, `${aln.sequences.length} sequences`, `${hits.length} domain hits`, ["hmmer"], { profiles: report.hmmProfileNames.join(", ") })
        ]
      }));
    } catch (e) {
      set({ isRunningJob: false, alertMessage: (e as Error).message });
    }
  },

  loadGff3ForAlignment: (alignmentId, text, sourceName = "annotations.gff3") => {
    try {
      const result = parseGFF3(text, sourceName);
      set((s) => ({
        gff3ByAlignment: { ...s.gff3ByAlignment, [alignmentId]: result },
        provenanceEvents: [
          ...s.provenanceEvents,
          makeProvenanceEvent("gff3", "SeqBench GFF3 Parser", "SeqBench", sourceName, `${result.totalGenesParsed} gene models`, [], { source: sourceName })
        ]
      }));
    } catch (e) {
      set({ alertMessage: (e as Error).message });
    }
  },

  setInterProReport: (alignmentId, report) =>
    set((s) => ({ interProReportsByAlignment: { ...s.interProReportsByAlignment, [alignmentId]: report } })),

  recordProvenance: (ev) => set((s) => ({ provenanceEvents: [...s.provenanceEvents, ev] })),

  saveWorkspace: async () => {
    const snapshot = buildSnapshot(get());
    const bytes = encodeWorkspace(snapshot);
    await saveWorkspaceFile("SeqBench_Workspace.seqbench", bytes);
  },

  openWorkspace: async () => {
    const data = await openWorkspaceFile();
    if (!data) return;
    try {
      applySnapshot(decodeWorkspace(data.bytes));
    } catch (e) {
      set({ alertMessage: `Workspace decode error: ${(e as Error).message}` });
    }
  },

  loadAutoSavedWorkspace: async () => {
    const bytes = await loadAutosaveWorkspace();
    if (!bytes || bytes.length === 0) return;
    try {
      const snapshot = decodeWorkspace(bytes);
      if (snapshot.sequences.length === 0 && (snapshot.alignments?.length ?? 0) === 0 && (snapshot.trees?.length ?? 0) === 0) return;
      applySnapshot(snapshot);
    } catch {
      // corrupted autosave is ignored
    }
  },

  autosaveWorkspace: async () => {
    const snapshot = buildSnapshot(get());
    await autosaveWorkspace(encodeWorkspace(snapshot));
  },

  importFile: async (file) => {
    const ext = file.name.split(".").pop()?.toLowerCase() ?? "";
    const baseName = file.name.replace(/\.[^.]+$/, "");
    if (ext === "seqbench") {
      try {
        applySnapshot(decodeWorkspace(new Uint8Array(await file.arrayBuffer())));
      } catch (e) {
        set({ alertMessage: `Workspace decode error: ${(e as Error).message}` });
      }
      return;
    }
    if (ext === "dna" || ext === "prot" || ext === "rna") {
      try {
        const rec = parseSnapGene(new Uint8Array(await file.arrayBuffer()), baseName);
        set((s) => ({ sequences: [...s.sequences, rec], selection: { kind: "sequence", id: rec.id } }));
      } catch (e) {
        set({ alertMessage: `SnapGene parse error: ${(e as Error).message}` });
      }
      return;
    }
    if (ext === "gff" || ext === "gff3") {
      const text = await file.text();
      const last = get().alignments.at(-1);
      if (!last) {
        set({ alertMessage: "Import sequences first, then import GFF3 for an alignment." });
        return;
      }
      get().loadGff3ForAlignment(last.id, text, baseName);
      return;
    }
    const text = await file.text();
    get().importText(text, baseName);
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
