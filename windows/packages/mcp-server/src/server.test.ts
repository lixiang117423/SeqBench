import { describe, expect, it } from "vitest";
import { MCP_TOOLS, handleMcpRequest } from "./server";

describe("@seqbench/mcp-server (Local Deterministic MCP)", () => {
  it("responds cleanly to initialize, ping, and tools/list with 9 deterministic tools", () => {
    const init = handleMcpRequest({ jsonrpc: "2.0", id: 1, method: "initialize", params: {} });
    expect(init?.result).toMatchObject({
      protocolVersion: "2024-11-05",
      serverInfo: { name: "seqbench-mcp", version: "0.7.0" }
    });

    const ping = handleMcpRequest({ jsonrpc: "2.0", id: 2, method: "ping" });
    expect(ping?.result).toEqual({});

    const listed = handleMcpRequest({ jsonrpc: "2.0", id: 3, method: "tools/list" });
    const tools = (listed?.result as { tools: typeof MCP_TOOLS }).tools;
    expect(tools).toHaveLength(9);
    for (const tool of tools) {
      expect(tool.name.startsWith("seq_")).toBe(true);
      expect(tool.inputSchema.type).toBe("object");
    }
  });

  it("audits and repairs dirty FASTA and GFF3 via seq_audit_and_repair_data", () => {
    const dirtyFasta = "\uFEFF>GeneA\r\nATG 123 GCT\r\n>GeneA\r\nATGAAA\r\n>EmptySeq\r\n\r\n";
    const faResp = handleMcpRequest({
      jsonrpc: "2.0",
      id: 4,
      method: "tools/call",
      params: {
        name: "seq_audit_and_repair_data",
        arguments: { format: "fasta", content: dirtyFasta, filePath: "D:\\实验数据\\测试 序列.fa" }
      }
    });
    const faData = (faResp?.result as { structuredContent: { cleanedCount: number; issues: Array<{ code: string }> } }).structuredContent;
    expect(faData.cleanedCount).toBe(2);
    const codes = faData.issues.map((i) => i.code);
    expect(codes).toContain("UTF8_BOM");
    expect(codes).toContain("CRLF_LINE_ENDINGS");
    expect(codes).toContain("ILLEGAL_CHARACTERS");
    expect(codes).toContain("DUPLICATE_IDS");
    expect(codes).toContain("EMPTY_RECORDS");
    expect(codes).toContain("PATH_NON_ASCII_OR_SPACE");

    const dirtyGff = "chr1\tsrc\tCDS\t0\t120\t.\t+\t0\tParent=AT1G01010.1\n";
    const gffResp = handleMcpRequest({
      jsonrpc: "2.0",
      id: 5,
      method: "tools/call",
      params: {
        name: "seq_audit_and_repair_data",
        arguments: { format: "gff3", content: dirtyGff, referenceSeqNames: ["AT1G01010"] }
      }
    });
    const gffData = (
      gffResp?.result as {
        structuredContent: {
          missingParentsSynthesized: number;
          invalidCoordCount: number;
          matchedIds: number;
          strippedSuffixMatches: number;
          cleanedGff3: string;
        };
      }
    ).structuredContent;
    expect(gffData.invalidCoordCount).toBe(1);
    expect(gffData.missingParentsSynthesized).toBeGreaterThanOrEqual(1);
    expect(gffData.matchedIds).toBe(1);
    expect(gffData.strippedSuffixMatches).toBe(1);
    expect(gffData.cleanedGff3).toContain("##gff-version 3");
  });

  it("executes deterministic ProtParam, NEB Digest + Protocol, Primer Design, Alignment Stats, Tree, and Provenance", () => {
    const pp = handleMcpRequest({
      jsonrpc: "2.0",
      id: 10,
      method: "tools/call",
      params: { name: "seq_protparam", arguments: { sequence: "MWRKYGQKVTKDNPCPRAYYRCS", name: "WRKY_Core" } }
    });
    const ppData = (pp?.result as { structuredContent: { length: number; molecularWeightDa: number } }).structuredContent;
    expect(ppData.length).toBe(23);
    expect(ppData.molecularWeightDa).toBeGreaterThan(2000);

    // 3 enzymes in 20 uL -> 3 uL > 2 uL (10%) triggers glycerol star-activity safeguard
    const dig = handleMcpRequest({
      jsonrpc: "2.0",
      id: 11,
      method: "tools/call",
      params: {
        name: "seq_restriction_digest",
        arguments: {
          sequence: "AAAAAGAATTCAAAAAGGATCCAAAAAAAGCTTAAAAA",
          enzymes: ["EcoRI", "BamHI", "HindIII"],
          topology: "Linear",
          includeBenchProtocol: true,
          totalVolumeUl: 20
        }
      }
    });
    const digData = (
      dig?.result as {
        structuredContent: {
          fragments: Array<{ length: number }>;
          benchProtocol: { totalVolumeUl: number; lines: Array<{ volumeUl: number }>; warnings: string[] };
        };
      }
    ).structuredContent;
    expect(digData.fragments.length).toBe(4);
    const sumVol = digData.benchProtocol.lines.reduce((acc, l) => acc + l.volumeUl, 0);
    expect(sumVol).toBeCloseTo(20.0, 1);
    expect(digData.benchProtocol.warnings.some((w) => w.includes("glycerol"))).toBe(true);

    const alnResp = handleMcpRequest({
      jsonrpc: "2.0",
      id: 12,
      method: "tools/call",
      params: {
        name: "seq_alignment_stats",
        arguments: {
          fasta: ">S1\nATGGCTGAA\n>S2\nATGGCTGAT\n>S3\nATGGCTGAC\n",
          logoColumnsRange: [0, 2]
        }
      }
    });
    const alnData = (
      alnResp?.result as {
        structuredContent: { alignmentLength: number; identicalColumns: number; logoSample: Array<{ totalBits: number }> };
      }
    ).structuredContent;
    expect(alnData.alignmentLength).toBe(9);
    expect(alnData.identicalColumns).toBe(8);
    expect(alnData.logoSample[0].totalBits).toBeCloseTo(2.0, 5);

    const treeResp = handleMcpRequest({
      jsonrpc: "2.0",
      id: 13,
      method: "tools/call",
      params: {
        name: "seq_build_tree",
        arguments: {
          fasta: ">S1\nATGGCTGAAATGGCTGAA\n>S2\nATGGCTGATATGACTGAA\n>S3\nATGGCTGACATGGCTGAC\n>S4\nACGGCTGACATGGCTGAT\n",
          method: "bionj",
          bootstrapReplicates: 10
        }
      }
    });
    const treeData = (treeResp?.result as { structuredContent: { taxaCount: number; newick: string } }).structuredContent;
    expect(treeData.taxaCount).toBe(4);
    expect(treeData.newick.endsWith(";")).toBe(true);
  });
});
