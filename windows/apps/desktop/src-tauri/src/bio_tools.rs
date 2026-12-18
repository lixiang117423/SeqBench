use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};

use crate::engines::{build_cmd, make_scratch_dir, resolved_threads, SequenceInput};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x08000000;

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

fn run_output(exe: &str, args: &[String], work_dir: &Path, extra_env: &HashMap<String, String>) -> Result<(String, String), String> {
    let mut cmd = build_cmd(exe, args, work_dir, extra_env);
    #[cfg(target_os = "windows")]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    let output = cmd.output().map_err(|e| format!("Failed to launch {}: {}", exe, e))?;
    let stdout = String::from_utf8_lossy(&output.stdout).to_string();
    let stderr = String::from_utf8_lossy(&output.stderr).to_string();
    if !output.status.success() {
        return Err(format!("{} exited with {}: {}", exe, output.status.code().unwrap_or(-1), stderr));
    }
    Ok((stdout, stderr))
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalBlastRequest {
    pub sequences: Vec<SequenceInput>,
    pub program: String,
    pub database_path: String,
    pub is_fasta_subject: bool,
    pub blast_bin_dir: String,
    pub threads: usize,
    pub outfmt: u32,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalBlastResponse {
    pub stdout: String,
    pub command_line: String,
    pub stderr_log: String,
}

pub fn run_local_blast_sync(req: LocalBlastRequest) -> Result<LocalBlastResponse, String> {
    if req.sequences.is_empty() {
        return Err("At least 1 query sequence is required for BLAST.".into());
    }
    let exe = exe_in_dir(&req.blast_bin_dir, &[
        &format!("{}.exe", req.program),
        &req.program,
    ]);
    if exe.is_empty() {
        return Err(format!("BLAST executable not configured for program '{}'.", req.program));
    }

    let work_dir = make_scratch_dir("blast")?;
    let input_path = work_dir.join("query.fasta");
    let mut fasta = String::new();
    for (idx, rec) in req.sequences.iter().enumerate() {
        let ungapped: String = rec.raw_sequence.chars().filter(|c| *c != '-').collect();
        fasta.push_str(&format!(">query_{}\n{}\n", idx, ungapped));
    }
    fs::write(&input_path, fasta).map_err(|e| e.to_string())?;

    let threads = resolved_threads(req.threads);
    let outfmt = if req.outfmt == 0 { 15 } else { req.outfmt };
    let mut args = vec![
        "-query".to_string(),
        input_path.to_string_lossy().to_string(),
        "-outfmt".to_string(),
        outfmt.to_string(),
        "-num_threads".to_string(),
        threads.to_string(),
    ];
    if req.is_fasta_subject {
        args.push("-subject".to_string());
    } else {
        args.push("-db".to_string());
    }
    args.push(req.database_path.clone());

    let env = HashMap::new();
    let (stdout, stderr) = run_output(&exe, &args, &work_dir, &env)?;
    Ok(LocalBlastResponse {
        stdout,
        command_line: format!("{} {}", exe, args.join(" ")),
        stderr_log: stderr,
    })
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalHMMERRequest {
    pub mode: String,
    pub sequences: Vec<SequenceInput>,
    pub hmm_profile_paths: Vec<String>,
    pub threshold_mode: String,
    pub domain_ievalue_cutoff: f64,
    pub hmmer_bin_dir: String,
    pub threads: usize,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalHMMERResponse {
    pub domtblout: String,
    pub command_line: String,
    pub stderr_log: String,
    pub hmmer_version: String,
}

fn pressed_indexes_present(hmm_path: &str) -> bool {
    [".h3m", ".h3i", ".h3f", ".h3p"]
        .iter()
        .all(|ext| Path::new(&format!("{}{}", hmm_path, ext)).is_file())
}

fn stable_dir_hash(input: &str) -> u64 {
    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    input.hash(&mut hasher);
    hasher.finish()
}

fn pressed_db_dir() -> PathBuf {
    dirs::home_dir()
        .unwrap_or_else(|| PathBuf::from("."))
        .join("tmp")
        .join("seqbench")
        .join("hmmer_pressed")
}

pub fn run_local_hmmer_sync(req: LocalHMMERRequest) -> Result<LocalHMMERResponse, String> {
    if req.sequences.is_empty() {
        return Err("No sequences available for HMMER domain search.".into());
    }
    let profiles: Vec<String> = req
        .hmm_profile_paths
        .iter()
        .map(|p| p.trim().to_string())
        .filter(|p| !p.is_empty())
        .collect();
    if profiles.is_empty() {
        return Err("Please select at least one .hmm profile file.".into());
    }
    for p in &profiles {
        if !Path::new(p).is_file() {
            return Err(format!("HMM profile file not found: {}", p));
        }
    }

    let mode = req.mode.clone();
    let exe = exe_in_dir(&req.hmmer_bin_dir, &[&format!("{}.exe", mode), &mode]);
    if exe.is_empty() {
        return Err(format!("HMMER executable '{}' not found.", mode));
    }
    let press_exe = exe_in_dir(&req.hmmer_bin_dir, &["hmmpress.exe", "hmmpress"]);

    let work_dir = make_scratch_dir("hmmer")?;
    let fasta_path = work_dir.join("input_proteins.faa");
    let domtbl_path = work_dir.join("domtblout.txt");

    let mut fasta = String::new();
    for (idx, rec) in req.sequences.iter().enumerate() {
        let protein: String = rec
            .raw_sequence
            .to_uppercase()
            .chars()
            .filter(|c| *c != '-' && *c != '*')
            .collect();
        if protein.is_empty() {
            continue;
        }
        fasta.push_str(&format!(">seq_{}\n{}\n", idx, protein));
    }
    if fasta.is_empty() {
        return Err("No valid protein sequences for HMMER search.".into());
    }
    fs::write(&fasta_path, fasta).map_err(|e| e.to_string())?;

    let target_hmm: String;
    if mode == "hmmsearch" {
        if profiles.len() == 1 {
            target_hmm = profiles[0].clone();
        } else {
            let merged_path = work_dir.join("merged_profiles.hmm");
            let mut merged = Vec::new();
            for p in &profiles {
                let data = fs::read(p).map_err(|e| e.to_string())?;
                merged.extend_from_slice(&data);
                if merged.last() != Some(&0x0A) {
                    merged.push(0x0A);
                }
            }
            fs::write(&merged_path, merged).map_err(|e| e.to_string())?;
            target_hmm = merged_path.to_string_lossy().to_string();
        }
    } else {
        let source = profiles[0].clone();
        if pressed_indexes_present(&source) {
            target_hmm = source;
        } else {
            if press_exe.is_empty() {
                return Err("HMMER executable 'hmmpress' not found.".into());
            }
            let meta = fs::metadata(&source).map_err(|e| e.to_string())?;
            let key = format!("{}|{}|{:?}", source, meta.len(), meta.modified().ok());
            let digest = format!("{:016x}", stable_dir_hash(&key));
            let cache_dir = pressed_db_dir().join(&digest);
            fs::create_dir_all(&cache_dir).map_err(|e| e.to_string())?;
            let base_name = Path::new(&source)
                .file_name()
                .map(|s| s.to_string_lossy().to_string())
                .unwrap_or_else(|| "db.hmm".to_string());
            let staged = cache_dir.join(&base_name);
            if !staged.is_file() {
                fs::copy(&source, &staged).map_err(|e| e.to_string())?;
            }
            if !pressed_indexes_present(&staged.to_string_lossy()) {
                let env = HashMap::new();
                let staged_str = staged.to_string_lossy().to_string();
                run_output(&press_exe, &["-f".to_string(), staged_str], &cache_dir, &env)?;
            }
            target_hmm = staged.to_string_lossy().to_string();
        }
    }

    let threads = resolved_threads(req.threads);
    let mut args = vec![
        "--noali".to_string(),
        "--cpu".to_string(),
        threads.to_string(),
        "--domtblout".to_string(),
        domtbl_path.to_string_lossy().to_string(),
    ];
    let threshold_summary: String;
    if req.threshold_mode == "cut_ga" {
        args.push("--cut_ga".to_string());
        threshold_summary = "--cut_ga".to_string();
    } else if req.threshold_mode == "cut_tc" {
        args.push("--cut_tc".to_string());
        threshold_summary = "--cut_tc".to_string();
    } else {
        let ev = format!("{:.2e}", req.domain_ievalue_cutoff.max(1e-300));
        args.push("-E".to_string());
        args.push(ev.clone());
        args.push("--domE".to_string());
        args.push(ev.clone());
        threshold_summary = format!("E-value <= {}", ev);
    }
    args.push(target_hmm.clone());
    args.push(fasta_path.to_string_lossy().to_string());

    let env = HashMap::new();
    let (_, stderr) = run_output(&exe, &args, &work_dir, &env)?;
    let domtbl = fs::read_to_string(&domtbl_path).unwrap_or_default();

    let version_exe = exe_in_dir(&req.hmmer_bin_dir, &["hmmsearch.exe", "hmmsearch"]);
    let version = if !version_exe.is_empty() {
        run_output(&version_exe, &["-h".to_string()], &work_dir, &env)
            .map(|(out, err)| {
                let combined = format!("{}\n{}", out, err);
                combined
                    .lines()
                    .map(str::trim)
                    .find(|l| !l.is_empty())
                    .unwrap_or("HMMER")
                    .to_string()
            })
            .unwrap_or_else(|_| mode.clone())
    } else {
        mode.clone()
    };

    Ok(LocalHMMERResponse {
        domtblout: domtbl,
        command_line: format!("{} {} (threshold: {})", exe, args.join(" "), threshold_summary),
        stderr_log: stderr,
        hmmer_version: version,
    })
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HttpProxyRequest {
    pub url: String,
    pub method: String,
    pub headers: HashMap<String, String>,
    pub body: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HttpProxyResponse {
    pub status: u16,
    pub body: String,
    pub content_type: String,
}

const NCBI_BLAST_PREFIX: &str = "https://blast.ncbi.nlm.nih.gov/";
const EBI_IPRSCAN5_PREFIX: &str = "https://www.ebi.ac.uk/Tools/services/rest/iprscan5/";

pub fn http_proxy_request_sync(req: HttpProxyRequest) -> Result<HttpProxyResponse, String> {
    let url = req.url.trim();
    if !url.starts_with(NCBI_BLAST_PREFIX) && !url.starts_with(EBI_IPRSCAN5_PREFIX) {
        return Err("URL is outside the allowlisted NCBI BLAST / EBI InterProScan5 endpoints.".into());
    }

    let agent = ureq::AgentBuilder::new()
        .timeout(std::time::Duration::from_secs(120))
        .build();

    let method = req.method.to_uppercase();
    let mut request = if method == "POST" {
        agent.post(url)
    } else {
        agent.get(url)
    };
    for (key, value) in &req.headers {
        request = request.set(key, value);
    }
    if method == "POST" && !req.headers.contains_key("Content-Type") {
        request = request.set("Content-Type", "application/x-www-form-urlencoded");
    }

    let response = if method == "POST" {
        request.send_string(&req.body)
    } else {
        request.call()
    }
    .map_err(|e| format!("HTTP request failed: {}", e))?;

    let status = response.status();
    let content_type = response
        .header("Content-Type")
        .unwrap_or("text/plain")
        .to_string();
    let body = response.into_string().map_err(|e| format!("Failed to read response: {}", e))?;
    Ok(HttpProxyResponse {
        status,
        body,
        content_type,
    })
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkspaceFileData {
    pub path: String,
    pub bytes: Vec<u8>,
}

fn autosave_path() -> PathBuf {
    let base = dirs::data_dir()
        .or_else(dirs::home_dir)
        .unwrap_or_else(|| PathBuf::from("."));
    base.join("SeqBench").join("last_session.seqbench")
}

pub fn autosave_workspace_sync(bytes: Vec<u8>) -> Result<bool, String> {
    let path = autosave_path();
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    fs::write(&path, bytes).map_err(|e| e.to_string())?;
    Ok(true)
}

pub fn load_autosave_workspace_sync() -> Option<Vec<u8>> {
    let path = autosave_path();
    fs::read(&path).ok()
}
