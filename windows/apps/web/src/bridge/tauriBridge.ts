import {
  AlignmentEngine,
  FastTreeModel,
  SequenceRecord,
  SequenceType,
  ToolPaths,
  ToolStatus,
  TreeMethod
} from "@seqbench/bio-core";

declare global {
  interface Window {
    __TAURI_INTERNALS__?: {
      invoke: <T>(cmd: string, args?: Record<string, unknown>) => Promise<T>;
    };
  }
}

export function isTauriDesktop(): boolean {
  return typeof window !== "undefined" && typeof window.__TAURI_INTERNALS__?.invoke === "function";
}

async function tauriInvoke<T>(cmd: string, args?: Record<string, unknown>): Promise<T> {
  if (!isTauriDesktop()) {
    throw new Error(`Tauri command '${cmd}' requires SeqBench Windows desktop runtime.`);
  }
  return window.__TAURI_INTERNALS__!.invoke<T>(cmd, args);
}

export async function getHostCpuCount(): Promise<number> {
  if (isTauriDesktop()) {
    try {
      return await tauriInvoke<number>("get_cpu_count");
    } catch {
      // fall through
    }
  }
  return typeof navigator !== "undefined" && navigator.hardwareConcurrency ? navigator.hardwareConcurrency : 8;
}

export async function detectHostTools(): Promise<ToolPaths> {
  if (isTauriDesktop()) {
    return tauriInvoke<ToolPaths>("detect_tools");
  }
  return {
    mafftPath: "",
    musclePath: "",
    clustaloPath: "",
    kalignPath: "",
    fastTreePath: "",
    iqtreePath: "",
    raxmlNGPath: "",
    threadCount: 0
  };
}

export async function probeHostTools(paths: ToolPaths): Promise<ToolStatus[]> {
  if (isTauriDesktop()) {
    return tauriInvoke<ToolStatus[]>("probe_tools", { paths });
  }
  const names = ["MAFFT", "MUSCLE", "Clustal Omega", "Kalign", "FastTree", "IQ-TREE", "RAxML-NG"];
  return names.map((name) => ({
    name,
    path: "",
    isAvailable: false,
    versionText: "Desktop Tauri runtime required (Built-in engines ready)",
    isBundled: false
  }));
}

export interface ExternalAlignResponse {
  alignedFasta: string;
  commandLine: string;
  stderrLog: string;
}

export async function runExternalAlignment(params: {
  sequences: SequenceRecord[];
  sequenceType: SequenceType;
  engine: AlignmentEngine;
  paths: ToolPaths;
  threads: number;
}): Promise<ExternalAlignResponse> {
  return tauriInvoke<ExternalAlignResponse>("run_external_alignment", { req: params });
}

export interface ExternalTreeResponse {
  newick: string;
  commandLine: string;
  stderrLog: string;
}

export async function runExternalTree(params: {
  sequences: SequenceRecord[];
  sequenceType: SequenceType;
  method: TreeMethod;
  fastTreeModel: FastTreeModel;
  bootstrapReplicates: number;
  paths: ToolPaths;
  threads: number;
}): Promise<ExternalTreeResponse> {
  return tauriInvoke<ExternalTreeResponse>("run_external_tree", { req: params });
}

export async function saveTextDownload(content: string, filename: string, mime = "text/plain;charset=utf-8"): Promise<void> {
  if (isTauriDesktop()) {
    const bytes = Array.from(new TextEncoder().encode(content));
    const saved = await tauriInvoke<boolean>("save_file_bytes", { defaultName: filename, bytes });
    if (saved) return;
  }
  const blob = new Blob([content], { type: mime });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = filename;
  a.click();
  URL.revokeObjectURL(url);
}

export async function saveDataUrlDownload(dataUrl: string, filename: string): Promise<void> {
  const res = await fetch(dataUrl);
  const buf = new Uint8Array(await res.arrayBuffer());
  if (isTauriDesktop()) {
    const saved = await tauriInvoke<boolean>("save_file_bytes", { defaultName: filename, bytes: Array.from(buf) });
    if (saved) return;
  }
  const a = document.createElement("a");
  a.href = dataUrl;
  a.download = filename;
  a.click();
}
