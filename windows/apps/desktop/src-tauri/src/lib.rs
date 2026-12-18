mod engines;
mod bio_tools;

use engines::{
    detect_all_tools, host_cpu_count, probe_all_tools, run_alignment_sync, run_tree_sync,
    ExternalAlignRequest, ExternalAlignResponse, ExternalTreeRequest, ExternalTreeResponse,
    ToolPaths, ToolStatus,
};
use bio_tools::{
    autosave_workspace_sync, http_proxy_request_sync, load_autosave_workspace_sync,
    run_local_blast_sync, run_local_hmmer_sync, HttpProxyRequest, HttpProxyResponse,
    LocalBlastRequest, LocalBlastResponse, LocalHMMERRequest, LocalHMMERResponse,
    WorkspaceFileData,
};
use tauri::AppHandle;
use tauri_plugin_dialog::DialogExt;

#[tauri::command]
fn get_cpu_count() -> usize {
    host_cpu_count()
}

#[tauri::command]
fn detect_tools(app: AppHandle) -> ToolPaths {
    detect_all_tools(&app)
}

#[tauri::command]
async fn probe_tools(paths: ToolPaths) -> Vec<ToolStatus> {
    tokio::task::spawn_blocking(move || probe_all_tools(&paths))
        .await
        .unwrap_or_default()
}

#[tauri::command]
async fn run_external_alignment(req: ExternalAlignRequest) -> Result<ExternalAlignResponse, String> {
    tokio::task::spawn_blocking(move || run_alignment_sync(req))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn run_external_tree(req: ExternalTreeRequest) -> Result<ExternalTreeResponse, String> {
    tokio::task::spawn_blocking(move || run_tree_sync(req))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn run_local_blast(req: LocalBlastRequest) -> Result<LocalBlastResponse, String> {
    tokio::task::spawn_blocking(move || run_local_blast_sync(req))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn run_local_hmmer(req: LocalHMMERRequest) -> Result<LocalHMMERResponse, String> {
    tokio::task::spawn_blocking(move || run_local_hmmer_sync(req))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn http_proxy_request(req: HttpProxyRequest) -> Result<HttpProxyResponse, String> {
    tokio::task::spawn_blocking(move || http_proxy_request_sync(req))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn save_file_bytes(app: AppHandle, default_name: String, bytes: Vec<u8>) -> Result<bool, String> {
    let picked = app
        .dialog()
        .file()
        .set_file_name(&default_name)
        .blocking_save_file();
    if let Some(path) = picked {
        if let Some(p) = path.as_path() {
            std::fs::write(p, bytes).map_err(|e| e.to_string())?;
            return Ok(true);
        }
    }
    Ok(false)
}

#[tauri::command]
async fn save_workspace_file(app: AppHandle, default_name: String, bytes: Vec<u8>) -> Result<bool, String> {
    let picked = app
        .dialog()
        .file()
        .set_file_name(&default_name)
        .blocking_save_file();
    if let Some(path) = picked {
        if let Some(p) = path.as_path() {
            std::fs::write(p, bytes).map_err(|e| e.to_string())?;
            return Ok(true);
        }
    }
    Ok(false)
}

#[tauri::command]
async fn open_workspace_file(app: AppHandle) -> Option<WorkspaceFileData> {
    let picked = app.dialog().file().blocking_pick_file();
    let path = picked?.as_path()?.to_path_buf();
    let bytes = std::fs::read(&path).ok()?;
    Some(WorkspaceFileData {
        path: path.to_string_lossy().to_string(),
        bytes,
    })
}

#[tauri::command]
async fn autosave_workspace(bytes: Vec<u8>) -> Result<bool, String> {
    tokio::task::spawn_blocking(move || autosave_workspace_sync(bytes))
        .await
        .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn load_autosave_workspace() -> Option<Vec<u8>> {
    tokio::task::spawn_blocking(load_autosave_workspace_sync)
        .await
        .ok()
        .flatten()
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_fs::init())
        .invoke_handler(tauri::generate_handler![
            get_cpu_count,
            detect_tools,
            probe_tools,
            run_external_alignment,
            run_external_tree,
            save_file_bytes,
            run_local_blast,
            run_local_hmmer,
            http_proxy_request,
            save_workspace_file,
            open_workspace_file,
            autosave_workspace,
            load_autosave_workspace
        ])
        .run(tauri::generate_context!())
        .expect("error while running SeqBench Windows desktop application");
}
