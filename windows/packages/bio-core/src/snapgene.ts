import { SequenceFeature, SequenceRecord, SequenceType, inferSequenceType, uid } from "./models";

const MAGIC = "SnapGene";

export class SnapGeneParseError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "SnapGeneParseError";
  }
}

export function looksLikeSnapGene(data: Uint8Array): boolean {
  if (data.length < 13) return false;
  if (data[0] !== 9) return false;
  for (let i = 0; i < 8; i++) {
    if (data[5 + i] !== MAGIC.charCodeAt(i)) return false;
  }
  return true;
}

function decodePayload(bytes: Uint8Array): string {
  return new TextDecoder("utf-8").decode(bytes);
}

function stripHTMLTags(input: string): string {
  let out = "";
  let inTag = false;
  for (const ch of input) {
    if (ch === "<") inTag = true;
    else if (ch === ">") inTag = false;
    else if (!inTag) out += ch;
  }
  return out
    .replace(/&nbsp;/g, " ")
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/\n/g, " ")
    .split(/\s+/)
    .filter(Boolean)
    .join(" ")
    .trim();
}

function parseRangeString(text: string): { start: number; end: number } | null {
  const parts = text.split("-");
  if (parts.length !== 2) return null;
  const s = Number(parts[0].trim());
  const e = Number(parts[1].trim());
  if (!Number.isFinite(s) || !Number.isFinite(e) || s < 1 || e < 1) return null;
  return { start: Math.min(s, e), end: Math.max(s, e) };
}

function parseFeaturesXML(xml: string): SequenceFeature[] {
  const features: SequenceFeature[] = [];
  const featureRe = /<Feature([^>]*)>([\s\S]*?)<\/Feature>/g;
  let fm: RegExpExecArray | null;
  while ((fm = featureRe.exec(xml)) !== null) {
    const attrs = fm[1];
    const body = fm[2];
    const attr = (name: string) => attrs.match(new RegExp(`${name}="([^"]*)"`))?.[1];
    const featureName = attr("name")?.trim() ?? "";
    const featureType = attr("type")?.trim() || "misc_feature";
    const directionality = attr("directionality") ?? "1";
    const strand: 1 | -1 = directionality === "2" ? -1 : 1;

    let minStart: number | null = null;
    let maxEnd: number | null = null;
    const segRe = /<Segment([^>]*)\/?>/g;
    let sm: RegExpExecArray | null;
    while ((sm = segRe.exec(body)) !== null) {
      const range = sm[1].match(/range="([^"]*)"/)?.[1];
      if (!range) continue;
      const parsed = parseRangeString(range);
      if (!parsed) continue;
      minStart = minStart == null ? parsed.start : Math.min(minStart, parsed.start);
      maxEnd = maxEnd == null ? parsed.end : Math.max(maxEnd, parsed.end);
    }

    const qualifiers: Record<string, string> = {};
    let currentQualifier: string | null = null;
    const qualRe = /<Q([^>]*)>|<\/Q>|<V([^>]*)>/g;
    let qm: RegExpExecArray | null;
    while ((qm = qualRe.exec(body)) !== null) {
      if (qm[0].startsWith("</Q>")) {
        currentQualifier = null;
      } else if (qm[1] != null) {
        currentQualifier = qm[1].match(/name="([^"]*)"/)?.[1] ?? null;
      } else if (qm[3] != null && currentQualifier) {
        const rawVal = qm[3].match(/text="([^"]*)"/)?.[1]
          ?? qm[3].match(/int="([^"]*)"/)?.[1]
          ?? qm[3].match(/predefined="([^"]*)"/)?.[1]
          ?? "";
        const cleaned = stripHTMLTags(rawVal);
        if (cleaned.length > 0) {
          qualifiers[currentQualifier] = qualifiers[currentQualifier]
            ? `${qualifiers[currentQualifier]}; ${cleaned}`
            : cleaned;
        }
      }
    }

    if (minStart != null && maxEnd != null) {
      const label = featureName || qualifiers["gene"] || qualifiers["label"] || qualifiers["product"] || featureType;
      features.push({ id: uid("feat"), type: featureType, label, start: minStart, end: maxEnd, strand });
    }
  }
  return features;
}

function parsePrimersXML(xml: string): SequenceFeature[] {
  const primers: SequenceFeature[] = [];
  const primerRe = /<Primer([^>]*)>([\s\S]*?)<\/Primer>/g;
  let pm: RegExpExecArray | null;
  while ((pm = primerRe.exec(xml)) !== null) {
    const attrs = pm[1];
    const body = pm[2];
    const attr = (name: string) => attrs.match(new RegExp(`${name}="([^"]*)"`))?.[1];
    const primerName = attr("name")?.trim() || "Primer";
    const primerSeq = attr("sequence")?.trim() ?? "";
    const seen = new Set<string>();
    const siteRe = /<BindingSite([^>]*)\/?>/g;
    let sm: RegExpExecArray | null;
    while ((sm = siteRe.exec(body)) !== null) {
      const a = sm[1];
      if (a.includes('simplified="1"')) continue;
      const loc = a.match(/location="([^"]*)"/)?.[1];
      if (!loc) continue;
      const parsed = parseRangeString(loc);
      if (!parsed) continue;
      const boundStrand = a.match(/boundStrand="([^"]*)"/)?.[1] ?? "0";
      const strand: 1 | -1 = boundStrand === "1" ? -1 : 1;
      const key = `${parsed.start}-${parsed.end}-${strand}`;
      if (seen.has(key)) continue;
      seen.add(key);
      primers.push({ id: uid("feat"), type: "primer_bind", label: primerName, start: parsed.start, end: parsed.end, strand });
    }
  }
  return primers;
}

function parseNotesXML(xml: string): { customMapLabel: string; accessionNumber: string; descriptionText: string; commentsText: string } {
  const notes = { customMapLabel: "", accessionNumber: "", descriptionText: "", commentsText: "" };
  for (const tag of ["CustomMapLabel", "AccessionNumber", "Description", "Comments"] as const) {
    const re = new RegExp(`<${tag}(?:[^>]*)>([\\s\\S]*?)<\\/${tag}>`, "g");
    const m = re.exec(xml);
    if (!m) continue;
    const cleaned = stripHTMLTags(m[1]);
    if (tag === "CustomMapLabel") notes.customMapLabel = cleaned;
    else if (tag === "AccessionNumber") notes.accessionNumber = cleaned;
    else if (tag === "Description") notes.descriptionText = cleaned;
    else if (tag === "Comments") notes.commentsText = cleaned;
  }
  return notes;
}

export function parseSnapGene(data: Uint8Array, defaultName = "SnapGene_Sequence"): SequenceRecord {
  if (data.length < 19) throw new SnapGeneParseError("SnapGene file is truncated or too small.");

  let sawCookie = false;
  let cookieSeqType: SequenceType | null = null;
  let rawSeqString: string | null = null;
  let packetSeqType: SequenceType | null = null;
  let topologyLabel: string | null = null;
  let strandnessLabel: string | null = null;
  let features: SequenceFeature[] = [];
  const primers: SequenceFeature[] = [];
  let notes = { customMapLabel: "", accessionNumber: "", descriptionText: "", commentsText: "" };

  let offset = 0;
  while (offset + 5 <= data.length) {
    const packetType = data[offset];
    const payloadLen = (data[offset + 1] << 24) | (data[offset + 2] << 16) | (data[offset + 3] << 8) | data[offset + 4];
    const payloadStart = offset + 5;
    if (payloadLen > data.length - payloadStart) throw new SnapGeneParseError("SnapGene packet length exceeds file bounds.");
    const payloadEnd = payloadStart + payloadLen;
    const payload = data.subarray(payloadStart, payloadEnd);
    offset = payloadEnd;

    if (packetType === 9) {
      if (payload.length < 14) throw new SnapGeneParseError("Invalid SnapGene header cookie.");
      const headMagic = decodePayload(payload.subarray(0, 8));
      if (headMagic !== MAGIC) throw new SnapGeneParseError("Missing SnapGene magic header.");
      sawCookie = true;
      const typeCode = (payload[8] << 8) | payload[9];
      if (typeCode === 1) cookieSeqType = "dna";
      else if (typeCode === 2) cookieSeqType = "protein";
      else if (typeCode === 3) cookieSeqType = "rna";
    } else if (packetType === 0 || packetType === 21 || packetType === 32) {
      if (payload.length >= 2) {
        const flags = payload[0];
        if (packetType === 0 || packetType === 32) {
          topologyLabel = (flags & 0x01) !== 0 ? "Circular" : "Linear";
          strandnessLabel = (flags & 0x02) !== 0
            ? (packetType === 32 ? "dsRNA" : "dsDNA")
            : (packetType === 32 ? "ssRNA" : "ssDNA");
        }
        if (packetType === 0) packetSeqType = "dna";
        else if (packetType === 21) packetSeqType = "protein";
        else if (packetType === 32) packetSeqType = "rna";

        const cleaned = decodePayload(payload.subarray(1)).toUpperCase().replace(/[^A-Z*\-]/g, "");
        if (cleaned.length > 0) rawSeqString = cleaned;
      }
    } else if (packetType === 10) {
      features = features.concat(parseFeaturesXML(decodePayload(payload)));
    } else if (packetType === 5) {
      primers.push(...parsePrimersXML(decodePayload(payload)));
    } else if (packetType === 6) {
      notes = parseNotesXML(decodePayload(payload));
    }
  }

  if (!sawCookie) throw new SnapGeneParseError("Not a valid SnapGene binary file (missing cookie).");
  if (!rawSeqString || rawSeqString.length === 0) throw new SnapGeneParseError("No sequence payload found in SnapGene file.");

  const resolvedType = packetSeqType ?? cookieSeqType ?? inferSequenceType(rawSeqString);
  const cleanDefault = defaultName.trim();
  let resolvedName: string;
  if (notes.customMapLabel.length > 0) resolvedName = notes.customMapLabel;
  else if (cleanDefault.length > 0) resolvedName = cleanDefault;
  else if (notes.accessionNumber.length > 0) resolvedName = notes.accessionNumber;
  else resolvedName = "SnapGene_Sequence";

  const descParts: string[] = [];
  if (topologyLabel && strandnessLabel) descParts.push(`${topologyLabel} ${strandnessLabel}`);
  else if (topologyLabel) descParts.push(topologyLabel);
  if (notes.descriptionText.length > 0) descParts.push(notes.descriptionText);
  if (notes.commentsText.length > 0 && notes.commentsText !== notes.descriptionText) descParts.push(notes.commentsText);
  if (notes.accessionNumber.length > 0) descParts.push(`Acc: ${notes.accessionNumber}`);

  const allFeatures = features.concat(primers).sort((a, b) => a.start - b.start || a.end - b.end);
  return {
    id: uid("seq"),
    name: resolvedName,
    description: descParts.join(" | "),
    rawSequence: rawSeqString,
    type: resolvedType,
    features: allFeatures
  };
}
