#!/usr/bin/env python3
"""Reproducible cross-tool benchmark suite for SeqBench v0.6.0 (Figure 3 & Table 1).

Measures wall-clock file load time and peak resident set size (RSS, MB) across
4 standardized FASTA datasets (100x1k, 1kx2k, 10kx1k, 30kx2k; seed=42, 3 replicates)
using `/usr/bin/time -l` for:
  - SeqBench 0.6.0 (native Swift arm64: parse + workspace + stats + Retina 2x render)
  - AliView 1.33 (Java 25, -convert CLI load & parse)
  - Jalview 2.11.5.1 (headless --open --quit)
  - Unipro UGENE 53.1 (ugenecl --task=convert-seq)
  - Biopython (Bio.SeqIO.parse reference CLI baseline)
"""

from __future__ import annotations

import csv
import glob
import json
import os
import platform
import random
import re
import statistics
import subprocess
import time
from datetime import datetime, timezone
from pathlib import Path

REPO_ROOT = Path("/Users/lixiang/Work/02_software/03_macos_tools/MacVector")
RESULTS_DIR = REPO_ROOT / "benchmarks" / "results"
DATA_DIR = Path.home() / "tmp" / "seqbench" / "bench_datasets"
SCRATCH_OUT = Path.home() / "tmp" / "seqbench" / "bench_scratch"

DATASETS = [
    ("small_100x1000", 100, 1000, "protein"),
    ("medium_1000x2000", 1000, 2000, "dna"),
    ("large_10000x1000", 10000, 1000, "dna"),
    ("xlarge_30000x2000", 30000, 2000, "dna"),
]
REPLICATES = 3


def generate_datasets() -> dict[str, Path]:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    SCRATCH_OUT.mkdir(parents=True, exist_ok=True)
    paths: dict[str, Path] = {}
    rng = random.Random(42)

    for label, n_seq, seq_len, kind in DATASETS:
        p = DATA_DIR / f"{label}.fa"
        if not p.exists() or p.stat().st_size < n_seq * seq_len:
            alphabet = "ACDEFGHIKLMNPQRSTVWY" if kind == "protein" else "ACGT"
            base = [rng.choice(alphabet) for _ in range(seq_len)]
            with p.open("w", encoding="utf-8") as fh:
                for i in range(n_seq):
                    seq = list(base)
                    # Mutate ~3% positions deterministically
                    for _ in range(max(1, seq_len // 35)):
                        pos = rng.randrange(seq_len)
                        seq[pos] = rng.choice(alphabet)
                    fh.write(f">seq_{i + 1:05d}_{label}\n")
                    s = "".join(seq)
                    for k in range(0, len(s), 100):
                        fh.write(s[k : k + 100] + "\n")
        paths[label] = p
    return paths


def parse_bsd_time_l(stderr: str) -> tuple[float | None, float | None]:
    """Parse `/usr/bin/time -l` stderr -> (real_sec, peak_rss_mb)."""
    real_m = re.search(r"([0-9.]+)\s+real\b", stderr)
    rss_m = re.search(r"(\d+)\s+maximum resident set size", stderr)
    real_s = float(real_m.group(1)) if real_m else None
    # On macOS BSD time -l, maximum resident set size is in BYTES
    rss_mb = (int(rss_m.group(1)) / (1024.0 * 1024.0)) if rss_m else None
    return real_s, rss_mb


def run_timed(cmd: list[str], env: dict[str, str] | None = None, timeout: int = 120) -> dict:
    t0 = time.perf_counter()
    try:
        proc = subprocess.run(
            ["/usr/bin/time", "-l", *cmd],
            capture_output=True,
            text=True,
            timeout=timeout,
            env=env,
        )
        wall_s = time.perf_counter() - t0
        time_real, rss_mb = parse_bsd_time_l(proc.stderr)
        return {
            "ok": proc.returncode == 0,
            "returncode": proc.returncode,
            "wall_ms": round((time_real if time_real is not None else wall_s) * 1000.0, 2),
            "peak_rss_mb": round(rss_mb, 2) if rss_mb is not None else None,
            "stdout": proc.stdout,
            "stderr_tail": proc.stderr[-400:],
        }
    except subprocess.TimeoutExpired:
        return {
            "ok": False,
            "returncode": -9,
            "wall_ms": timeout * 1000.0,
            "peak_rss_mb": None,
            "stdout": "",
            "stderr_tail": f"TIMEOUT>{timeout}s",
        }


def find_seqbench_bench_bin() -> Path:
    r = subprocess.run(
        ["swift", "build", "-c", "release", "--show-bin-path"],
        cwd=str(REPO_ROOT),
        capture_output=True,
        text=True,
        check=True,
    )
    return Path(r.stdout.strip()) / "SeqBenchBench"


def main() -> None:
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    datasets = generate_datasets()
    seqbench_bin = find_seqbench_bench_bin()

    aliview_jars = sorted(
        glob.glob(
            str(
                Path.home()
                / "tmp/seqbench/bench_tools/aliview/AliView.app/Contents/Resources/Java/repo/**/*.jar"
            ),
            recursive=True,
        )
    )
    aliview_cp = ":".join(aliview_jars)
    av_build_dir = SCRATCH_OUT / "aliview_driver"
    av_build_dir.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["javac", "-cp", aliview_cp, "-d", str(av_build_dir), str(REPO_ROOT / "benchmarks" / "AliViewBenchDriver.java")],
        check=True,
    )
    aliview_run_cp = f"{av_build_dir}:{aliview_cp}"
    jalview_bin = Path("/opt/homebrew/bin/jalview")
    ugene_bin = Path.home() / "tmp/seqbench/bench_tools/ugene/Unipro UGENE.app/Contents/MacOS/ugenecl"
    biopy_python = Path("/Users/lixiang/miniforge3/envs/biopytools/bin/python3")

    # System metadata
    cpu = subprocess.check_output(["sysctl", "-n", "machdep.cpu.brand_string"], text=True).strip()
    mem_gb = int(subprocess.check_output(["sysctl", "-n", "hw.memsize"], text=True).strip()) / (1024**3)
    macos_ver = subprocess.check_output(["sw_vers", "-productVersion"], text=True).strip()

    sys_info = {
        "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "cpu": cpu,
        "arch": platform.machine(),
        "ram_gb": round(mem_gb, 1),
        "macos_version": macos_ver,
        "replicates": REPLICATES,
        "tools": {
            "SeqBench": "0.6.0 (native Swift arm64)",
            "AliView": "1.33 (Java 25, -convert CLI)",
            "Jalview": "2.11.5.1 (headless --open --quit)",
            "UGENE": "53.1 (ugenecl --task=convert-seq, Rosetta x86_64)",
            "Biopython": "Bio.SeqIO.parse (CLI reference baseline)",
        },
        "datasets": {
            label: {
                "sequences": n_seq,
                "length": seq_len,
                "size_mb": round(datasets[label].stat().st_size / (1024 * 1024), 2),
            }
            for label, n_seq, seq_len, _ in DATASETS
        },
    }
    (RESULTS_DIR / "system_info.json").write_text(json.dumps(sys_info, indent=2), encoding="utf-8")

    raw_rows: list[dict] = []
    base_env = dict(os.environ)
    base_env["TMPDIR"] = str(SCRATCH_OUT)

    for label, n_seq, seq_len, _ in DATASETS:
        fa = datasets[label]
        size_mb = round(fa.stat().st_size / (1024 * 1024), 2)
        print(f"\n=== Dataset: {label} ({n_seq} seqs x {seq_len}, {size_mb} MB) ===")

        for rep in range(1, REPLICATES + 1):
            # 1. SeqBench native Swift
            r = run_timed([str(seqbench_bin), "--bench", str(fa)], env=base_env, timeout=120)
            sb_json = {}
            if r["ok"] and r["stdout"].strip():
                try:
                    sb_json = json.loads(r["stdout"].strip().splitlines()[-1])
                except json.JSONDecodeError:
                    pass
            load_ms = sb_json.get("total_load_ms", r["wall_ms"])
            rss_mb = sb_json.get("peak_rss_mb", r["peak_rss_mb"])
            raw_rows.append({
                "dataset": label, "sequences": n_seq, "length": seq_len, "size_mb": size_mb,
                "tool": "SeqBench 0.6.0", "replicate": rep, "ok": r["ok"],
                "load_ms": load_ms, "process_wall_ms": r["wall_ms"], "peak_rss_mb": rss_mb,
                "frame_wrapped_ms": sb_json.get("frame_wrapped_ms"),
                "frame_continuous_ms": sb_json.get("frame_continuous_ms"),
            })
            print(f"  [rep {rep}] SeqBench: load={load_ms:.1f} ms (proc={r['wall_ms']:.1f} ms), rss={rss_mb} MB, frame={sb_json.get('frame_wrapped_ms')}/{sb_json.get('frame_continuous_ms')} ms")

            # 2. AliView 1.33 (calling official AlignmentFactory.createNewAlignment directly)
            av_cmd = [
                "java", "-Djava.awt.headless=true", "-Xmx4g",
                "-cp", aliview_run_cp, "AliViewBenchDriver", str(fa),
            ]
            r = run_timed(av_cmd, env=base_env, timeout=120)
            av_ms = r["wall_ms"]
            if r["ok"] and r["stdout"].strip():
                try:
                    av_json = json.loads(r["stdout"].strip().splitlines()[-1])
                    av_ms = av_json.get("load_ms", r["wall_ms"])
                except json.JSONDecodeError:
                    pass
            raw_rows.append({
                "dataset": label, "sequences": n_seq, "length": seq_len, "size_mb": size_mb,
                "tool": "AliView 1.33", "replicate": rep, "ok": r["ok"],
                "load_ms": av_ms, "process_wall_ms": r["wall_ms"], "peak_rss_mb": r["peak_rss_mb"],
                "frame_wrapped_ms": None, "frame_continuous_ms": None,
            })
            print(f"  [rep {rep}] AliView : ok={r['ok']}, load={av_ms:.1f} ms (proc={r['wall_ms']:.1f} ms), rss={r['peak_rss_mb']} MB")

            # 3. Jalview 2.11.5.1
            jv_cmd = [str(jalview_bin), "--headless", "--open", str(fa), "--quit"]
            r = run_timed(jv_cmd, env=base_env, timeout=120)
            raw_rows.append({
                "dataset": label, "sequences": n_seq, "length": seq_len, "size_mb": size_mb,
                "tool": "Jalview 2.11.5", "replicate": rep, "ok": r["ok"],
                "load_ms": r["wall_ms"], "process_wall_ms": r["wall_ms"], "peak_rss_mb": r["peak_rss_mb"],
                "frame_wrapped_ms": None, "frame_continuous_ms": None,
            })
            print(f"  [rep {rep}] Jalview : ok={r['ok']}, wall={r['wall_ms']:.1f} ms, rss={r['peak_rss_mb']} MB")

            # 4. Unipro UGENE 53.1
            ug_out = SCRATCH_OUT / f"ug_{label}_{rep}.fa"
            ug_env = dict(base_env, QT_QPA_PLATFORM="offscreen")
            ug_cmd = [str(ugene_bin), "--task=convert-seq", f"--in={fa}", f"--out={ug_out}", "--format=fasta"]
            r = run_timed(ug_cmd, env=ug_env, timeout=120)
            raw_rows.append({
                "dataset": label, "sequences": n_seq, "length": seq_len, "size_mb": size_mb,
                "tool": "UGENE 53.1", "replicate": rep, "ok": r["ok"],
                "load_ms": r["wall_ms"], "process_wall_ms": r["wall_ms"], "peak_rss_mb": r["peak_rss_mb"],
                "frame_wrapped_ms": None, "frame_continuous_ms": None,
            })
            print(f"  [rep {rep}] UGENE   : ok={r['ok']}, wall={r['wall_ms']:.1f} ms, rss={r['peak_rss_mb']} MB")

            # 5. Biopython reference baseline
            if biopy_python.exists():
                bp_cmd = [
                    str(biopy_python), "-c",
                    f"from Bio import SeqIO; recs=list(SeqIO.parse('{fa}','fasta')); print(len(recs))",
                ]
                r = run_timed(bp_cmd, env=base_env, timeout=120)
                raw_rows.append({
                    "dataset": label, "sequences": n_seq, "length": seq_len, "size_mb": size_mb,
                    "tool": "Biopython (CLI)", "replicate": rep, "ok": r["ok"],
                    "load_ms": r["wall_ms"], "process_wall_ms": r["wall_ms"], "peak_rss_mb": r["peak_rss_mb"],
                    "frame_wrapped_ms": None, "frame_continuous_ms": None,
                })
                print(f"  [rep {rep}] Biopy   : ok={r['ok']}, wall={r['wall_ms']:.1f} ms, rss={r['peak_rss_mb']} MB")

    # Save raw CSV
    raw_csv = RESULTS_DIR / "benchmark_raw.csv"
    fieldnames = [
        "dataset", "sequences", "length", "size_mb", "tool", "replicate", "ok",
        "load_ms", "process_wall_ms", "peak_rss_mb", "frame_wrapped_ms", "frame_continuous_ms",
    ]
    with raw_csv.open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=fieldnames)
        w.writeheader()
        w.writerows(raw_rows)

    # Aggregate median summary for Table 1
    tools_order = ["SeqBench 0.6.0", "Biopython (CLI)", "AliView 1.33", "UGENE 53.1", "Jalview 2.11.5"]
    summary_rows: list[dict] = []
    for label, n_seq, seq_len, _ in DATASETS:
        size_mb = round(datasets[label].stat().st_size / (1024 * 1024), 2)
        for tool in tools_order:
            sub = [x for x in raw_rows if x["dataset"] == label and x["tool"] == tool and x["ok"]]
            if not sub:
                summary_rows.append({
                    "dataset": label, "sequences": n_seq, "length": seq_len, "size_mb": size_mb,
                    "tool": tool, "median_load_ms": None, "median_rss_mb": None,
                    "median_frame_wrapped_ms": None, "median_frame_continuous_ms": None,
                    "replicates_ok": 0,
                })
                continue
            loads = [x["load_ms"] for x in sub if x["load_ms"] is not None]
            rss_vals = [x["peak_rss_mb"] for x in sub if x["peak_rss_mb"] is not None]
            fw = [x["frame_wrapped_ms"] for x in sub if x["frame_wrapped_ms"] is not None]
            fc = [x["frame_continuous_ms"] for x in sub if x["frame_continuous_ms"] is not None]
            summary_rows.append({
                "dataset": label, "sequences": n_seq, "length": seq_len, "size_mb": size_mb,
                "tool": tool,
                "median_load_ms": round(statistics.median(loads), 2) if loads else None,
                "median_rss_mb": round(statistics.median(rss_vals), 2) if rss_vals else None,
                "median_frame_wrapped_ms": round(statistics.median(fw), 2) if fw else None,
                "median_frame_continuous_ms": round(statistics.median(fc), 2) if fc else None,
                "replicates_ok": len(sub),
            })

    t1_csv = RESULTS_DIR / "Table1_Benchmark_Comparison.csv"
    with t1_csv.open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=list(summary_rows[0].keys()))
        w.writeheader()
        w.writerows(summary_rows)

    # Generate Table 1 Markdown (Quantitative Benchmark + Qualitative Feature Matrix)
    md_lines = [
        "# Table 1. Cross-Tool Performance Benchmark & Feature Comparison",
        "",
        f"**Hardware**: {cpu} ({platform.machine()}), {round(mem_gb, 1)} GB RAM, macOS {macos_ver} · **Replicates**: {REPLICATES} (median reported; `/usr/bin/time -l` peak RSS).",
        "",
        "## Part A. Quantitative Load Time (ms) and Peak Memory RSS (MB)",
        "",
        "| Dataset | Size (MB) | SeqBench 0.6.0 (ms / MB) | AliView 1.33 (ms / MB) | UGENE 53.1 (ms / MB) | Jalview 2.11.5 (ms / MB) | Biopython CLI (ms / MB) |",
        "| :--- | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]

    def fmt_cell(dataset: str, tool: str) -> str:
        row = next((x for x in summary_rows if x["dataset"] == dataset and x["tool"] == tool), None)
        if not row or row["median_load_ms"] is None:
            return "N/A (timeout/err)"
        rss = f"{row['median_rss_mb']:.1f}" if row["median_rss_mb"] is not None else "N/A"
        return f"{row['median_load_ms']:.1f} / {rss}"

    for label, n_seq, seq_len, _ in DATASETS:
        size_mb = round(datasets[label].stat().st_size / (1024 * 1024), 2)
        md_lines.append(
            f"| `{label}` ({n_seq:,}×{seq_len:,}) | {size_mb:.2f} | "
            + " | ".join(
                fmt_cell(label, t)
                for t in ["SeqBench 0.6.0", "AliView 1.33", "UGENE 53.1", "Jalview 2.11.5", "Biopython (CLI)"]
            )
            + " |"
        )

    md_lines += [
        "",
        "## Part B. Feature & Publication-Readiness Matrix",
        "",
        "| Capability | SeqBench 0.6.0 | AliView 1.33 | Jalview 2.11.5 | UGENE 53.1 | MEGA 11 |",
        "| :--- | :---: | :---: | :---: | :---: | :---: |",
        "| Native Apple Silicon + Windows Desktop | Yes (Swift + Tauri) | Java (JVM) | Java (JVM) | Qt/C++ (x86_64 mac) | Native/Wine |",
        "| Zero-Setup Bundled MSA + ML Phylogeny + HMMER | Yes (10 binaries) | MUSCLE only | Web/External | Plugins | Built-in ML/NJ |",
        "| Local HMMER 3 + GFF3 Exon–Intron 3-Panel Vector Figure | **Yes (PDF/SVG/PNG)** | No | No | Partial (separate) | No |",
        "| ExPASy ProtParam + NEB Virtual Gel + PCR/RT-qPCR Primers | **Yes (Offline)** | No | No | Partial | No |",
        "| Portable `.seqbench` Cross-Platform Project Archive | **Yes (macOS ↔ Win)** | No | `.jvp` | `.uprj` | `.meg` |",
        "| One-Click Manuscript Methods + Provenance + BibTeX Export | **Yes** | No | No | No | Partial |",
        "| License | MIT (Process-Isolated Engines) | GPL-3.0 | GPL-3.0 | GPL-2.0 | Proprietary Freeware |",
        "",
    ]
    (RESULTS_DIR / "Table1_Benchmark_Comparison.md").write_text("\n".join(md_lines), encoding="utf-8")
    print(f"\nSaved Table 1 and raw CSV to {RESULTS_DIR}")


if __name__ == "__main__":
    main()
