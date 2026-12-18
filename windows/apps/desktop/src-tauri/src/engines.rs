use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};
use tauri::{AppHandle, Manager};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x08000000;

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ToolPaths {
    pub mafft_path: String,
    pub muscle_path: String,
    pub clustalo_path: String,
    pub kalign_path: String,
    pub fast_tree_path: String,
    pub iqtree_path: String,
    pub raxml_ng_path: String,
    #[serde(default)]
    pub blast_bin_dir: String,
    #[serde(default)]
    pub hmmer_bin_dir: String,
    #[serde(default)]
    pub thread_count: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ToolStatus {
    pub name: String,
    pub path: String,
    pub is_available: bool,
    pub version_text: String,
    pub is_bundled: bool,
    pub is_muscle_v5: bool,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SequenceInput {
    pub name: String,
    pub raw_sequence: String,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExternalAlignRequest {
    pub sequences: Vec<SequenceInput>,
    pub sequence_type: String,
    pub engine: String,
    pub paths: ToolPaths,
    pub threads: usize,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ExternalAlignResponse {
    pub aligned_fasta: String,
    pub command_line: String,
    pub stderr_log: String,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExternalTreeRequest {
    pub sequences: Vec<SequenceInput>,
    pub sequence_type: String,
    pub method: String,
    pub fast_tree_model: String,
    pub bootstrap_replicates: usize,
    pub paths: ToolPaths,
    pub threads: usize,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ExternalTreeResponse {
    pub newick: String,
    pub command_line: String,
    pub stderr_log: String,
}

pub fn host_cpu_count() -> usize {
    std::thread::available_parallelism()
        .map(|n| n.get())
        .unwrap_or(4)
}

pub fn resolved_threads(configured: usize) -> usize {
    if configured > 0 {
        configured
    } else {
        (host_cpu_count() / 2).max(1)
    }
}

fn bundled_engines_dir(app: &AppHandle) -> Option<PathBuf> {
    if let Ok(res_dir) = app.path().resource_dir() {
        let p = res_dir.join("resources").join("engines").join("bin");
        if p.exists() {
            return Some(p);
        }
        let alt = res_dir.join("engines").join("bin");
        if alt.exists() {
            return Some(alt);
        }
    }
    None
}

fn candidate_search_dirs(app: &AppHandle) -> Vec<PathBuf> {
    let mut dirs_list = Vec::new();
    if let Some(bundled) = bundled_engines_dir(app) {
        dirs_list.push(bundled);
    }
    if let Ok(path_var) = std::env::var("PATH") {
        for p in std::env::split_paths(&path_var) {
            if p.exists() {
                dirs_list.push(p);
            }
        }
    }
    if let Some(home) = dirs::home_dir() {
        for sub in ["miniforge3", "miniconda3", "anaconda3"] {
            let envs = home.join(sub).join("envs");
            if let Ok(entries) = fs::read_dir(&envs) {
                for entry in entries.flatten() {
                    let bin = entry.path().join(if cfg!(windows) { "Library\\bin" } else { "bin" });
                    if bin.exists() {
                        dirs_list.push(bin);
                    }
                }
            }
        }
    }
    dirs_list
}

fn find_executable(dirs_list: &[PathBuf], names: &[&str]) -> String {
    for dir in dirs_list {
        for name in names {
            let full = dir.join(name);
            if full.is_file() {
                return full.to_string_lossy().to_string();
            }
        }
    }
    String::new()
}

fn find_dir_containing(dirs_list: &[PathBuf], names: &[&str]) -> String {
    for dir in dirs_list {
        for name in names {
            if dir.join(name).is_file() {
                return dir.to_string_lossy().to_string();
            }
        }
    }
    String::new()
}

fn exe_in_dir(bin_dir: &str, names: &[&str]) -> String {
    if bin_dir.trim().is_empty() {
        return String::new();
    }
    for name in names {
        let full = Path::new(bin_dir).join(name);
        if full.is_file() {
            return full.to_string_lossy().to_string();
        }
    }
    String::new()
}

pub fn detect_all_tools(app: &AppHandle) -> ToolPaths {
    let search_dirs = candidate_search_dirs(app);
    ToolPaths {
        mafft_path: find_executable(&search_dirs, &["mafft.bat", "mafft.exe", "mafft"]),
        muscle_path: find_executable(&search_dirs, &["muscle.exe", "muscle"]),
        clustalo_path: find_executable(&search_dirs, &["clustalo.exe", "clustalo"]),
        kalign_path: find_executable(&search_dirs, &["kalign.exe", "kalign"]),
        fast_tree_path: find_executable(&search_dirs, &["FastTree.exe", "fasttree.exe", "FastTree", "fasttree"]),
        iqtree_path: find_executable(&search_dirs, &["iqtree3.exe", "iqtree2.exe", "iqtree.exe", "iqtree3", "iqtree2", "iqtree"]),
        raxml_ng_path: find_executable(&search_dirs, &["raxml-ng.exe", "raxml-ng"]),
        blast_bin_dir: find_dir_containing(&search_dirs, &["blastn.exe", "blastn"]),
        hmmer_bin_dir: find_dir_containing(&search_dirs, &["hmmsearch.exe", "hmmsearch"]),
        thread_count: 0,
    }
}

pub(crate) fn build_cmd(executable: &str, args: &[String], work_dir: &Path, extra_env: &HashMap<String, String>) -> Command {
    let mut cmd = if cfg!(windows) && executable.to_lowercase().ends_with(".bat") {
        let mut c = Command::new("cmd.exe");
        c.arg("/C").arg(executable).args(args);
        c
    } else {
        let mut c = Command::new(executable);
        c.args(args);
        c
    };

    cmd.current_dir(work_dir);
    cmd.env("TMPDIR", work_dir);
    cmd.env("TMP", work_dir);
    cmd.env("TEMP", work_dir);
    if let Some(parent) = Path::new(executable).parent().and_then(|p| p.parent()) {
        let mafft_libexec = parent.join("libexec").join("mafft");
        if mafft_libexec.exists() {
            cmd.env("MAFFT_BINARIES", mafft_libexec);
        }
    }
    for (k, v) in extra_env {
        cmd.env(k, v);
    }
    #[cfg(target_os = "windows")]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    cmd
}

pub fn probe_one_tool(name: &str, path: &str, args: &[&str]) -> ToolStatus {
    let trimmed = path.trim();
    if trimmed.is_empty() || !Path::new(trimmed).is_file() {
        return ToolStatus {
            name: name.to_string(),
            path: trimmed.to_string(),
            is_available: false,
            version_text: "Not installed or path not found".to_string(),
            is_bundled: false,
            is_muscle_v5: false,
        };
    }

    let tmp_dir = make_scratch_dir("probe").unwrap_or_else(|_| std::env::temp_dir());
    let arg_vec: Vec<String> = args.iter().map(|s| s.to_string()).collect();
    let env_map = HashMap::new();
    let out = build_cmd(trimmed, &arg_vec, &tmp_dir, &env_map).output();

    let version_text = match out {
        Ok(o) => {
            let combined = format!(
                "{}\n{}",
                String::from_utf8_lossy(&o.stdout),
                String::from_utf8_lossy(&o.stderr)
            );
            combined
                .lines()
                .map(str::trim)
                .find(|l| !l.is_empty())
                .unwrap_or("Available")
                .to_string()
        }
        Err(e) => format!("Error: {}", e),
    };

    let lower = version_text.to_lowercase();
    let is_v5 = name == "MUSCLE" && (lower.contains("muscle 5") || lower.contains("v5.") || lower.contains("5."));
    let is_bundled = trimmed.contains("engines") && (trimmed.contains("resources") || trimmed.contains("Resources"));

    ToolStatus {
        name: name.to_string(),
        path: trimmed.to_string(),
        is_available: true,
        version_text,
        is_bundled,
        is_muscle_v5: is_v5,
    }
}

pub fn probe_all_tools(paths: &ToolPaths) -> Vec<ToolStatus> {
    vec![
        probe_one_tool("MAFFT", &paths.mafft_path, &["--version"]),
        probe_one_tool("MUSCLE", &paths.muscle_path, &["-version"]),
        probe_one_tool("Clustal Omega", &paths.clustalo_path, &["--version"]),
        probe_one_tool("Kalign", &paths.kalign_path, &["--version"]),
        probe_one_tool("FastTree", &paths.fast_tree_path, &["-help"]),
        probe_one_tool("IQ-TREE", &paths.iqtree_path, &["--version"]),
        probe_one_tool("RAxML-NG", &paths.raxml_ng_path, &["--version"]),
        probe_one_tool("BLAST+", &exe_in_dir(&paths.blast_bin_dir, &["blastn.exe", "blastn"]), &["-version"]),
        probe_one_tool("HMMER", &exe_in_dir(&paths.hmmer_bin_dir, &["hmmsearch.exe", "hmmsearch"]), &["-h"]),
    ]
}

pub(crate) fn make_scratch_dir(prefix: &str) -> Result<PathBuf, String> {
    let base = dirs::home_dir()
        .ok_or_else(|| "Unable to resolve user home directory".to_string())?
        .join("tmp")
        .join("seqbench");
    let ts = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0);
    let dir = base.join(format!("{}_{}", prefix, ts));
    fs::create_dir_all(&dir).map_err(|e| format!("Failed to create scratch directory: {}", e))?;
    Ok(dir)
}

pub fn run_alignment_sync(req: ExternalAlignRequest) -> Result<ExternalAlignResponse, String> {
    if req.sequences.len() < 2 {
        return Err("At least 2 sequences are required for alignment.".into());
    }
    let work_dir = make_scratch_dir("align")?;
    let input_path = work_dir.join("input.fasta");
    let output_path = work_dir.join("aligned.fasta");

    let mut id_map: HashMap<String, String> = HashMap::new();
    let mut fasta_buf = String::new();
    for (idx, rec) in req.sequences.iter().enumerate() {
        let safe = format!("SEQ_{:04}", idx + 1);
        id_map.insert(safe.clone(), rec.name.clone());
        let ungapped: String = rec.raw_sequence.chars().filter(|c| *c != '-').collect();
        fasta_buf.push_str(&format!(">{}\n{}\n", safe, ungapped));
    }
    fs::write(&input_path, fasta_buf).map_err(|e| e.to_string())?;

    let threads = resolved_threads(req.threads);
    let mut extra_env = HashMap::new();
    let in_str = input_path.to_string_lossy().to_string();
    let out_str = output_path.to_string_lossy().to_string();

    let (exe, args, read_stdout): (String, Vec<String>, bool) = match req.engine.as_str() {
        "mafftAuto" => (req.paths.mafft_path.clone(), vec!["--auto".into(), "--thread".into(), threads.to_string(), in_str], true),
        "mafftLinsi" => (req.paths.mafft_path.clone(), vec!["--maxiterate".into(), "1000".into(), "--localpair".into(), "--thread".into(), threads.to_string(), in_str], true),
        "mafftGinsi" => (req.paths.mafft_path.clone(), vec!["--maxiterate".into(), "1000".into(), "--globalpair".into(), "--thread".into(), threads.to_string(), in_str], true),
        "mafftEinsi" => (req.paths.mafft_path.clone(), vec!["--maxiterate".into(), "1000".into(), "--genafpair".into(), "--thread".into(), threads.to_string(), in_str], true),
        "mafftFftns2" => (req.paths.mafft_path.clone(), vec!["--retree".into(), "2".into(), "--thread".into(), threads.to_string(), in_str], true),
        "muscle5" | "muscle5Super5" => {
            let mode = if req.engine == "muscle5Super5" { "-super5" } else { "-align" };
            extra_env.insert("OMP_NUM_THREADS".into(), threads.to_string());
            (req.paths.muscle_path.clone(), vec![mode.into(), in_str, "-output".into(), out_str, "-threads".into(), threads.to_string()], false)
        }
        "clustalOmega" => {
            let t_flag = match req.sequence_type.as_str() {
                "protein" => "Protein",
                "rna" => "RNA",
                _ => "DNA",
            };
            let mut a = vec!["-i".into(), in_str, "-o".into(), out_str, "--force".into(), "--auto".into(), "--output-order=input-order".into(), "-t".into(), t_flag.into()];
            if threads > 1 {
                a.push(format!("--threads={}", threads));
            }
            (req.paths.clustalo_path.clone(), a, false)
        }
        "kalign" => (req.paths.kalign_path.clone(), vec!["-i".into(), in_str, "-o".into(), out_str, "-n".into(), threads.to_string()], false),
        other => return Err(format!("Unsupported external alignment engine: {}", other)),
    };

    if exe.trim().is_empty() {
        return Err(format!("Executable path not configured for engine '{}'.", req.engine));
    }

    let mut output = build_cmd(&exe, &args, &work_dir, &extra_env)
        .output()
        .map_err(|e| format!("Failed to launch {}: {}", exe, e))?;

    // Clustal Omega 非 OpenMP 版本自动降级单线程重试
    if !output.status.success() && req.engine == "clustalOmega" {
        let err_str = String::from_utf8_lossy(&output.stderr).to_lowercase();
        if err_str.contains("openmp") {
            let fallback_args: Vec<String> = args.iter().filter(|a| !a.starts_with("--threads=")).cloned().collect();
            output = build_cmd(&exe, &fallback_args, &work_dir, &extra_env)
                .output()
                .map_err(|e| format!("Failed to retry Clustal Omega: {}", e))?;
        }
    }

    if !output.status.success() {
        return Err(format!(
            "{} exited with {}: {}",
            exe,
            output.status.code().unwrap_or(-1),
            String::from_utf8_lossy(&output.stderr)
        ));
    }

    let raw_aligned = if read_stdout {
        String::from_utf8_lossy(&output.stdout).to_string()
    } else {
        fs::read_to_string(&output_path).map_err(|e| format!("Failed to read alignment output: {}", e))?
    };

    // 还原原始序列名称
    let mut restored = String::new();
    for line in raw_aligned.lines() {
        if let Some(rest) = line.strip_prefix('>') {
            let safe = rest.split_whitespace().next().unwrap_or("").trim();
            let orig = id_map.get(safe).map(|s| s.as_str()).unwrap_or(safe);
            restored.push_str(&format!(">{}\n", orig));
        } else {
            restored.push_str(line);
            restored.push('\n');
        }
    }

    Ok(ExternalAlignResponse {
        aligned_fasta: restored,
        command_line: format!("{} {}", exe, args.join(" ")),
        stderr_log: String::from_utf8_lossy(&output.stderr).to_string(),
    })
}

pub fn run_tree_sync(req: ExternalTreeRequest) -> Result<ExternalTreeResponse, String> {
    if req.sequences.len() < 3 {
        return Err("At least 3 sequences are required to build a tree.".into());
    }
    let work_dir = make_scratch_dir("tree")?;
    let input_path = work_dir.join("aligned.fasta");

    let mut fasta_buf = String::new();
    for (idx, rec) in req.sequences.iter().enumerate() {
        let safe = format!("TAX_{:04}", idx + 1);
        fasta_buf.push_str(&format!(">{}\n{}\n", safe, rec.raw_sequence));
    }
    fs::write(&input_path, fasta_buf).map_err(|e| e.to_string())?;

    let threads = resolved_threads(req.threads);
    let in_str = input_path.to_string_lossy().to_string();
    let is_nuc = req.sequence_type == "dna" || req.sequence_type == "rna";
    let mut extra_env = HashMap::new();

    let (exe, args, candidates): (String, Vec<String>, Vec<PathBuf>) = match req.method.as_str() {
        "fastTree" => {
            extra_env.insert("OMP_NUM_THREADS".into(), threads.to_string());
            let out_tree = work_dir.join("tree.nwk");
            let mut a = Vec::new();
            if is_nuc {
                a.push("-nt".into());
                if req.fast_tree_model != "jcCat" {
                    a.push("-gtr".into());
                }
            } else if req.fast_tree_model == "lgCat" {
                a.push("-lg".into());
            } else if req.fast_tree_model == "wagCat" {
                a.push("-wag".into());
            }
            a.push("-out".into());
            a.push(out_tree.to_string_lossy().to_string());
            a.push(in_str);
            (req.paths.fast_tree_path.clone(), a, vec![out_tree])
        }
        "iqtree" => {
            let prefix = work_dir.join("iqrun");
            let out_tree = work_dir.join("iqrun.treefile");
            let st = probe_one_tool("IQ-TREE", &req.paths.iqtree_path, &["--version"]);
            let is_single = st.version_text.to_lowercase().contains("single-core");
            let mut a = vec!["-s".into(), in_str, "-m".into(), "MFP".into(), "--prefix".into(), prefix.to_string_lossy().to_string()];
            if req.sequences.len() >= 4 {
                a.push("-B".into());
                a.push("1000".into());
            }
            if !is_single {
                a.push("-T".into());
                a.push(threads.to_string());
            }
            (req.paths.iqtree_path.clone(), a, vec![out_tree])
        }
        "raxmlNG" => {
            let prefix = work_dir.join("raxmlrun");
            let sup = work_dir.join("raxmlrun.raxml.support");
            let best = work_dir.join("raxmlrun.raxml.bestTree");
            let model = if is_nuc { "GTR+G" } else { "LG+G" };
            let mut a = Vec::new();
            if req.bootstrap_replicates > 0 && req.sequences.len() >= 4 {
                a.extend(["--all".into(), "--msa".into(), in_str, "--model".into(), model.into(), "--prefix".into(), prefix.to_string_lossy().to_string(), "--bs-trees".into(), req.bootstrap_replicates.max(50).to_string(), "--threads".into(), threads.to_string(), "--redo".into()]);
                (req.paths.raxml_ng_path.clone(), a, vec![sup, best])
            } else {
                a.extend(["--msa".into(), in_str, "--model".into(), model.into(), "--prefix".into(), prefix.to_string_lossy().to_string(), "--threads".into(), threads.to_string(), "--redo".into()]);
                (req.paths.raxml_ng_path.clone(), a, vec![best])
            }
        }
        other => return Err(format!("Unsupported external tree method: {}", other)),
    };

    if exe.trim().is_empty() {
        return Err(format!("Executable path not configured for tree method '{}'.", req.method));
    }

    let output = build_cmd(&exe, &args, &work_dir, &extra_env)
        .output()
        .map_err(|e| format!("Failed to launch {}: {}", exe, e))?;

    if !output.status.success() {
        return Err(format!(
            "{} exited with {}: {}",
            exe,
            output.status.code().unwrap_or(-1),
            String::from_utf8_lossy(&output.stderr)
        ));
    }

    let tree_path = candidates
        .into_iter()
        .find(|p| p.is_file())
        .ok_or_else(|| "Expected tree output file was not generated.".to_string())?;

    let newick = fs::read_to_string(&tree_path).map_err(|e| e.to_string())?;
    Ok(ExternalTreeResponse {
        newick,
        command_line: format!("{} {}", exe, args.join(" ")),
        stderr_log: String::from_utf8_lossy(&output.stderr).to_string(),
    })
}
