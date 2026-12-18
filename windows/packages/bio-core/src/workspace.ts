import { deflateSync, inflateSync, unzlibSync } from "fflate";
import { SequenceRecord } from "./models";

export const SQBW_MAGIC_HEADER = "SQBW01\n";

export interface WorkspaceSnapshot {
  schemaVersion: number;
  savedAt: string;
  workspaceName: string;
  sequences: SequenceRecord[];
  alignments: unknown[];
  trees: unknown[];
  interProReportsByAlignment?: Record<string, unknown>;
  interProAnalysesBySequence?: Record<string, unknown>;
  blastReportsByAlignment?: Record<string, unknown>;
  blastReportsBySequence?: Record<string, unknown>;
  hmmerReportsByAlignment?: Record<string, unknown>;
  geneStructuresByAlignment?: Record<string, unknown>;
  provenanceEvents?: unknown[];
  selection?: unknown;
  activeAlignmentTabRaw?: string;
  alignmentDisplayFrame?: number | null;
  openedFileMap?: Record<string, unknown>;
  [key: string]: unknown;
}

export function emptyWorkspaceSnapshot(workspaceName = ""): WorkspaceSnapshot {
  return {
    schemaVersion: 2,
    savedAt: new Date().toISOString(),
    workspaceName,
    sequences: [],
    alignments: [],
    trees: []
  };
}

const encoder = new TextEncoder();
const decoder = new TextDecoder();

function magicBytes(): Uint8Array {
  return encoder.encode(SQBW_MAGIC_HEADER);
}

export function encodeWorkspace(snapshot: WorkspaceSnapshot): Uint8Array {
  const json = JSON.stringify(snapshot);
  const jsonBytes = encoder.encode(json);
  const compressed = deflateSync(jsonBytes);
  const out = new Uint8Array(magicBytes().length + compressed.length);
  out.set(magicBytes(), 0);
  out.set(compressed, magicBytes().length);
  return out;
}

export function encodeWorkspaceBase64(snapshot: WorkspaceSnapshot): string {
  const bytes = encodeWorkspace(snapshot);
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary);
}

function tryInflate(payload: Uint8Array): Uint8Array | null {
  try {
    return inflateSync(payload);
  } catch {
    return null;
  }
}

function tryUnzlib(payload: Uint8Array): Uint8Array | null {
  try {
    return unzlibSync(payload);
  } catch {
    return null;
  }
}

export function decodeWorkspace(data: Uint8Array): WorkspaceSnapshot {
  const magic = magicBytes();
  let jsonText: string;

  if (data.length >= magic.length && startsWithBytes(data, magic)) {
    const payload = data.subarray(magic.length);
    const raw = tryInflate(payload) ?? tryUnzlib(payload);
    if (raw) {
      jsonText = decoder.decode(raw);
    } else {
      jsonText = decoder.decode(payload);
    }
  } else {
    jsonText = decoder.decode(data);
  }

  const parsed = JSON.parse(jsonText) as WorkspaceSnapshot;
  if (typeof parsed.schemaVersion !== "number") parsed.schemaVersion = parsed.schemaVersion ?? 1;
  return parsed;
}

export function decodeWorkspaceFromBase64(base64: string): WorkspaceSnapshot {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return decodeWorkspace(bytes);
}

function startsWithBytes(data: Uint8Array, prefix: Uint8Array): boolean {
  if (data.length < prefix.length) return false;
  for (let i = 0; i < prefix.length; i++) {
    if (data[i] !== prefix[i]) return false;
  }
  return true;
}

export function isRawDeflate(bytes: Uint8Array): boolean {
  // RFC 1950 zlib header is 0x78 0x9c for default compression; raw DEFLATE starts differently.
  return !(bytes.length >= 2 && bytes[0] === 0x78 && bytes[1] === 0x9c);
}
