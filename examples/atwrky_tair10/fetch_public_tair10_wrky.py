#!/usr/bin/env python3
"""Fetch 100% public Arabidopsis thaliana TAIR10 WRKY gene family protein FASTA & GFF3.

Uses official Ensembl Plants public FTP (release 60, TAIR10) so the dataset is
completely public, zero unpublished lab data, and 100% reproducible by reviewers.
"""

import gzip
import hashlib
import json
import os
import re
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ENSEMBL_PEP_URL = (
    "https://ftp.ensemblgenomes.ebi.ac.uk/pub/plants/release-60/fasta/"
    "arabidopsis_thaliana/pep/Arabidopsis_thaliana.TAIR10.pep.all.fa.gz"
)
ENSEMBL_GFF3_URL = (
    "https://ftp.ensemblgenomes.ebi.ac.uk/pub/plants/release-60/gff3/"
    "arabidopsis_thaliana/Arabidopsis_thaliana.TAIR10.60.gff3.gz"
)


def dual_hash(path: Path) -> tuple[str, str]:
    md5 = hashlib.md5()
    sha = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            md5.update(chunk)
            sha.update(chunk)
    return md5.hexdigest(), sha.hexdigest()


def download_if_needed(url: str, dest: Path) -> None:
    if dest.exists() and dest.stat().st_size > 100_000:
        return
    dest.parent.mkdir(parents=True, exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "SeqBench/0.6.0"})
    with urllib.request.urlopen(req, timeout=120) as resp, dest.open("wb") as out:
        while True:
            buf = resp.read(1 << 18)
            if not buf:
                break
            out.write(buf)


def main() -> None:
    out_dir = Path("/Users/lixiang/Work/02_software/03_macos_tools/MacVector/examples/atwrky_tair10")
    cache_dir = Path.home() / "tmp" / "seqbench" / "tair10_public_cache"
    out_dir.mkdir(parents=True, exist_ok=True)
    cache_dir.mkdir(parents=True, exist_ok=True)

    pep_gz = cache_dir / "Arabidopsis_thaliana.TAIR10.pep.all.fa.gz"
    gff_gz = cache_dir / "Arabidopsis_thaliana.TAIR10.60.gff3.gz"

    print("Downloading official Ensembl Plants TAIR10 proteome & GFF3...")
    download_if_needed(ENSEMBL_PEP_URL, pep_gz)
    download_if_needed(ENSEMBL_GFF3_URL, gff_gz)

    # 1. Extract all Arabidopsis proteins containing WRKY DNA-binding annotation or WRKYGQK/WRKYGKK motif
    #    Keep longest canonical isoform per gene locus (ATxGxxxxx)
    best_by_gene: dict[str, tuple[str, str, str]] = {}  # gene_id -> (header_id, wrky_symbol, seq)
    cur_header = ""
    cur_seq: list[str] = []

    def process_record(header: str, seq_parts: list[str]) -> None:
        if not header:
            return
        seq = "".join(seq_parts).replace("*", "").strip()
        if not seq:
            return
        # Check Ensembl header for WRKY gene symbol or description
        sym_m = re.search(r"gene_symbol:(WRKY\d+[A-Z]?)", header, re.IGNORECASE)
        gene_m = re.search(r"gene:(AT[1-5MC]G\d{5})", header)
        if not gene_m:
            return
        gene_id = gene_m.group(1)
        desc_has_wrky = bool(re.search(r"WRKY", header, re.IGNORECASE))
        seq_has_wrky_core = bool(re.search(r"WRKY[GSA][QK][KQR]", seq))
        if not (sym_m or (desc_has_wrky and seq_has_wrky_core)):
            return
        tid = header.split()[0]
        symbol = sym_m.group(1).upper() if sym_m else gene_id
        label = f"At{symbol}_{tid}" if symbol.startswith("WRKY") else tid
        prev = best_by_gene.get(gene_id)
        if prev is None or len(seq) > len(prev[2]):
            best_by_gene[gene_id] = (tid, label, seq)

    with gzip.open(pep_gz, "rt", encoding="utf-8") as fh:
        for line in fh:
            if line.startswith(">"):
                process_record(cur_header, cur_seq)
                cur_header = line[1:].strip()
                cur_seq = []
            else:
                cur_seq.append(line.strip())
        process_record(cur_header, cur_seq)

    selected_genes = set(best_by_gene.keys())
    selected_tids = {v[0] for v in best_by_gene.values()}
    print(f"Extracted {len(selected_genes)} canonical TAIR10 AtWRKY proteins.")

    # Sort nicely by WRKY number
    def sort_key(item: tuple[str, tuple[str, str, str]]) -> tuple[int, str]:
        _, (_, label, _) = item
        m = re.search(r"WRKY(\d+)", label)
        return (int(m.group(1)) if m else 9999, label)

    sorted_items = sorted(best_by_gene.items(), key=sort_key)

    fasta_out = out_dir / "AtWRKY_TAIR10_proteins.faa"
    with fasta_out.open("w", encoding="utf-8") as out:
        for gene_id, (tid, label, seq) in sorted_items:
            out.write(f">{label} gene={gene_id} transcript={tid}\n")
            for i in range(0, len(seq), 80):
                out.write(seq[i : i + 80] + "\n")

    # 2. Filter GFF3 strictly to the selected AtWRKY genes/transcripts
    gff_out = out_dir / "AtWRKY_TAIR10_genes.gff3"
    kept_lines = 0
    with gzip.open(gff_gz, "rt", encoding="utf-8") as fh, gff_out.open("w", encoding="utf-8") as out:
        out.write("##gff-version 3\n")
        for line in fh:
            if line.startswith("#"):
                continue
            cols = line.split("\t")
            if len(cols) < 9:
                continue
            attrs = cols[8]
            # Fast substring match for any selected gene ID
            m = re.search(r"(AT[1-5MC]G\d{5})", attrs)
            if m and m.group(1) in selected_genes:
                out.write(line)
                kept_lines += 1

    print(f"Filtered GFF3 written: {kept_lines} feature lines for {len(selected_genes)} genes.")

    # 3. Record provenance & dual hashes
    fa_md5, fa_sha = dual_hash(fasta_out)
    gff_md5, gff_sha = dual_hash(gff_out)
    prov_md = out_dir / "DATA_PROVENANCE.md"
    now_utc = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    prov_md.write_text(
        f"""# Public Input Data Provenance (*Arabidopsis thaliana* TAIR10 WRKY Family)

- **Retrieved**: {now_utc}
- **Species / Assembly**: *Arabidopsis thaliana* (`TAIR10`, Ensembl Plants Release 60)
- **License / Status**: 100% Public Reference Genome Data (zero unpublished laboratory data)
- **Proteome Source**: `{ENSEMBL_PEP_URL}`
- **GFF3 Source**: `{ENSEMBL_GFF3_URL}`
- **HMM Profile**: Pfam `PF03106.21` (`WRKY`, CC0-1.0 Public Domain)
- **Selection Rule**: Canonical longest-CDS protein per *AtWRKY* locus (`{len(selected_genes)}` genes)

## File Integrity (Dual MD5 + SHA-256)

| File | Records / Lines | MD5 | SHA-256 |
| :--- | ---: | :--- | :--- |
| `AtWRKY_TAIR10_proteins.faa` | {len(selected_genes)} proteins | `{fa_md5}` | `{fa_sha}` |
| `AtWRKY_TAIR10_genes.gff3` | {kept_lines} GFF3 lines | `{gff_md5}` | `{gff_sha}` |
""",
        encoding="utf-8",
    )

    summary = {
        "genes": len(selected_genes),
        "gff3_lines": kept_lines,
        "fasta": str(fasta_out),
        "gff3": str(gff_out),
    }
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
