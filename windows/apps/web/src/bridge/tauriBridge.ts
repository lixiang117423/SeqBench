import {
  AlignmentEngine,
  FastTreeModel,
  SequenceRecord,
  SequenceType,
  ToolPaths,
  ToolStatus,
  TreeMethod
} from "@seqbench/bio-core";

export interface DesktopToolPaths extends ToolPaths {
  blastBinDir: string;
  hmmerBinDir: string;
}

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

export async function detectHostTools(): Promise<DesktopToolPaths> {
  if (isTauriDesktop()) {
    return tauriInvoke<DesktopToolPaths>("detect_tools");
  }
  return {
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

export interface LocalBlastResponse {
  stdout: string;
  commandLine: string;
  stderrLog: string;
}

export async function runLocalBlast(params: {
  sequences: SequenceRecord[];
  program: string;
  databasePath: string;
  isFastaSubject: boolean;
  blastBinDir: string;
  threads: number;
  outfmt: number;
}): Promise<LocalBlastResponse> {
  return tauriInvoke<LocalBlastResponse>("run_local_blast", { req: params });
}

export interface LocalHMMERResponse {
  domtblout: string;
  commandLine: string;
  stderrLog: string;
  hmmerVersion: string;
}

export async function runLocalHmmer(params: {
  mode: string;
  sequences: SequenceRecord[];
  hmmProfilePaths: string[];
  thresholdMode: string;
  domainIevalueCutoff: number;
  hmmerBinDir: string;
  threads: number;
}): Promise<LocalHMMERResponse> {
  return tauriInvoke<LocalHMMERResponse>("run_local_hmmer", { req: params });
}

export interface HttpProxyResponse {
  status: number;
  body: string;
  contentType: string;
}

export async function httpProxyRequest(params: {
  url: string;
  method: string;
  headers: Record<string, string>;
  body: string;
}): Promise<HttpProxyResponse> {
  if (isTauriDesktop()) {
    return tauriInvoke<HttpProxyResponse>("http_proxy_request", { req: params });
  }
  const init: RequestInit = { method: params.method.toUpperCase() };
  if (params.method.toUpperCase() !== "GET" && params.method.toUpperCase() !== "HEAD") {
    init.body = params.body;
  }
  init.headers = params.headers;
  const res = await fetch(params.url, init);
  return {
    status: res.status,
    body: await res.text(),
    contentType: res.headers.get("Content-Type") ?? "text/plain"
  };
}

export interface WorkspaceFileData {
  path: string;
  bytes: Uint8Array;
}

export async function saveWorkspaceFile(defaultName: string, bytes: Uint8Array): Promise<boolean> {
  if (isTauriDesktop()) {
    return tauriInvoke<boolean>("save_workspace_file", {
      defaultName,
      bytes: Array.from(bytes)
    });
  }
  const blob = new Blob([bytes as BlobPart], { type: "application/octet-stream" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = defaultName;
  a.click();
  URL.revokeObjectURL(url);
  return true;
}

export async function openWorkspaceFile(): Promise<WorkspaceFileData | null> {
  if (isTauriDesktop()) {
    const data = await tauriInvoke<{ path: string; bytes: number[] } | null>("open_workspace_file");
    if (!data) return null;
    return { path: data.path, bytes: new Uint8Array(data.bytes) };
  }
  return new Promise((resolve) => {
    const input = document.createElement("input");
    input.type = "file";
    input.accept = ".seqbench";
    input.onchange = async () => {
      const file = input.files?.[0];
      if (!file) {
        resolve(null);
        return;
      }
      resolve({ path: file.name, bytes: new Uint8Array(await file.arrayBuffer()) });
    };
    input.click();
  });
}

const AUTOSAVE_BROWSER_KEY = "SeqBench.Win.AutoSave.v1";

function bytesToBase64(bytes: Uint8Array): string {
  let binary = "";
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

export async function autosaveWorkspace(bytes: Uint8Array): Promise<boolean> {
  if (isTauriDesktop()) {
    return tauriInvoke<boolean>("autosave_workspace", { bytes: Array.from(bytes) });
  }
  try {
    localStorage.setItem(AUTOSAVE_BROWSER_KEY, bytesToBase64(bytes));
    return true;
  } catch {
    return false;
  }
}

export async function loadAutosaveWorkspace(): Promise<Uint8Array | null> {
  if (isTauriDesktop()) {
    const bytes = await tauriInvoke<number[] | null>("load_autosave_workspace");
    return bytes ? new Uint8Array(bytes) : null;
  }
  try {
    const b64 = localStorage.getItem(AUTOSAVE_BROWSER_KEY);
    if (!b64) return null;
    const binary = atob(b64);
    const out = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) out[i] = binary.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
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
