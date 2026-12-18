import { SequenceFeature, SequenceRecord, uid } from "./models";
import { InterProDomainHit, InterProSequenceAnalysis } from "./interpro";

export type HMMERMode = "hmmsearch" | "hmmscan";
export type HMMERThresholdMode = "evalue" | "cut_ga" | "cut_tc";

export interface HMMERRequest {
  mode: HMMERMode;
  hmmProfilePaths: string[];
  thresholdMode: HMMERThresholdMode;
  domainIEvalueCutoff: number;
  nucleicStrategy: string;
  threads: number;
  hmmerBinDir: string;
}

export interface HMMERDomainHit {
  id: string;
  sequenceID: string;
  sequenceName: string;
  sequenceLength: number;
  hmmName: string;
  hmmAccession: string;
  hmmLength: number;
  fullSeqEValue: number;
  fullSeqScore: number;
  domainIndex: number;
  domainTotal: number;
  cEValue: number;
  iEValue: number;
  domainScore: number;
  hmmFrom: number;
  hmmTo: number;
  aliFrom: number;
  aliTo: number;
  envFrom: number;
  envTo: number;
  accuracy: number;
  description: string;
}

export interface HMMERReport {
  id: string;
  createdAt: string;
  mode: HMMERMode;
  hmmerVersion: string;
  hmmProfileNames: string[];
  thresholdSummary: string;
  hits: HMMERDomainHit[];
  sequenceLengths: Record<string, number>;
  commandLineSummary: string;
}

export function defaultHMMERRequest(): HMMERRequest {
  return {
    mode: "hmmsearch",
    hmmProfilePaths: [],
    thresholdMode: "evalue",
    domainIEvalueCutoff: 1e-5,
    nucleicStrategy: "longest_orf",
    threads: 0,
    hmmerBinDir: ""
  };
}

export function hmmerDisplayAccession(hit: HMMERDomainHit): string {
  return hit.hmmAccession === "-" || hit.hmmAccession.length === 0 ? hit.hmmName : hit.hmmAccession;
}

export function hmmerFormattedIEValue(hit: HMMERDomainHit): string {
  if (hit.iEValue === 0) return "0";
  if (hit.iEValue < 1e-3 || hit.iEValue >= 1e4) return hit.iEValue.toExponential(2);
  return hit.iEValue.toFixed(4);
}

function splitDomtblLine(line: string): string[] {
  const result: string[] = [];
  let idx = 0;
  while (idx < line.length && result.length < 22) {
    while (idx < line.length && (line[idx] === " " || line[idx] === "\t")) idx += 1;
    if (idx >= line.length) break;
    const start = idx;
    while (idx < line.length && line[idx] !== " " && line[idx] !== "\t") idx += 1;
    result.push(line.slice(start, idx));
  }
  while (idx < line.length && (line[idx] === " " || line[idx] === "\t")) idx += 1;
  if (idx < line.length) result.push(line.slice(idx));
  return result;
}

export function parseHMMERDomtblout(
  content: string,
  mode: HMMERMode,
  idToRecord: Record<string, SequenceRecord>,
  domainIEvalueCutoff?: number
): HMMERDomainHit[] {
  const hits: HMMERDomainHit[] = [];
  for (const rawLine of content.split("\n")) {
    const line = rawLine.trim();
    if (line.length === 0 || line.startsWith("#")) continue;
    const fields = splitDomtblLine(line);
    if (fields.length < 22) continue;

    const targetName = fields[0];
    const targetAcc = fields[1];
    const tlen = Number(fields[2]) || 0;
    const queryName = fields[3];
    const queryAcc = fields[4];
    const qlen = Number(fields[5]) || 0;

    const fullEVal = Number(fields[6]) || 1.0;
    const fullScore = Number(fields[7]) || 0.0;
    const domIdx = Number(fields[9]) || 1;
    const domTotal = Number(fields[10]) || 1;
    const cEVal = Number(fields[11]) || 1.0;
    const iEVal = Number(fields[12]) || 1.0;
    const domScore = Number(fields[13]) || 0.0;
    const hmmFrom = Number(fields[15]) || 1;
    const hmmTo = Number(fields[16]) || 1;
    const aliFrom = Number(fields[17]) || 1;
    const aliTo = Number(fields[18]) || 1;
    const envFrom = Number(fields[19]) || aliFrom;
    const envTo = Number(fields[20]) || aliTo;
    const acc = Number(fields[21]) || 0.0;
    const desc = fields.length > 22 ? fields[22] : "";

    if (domainIEvalueCutoff != null && iEVal > domainIEvalueCutoff) continue;

    let seqShortID: string;
    let seqLen: number;
    let hmmName: string;
    let hmmAcc: string;
    let hmmLen: number;
    if (mode === "hmmsearch") {
      seqShortID = targetName;
      seqLen = tlen;
      hmmName = queryName;
      hmmAcc = queryAcc;
      hmmLen = qlen;
    } else {
      seqShortID = queryName;
      seqLen = qlen;
      hmmName = targetName;
      hmmAcc = targetAcc;
      hmmLen = tlen;
    }

    const record = idToRecord[seqShortID];
    hits.push({
      id: uid("hmh"),
      sequenceID: record?.id ?? seqShortID,
      sequenceName: record?.name ?? seqShortID,
      sequenceLength: Math.max(1, seqLen),
      hmmName,
      hmmAccession: hmmAcc,
      hmmLength: Math.max(1, hmmLen),
      fullSeqEValue: fullEVal,
      fullSeqScore: fullScore,
      domainIndex: domIdx,
      domainTotal: domTotal,
      cEValue: cEVal,
      iEValue: iEVal,
      domainScore: domScore,
      hmmFrom: Math.min(hmmFrom, hmmTo),
      hmmTo: Math.max(hmmFrom, hmmTo),
      aliFrom: Math.min(aliFrom, aliTo),
      aliTo: Math.max(aliFrom, aliTo),
      envFrom: Math.min(envFrom, envTo),
      envTo: Math.max(envFrom, envTo),
      accuracy: acc,
      description: desc
    });
  }

  return hits.sort((a, b) => {
    if (a.sequenceName !== b.sequenceName) return a.sequenceName.localeCompare(b.sequenceName);
    if (a.envFrom !== b.envFrom) return a.envFrom - b.envFrom;
    return a.iEValue - b.iEValue;
  });
}

export function hmmerReportToTSV(report: HMMERReport): string {
  const header = "Sequence\tSeqLength\tDomainName\tAccession\tHMMLength\tDomainIdx\tDomainTotal\tFullSeqEValue\tFullSeqScore\tcEValue\tiEValue\tDomainScore\tHMMFrom\tHMMTo\tAliFrom\tAliTo\tEnvFrom\tEnvTo\tAccuracy\tDescription";
  const rows = report.hits.map((h) => [
    h.sequenceName,
    h.sequenceLength.toFixed(0),
    h.hmmName,
    h.hmmAccession,
    h.hmmLength.toFixed(0),
    h.domainIndex.toFixed(0),
    h.domainTotal.toFixed(0),
    h.fullSeqEValue.toExponential(3),
    h.fullSeqScore.toFixed(1),
    h.cEValue.toExponential(3),
    h.iEValue.toExponential(3),
    h.domainScore.toFixed(1),
    h.hmmFrom.toFixed(0),
    h.hmmTo.toFixed(0),
    h.aliFrom.toFixed(0),
    h.aliTo.toFixed(0),
    h.envFrom.toFixed(0),
    h.envTo.toFixed(0),
    h.accuracy.toFixed(2),
    h.description.replace(/\t/g, " ").replace(/\n/g, " ")
  ].join("\t"));
  return [header, ...rows].join("\n") + "\n";
}

export function hmmerHitsToFeatures(report: HMMERReport, sequenceID: string): SequenceFeature[] {
  return report.hits
    .filter((h) => h.sequenceID === sequenceID)
    .sort((a, b) => a.envFrom - b.envFrom)
    .map((h) => ({
      id: uid("feat"),
      type: "domain",
      label: h.hmmName,
      start: h.envFrom,
      end: h.envTo,
      strand: 1 as const
    }));
}

export function hmmerReportToInterProAnalyses(report: HMMERReport, sequences: SequenceRecord[]): InterProSequenceAnalysis[] {
  const byID = new Map<string, HMMERDomainHit[]>();
  const byName = new Map<string, HMMERDomainHit[]>();
  for (const hit of report.hits) {
    const idList = byID.get(hit.sequenceID) ?? [];
    idList.push(hit);
    byID.set(hit.sequenceID, idList);
    const nameList = byName.get(hit.sequenceName) ?? [];
    nameList.push(hit);
    byName.set(hit.sequenceName, nameList);
  }

  return sequences.map((seq) => {
    const seqHits = byID.get(seq.id) ?? byName.get(seq.name) ?? [];
    const protLen = report.sequenceLengths[seq.id]
      ?? seqHits[0]?.sequenceLength
      ?? Math.max(1, seq.rawSequence.replace(/-/g, "").length);
    const hits: InterProDomainHit[] = seqHits.map((hit) => ({
      id: uid("ipr"),
      library: "HMMER-Pfam",
      libraryVersion: report.hmmerVersion,
      signatureAccession: hmmerDisplayAccession(hit),
      signatureName: hit.hmmName,
      signatureDescription: hit.description.length > 0 ? hit.description : hit.hmmName,
      interProAccession: hit.hmmAccession === "-" ? undefined : hit.hmmAccession,
      interProName: hit.hmmName,
      interProType: "Domain",
      start: hit.envFrom,
      end: hit.envTo,
      evalue: hit.iEValue,
      score: hit.domainScore,
      fragments: [],
      goTerms: [],
      pathways: []
    }));
    return {
      id: uid("ipra"),
      sourceSequenceID: seq.id,
      sequenceName: seq.name,
      submittedType: "p",
      submittedLength: protLen,
      submittedSequence: "",
      jobID: `hmmer-${report.id.slice(0, 8)}`,
      interProScanVersion: report.hmmerVersion,
      completedAt: report.createdAt,
      hits
    };
  });
}
