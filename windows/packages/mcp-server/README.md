# SeqBench Local Deterministic MCP Server (`seqbench-mcp`)

Zero-dependency, offline-first **Model Context Protocol (MCP)** stdio server exposing SeqBench's deterministic `@seqbench/bio-core` engines to AI agents (Claude Desktop, Cursor, Antigravity, Codex) with **zero base-level LLM hallucination** and **zero external API keys**.

## Build

```bash
cd windows
npm run build --workspace=@seqbench/mcp-server
```

## Client Configuration (stdio)

```json
{
  "mcpServers": {
    "seqbench": {
      "command": "node",
      "args": ["/path/to/SeqBench/windows/packages/mcp-server/dist/cli.mjs"]
    }
  }
}
```

## Exposed Deterministic Tools (9)

1. `seq_audit_and_repair_data` — Pre-import FASTA / GFF3 dirty-data health audit & 1-click auto-repair
2. `seq_protparam` — Offline ExPASy ProtParam physicochemical profiling
3. `seq_nucleic_properties` — Nucleic composition, GC%, CpG islands & ORF scan
4. `seq_restriction_digest` — 186 NEB enzyme digest simulation + 20/50 µL wet-lab bench protocol
5. `seq_design_primers` — SantaLucia/Owczarzy PCR/RT-qPCR primer design + 20/50 µL bench protocol
6. `seq_alignment_stats` — MSA consensus, IUPAC, pairwise identity & Shannon-bits SeqLogo
7. `seq_parse_hmmer_and_gff3` — HMMER 3 `domtblout` + 5'→3' strand-normalized GFF3 parser
8. `seq_build_tree` — Deterministic NJ / BioNJ / UPGMA / WPGMA / Maximum Parsimony Newick builder
9. `seq_export_provenance` — Bilingual (EN/ZH) Methods paragraph, provenance table, JSON & BibTeX exporter
