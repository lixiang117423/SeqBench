import {
  AlignmentResult,
  PhyloNode,
  SequenceFeature,
  SequenceRecord,
  inferSequenceType,
  uid
} from "./models";

export function stripBOM(text: string): string {
  return text.charCodeAt(0) === 0xfeff ? text.slice(1) : text;
}

export function parseFasta(text: string): SequenceRecord[] {
  const clean = stripBOM(text).replace(/\r\n?/g, "\n");
  const lines = clean.split("\n");
  const records: SequenceRecord[] = [];
  let currentName = "";
  let currentDesc = "";
  let buf: string[] = [];

  const flush = () => {
    if (!currentName) return;
    const raw = buf.join("").toUpperCase().replace(/[^A-Z*\-]/g, "");
    if (raw.length > 0) {
      records.push({
        id: uid("seq"),
        name: currentName,
        description: currentDesc,
        rawSequence: raw,
        type: inferSequenceType(raw),
        features: []
      });
    }
  };

  for (const line of lines) {
    const trimmed = line.trim();
    if (!trimmed) continue;
    if (trimmed.startsWith(">")) {
      flush();
      const header = trimmed.slice(1).trim();
      const spaceIdx = header.search(/\s/);
      if (spaceIdx >= 0) {
        currentName = header.slice(0, spaceIdx);
        currentDesc = header.slice(spaceIdx + 1).trim();
      } else {
        currentName = header || `Sequence_${records.length + 1}`;
        currentDesc = "";
      }
      buf = [];
    } else if (currentName) {
      buf.push(trimmed);
    }
  }
  flush();
  return records;
}

export function formatFasta(records: SequenceRecord[], lineWidth = 80): string {
  return records
    .map((r) => {
      const header = r.description ? `>${r.name} ${r.description}` : `>${r.name}`;
      const chunks: string[] = [];
      for (let i = 0; i < r.rawSequence.length; i += lineWidth) {
        chunks.push(r.rawSequence.slice(i, i + lineWidth));
      }
      return `${header}\n${chunks.join("\n")}`;
    })
    .join("\n") + "\n";
}

export function parseGenBank(text: string): SequenceRecord[] {
  const clean = stripBOM(text).replace(/\r\n?/g, "\n");
  const entries = clean.split(/\n\/\/\s*(?:\n|$)/).filter((e) => e.includes("LOCUS") || e.includes("ORIGIN"));
  const records: SequenceRecord[] = [];

  for (const entry of entries) {
    const lines = entry.split("\n");
    let name = `GenBank_${records.length + 1}`;
    let desc = "";
    const features: SequenceFeature[] = [];
    let inFeatures = false;
    let inOrigin = false;
    let currentFeature: SequenceFeature | null = null;
    const seqParts: string[] = [];

    for (const line of lines) {
      if (line.startsWith("LOCUS")) {
        const toks = line.trim().split(/\s+/);
        if (toks[1]) name = toks[1];
      } else if (line.startsWith("DEFINITION")) {
        desc = line.replace(/^DEFINITION\s+/, "").trim();
      } else if (line.startsWith("FEATURES")) {
        inFeatures = true;
        inOrigin = false;
      } else if (line.startsWith("ORIGIN")) {
        if (currentFeature) {
          features.push(currentFeature);
          currentFeature = null;
        }
        inFeatures = false;
        inOrigin = true;
      } else if (inOrigin) {
        const letters = line.replace(/[^A-Za-z]/g, "").toUpperCase();
        if (letters) seqParts.push(letters);
      } else if (inFeatures) {
        const featMatch = line.match(/^     (\S+)\s+(.+)$/);
        if (featMatch) {
          if (currentFeature) features.push(currentFeature);
          const ftype = featMatch[1];
          const loc = featMatch[2].trim();
          const strand: 1 | -1 = loc.includes("complement") ? -1 : 1;
          const nums = Array.from(loc.matchAll(/(\d+)/g)).map((m) => parseInt(m[1], 10));
          const start = nums.length ? Math.min(...nums) : 1;
          const end = nums.length ? Math.max(...nums) : start;
          currentFeature = {
            id: uid("feat"),
            type: ftype,
            label: ftype,
            start,
            end,
            strand
          };
        } else if (currentFeature) {
          const labelMatch = line.match(/\/(?:gene|label|product)="([^"]+)"/);
          if (labelMatch) currentFeature.label = labelMatch[1];
        }
      }
    }
    if (currentFeature) features.push(currentFeature);
    const raw = seqParts.join("");
    if (raw.length > 0) {
      records.push({
        id: uid("seq"),
        name,
        description: desc,
        rawSequence: raw,
        type: inferSequenceType(raw),
        features
      });
    }
  }
  return records;
}

export function loadSequencesFromText(text: string, fallbackName = "Pasted_Seq"): SequenceRecord[] {
  const clean = stripBOM(text).trim();
  if (!clean) return [];
  if (clean.includes("LOCUS") && clean.includes("ORIGIN")) {
    const gb = parseGenBank(clean);
    if (gb.length > 0) return gb;
  }
  if (clean.includes(">")) {
    const fa = parseFasta(clean);
    if (fa.length > 0) return fa;
  }
  const raw = clean.toUpperCase().replace(/[^A-Z*\-]/g, "");
  if (!raw) return [];
  return [
    {
      id: uid("seq"),
      name: fallbackName,
      description: "",
      rawSequence: raw,
      type: inferSequenceType(raw),
      features: []
    }
  ];
}

export function formatClustal(alignment: AlignmentResult, lineWidth = 60): string {
  const len = alignment.statistics.alignmentLength;
  const maxNameLen = Math.min(28, Math.max(12, ...alignment.sequences.map((s) => s.name.length)));
  const out: string[] = ["CLUSTAL W (SeqBench) multiple sequence alignment", ""];
  const symbols = alignment.statistics.clustalSymbols;

  for (let start = 0; start < len; start += lineWidth) {
    const end = Math.min(len, start + lineWidth);
    const width = end - start;
    for (const seq of alignment.sequences) {
      const label = seq.name.slice(0, maxNameLen).padEnd(maxNameLen + 2, " ");
      const rawSlice = seq.rawSequence.slice(start, end);
      const slice = rawSlice.length < width ? rawSlice.padEnd(width, "-") : rawSlice;
      out.push(`${label}${slice}`);
    }
    out.push(`${" ".repeat(maxNameLen + 2)}${symbols.slice(start, end)}`);
    out.push("");
  }
  return out.join("\n");
}

// MARK: - Newick 解析与序列化

export function parseNewick(input: string): PhyloNode {
  const s = stripBOM(input).trim();
  if (!s) throw new Error("Empty Newick string.");
  let pos = 0;

  const skipWS = () => {
    while (pos < s.length && /\s/.test(s[pos])) pos++;
  };

  const readLabel = (): string => {
    skipWS();
    if (pos < s.length && (s[pos] === "'" || s[pos] === '"')) {
      const quote = s[pos++];
      let out = "";
      while (pos < s.length && s[pos] !== quote) {
        out += s[pos++];
      }
      if (pos < s.length) pos++;
      return out;
    }
    const start = pos;
    while (pos < s.length && !",():;".includes(s[pos])) pos++;
    return s.slice(start, pos).trim();
  };

  const parseSubtree = (): PhyloNode => {
    skipWS();
    const children: PhyloNode[] = [];
    if (s[pos] === "(") {
      pos++; // '('
      while (true) {
        children.push(parseSubtree());
        skipWS();
        if (s[pos] === ",") {
          pos++;
          continue;
        }
        if (s[pos] === ")") {
          pos++;
          break;
        }
        throw new Error(`Unexpected character '${s[pos] ?? "EOF"}' in Newick at position ${pos}`);
      }
    }

    const rawLabel = readLabel();
    let name = "";
    let support: number | undefined;
    if (children.length > 0 && rawLabel) {
      const firstPart = rawLabel.split("/")[0];
      const num = Number(firstPart);
      if (!Number.isNaN(num) && Number.isFinite(num)) {
        support = num;
      } else {
        name = rawLabel;
      }
    } else {
      name = rawLabel;
    }

    let branchLength: number | undefined;
    skipWS();
    if (s[pos] === ":") {
      pos++;
      const numStr = readLabel();
      const val = Number(numStr);
      if (!Number.isNaN(val) && Number.isFinite(val)) {
        branchLength = Math.max(0, val);
      }
    }

    return {
      id: uid("node"),
      name,
      branchLength,
      support,
      children
    };
  };

  const root = parseSubtree();
  return root;
}

export function serializeNewick(root: PhyloNode): string {
  const escapeLabel = (name: string): string => {
    if (!name) return "";
    if (/[\s(),:;'"[\]]/.test(name)) {
      return `'${name.replace(/'/g, "''")}'`;
    }
    return name;
  };

  const fmt = (node: PhyloNode): string => {
    let out = "";
    if (node.children.length > 0) {
      out += `(${node.children.map(fmt).join(",")})`;
      if (node.support !== undefined) {
        out += Number.isInteger(node.support) ? `${node.support}` : node.support.toFixed(2);
      } else if (node.name) {
        out += escapeLabel(node.name);
      }
    } else {
      out += escapeLabel(node.name);
    }
    if (node.branchLength !== undefined) {
      out += `:${node.branchLength.toFixed(6)}`;
    }
    return out;
  };

  return `${fmt(root)};`;
}
