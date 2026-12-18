import {
  DistanceModel,
  PrimerPreset,
  ProvenanceEvent,
  TreeMethod,
  analyzeNucleic,
  analyzePrimer,
  analyzeProtein,
  auditAndRepairFasta,
  auditAndRepairGff3,
  buildDistanceTree,
  buildMaximumParsimonyTree,
  computeAlignmentStatistics,
  computePairwiseMatrix,
  createAlignmentResult,
  designPrimerPairs,
  findAllCuts,
  findCpGIslands,
  findORFs,
  generateDigestBenchProtocol,
  generateMethodsProvenance,
  generatePcrBenchProtocol,
  getColumnLogoProfile,
  inferSequenceType,
  leafCount,
  parseFasta,
  parseGFF3,
  parseHMMERDomtblout,
  primerPresetParameters,
  serializeNewick,
  simulateDigest,
  standardEnzymes,
  uid
} from "@seqbench/bio-core";

export interface JsonRpcRequest {
  jsonrpc: "2.0";
  id?: string | number | null;
  method: string;
  params?: Record<string, unknown>;
}

export interface JsonRpcResponse {
  jsonrpc: "2.0";
  id: string | number | null;
  result?: unknown;
  error?: { code: number; message: string; data?: unknown };
}

export interface McpToolDefinition {
  name: string;
  description: string;
  inputSchema: Record<string, unknown>;
}

export const MCP_SERVER_INFO = {
  name: "seqbench-mcp",
  version: "0.7.0"
};

export const MCP_PROTOCOL_VERSION = "2024-11-05";

export const MCP_TOOLS: McpToolDefinition[] = [
  {
    name: "seq_audit_and_repair_data",
    description:
      "Pre-import dirty-data self-healing gateway: audits and auto-repairs FASTA (UTF-8 BOM, CRLF, duplicate IDs, verbose headers, illegal non-IUPAC characters, path hygiene) or GFF3/GTF (GTF-to-GFF3 attributes, missing parent gene/mRNA rows, 1-based coordinate anomalies, isoform suffix mismatches).",
    inputSchema: {
      type: "object",
      properties: {
        format: { type: "string", enum: ["fasta", "gff3"] },
        content: { type: "string", description: "Raw FASTA or GFF3/GTF text content" },
        filePath: { type: "string", description: "Optional original file path for non-ASCII/space CLI safety audit" },
        referenceSeqNames: {
          type: "array",
          items: { type: "string" },
          description: "Optional workspace sequence names to align against GFF3 gene/transcript IDs"
        }
      },
      required: ["format", "content"]
    }
  },
  {
    name: "seq_protparam",
    description:
      "Deterministic offline ExPASy ProtParam calculation (length, molecular weight, Bjellqvist pI, Guruprasad instability index, Ikai aliphatic index, Kyte-Doolittle GRAVY, extinction coefficients).",
    inputSchema: {
      type: "object",
      properties: {
        sequence: { type: "string", description: "Amino acid sequence (single-letter IUPAC)" },
        name: { type: "string", description: "Optional protein identifier" }
      },
      required: ["sequence"]
    }
  },
  {
    name: "seq_nucleic_properties",
    description:
      "Deterministic nucleic acid properties: length, GC/AT content, base counts, molecular weight, CpG islands (Gardiner-Garden & Frommer), and ORF finder.",
    inputSchema: {
      type: "object",
      properties: {
        sequence: { type: "string", description: "DNA or RNA sequence" },
        name: { type: "string" },
        minOrfAa: { type: "number", description: "Minimum ORF length in amino acids (default 30)" }
      },
      required: ["sequence"]
    }
  },
  {
    name: "seq_restriction_digest",
    description:
      "Deterministic NEB restriction enzyme cut-site scan and linear/circular digest fragment simulation across 186 curated Type II/IIS enzymes, with optional 20/50 uL wet-lab bench protocol and glycerol star-activity safeguard.",
    inputSchema: {
      type: "object",
      properties: {
        sequence: { type: "string", description: "DNA sequence" },
        enzymes: { type: "array", items: { type: "string" }, description: "NEB enzyme names (e.g. ['EcoRI', 'BamHI'])" },
        name: { type: "string" },
        topology: { type: "string", enum: ["Linear", "Circular"] },
        includeBenchProtocol: { type: "boolean" },
        totalVolumeUl: { type: "number", enum: [20, 50] }
      },
      required: ["sequence", "enzymes"]
    }
  },
  {
    name: "seq_design_primers",
    description:
      "Deterministic SantaLucia (1998) / Owczarzy (2008) salt-corrected PCR and RT-qPCR primer pair design (or single-primer QC), with optional 20/50 uL wet-lab PCR bench protocol.",
    inputSchema: {
      type: "object",
      properties: {
        sequence: { type: "string", description: "Template DNA sequence (or single primer when checkPrimerOnly=true)" },
        name: { type: "string" },
        preset: { type: "string", enum: ["Standard PCR", "RT-qPCR", "Cloning / Full-Length", "Custom"] },
        targetStart: { type: "number" },
        targetEnd: { type: "number" },
        checkPrimerOnly: { type: "boolean" },
        includeBenchProtocol: { type: "boolean" },
        totalVolumeUl: { type: "number", enum: [20, 50] }
      },
      required: ["sequence"]
    }
  },
  {
    name: "seq_alignment_stats",
    description:
      "Deterministic multiple sequence alignment statistics: consensus, IUPAC consensus, identical/variable columns, optional pairwise identity matrix, and on-demand Shannon-bits SeqLogo profiles.",
    inputSchema: {
      type: "object",
      properties: {
        fasta: { type: "string", description: "Aligned FASTA text" },
        includePairwiseMatrix: { type: "boolean" },
        logoColumnsRange: {
          type: "array",
          items: { type: "number" },
          description: "Optional [startCol, endCol] 0-based inclusive range for SeqLogo profiles"
        }
      },
      required: ["fasta"]
    }
  },
  {
    name: "seq_parse_hmmer_and_gff3",
    description:
      "Deterministic parser for HMMER 3 domtblout outputs (hmmsearch/hmmscan) and 9-column GFF3 gene structures (1-based inclusive normalized to 5'->3' strand orientation).",
    inputSchema: {
      type: "object",
      properties: {
        hmmerDomtblout: { type: "string", description: "Raw HMMER --domtblout text" },
        gff3Content: { type: "string", description: "Raw GFF3 text" },
        maxEValue: { type: "number", description: "Maximum i-E value threshold (default 1e-5)" }
      }
    }
  },
  {
    name: "seq_build_tree",
    description:
      "Deterministic pure-code phylogenetic tree inference (NJ, BioNJ, UPGMA, WPGMA, or Fitch Maximum Parsimony with bootstrap) returning standard Newick format.",
    inputSchema: {
      type: "object",
      properties: {
        fasta: { type: "string", description: "Aligned FASTA text (>=3 sequences)" },
        method: { type: "string", enum: ["nj", "bionj", "upgma", "wpgma", "maximumParsimony"] },
        distanceModel: { type: "string", enum: ["pDistance", "jukesCantor", "kimura2P", "tamuraNei", "poisson", "kimuraProtein"] },
        bootstrapReplicates: { type: "number", description: "Bootstrap replicates (0-500, default 100)" },
        seed: { type: "number", description: "Deterministic PRNG seed (default 42)" }
      },
      required: ["fasta"]
    }
  },
  {
    name: "seq_export_provenance",
    description:
      "Generate publication-ready bilingual (English/Chinese) Methods paragraphs, Markdown provenance table, JSON manifest, and verified BibTeX citations from structured analysis events.",
    inputSchema: {
      type: "object",
      properties: {
        workspaceName: { type: "string" },
        sequenceCount: { type: "number" },
        events: { type: "array", items: { type: "object" } }
      },
      required: ["workspaceName", "sequenceCount", "events"]
    }
  }
];

function toolSuccess(payload: unknown): { content: Array<{ type: "text"; text: string }>; structuredContent: unknown } {
  return {
    content: [{ type: "text", text: JSON.stringify(payload, null, 2) }],
    structuredContent: payload
  };
}

function executeTool(name: string, args: Record<string, unknown>): unknown {
  switch (name) {
    case "seq_audit_and_repair_data": {
      const format = String(args.format ?? "fasta");
      const content = String(args.content ?? "");
      if (format === "gff3") {
        const refs = Array.isArray(args.referenceSeqNames) ? args.referenceSeqNames.map(String) : undefined;
        return auditAndRepairGff3(content, refs);
      }
      return auditAndRepairFasta(content, typeof args.filePath === "string" ? args.filePath : undefined);
    }

    case "seq_protparam": {
      const seq = String(args.sequence ?? "");
      const recName = typeof args.name === "string" ? args.name : "Protein";
      return analyzeProtein(seq, recName);
    }

    case "seq_nucleic_properties": {
      const raw = String(args.sequence ?? "").toUpperCase().replace(/[^A-Z\-]/g, "");
      const recName = typeof args.name === "string" ? args.name : "Sequence";
      const rec = {
        id: uid("seq"),
        name: recName,
        description: "",
        rawSequence: raw,
        type: inferSequenceType(raw),
        features: []
      };
      const props = analyzeNucleic(rec);
      const cpg = findCpGIslands(raw);
      const minOrfAa = typeof args.minOrfAa === "number" ? args.minOrfAa : 30;
      const orfs = findORFs(raw, minOrfAa, 1);
      return { properties: props, cpgIslands: cpg, orfs: orfs.slice(0, 50), totalOrfCount: orfs.length };
    }

    case "seq_restriction_digest": {
      const seq = String(args.sequence ?? "");
      const recName = typeof args.name === "string" ? args.name : "DNA";
      const topology = args.topology === "Circular" ? "Circular" : "Linear";
      const reqNames = Array.isArray(args.enzymes) ? args.enzymes.map((e) => String(e).toLowerCase()) : [];
      const enzymes = standardEnzymes.filter((e) => reqNames.includes(e.name.toLowerCase()));
      const cuts = findAllCuts(seq, topology, enzymes);
      const fragments = simulateDigest(seq, enzymes, topology);
      const totalVolumeUl = args.totalVolumeUl === 50 ? 50 : 20;
      const protocol = args.includeBenchProtocol
        ? generateDigestBenchProtocol({
            sequenceName: recName,
            enzymes,
            fragments,
            topology,
            totalVolumeUl
          })
        : undefined;
      return {
        matchedEnzymes: enzymes.map((e) => e.name),
        cutSummaries: cuts.map((c) => ({ enzyme: c.enzyme.name, cutCount: c.cutCount, positions: c.hits.map((h) => h.cutPosition) })),
        fragments,
        benchProtocol: protocol
      };
    }

    case "seq_design_primers": {
      const seq = String(args.sequence ?? "");
      const recName = typeof args.name === "string" ? args.name : "Template";
      if (args.checkPrimerOnly) {
        return { primerMetrics: analyzePrimer(seq) };
      }
      const preset = (typeof args.preset === "string" ? args.preset : "Standard PCR") as PrimerPreset;
      const params = primerPresetParameters(preset, seq.length);
      if (typeof args.targetStart === "number" && typeof args.targetEnd === "number") {
        params.targetStart = args.targetStart;
        params.targetEnd = args.targetEnd;
      }
      const pairs = designPrimerPairs(seq, params);
      const totalVolumeUl = args.totalVolumeUl === 50 ? 50 : 20;
      const protocol =
        args.includeBenchProtocol && pairs.length > 0
          ? generatePcrBenchProtocol({ sequenceName: recName, pair: pairs[0], totalVolumeUl })
          : undefined;
      return { pairCount: pairs.length, topPairs: pairs.slice(0, 10), benchProtocol: protocol };
    }

    case "seq_alignment_stats": {
      const fasta = String(args.fasta ?? "");
      const seqs = parseFasta(fasta);
      if (seqs.length === 0) throw new Error("No valid FASTA records found.");
      const aln = createAlignmentResult({ name: "MCP_Alignment", engine: "mafftAuto", sequences: seqs });
      const stats = computeAlignmentStatistics(seqs, aln.sequenceType);
      const matrix = args.includePairwiseMatrix ? computePairwiseMatrix(aln) : undefined;
      let logoSample: Array<{ col: number; totalBits: number; occupancy: number; letters: unknown[] }> | undefined;
      if (Array.isArray(args.logoColumnsRange) && args.logoColumnsRange.length === 2) {
        const s = Math.max(0, Math.floor(Number(args.logoColumnsRange[0])));
        const e = Math.min(stats.alignmentLength - 1, Math.floor(Number(args.logoColumnsRange[1])));
        logoSample = [];
        for (let c = s; c <= e && logoSample.length < 120; c++) {
          const prof = getColumnLogoProfile(aln, c);
          logoSample.push({ col: c, totalBits: prof.totalBits, occupancy: prof.occupancy, letters: prof.letters });
        }
      }
      return {
        sequenceCount: seqs.length,
        sequenceType: aln.sequenceType,
        alignmentLength: stats.alignmentLength,
        identicalColumns: stats.identicalColumns,
        variableColumns: stats.variableColumns,
        identityPercentage: stats.identityPercentage,
        consensus: stats.consensus.slice(0, 2000),
        iupacConsensus: stats.iupacConsensus.slice(0, 2000),
        pairwiseMatrix: matrix,
        logoSample
      };
    }

    case "seq_parse_hmmer_and_gff3": {
      const maxE = typeof args.maxEValue === "number" ? args.maxEValue : 1e-5;
      const hmmerHits =
        typeof args.hmmerDomtblout === "string" && args.hmmerDomtblout.trim()
          ? parseHMMERDomtblout(args.hmmerDomtblout, "hmmsearch", {}, maxE)
          : undefined;
      const gff3 =
        typeof args.gff3Content === "string" && args.gff3Content.trim()
          ? parseGFF3(args.gff3Content, "mcp_input.gff3")
          : undefined;
      return {
        hmmer: hmmerHits
          ? {
              totalHits: hmmerHits.length,
              hits: hmmerHits.slice(0, 200)
            }
          : undefined,
        gff3: gff3
          ? {
              totalGenesParsed: gff3.totalGenesParsed,
              sampleGenes: gff3.records.slice(0, 50)
            }
          : undefined
      };
    }

    case "seq_build_tree": {
      const fasta = String(args.fasta ?? "");
      const seqs = parseFasta(fasta);
      if (seqs.length < 3) throw new Error("At least 3 aligned sequences are required for tree inference.");
      const aln = createAlignmentResult({ name: "MCP_Tree_Input", engine: "mafftAuto", sequences: seqs });
      const method = (typeof args.method === "string" ? args.method : "bionj") as TreeMethod;
      const model = (
        typeof args.distanceModel === "string"
          ? args.distanceModel
          : aln.sequenceType === "protein"
            ? "poisson"
            : "kimura2P"
      ) as DistanceModel;
      const bs = Math.max(0, Math.min(500, typeof args.bootstrapReplicates === "number" ? args.bootstrapReplicates : 100));
      const seed = typeof args.seed === "number" ? args.seed : 42;
      const root =
        method === "maximumParsimony"
          ? buildMaximumParsimonyTree(aln, bs, seed)
          : buildDistanceTree(aln, method as "nj" | "bionj" | "upgma" | "wpgma", model, bs, seed);
      return {
        method,
        distanceModel: method === "maximumParsimony" ? "parsimony" : model,
        bootstrapReplicates: bs,
        taxaCount: leafCount(root),
        newick: serializeNewick(root)
      };
    }

    case "seq_export_provenance": {
      const workspaceName = String(args.workspaceName ?? "Workspace");
      const sequenceCount = typeof args.sequenceCount === "number" ? args.sequenceCount : 0;
      const events = (Array.isArray(args.events) ? args.events : []) as ProvenanceEvent[];
      return generateMethodsProvenance({ workspaceName, sequenceCount, events }, MCP_SERVER_INFO.version);
    }

    default:
      throw new Error(`Unknown MCP tool: ${name}`);
  }
}

export function handleMcpRequest(req: JsonRpcRequest): JsonRpcResponse | null {
  const id = req.id ?? null;
  if (req.method === "notifications/initialized") {
    return null;
  }
  if (req.method === "ping") {
    return { jsonrpc: "2.0", id, result: {} };
  }
  if (req.method === "initialize") {
    return {
      jsonrpc: "2.0",
      id,
      result: {
        protocolVersion: MCP_PROTOCOL_VERSION,
        capabilities: { tools: {} },
        serverInfo: MCP_SERVER_INFO
      }
    };
  }
  if (req.method === "tools/list") {
    return {
      jsonrpc: "2.0",
      id,
      result: { tools: MCP_TOOLS }
    };
  }
  if (req.method === "tools/call") {
    const params = req.params ?? {};
    const toolName = String(params.name ?? "");
    const toolArgs = (params.arguments && typeof params.arguments === "object"
      ? params.arguments
      : {}) as Record<string, unknown>;
    try {
      const data = executeTool(toolName, toolArgs);
      return { jsonrpc: "2.0", id, result: toolSuccess(data) };
    } catch (err) {
      return {
        jsonrpc: "2.0",
        id,
        result: {
          isError: true,
          content: [{ type: "text", text: `Error executing ${toolName}: ${(err as Error).message}` }]
        }
      };
    }
  }
  return {
    jsonrpc: "2.0",
    id,
    error: { code: -32601, message: `Method not found: ${req.method}` }
  };
}
