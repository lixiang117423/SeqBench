mod engines;

use engines::{
    detect_all_tools, host_cpu_count, probe_all_tools, run_alignment_sync, run_tree_sync,
    ExternalAlignRequest, ExternalAlignResponse, ExternalTreeRequest, ExternalTreeResponse,
    ToolPaths, ToolStatus,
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
            save_file_bytes
        ])
        .run(tauri::generate_context!())
        .expect("error while running SeqBench Windows desktop application");
}
