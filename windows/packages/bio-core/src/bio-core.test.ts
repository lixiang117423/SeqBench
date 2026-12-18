import { describe, expect, it } from "vitest";
import { deflateRawSync, deflateSync as zlibDeflateSync } from "node:zlib";
import {
  ALL_DISTANCE_MODELS,
  INTERPRO_DATABASE_OPTIONS,
  MAX_CANVAS_CSS_SIDE,
  MAX_SCROLL_CSS_EXTENT,
  VIRTUAL_PADDING_CELL_THRESHOLD,
  analyzeNucleic,
  analyzePrimer,
  analyzeProtein,
  availableThreadChoices,
  autoCurateInterProDomains,
  blastScoreTier,
  buildDistanceTree,
  buildMaximumParsimonyTree,
  calculatePrimerTm,
  candidateLookupKeys,
  clampCanvasViewport,
  computeAlignmentLayoutMetrics,
  computeAlignmentStatistics,
  computeColumnLogoProfile,
  computeDistanceMatrix,
  computePairwiseMatrix,
  computeVisibleWindow,
  cpgIslandsToTSV,
  createAlignmentResult,
  createUnalignedWorkspace,
  decodeWorkspaceFromBase64,
  decodeWorkspace,
  defaultGeneFamilyFigureConfig,
  defaultHalfThreads,
  demoDNASequences,
  demoProteinSequences,
  designPrimerPairs,
  encodeWorkspaceBase64,
  encodeWorkspace,
  exportTreeSVG,
  findCpGIslands,
  findORFs,
  findAllCuts,
  findPrimerBindingSites,
  formatClustal,
  generateMethodsProvenance,
  getColumnLogoProfile,
  hmmerDisplayAccession,
  hmmerHitsToFeatures,
  hmmerReportToInterProAnalyses,
  hydropathyProfile,
  iupacReverseComplement,
  leafCount,
  matchGFF3Record,
  midpointRoot,
  normalizedGelMigration,
  packDomainLanes,
  pairwiseMatrixToDelimited,
  parseBlastXML,
  parseFasta,
  parseGenBank,
  parseGFF3,
  parseHMMERDomtblout,
  parseInterProJSON,
  parseSnapGene,
  parseNewick,
  predictHairpin,
  predictPrimerDimer,
  primerPresetParameters,
  proteinPropertiesSummaryText,
  proteinPropertiesToTSV,
  progressiveAlign,
  renderBlastGraphicSummarySVG,
  renderGeneFamilyFigure,
  renderInterProDomainSVG,
  renderPublicationDomainFigure,
  renderVirtualGelSVG,
  rerootOutgroup,
  reverseComplement,
  searchIUPACMotif,
  serializeNewick,
  simulateDigest,
  slidingWindowProfile,
  standardEnzymes,
  suggestedDomainShortLabel,
  totalBranchLength,
  translateAlignmentInPlace,
  translateSequence
} from "./index";
import type { HMMERReport, GFF3ParseResult } from "./index";
import { parseBlastJSON2, parseBlastOutfmt6 } from "./blast";
import { defaultConditions } from "./primerDesign";
import type { TreeResult, SequenceRecord } from "./models";

describe("@seqbench/bio-core", () => {
  it("parses FASTA with BOM/CRLF and GenBank features", () => {
    const fa = "\uFEFF>Seq1 desc\r\nATG-GCT\r\n>Seq2\r\nATG-GCA\r\n";
    const recs = parseFasta(fa);
    expect(recs).toHaveLength(2);
    expect(recs[0].name).toBe("Seq1");
    expect(recs[0].rawSequence).toBe("ATG-GCT");

    const gb = `LOCUS       TestGene 15 bp DNA linear\nDEFINITION  Demo gene\nFEATURES             Location/Qualifiers\n     CDS             1..15\n                     /gene="WRKY1"\nORIGIN\n        1 atggctgaag gttaa\n//\n`;
    const gRecs = parseGenBank(gb);
    expect(gRecs).toHaveLength(1);
    expect(gRecs[0].name).toBe("TestGene");
    expect(gRecs[0].features[0].label).toBe("WRKY1");
  });

  it("handles reverse complement, translation, ORFs, and IUPAC motif search", () => {
    expect(reverseComplement("ATGRY")).toBe("RYCAT");
    expect(translateSequence("ATGGCTGAA", 1, 1)).toBe("MAE");
    const dna = demoDNASequences()[0].rawSequence;
    const orfs = findORFs(dna + "TAA", 20, 1);
    expect(orfs.length).toBeGreaterThan(0);
    const hits = searchIUPACMotif("ATGGCTAGCATG", "ATGR", true);
    expect(hits.length).toBeGreaterThan(0);
  });

  it("computes IUPAC consensus, SeqLogo bits/frequencies, and pairwise matrix", () => {
    const seqs = parseFasta(">S1\nAAAA-\n>S2\nAAC--\n>S3\nAGG--\n>S4\nAGT--\n");
    const stats = computeAlignmentStatistics(seqs, "dna");
    expect(stats.logoColumns[0].totalBits).toBeCloseTo(2.0, 5);
    expect(stats.logoColumns[1].totalBits).toBeCloseTo(1.0, 5);
    expect(stats.logoColumns[2].totalBits).toBeCloseTo(0.0, 5);
    expect(stats.logoColumns[3].occupancy).toBeCloseTo(0.25, 5);
    expect(stats.logoColumns[3].totalBits).toBeCloseTo(0.5, 5);
    expect(stats.logoColumns[4].letters).toHaveLength(0);

    const aln = createAlignmentResult({ name: "Test", engine: "mafftAuto", sequences: seqs });
    const mat = computePairwiseMatrix(aln);
    expect(pairwiseMatrixToDelimited(mat, "\t")).toContain("Sequence\tS1\tS2\tS3\tS4");
    expect(formatClustal(aln)).toContain("CLUSTAL W");
  });

  it("runs built-in progressive aligner on DNA and Protein and in-place translation", () => {
    const dna = demoDNASequences().slice(0, 5);
    const aligned = progressiveAlign(dna, "dna");
    const len = aligned[0].rawSequence.length;
    expect(aligned.every((s) => s.rawSequence.length === len)).toBe(true);
    const aln = createAlignmentResult({ name: "Prog", engine: "builtInProgressive", sequences: aligned });
    const aa = translateAlignmentInPlace(aln, 1, 1);
    expect(aa.sequenceType).toBe("protein");

    const prot = demoProteinSequences().slice(0, 4);
    const pAligned = progressiveAlign(prot, "protein");
    const pLen = pAligned[0].rawSequence.length;
    expect(pAligned.every((s) => s.rawSequence.length === pLen)).toBe(true);
  });

  it("builds NJ, BioNJ, ultrametric UPGMA, WPGMA, Maximum Parsimony, and exports SVG", () => {
    const seqs = demoDNASequences();
    const aln = createAlignmentResult({ name: "Demo", engine: "mafftAuto", sequences: seqs });
    const raw = seqs.map((s) => s.rawSequence);
    const cols = Array.from({ length: aln.statistics.alignmentLength }, (_, i) => i);
    for (const model of ALL_DISTANCE_MODELS) {
      const dm = computeDistanceMatrix(raw, cols, model);
      expect(dm[0][0]).toBe(0);
      expect(dm[0][1]).toBeCloseTo(dm[1][0], 10);
    }

    const bionj = buildDistanceTree(aln, "bionj", "tamuraNei", 20, 42);
    expect(leafCount(bionj)).toBe(seqs.length);

    const upgma = buildDistanceTree(aln, "upgma", "jukesCantor", 20, 42);
    const dists: number[] = [];
    const walk = (n: typeof upgma, acc: number) => {
      const d = acc + (n.branchLength ?? 0);
      if (n.children.length === 0) dists.push(d);
      else n.children.forEach((c) => walk(c, d));
    };
    walk(upgma, 0);
    for (const d of dists) expect(d).toBeCloseTo(dists[0], 5);

    const wpgma = buildDistanceTree(aln, "wpgma", "kimura2P", 10, 42);
    expect(leafCount(wpgma)).toBe(seqs.length);

    const mp = buildMaximumParsimonyTree(aln, 20, 42);
    expect(leafCount(mp)).toBe(seqs.length);
    expect(totalBranchLength(mp)).toBeGreaterThan(0);

    const nwk = serializeNewick(bionj);
    const reparsed = parseNewick(nwk);
    expect(leafCount(reparsed)).toBe(seqs.length);
    const mid = midpointRoot(reparsed);
    const firstLeaf = (function findLeaf(n: typeof mid): string {
      return n.children.length === 0 ? n.id : findLeaf(n.children[0]);
    })(mid);
    const rerooted = rerootOutgroup(mid, firstLeaf);
    expect(leafCount(rerooted)).toBe(seqs.length);

    const svg = exportTreeSVG(mid, { layoutMode: "rectangular", branchStyle: "phylogram", showSupport: true, supportThreshold: 50 });
    expect(svg).toContain("<svg");
    expect(svg).toContain("Gmax_WRKY1_A");
  });

  it("computes default half CPU threads cleanly", () => {
    expect(defaultHalfThreads(10)).toBe(5);
    expect(defaultHalfThreads(1)).toBe(1);
    expect(availableThreadChoices(10)).toContain(5);
    expect(availableThreadChoices(10)).toContain(10);
  });
});

describe("Wave 1 bio engines", () => {
  it("round-trips a .seqbench workspace with SQBW01 + raw DEFLATE", () => {
    const snapshot = {
      schemaVersion: 2,
      savedAt: "2026-12-18T08:00:00Z",
      workspaceName: "Demo",
      sequences: [{ id: "s1", name: "Seq1", description: "", rawSequence: "ATGC", type: "dna" as const, features: [] }],
      alignments: [],
      trees: []
    };
    const encoded = encodeWorkspace(snapshot);
    expect(new TextDecoder().decode(encoded.subarray(0, 7))).toBe("SQBW01\n");
    // Swift NSData.compressed(.zlib) emits raw DEFLATE, not zlib-wrapped (no 78 9c header).
    expect(encoded[7]).not.toBe(0x78);
    const decoded = decodeWorkspace(encoded);
    expect(decoded.workspaceName).toBe("Demo");
    expect(decoded.sequences[0].rawSequence).toBe("ATGC");
  });

  it("decodes independent raw-DEFLATE bytes (Node zlib, Swift-equivalent) and zlib fallback", () => {
    const json = JSON.stringify({ schemaVersion: 2, workspaceName: "Swift", sequences: [], alignments: [], trees: [] });
    const rawDeflate = deflateRawSync(Buffer.from(json, "utf8"));
    const header = new TextEncoder().encode("SQBW01\n");
    const file = new Uint8Array(header.length + rawDeflate.length);
    file.set(header, 0);
    file.set(rawDeflate, header.length);
    expect(decodeWorkspace(file).workspaceName).toBe("Swift");

    const zlibWrapped = zlibDeflateSync(Buffer.from(json, "utf8"));
    expect(zlibWrapped[0]).toBe(0x78);
    const zlibFile = new Uint8Array(header.length + zlibWrapped.length);
    zlibFile.set(header, 0);
    zlibFile.set(zlibWrapped, header.length);
    expect(decodeWorkspace(zlibFile).workspaceName).toBe("Swift");

    expect(decodeWorkspace(new TextEncoder().encode(json)).workspaceName).toBe("Swift");
  });

  it("computes ExPASy ProtParam values accurately", () => {
    const ala = analyzeProtein("A");
    expect(ala.molecularWeightDa).toBeCloseTo(89.0941, 3);
    expect(ala.theoreticalPI).toBeCloseTo(5.57, 1);
    expect(ala.aliphaticIndex).toBeCloseTo(100, 5);
    expect(ala.gravy).toBeCloseTo(1.8, 5);
    expect(ala.extinctionCoeffReduced).toBe(0);

    const mae = analyzeProtein("MAE");
    expect(mae.molecularWeightDa).toBeCloseTo(349.4022, 3);
    expect(mae.instabilityIndex).toBeCloseTo(47.8, 1);
    expect(mae.isStable).toBe(false);

    const all = analyzeProtein("ACDEFGHIKLMNPQRSTVWY");
    expect(all.composition).toHaveLength(20);
    expect(all.composition.every((c) => c.count === 1)).toBe(true);
    expect(hydropathyProfile("AAAAA", 3).map((p) => p.score)).toEqual([1.8, 1.8, 1.8]);
  });

  it("computes nucleic composition, GC windows, and CpG islands", () => {
    const record: SequenceRecord = { id: "n1", name: "ATGC", description: "", rawSequence: "ATGC", type: "dna", features: [] };
    const props = analyzeNucleic(record);
    expect(props.gcPercent).toBeCloseTo(50, 5);
    expect(props.ssMWKDa).toBeCloseTo(1.25382, 5);
    expect(props.dsMWKDa).toBeCloseTo(2.50764, 5);

    const cpgSeq = "CG".repeat(150);
    const islands = findCpGIslands(cpgSeq, 200, 0.5, 0.6);
    expect(islands.length).toBeGreaterThan(0);
    expect(islands[0].length).toBeGreaterThanOrEqual(200);
    expect(slidingWindowProfile("A".repeat(100) + "G".repeat(100), 50, 50).length).toBeGreaterThan(0);
  });

  it("scans restriction sites and simulates linear/circular digests", () => {
    expect(standardEnzymes.length).toBeGreaterThanOrEqual(170);
    expect(iupacReverseComplement("ATGRY")).toBe("RYCAT");
    const eco = standardEnzymes.find((e) => e.name === "EcoRI")!;
    const cuts = findAllCuts("GAATTC", "Linear", [eco]);
    expect(cuts[0].hits).toHaveLength(1);
    expect(cuts[0].hits[0].cutPosition).toBe(1);
    const frags = simulateDigest("GAATTC", [eco], "Linear");
    expect(frags.map((f) => f.length)).toEqual([5, 1]);
    const circ = simulateDigest("GAATTC", [eco], "Circular");
    expect(circ[0].length).toBe(6);
    expect(normalizedGelMigration(10000, 1.0)).toBeLessThan(normalizedGelMigration(100, 1.0));
    expect(renderVirtualGelSVG(frags)).toContain("<svg");
  });

  it("designs primers with SantaLucia/Owczarzy thermodynamics", () => {
    expect(calculatePrimerTm("ACGTACGTACGTACGTACGT", defaultConditions())).toBeGreaterThan(40);
    const metrics = analyzePrimer("ACGTACGTACGTACGTACGT");
    expect(metrics.length).toBe(20);
    expect(metrics.gcPercent).toBeCloseTo(50, 2);
    const hits = findPrimerBindingSites("ACGTACGTAC", "TTTTACGTACGTACTTTTT", 0);
    expect(hits.some((h) => h.mismatches === 0)).toBe(true);
    const template = "ATGC".repeat(150);
    const pairs = designPrimerPairs(template, primerPresetParameters("RT-qPCR", template.length));
    expect(pairs.length).toBeGreaterThan(0);
    expect(pairs[0].forwardStart).toBeGreaterThan(0);
  });

  it("parses BLAST JSON2, outfmt 6, and renders graphic summary", () => {
    const json = JSON.stringify({
      BlastOutput2: [{
        report: {
          program: "blastp", version: "BLASTP 2.15.0+",
          search_target: { db: "nr" },
          results: {
            search: {
              query_id: "q1", query_title: "WRKY1", query_len: 300,
              hits: [{
                num: 1, len: 500,
                description: [{ id: "NP_001", accession: "NP_001", title: "WRKY1 protein", taxid: 3847, sciname: "Glycine max" }],
                hsps: [{ num: 1, bit_score: 120, score: 300, evalue: 1e-30, identity: 200, positive: 240, gaps: 2, align_len: 250, query_from: 10, query_to: 250, hit_from: 20, hit_to: 260, qseq: "MAAAA", hseq: "MAAAA", midline: "|||||" }]
              }],
              stat: { db_num: 1000, db_len: 1000000 }
            }
          }
        }
      }]
    });
    const queries = parseBlastJSON2(json, "blastp", "nr", false);
    expect(queries).toHaveLength(1);
    expect(queries[0].hits[0].accession).toBe("NP_001");
    expect(blastScoreTier(queries[0].hits[0].hsps[0].bitScore)).toBe("s80to200");
    expect(renderBlastGraphicSummarySVG(queries[0])).toContain("<svg");

    const outfmt6 = "q1\tNP_001\t90.00\t100\t0\t0\t1\t100\t1\t100\t1e-20\t150\n";
    const q6 = parseBlastOutfmt6(outfmt6, "blastp", "nr", 100);
    expect(q6[0].hits[0].hsps[0].identity).toBe(90);
  });

  it("parses InterProScan JSON, curates domains, and renders SVG", () => {
    expect(INTERPRO_DATABASE_OPTIONS).toHaveLength(24);
    const json = JSON.stringify({
      "interproscan-version": "5.69-101.0",
      results: [{
        sequence: "MAAAAAAA",
        matches: [{
          signature: {
            accession: "PF03106", name: "WRKY", description: "WRKY domain",
            signatureLibraryRelease: { library: "Pfam", version: "35.0" },
            entry: { accession: "IPR003657", name: "WRKY domain", type: "Domain" }
          },
          locations: [{ start: 5, end: 60, evalue: 1e-20, score: 40, "location-fragments": [{ start: 5, end: 60 }] }]
        }]
      }]
    });
    const analysis = parseInterProJSON(json, {
      sourceSequenceID: "s1", sequenceName: "WRKY1", submittedType: "p",
      submittedLength: 300, submittedSequence: "MAAAAAAA", jobID: "job-1"
    });
    expect(analysis.hits).toHaveLength(1);
    expect(analysis.hits[0].interProAccession).toBe("IPR003657");
    const curated = autoCurateInterProDomains(analysis);
    expect(curated.size).toBe(1);
    expect(renderInterProDomainSVG([analysis])).toContain("<svg");
    expect(renderPublicationDomainFigure([analysis], curated)).toContain("WRKY");
  });

  it("parses HMMER domtblout in both hmmsearch and hmmscan orientations", () => {
    const record: SequenceRecord = { id: "s1", name: "WRKY1", description: "", rawSequence: "M".repeat(300), type: "protein", features: [] };
    const idToRecord = { seq_0: record };
    const hmmsearch = "seq_0 - 300 WRKY PF03106 50 1e-20 120.5 0.1 1 1 1e-25 1e-25 90.0 0.0 1 50 5 40 8 42 0.93 WRKY domain";
    const h1 = parseHMMERDomtblout(hmmsearch, "hmmsearch", idToRecord);
    expect(h1).toHaveLength(1);
    expect(h1[0].sequenceName).toBe("WRKY1");
    expect(h1[0].hmmName).toBe("WRKY");
    expect(h1[0].envFrom).toBe(8);
    expect(hmmerDisplayAccession(h1[0])).toBe("PF03106");

    const hmmscan = "WRKY PF03106 50 seq_0 - 300 1e-20 120.5 0.1 1 1 1e-25 1e-25 90.0 0.0 1 50 5 40 8 42 0.93 WRKY domain";
    const h2 = parseHMMERDomtblout(hmmscan, "hmmscan", idToRecord);
    expect(h2[0].sequenceName).toBe("WRKY1");
    expect(h2[0].hmmName).toBe("WRKY");
  });

  it("parses GFF3 with minus-strand 5'->3' normalization", () => {
    const gff = [
      "##gff-version 3",
      "chr1\ttest\tmRNA\t100\t200\t.\t-\t.\tID=t1;Name=Gene1",
      "chr1\ttest\tCDS\t100\t120\t.\t-\t0\tParent=t1",
      "chr1\ttest\tCDS\t180\t200\t.\t-\t0\tParent=t1"
    ].join("\n");
    const result = parseGFF3(gff, "test.gff3");
    expect(result.records).toHaveLength(1);
    const rec = result.records[0];
    expect(rec.strand).toBe("-");
    expect(rec.cdsLength).toBe(42);
    expect(rec.segments.map((s) => [s.relativeStart, s.relativeEnd])).toEqual([[0, 21], [80, 101]]);
    expect(candidateLookupKeys("AtWRKY1_AT2G04880.1")).toContain("at2g04880");
  });

  it("parses a minimal SnapGene binary TLV stream", () => {
    const cookie = new Uint8Array([9, 0, 0, 0, 14, ...new TextEncoder().encode("SnapGene"), 0, 1, 0, 0, 0, 0]);
    const seqPayload = new Uint8Array([0, ...new TextEncoder().encode("ATGATGGCT")]);
    const seqPacket = new Uint8Array([0, 0, 0, 0, seqPayload.length, ...seqPayload]);
    const data = new Uint8Array(cookie.length + seqPacket.length);
    data.set(cookie, 0);
    data.set(seqPacket, cookie.length);
    const record = parseSnapGene(data, "MyConstruct");
    expect(record.name).toBe("MyConstruct");
    expect(record.rawSequence).toBe("ATGATGGCT");
    expect(record.type).toBe("dna");
  });

  it("renders a 3-panel Tree + Domain + Gene Structure SVG", () => {
    const tree: TreeResult = {
      id: "t1", name: "demo", method: "nj", createdAt: "2026-12-18T00:00:00Z",
      root: {
        id: "n1", name: "root", children: [
          { id: "l1", name: "Gmax1", children: [], branchLength: 0.1 },
          { id: "l2", name: "Gmax2", children: [], branchLength: 0.1 }
        ]
      },
      originalRoot: {
        id: "n1", name: "root", children: [
          { id: "l1", name: "Gmax1", children: [], branchLength: 0.1 },
          { id: "l2", name: "Gmax2", children: [], branchLength: 0.1 }
        ]
      },
      newick: "(Gmax1:0.1,Gmax2:0.1);",
      commandLine: "",
      stderrLog: ""
    };
    const report: HMMERReport = {
      id: "h1", createdAt: "2026-12-18T00:00:00Z", mode: "hmmsearch", hmmerVersion: "3.4",
      hmmProfileNames: ["WRKY"], thresholdSummary: "E <= 1e-5",
      sequenceLengths: { s1: 300, s2: 300 },
      commandLineSummary: "",
      hits: [
        { id: "d1", sequenceID: "s1", sequenceName: "Gmax1", sequenceLength: 300, hmmName: "WRKY", hmmAccession: "PF03106", hmmLength: 50, fullSeqEValue: 1e-20, fullSeqScore: 120, domainIndex: 1, domainTotal: 1, cEValue: 1e-25, iEValue: 1e-25, domainScore: 90, hmmFrom: 1, hmmTo: 50, aliFrom: 10, aliTo: 60, envFrom: 10, envTo: 60, accuracy: 0.9, description: "WRKY domain" }
      ]
    };
    const gff: GFF3ParseResult = {
      sourceFileName: "genes.gff3", totalGenesParsed: 1,
      records: [{
        geneID: "g1", transcriptID: "t1", seqid: "chr1", strand: "+",
        genomicStart: 1, genomicEnd: 300, geneLength: 300,
        segments: [
          { kind: "five_prime_UTR", relativeStart: 0, relativeEnd: 20, genomicStart: 1, genomicEnd: 20 },
          { kind: "CDS", relativeStart: 20, relativeEnd: 120, genomicStart: 21, genomicEnd: 120 },
          { kind: "three_prime_UTR", relativeStart: 120, relativeEnd: 300, genomicStart: 121, genomicEnd: 300 }
        ],
        introns: [{ start: 20, end: 30 }], exonCount: 2, cdsLength: 100
      }],
      recordsByNormalizedKey: { gmax1: {
        geneID: "g1", transcriptID: "t1", seqid: "chr1", strand: "+",
        genomicStart: 1, genomicEnd: 300, geneLength: 300,
        segments: [],
        introns: [], exonCount: 1, cdsLength: 100
      } }
    };
    const sequences: SequenceRecord[] = [
      { id: "s1", name: "Gmax1", description: "", rawSequence: "M".repeat(300), type: "protein", features: [] },
      { id: "s2", name: "Gmax2", description: "", rawSequence: "M".repeat(300), type: "protein", features: [] }
    ];
    const svg = renderGeneFamilyFigure(tree, report, undefined, gff, sequences, defaultGeneFamilyFigureConfig());
    expect(svg).toContain("<svg");
    expect(svg).toContain("Conserved Domains");
    expect(svg).toContain("Gene Structure");
    expect(svg).toContain("Gmax1");
  });

  it("generates Methods provenance with verified BibTeX", () => {
    const bundle = generateMethodsProvenance({
      workspaceName: "WRKY",
      sequenceCount: 10,
      events: [{
        id: "p1", timestamp: "2026-12-18T00:00:00Z", category: "hmmer", toolName: "HMMER (hmmsearch)",
        toolVersion: "3.4", isBundled: true, parameters: { profiles: "WRKY" },
        inputSummary: "10 sequences", outputSummary: "12 domain hits", citationKeys: ["hmmer"]
      }]
    });
    expect(bundle.methodsParagraphEN).toContain("SeqBench");
    expect(bundle.bibtex).toContain("Eddy2011HMMER");
    expect(bundle.provenanceMarkdownTable).toContain("hmmsearch");
    expect(JSON.parse(bundle.manifestJSON).citationKeys).toEqual(["hmmer"]);
  });

  it("exports ProtParam TSV and CpG island TSV", () => {
    const tsv = proteinPropertiesToTSV([analyzeProtein("MAE", "Test")]);
    expect(tsv).toContain("Theoretical_pI");
    expect(tsv).toContain("Test");
    const cpgTsv = cpgIslandsToTSV([{ id: "c1", start: 1, end: 200, length: 200, gcPercent: 60, cpgCount: 30, obsExpRatio: 0.7 }], "Seq");
    expect(cpgTsv).toContain("Obs_Exp_Ratio");
    expect(cpgTsv).toContain("CpG_Island_1");
  });

  it("parses BLAST XML and predicts primer secondary structure", () => {
    const xml = [
      "<BlastOutput>",
      "<BlastOutput_program>blastn</BlastOutput_program>",
      "<BlastOutput_version>BLASTN 2.15.0+</BlastOutput_version>",
      "<BlastOutput_db>nt</BlastOutput_db>",
      "<Iteration>",
      "<Iteration_query-ID>q1</Iteration_query-ID>",
      "<Iteration_query-def>q1</Iteration_query-def>",
      "<Iteration_query-len>100</Iteration_query-len>",
      "<Hit><Hit_num>1</Hit_num><Hit_id>ref</Hit_id><Hit_def>ref seq</Hit_def><Hit_accession>AC123456</Hit_accession><Hit_len>200</Hit_len>",
      "<Hsp><Hsp_num>1</Hsp_num><Hsp_bit-score>100</Hsp_bit-score><Hsp_score>250</Hsp_score><Hsp_evalue>1e-20</Hsp_evalue><Hsp_identity>90</Hsp_identity><Hsp_gaps>0</Hsp_gaps><Hsp_align-len>100</Hsp_align-len><Hsp_query-from>1</Hsp_query-from><Hsp_query-to>100</Hsp_query-to><Hsp_hit-from>1</Hsp_hit-from><Hsp_hit-to>100</Hsp_hit-to><Hsp_qseq>ACGT</Hsp_qseq><Hsp_hseq>ACGT</Hsp_hseq><Hsp_midline>||||</Hsp_midline></Hsp>",
      "</Hit>",
      "</Iteration>",
      "</BlastOutput>"
    ].join("");
    const queries = parseBlastXML(xml, "blastn", "nt", false);
    expect(queries[0].hits[0].accession).toBe("AC123456");
    expect(predictHairpin("AAAAAAAAAACCCCCCCCCC")).toBeNull();
    expect(predictPrimerDimer("AAAAACCCCCGGGGGTTTTT", "AAAAACCCCCGGGGGTTTTT")).not.toBeNull();
  });

  it("converts HMMER hits to features and InterPro analyses", () => {
    const record: SequenceRecord = { id: "s1", name: "WRKY1", description: "", rawSequence: "M".repeat(300), type: "protein", features: [] };
    const report: HMMERReport = {
      id: "h1", createdAt: "2026-12-18T00:00:00Z", mode: "hmmsearch", hmmerVersion: "3.4",
      hmmProfileNames: ["WRKY"], thresholdSummary: "E <= 1e-5",
      sequenceLengths: { s1: 300 }, commandLineSummary: "",
      hits: [{
        id: "d1", sequenceID: "s1", sequenceName: "WRKY1", sequenceLength: 300, hmmName: "WRKY",
        hmmAccession: "PF03106", hmmLength: 50, fullSeqEValue: 1e-20, fullSeqScore: 120,
        domainIndex: 1, domainTotal: 1, cEValue: 1e-25, iEValue: 1e-25, domainScore: 90,
        hmmFrom: 1, hmmTo: 50, aliFrom: 10, aliTo: 60, envFrom: 10, envTo: 60,
        accuracy: 0.9, description: "WRKY domain"
      }]
    };
    const feats = hmmerHitsToFeatures(report, "s1");
    expect(feats[0].start).toBe(10);
    expect(feats[0].end).toBe(60);
    const analyses = hmmerReportToInterProAnalyses(report, [record]);
    expect(analyses[0].hits[0].signatureAccession).toBe("PF03106");
  });

  it("digests circular DNA with two sites and wraps across origin", () => {
    const eco = standardEnzymes.find((e) => e.name === "EcoRI")!;
    const frags = simulateDigest("GAATTCAAAAAGAATTC", [eco], "Circular");
    expect(frags).toHaveLength(2);
    expect(frags.reduce((a, f) => a + f.length, 0)).toBe(17);
    expect(frags.some((f) => f.wrapsOrigin)).toBe(true);
  });

  it("matches GFF3 records and filters by ID", () => {
    const gff = [
      "chr1\ttest\tgene\t1\t100\t.\t+\t.\tID=gene1;Name=WRKY1",
      "chr1\ttest\tmRNA\t1\t100\t.\t+\t.\tID=t1;Parent=gene1;Name=WRKY1",
      "chr1\ttest\tCDS\t10\t90\t.\t+\t0\tParent=t1"
    ].join("\n");
    const result = parseGFF3(gff, "genes.gff3");
    expect(matchGFF3Record("WRKY1", result)?.geneID).toBe("gene1");
    const filtered = parseGFF3(gff, "genes.gff3", new Set(["gene1"]));
    expect(filtered.totalGenesParsed).toBe(1);
  });

  it("packs overlapping domains and rounds-trips workspace base64", () => {
    const hits = [
      { id: "a", library: "Pfam", signatureAccession: "PF1", start: 10, end: 50, fragments: [], goTerms: [], pathways: [] },
      { id: "b", library: "Pfam", signatureAccession: "PF2", start: 55, end: 90, fragments: [], goTerms: [], pathways: [] }
    ];
    expect(packDomainLanes(hits)).toHaveLength(1);
    expect(suggestedDomainShortLabel({ ...hits[0], interProName: "WRKY transcription factor domain", signatureName: "WRKY domain" })).toBe("WRKY transcription factor");
    const snapshot = { schemaVersion: 2, savedAt: "2026-12-18T00:00:00Z", workspaceName: "B64", sequences: [], alignments: [], trees: [] };
    const b64 = encodeWorkspaceBase64(snapshot);
    expect(decodeWorkspaceFromBase64(b64).workspaceName).toBe("B64");
  });

  it("reports stability threshold and formats summary text", () => {
    const aa = analyzeProtein("AA");
    expect(aa.instabilityIndex).toBeCloseTo(5.0, 5);
    expect(aa.isStable).toBe(true);
    const summary = proteinPropertiesSummaryText(aa);
    expect(summary).toContain("Stable");
  });

  it("handles 166x82,424 large unaligned datasets with virtual right-padding and lazy SeqLogo", () => {
    const nSeq = 166;
    const maxLen = 82424;
    expect(nSeq * maxLen).toBeGreaterThan(VIRTUAL_PADDING_CELL_THRESHOLD);

    const longSeq = "ACGT".repeat(maxLen / 4);
    const shortSeq = "ACGT".repeat(250); // 1,000 bp
    const seqs = Array.from({ length: nSeq }, (_, i) => ({
      id: `seq_${i}`,
      name: `Gene_${i + 1}`,
      description: "",
      rawSequence: i === 0 ? longSeq : shortSeq,
      type: "dna" as const,
      features: []
    }));

    const t0 = performance.now();
    const ws = createUnalignedWorkspace("Large_166x82424", seqs);
    const elapsedMs = performance.now() - t0;

    // 虚拟右填充：短序列不被物化填充到 82,424 bp
    expect(ws.engine).toBe("unaligned");
    expect(ws.sequences[0].rawSequence.length).toBe(maxLen);
    expect(ws.sequences[1].rawSequence.length).toBe(1000);
    expect(ws.statistics.alignmentLength).toBe(maxLen);
    // 超大矩阵延迟计算 SeqLogo，不预分配 82,424 个对象
    expect(ws.statistics.logoColumns).toHaveLength(0);
    expect(elapsedMs).toBeLessThan(1500);

    // 按需计算的 SeqLogo 与精确公式一致
    const col0 = getColumnLogoProfile(ws, 0);
    const col0Direct = computeColumnLogoProfile(ws.sequences, 0, "dna");
    expect(col0.totalBits).toBeCloseTo(2.0, 5);
    expect(col0.totalBits).toBeCloseTo(col0Direct.totalBits, 6);
    expect(col0.letters[0].symbol).toBe("A");

    // 尾随虚拟缺口列（第 1000 列仅第 1 条序列有碱基）
    const col1000 = getColumnLogoProfile(ws, 1000);
    expect(col1000.occupancy).toBeCloseTo(1 / nSeq, 6);
    expect(col1000.totalBits).toBeCloseTo(2.0 / nSeq, 6);

    // formatClustal 对虚拟右填充序列仍正确补齐 '-'
    const smallVirtual = {
      ...ws,
      sequences: ws.sequences.slice(0, 2),
      statistics: { ...ws.statistics, alignmentLength: 1020 }
    };
    const clu = formatClustal(smallVirtual, 60);
    expect(clu).toContain("-".repeat(20));
  });

  it("locks viewport canvas backing size and culls 166x82,424 cells in both Wrapped and Continuous modes", () => {
    const nSeq = 166;
    const totalCols = 82424;
    const clamped = clampCanvasViewport(1920, 1080);
    expect(clamped.width).toBeLessThanOrEqual(MAX_CANVAS_CSS_SIDE);
    expect(clamped.height).toBeLessThanOrEqual(MAX_CANVAS_CSS_SIDE);
    expect(clamped.width * 2).toBeLessThan(32767);
    expect(clamped.height * 2).toBeLessThan(32767);

    // Continuous 模式：2D 行列裁剪
    const contMetrics = computeAlignmentLayoutMetrics(nSeq, totalCols, {
      wrapped: false,
      lineLength: 70,
      blockingSize: 0,
      showCellBorders: true,
      showRuler: true,
      consensusStyle: "seqLogoAndClassic",
      seqLogoHeight: 54,
      fontSize: 12.5
    });
    expect(contMetrics.cssScrollW).toBeLessThanOrEqual(MAX_SCROLL_CSS_EXTENT);
    expect(contMetrics.cssScrollH).toBeLessThanOrEqual(MAX_SCROLL_CSS_EXTENT);
    const contWin = computeVisibleWindow(contMetrics, 250000, 1200, 1440, 900);
    const contVisibleRows = contWin.lastRow - contWin.firstRow + 1;
    const contVisibleCols = contWin.lastCol - contWin.firstCol + 1;
    expect(contVisibleRows).toBeLessThan(60);
    expect(contVisibleCols).toBeLessThan(150);
    expect(contVisibleRows * contVisibleCols).toBeLessThan(10000);

    // Wrapped 模式（70 bp/行，1,178 块，总高度 ~400 万 px）：按可见块裁剪
    const wrapMetrics = computeAlignmentLayoutMetrics(nSeq, totalCols, {
      wrapped: true,
      lineLength: 70,
      blockingSize: 0,
      showCellBorders: true,
      showRuler: true,
      consensusStyle: "seqLogoAndClassic",
      seqLogoHeight: 54,
      fontSize: 12.5
    });
    expect(wrapMetrics.totalBlocks).toBe(Math.ceil(totalCols / 70));
    expect(wrapMetrics.logicalH).toBeGreaterThan(3_000_000);
    expect(wrapMetrics.cssScrollH).toBeLessThanOrEqual(MAX_SCROLL_CSS_EXTENT);
    const wrapWin = computeVisibleWindow(wrapMetrics, 0, 1_500_000, 1440, 900);
    const visibleBlocks = wrapWin.lastBlock - wrapWin.firstBlock + 1;
    expect(visibleBlocks).toBeGreaterThanOrEqual(1);
    expect(visibleBlocks).toBeLessThanOrEqual(2);
  });
});
