import { SequenceRecord, inferSequenceType, uid } from "./models";
import { formatFasta } from "./parsers";

export type DataHealthSeverity = "info" | "warning" | "error";

export interface DataHealthIssue {
  id: string;
  code: string;
  severity: DataHealthSeverity;
  titleEn: string;
  titleZh: string;
  detailEn: string;
  detailZh: string;
  autoFixable: boolean;
  count: number;
}

export interface FastaHealthReport {
  issues: DataHealthIssue[];
  originalCount: number;
  cleanedCount: number;
  cleanedFasta: string;
  cleanedSequences: SequenceRecord[];
  hasAutoFixes: boolean;
}

export interface Gff3HealthReport {
  issues: DataHealthIssue[];
  totalFeatures: number;
  matchedIds: number;
  strippedSuffixMatches: number;
  missingParentsSynthesized: number;
  invalidCoordCount: number;
  cleanedGff3: string;
  idMapping: Record<string, string>;
  hasAutoFixes: boolean;
}

function stripIsoformSuffix(id: string): string {
  return id
    .replace(/^(gene:|transcript:|mRNA:|CDS:|exon:)/i, "")
    .replace(/(\.\d+|[-_]T\d+|[-_]P\d+)$/i, "");
}

function makeIssue(
  code: string,
  severity: DataHealthSeverity,
  titleEn: string,
  titleZh: string,
  detailEn: string,
  detailZh: string,
  autoFixable: boolean,
  count: number
): DataHealthIssue {
  return {
    id: `${code}_${count}`,
    code,
    severity,
    titleEn,
    titleZh,
    detailEn,
    detailZh,
    autoFixable,
    count
  };
}

export function auditAndRepairFasta(rawText: string, filePath?: string): FastaHealthReport {
  const issues: DataHealthIssue[] = [];
  let text = rawText;

  // 1. 路径非 ASCII 或空格检查（防止 Windows 外部 CLI 工具路径解析异常）
  if (filePath && (/[^\x20-\x7E]/.test(filePath) || /\s/.test(filePath))) {
    issues.push(
      makeIssue(
        "PATH_NON_ASCII_OR_SPACE",
        "warning",
        "Non-ASCII or whitespace in file path",
        "文件路径包含中文/非 ASCII 字符或空格",
        `Path "${filePath}" contains spaces or non-ASCII characters that can break external CLI engines on Windows; SeqBench isolates tool runs in an ASCII scratch directory.`,
        `路径“${filePath}”含空格或中文字符，外部 CLI 引擎在 Windows 下可能报错；SeqBench 会在纯 ASCII 临时目录中安全隔离运行。`,
        false,
        1
      )
    );
  }

  // 2. UTF-8 BOM 与 CRLF 检测
  if (text.startsWith("\uFEFF")) {
    text = text.slice(1);
    issues.push(
      makeIssue(
        "UTF8_BOM",
        "warning",
        "UTF-8 BOM header removed",
        "检测到 UTF-8 BOM 文件头（已自动清除）",
        "Leading UTF-8 Byte Order Mark (\\uFEFF) can corrupt the first FASTA '>' header in CLI parsers.",
        "文件开头的 UTF-8 BOM 标记可能导致部分命令行工具无法识别首条 FASTA 记录。",
        true,
        1
      )
    );
  }

  const crlfMatches = text.match(/\r\n/g);
  if (crlfMatches && crlfMatches.length > 0) {
    text = text.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
    issues.push(
      makeIssue(
        "CRLF_LINE_ENDINGS",
        "info",
        "Windows CRLF line endings normalized to LF",
        "已将 Windows CRLF 换行符统一转换为 LF",
        `Normalized ${crlfMatches.length} CRLF line endings to Unix LF for cross-platform compatibility.`,
        `已自动标准化 ${crlfMatches.length} 处 CRLF 换行符，避免跨平台解析差异。`,
        true,
        crlfMatches.length
      )
    );
  }

  // 3. 逐条解析并自愈 FASTA
  const lines = text.split("\n");
  interface RawRec {
    rawHeader: string;
    seqLines: string[];
  }
  const rawRecs: RawRec[] = [];
  let current: RawRec | null = null;
  let orphanSeqLines = 0;

  for (const rawLine of lines) {
    const trimmed = rawLine.trim();
    if (!trimmed) continue;
    if (trimmed.startsWith(">")) {
      if (current) rawRecs.push(current);
      current = { rawHeader: trimmed.slice(1).trim(), seqLines: [] };
    } else if (current) {
      current.seqLines.push(trimmed);
    } else {
      orphanSeqLines++;
      current = { rawHeader: "Unnamed_Sequence_1", seqLines: [trimmed] };
    }
  }
  if (current) rawRecs.push(current);

  if (orphanSeqLines > 0) {
    issues.push(
      makeIssue(
        "MISSING_FASTA_HEADER",
        "warning",
        "Raw sequence without '>' header wrapped automatically",
        "检测到缺少 '>' 标题行的裸序列（已自动补齐标题）",
        "Input began with sequence characters before any '>' header; wrapped as 'Unnamed_Sequence_1'.",
        "输入内容开头缺少 FASTA 标题行，已自动封装为 Unnamed_Sequence_1。",
        true,
        orphanSeqLines
      )
    );
  }

  let emptyCount = 0;
  let illegalCharCount = 0;
  let duplicateIdCount = 0;
  let verboseHeaderCount = 0;
  const seenIds = new Map<string, number>();
  const cleanedSequences: SequenceRecord[] = [];
  let nucleicCount = 0;
  let proteinCount = 0;

  for (let i = 0; i < rawRecs.length; i++) {
    const rec = rawRecs[i];
    const joined = rec.seqLines.join("");
    const stripped = joined.toUpperCase().replace(/[^A-Z*\-]/g, "");
    const removed = joined.length - stripped.length;
    if (removed > 0) illegalCharCount += removed;

    if (!stripped) {
      emptyCount++;
      continue;
    }

    const parts = rec.rawHeader.split(/\s+/);
    let baseId = parts[0] || `Seq_${i + 1}`;
    let desc = parts.slice(1).join(" ");

    if (rec.rawHeader.length > 40 || (baseId.includes("|") && baseId.length > 32)) {
      verboseHeaderCount++;
      if (baseId.includes("|")) {
        const tokens = baseId.split("|").filter(Boolean);
        const preferred = tokens.find((tok) => /^[A-Z]{1,3}\d+/i.test(tok) || /^[A-Z0-9_.-]{4,24}$/i.test(tok)) ?? tokens[0];
        desc = desc ? `${baseId} ${desc}` : baseId;
        baseId = preferred;
      }
      baseId = baseId.replace(/[^A-Za-z0-9_.-]/g, "_").slice(0, 40);
    }

    const prevCount = seenIds.get(baseId) ?? 0;
    let finalId = baseId;
    if (prevCount > 0) {
      duplicateIdCount++;
      finalId = `${baseId}_${prevCount + 1}`;
    }
    seenIds.set(baseId, prevCount + 1);

    const seqType = inferSequenceType(stripped);
    if (seqType === "protein") proteinCount++;
    else nucleicCount++;

    cleanedSequences.push({
      id: uid("seq"),
      name: finalId,
      description: desc,
      rawSequence: stripped,
      type: seqType,
      features: []
    });
  }

  if (emptyCount > 0) {
    issues.push(
      makeIssue(
        "EMPTY_RECORDS",
        "error",
        `Removed ${emptyCount} empty FASTA record(s)`,
        `移除 ${emptyCount} 条空序列记录`,
        `Found ${emptyCount} FASTA header(s) with no valid sequence residues; removed to prevent downstream aligner crashes.`,
        `发现 ${emptyCount} 条仅有标题行而无有效残基的空序列，已自动移除以防比对工具崩溃。`,
        true,
        emptyCount
      )
    );
  }

  if (illegalCharCount > 0) {
    issues.push(
      makeIssue(
        "ILLEGAL_CHARACTERS",
        "warning",
        `Stripped ${illegalCharCount} non-IUPAC character(s)`,
        `清除 ${illegalCharCount} 个非法非 IUPAC 字符（如数字/空格/标点）`,
        `Removed ${illegalCharCount} digits, spaces, or non-standard symbols while preserving IUPAC letters, '-', and '*'.`,
        `已剔除序列中混入的 ${illegalCharCount} 个数字、空格或非法符号，保留标准 IUPAC 字母与缺口/终止符。`,
        true,
        illegalCharCount
      )
    );
  }

  if (duplicateIdCount > 0) {
    issues.push(
      makeIssue(
        "DUPLICATE_IDS",
        "error",
        `Disambiguated ${duplicateIdCount} duplicate sequence ID(s)`,
        `自动去重 ${duplicateIdCount} 个重复序列 ID`,
        `Duplicate FASTA IDs cause silent overwrites in FastTree/IQ-TREE/Newick parsers; appended _2/_3 suffixes automatically.`,
        `重复序列 ID 会导致建树工具（FastTree/IQ-TREE）报错或静默覆盖，已自动追加 _2/_3 后缀消歧。`,
        true,
        duplicateIdCount
      )
    );
  }

  if (verboseHeaderCount > 0) {
    issues.push(
      makeIssue(
        "VERBOSE_HEADERS",
        "info",
        `Normalized ${verboseHeaderCount} verbose FASTA header(s)`,
        `标准化 ${verboseHeaderCount} 条冗长或含竖线的 FASTA 标题`,
        `Shortened overly long/pipe-delimited headers into clean canonical IDs while preserving full annotation in descriptions.`,
        `已提取规范短 ID（原始完整注释保留在描述字段中），避免进化树标签与图注溢出。`,
        true,
        verboseHeaderCount
      )
    );
  }

  if (nucleicCount > 0 && proteinCount > 0) {
    issues.push(
      makeIssue(
        "MIXED_MOLECULE_TYPES",
        "warning",
        `Mixed nucleic (${nucleicCount}) and protein (${proteinCount}) sequences detected`,
        `检测到核酸（${nucleicCount} 条）与蛋白（${proteinCount} 条）混杂`,
        "Aligning DNA and protein sequences together produces invalid results; verify sequence types before running MSA.",
        "核酸与蛋白序列混放会导致比对和建树模型失真，请先按分子类型拆分后再分析。",
        false,
        Math.min(nucleicCount, proteinCount)
      )
    );
  }

  return {
    issues,
    originalCount: rawRecs.length,
    cleanedCount: cleanedSequences.length,
    cleanedFasta: cleanedSequences.length > 0 ? formatFasta(cleanedSequences, 60) : "",
    cleanedSequences,
    hasAutoFixes: issues.some((it) => it.autoFixable)
  };
}

export function auditAndRepairGff3(rawText: string, referenceSeqNames?: string[]): Gff3HealthReport {
  const issues: DataHealthIssue[] = [];
  let text = rawText;

  if (text.startsWith("\uFEFF")) {
    text = text.slice(1);
    issues.push(
      makeIssue(
        "GFF_UTF8_BOM",
        "warning",
        "UTF-8 BOM header removed from GFF3",
        "已清除 GFF3 开头的 UTF-8 BOM 标记",
        "Stripped leading BOM so the '##gff-version 3' directive and first chromosome column parse cleanly.",
        "已移除 BOM 标记，确保首行指令与染色体名称解析正常。",
        true,
        1
      )
    );
  }

  const crlfMatches = text.match(/\r\n/g);
  if (crlfMatches && crlfMatches.length > 0) {
    text = text.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
    issues.push(
      makeIssue(
        "GFF_CRLF",
        "info",
        "Normalized CRLF line endings in GFF3",
        "已标准化 GFF3 中的 CRLF 换行符",
        `Converted ${crlfMatches.length} CRLF line breaks to LF.`,
        `已转换 ${crlfMatches.length} 处 Windows CRLF 换行符为 LF。`,
        true,
        crlfMatches.length
      )
    );
  }

  const lines = text.split("\n");
  const outLines: string[] = [];
  let hasHeader = false;
  let totalFeatures = 0;
  let gtfConverted = 0;
  let invalidCoordCount = 0;

  const definedIds = new Set<string>();
  const featureRows: Array<{
    seqid: string;
    source: string;
    ftype: string;
    start: number;
    end: number;
    score: string;
    strand: string;
    phase: string;
    attrs: string;
    id?: string;
    parent?: string;
  }> = [];

  for (const rawLine of lines) {
    const trimmed = rawLine.trim();
    if (!trimmed) continue;
    if (trimmed.startsWith("##gff-version")) {
      hasHeader = true;
      outLines.push(trimmed);
      continue;
    }
    if (trimmed.startsWith("#")) {
      outLines.push(trimmed);
      continue;
    }

    const cols = trimmed.split("\t");
    if (cols.length < 9) {
      invalidCoordCount++;
      continue;
    }

    let start = Number.parseInt(cols[3], 10);
    let end = Number.parseInt(cols[4], 10);
    if (!Number.isFinite(start) || !Number.isFinite(end) || start < 1 || end < 1 || start > end) {
      invalidCoordCount++;
      if (Number.isFinite(start) && Number.isFinite(end)) {
        if (start === 0 && end >= 1) start = 1; // 疑似 0-based BED 坐标偏移，纠正为 1-based 下界
        if (start > end) {
          const tmp = start;
          start = end;
          end = tmp;
        }
      } else {
        continue;
      }
    }

    let attrs = cols[8];
    // 检测并转换常见 GTF 属性语法 (gene_id "X"; transcript_id "Y";) -> GFF3 (ID=...;Parent=...)
    if (!attrs.includes("=") && /gene_id\s+"[^"]+"/.test(attrs)) {
      gtfConverted++;
      const geneM = attrs.match(/gene_id\s+"([^"]+)"/);
      const txM = attrs.match(/transcript_id\s+"([^"]+)"/);
      const ftypeLower = cols[2].toLowerCase();
      if (ftypeLower === "gene" && geneM) {
        attrs = `ID=${geneM[1]};Name=${geneM[1]}`;
      } else if ((ftypeLower === "mrna" || ftypeLower === "transcript") && txM) {
        attrs = `ID=${txM[1]}${geneM ? `;Parent=${geneM[1]}` : ""}`;
      } else if (txM) {
        attrs = `Parent=${txM[1]}`;
      }
    }

    const idM = attrs.match(/(?:^|;)ID=([^;]+)/);
    const parentM = attrs.match(/(?:^|;)Parent=([^;]+)/);
    const featId = idM ? idM[1].trim() : undefined;
    const featParent = parentM ? parentM[1].split(",")[0].trim() : undefined;
    if (featId) definedIds.add(featId);

    totalFeatures++;
    featureRows.push({
      seqid: cols[0],
      source: cols[1],
      ftype: cols[2],
      start,
      end,
      score: cols[5],
      strand: cols[6],
      phase: cols[7],
      attrs,
      id: featId,
      parent: featParent
    });
  }

  // 为孤立 CDS/exon 自动补全缺失的父级 mRNA/gene 行（30+ GFF 变体最常见缺失）
  const orphanBounds = new Map<string, { seqid: string; source: string; strand: string; minStart: number; maxEnd: number }>();
  for (const r of featureRows) {
    if (r.parent && !definedIds.has(r.parent)) {
      const prev = orphanBounds.get(r.parent);
      if (!prev) {
        orphanBounds.set(r.parent, {
          seqid: r.seqid,
          source: r.source,
          strand: r.strand,
          minStart: r.start,
          maxEnd: r.end
        });
      } else {
        if (r.start < prev.minStart) prev.minStart = r.start;
        if (r.end > prev.maxEnd) prev.maxEnd = r.end;
      }
    }
  }

  const finalLines: string[] = hasHeader ? [...outLines] : ["##gff-version 3", ...outLines];
  let missingParentsSynthesized = 0;
  for (const [parentId, b] of orphanBounds.entries()) {
    const geneId = stripIsoformSuffix(parentId) || parentId;
    if (geneId !== parentId && !definedIds.has(geneId)) {
      finalLines.push(`${b.seqid}\t${b.source}\tgene\t${b.minStart}\t${b.maxEnd}\t.\t${b.strand}\t.\tID=${geneId};Name=${geneId}`);
      definedIds.add(geneId);
      missingParentsSynthesized++;
    }
    finalLines.push(
      `${b.seqid}\t${b.source}\tmRNA\t${b.minStart}\t${b.maxEnd}\t.\t${b.strand}\t.\tID=${parentId};Parent=${geneId}`
    );
    definedIds.add(parentId);
    missingParentsSynthesized++;
  }

  for (const r of featureRows) {
    finalLines.push(`${r.seqid}\t${r.source}\t${r.ftype}\t${r.start}\t${r.end}\t${r.score}\t${r.strand}\t${r.phase}\t${r.attrs}`);
  }

  // 比对参考序列 ID 与 GFF3 ID（捕获转录本版本号 .1 / -T1 失配）
  const idMapping: Record<string, string> = {};
  let matchedIds = 0;
  let strippedSuffixMatches = 0;
  if (referenceSeqNames && referenceSeqNames.length > 0) {
    const explicitSet = new Set<string>(featureRows.map((r) => r.id).filter((x): x is string => Boolean(x)));
    const strippedToGff = new Map<string, string>();
    for (const gid of definedIds) {
      const stripped = stripIsoformSuffix(gid).toLowerCase();
      if (!strippedToGff.has(stripped)) strippedToGff.set(stripped, gid);
    }
    for (const refName of referenceSeqNames) {
      if (explicitSet.has(refName)) {
        idMapping[refName] = refName;
        matchedIds++;
      } else {
        const key = stripIsoformSuffix(refName).toLowerCase();
        const hit = strippedToGff.get(key);
        if (hit) {
          idMapping[refName] = hit;
          matchedIds++;
          strippedSuffixMatches++;
        }
      }
    }
  }

  if (gtfConverted > 0) {
    issues.push(
      makeIssue(
        "GTF_SYNTAX_CONVERTED",
        "warning",
        `Converted ${gtfConverted} GTF attribute row(s) to GFF3`,
        `自动将 ${gtfConverted} 行 GTF 属性转换为标准 GFF3 格式`,
        `Detected GTF-style 'gene_id "..."' attributes and converted them to GFF3 'ID=...;Parent=...' syntax.`,
        `检测到 GTF 风格属性（gene_id/transcript_id），已自动转为 GFF3 标准键值对。`,
        true,
        gtfConverted
      )
    );
  }

  if (invalidCoordCount > 0) {
    issues.push(
      makeIssue(
        "GFF_COORDINATE_ANOMALY",
        "error",
        `Detected ${invalidCoordCount} invalid 1-based coordinate row(s) (check BED 0-based shift)`,
        `发现 ${invalidCoordCount} 行异常坐标（请警惕 BED 0-based 与 GFF3 1-based 偏移）`,
        "GFF3 uses 1-based closed intervals [start, end]; rows with start < 1 or start > end were repaired or skipped.",
        "GFF3 遵循 1-based 闭区间 [start, end]；已对 start < 1 或 start > end 的异常行进行纠正或跳过。",
        true,
        invalidCoordCount
      )
    );
  }

  if (missingParentsSynthesized > 0) {
    issues.push(
      makeIssue(
        "GFF_ORPHAN_PARENTS_SYNTHESIZED",
        "warning",
        `Synthesized ${missingParentsSynthesized} missing parent gene/mRNA row(s)`,
        `为孤立 CDS/exon 自动补齐 ${missingParentsSynthesized} 条缺失的父级 gene/mRNA 行`,
        "Orphan CDS/exon features without parent gene/mRNA definitions would render blank in gene-structure tracks; synthesized minimal parents automatically.",
        "缺失父级 gene/mRNA 定义的孤立 CDS/exon 会导致基因结构图空白，已自动推算边界并补齐父行。",
        true,
        missingParentsSynthesized
      )
    );
  }

  if (strippedSuffixMatches > 0) {
    issues.push(
      makeIssue(
        "GFF_ISOFORM_SUFFIX_ALIGNED",
        "info",
        `Aligned ${strippedSuffixMatches} ID(s) across transcript suffixes (.1 / -T1 / prefix)`,
        `自动消除 ${strippedSuffixMatches} 个转录本后缀（.1 / -T1 / 前缀）失配`,
        `Matched ${matchedIds}/${referenceSeqNames?.length ?? 0} workspace sequences to GFF3 records (${strippedSuffixMatches} via isoform suffix stripping).`,
        `共成功对齐 ${matchedIds}/${referenceSeqNames?.length ?? 0} 条序列（其中 ${strippedSuffixMatches} 条通过去除 .1/-T1 后缀自动匹配）。`,
        true,
        strippedSuffixMatches
      )
    );
  }

  return {
    issues,
    totalFeatures,
    matchedIds,
    strippedSuffixMatches,
    missingParentsSynthesized,
    invalidCoordCount,
    cleanedGff3: finalLines.join("\n") + "\n",
    idMapping,
    hasAutoFixes: issues.some((it) => it.autoFixable)
  };
}
