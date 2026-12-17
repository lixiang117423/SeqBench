import { describe, expect, it } from "vitest";
import {
  ALL_DISTANCE_MODELS,
  availableThreadChoices,
  buildDistanceTree,
  buildMaximumParsimonyTree,
  computeAlignmentStatistics,
  computeDistanceMatrix,
  computePairwiseMatrix,
  createAlignmentResult,
  defaultHalfThreads,
  demoDNASequences,
  demoProteinSequences,
  exportTreeSVG,
  findORFs,
  formatClustal,
  leafCount,
  midpointRoot,
  pairwiseMatrixToDelimited,
  parseFasta,
  parseGenBank,
  parseNewick,
  progressiveAlign,
  rerootOutgroup,
  reverseComplement,
  searchIUPACMotif,
  serializeNewick,
  totalBranchLength,
  translateAlignmentInPlace,
  translateSequence
} from "./index";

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
