use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Runtime, State};
use tauri_plugin_cloud_bridge::CloudBridgeExt;

use crate::pdfium_ios::PdfiumState;

#[derive(Serialize, Deserialize, Clone)]
pub struct StagedDocResponse {
    pub doc_id: String,
    pub local_path: String,
    pub display_name: String,
    pub bookmark_base64: String,
}

#[derive(Serialize)]
struct SyncPayload {
    #[serde(rename = "localStagedPath")]
    local_staged_path: String,
    #[serde(rename = "bookmarkBase64")]
    bookmark_base64: String,
}

#[derive(Deserialize)]
struct SyncResponse {
    refreshed_bookmark: Option<String>,
}

#[derive(Serialize)]
struct ResolvePayload {
    #[serde(rename = "bookmarkBase64")]
    bookmark_base64: String,
}

#[tauri::command]
pub async fn open_cloud_pdf<R: Runtime>(
    app: AppHandle<R>,
    pdf_state: State<'_, PdfiumState>,
) -> Result<StagedDocResponse, String> {
    let staged: StagedDocResponse = app
        .cloud_bridge()
        .0
        .run_mobile_plugin("presentOpenPicker", ())
        .map_err(|e| format!("Picker failed: {e}"))?;

    pdf_state
        .open_staged_document(&staged.doc_id, &staged.local_path)
        .map_err(|e| format!("PDFium load failed: {e}"))?;

    Ok(staged)
}

#[tauri::command]
pub async fn open_recent_cloud_pdf<R: Runtime>(
    app: AppHandle<R>,
    pdf_state: State<'_, PdfiumState>,
    bookmark_base64: String,
) -> Result<StagedDocResponse, String> {
    let staged: StagedDocResponse = app
        .cloud_bridge()
        .0
        .run_mobile_plugin("resolveBookmark", ResolvePayload { bookmark_base64 })
        .map_err(|e| format!("Recent file resolution failed: {e}"))?;

    pdf_state
        .open_staged_document(&staged.doc_id, &staged.local_path)
        .map_err(|e| format!("PDFium load failed: {e}"))?;

    Ok(staged)
}

#[tauri::command]
pub async fn save_cloud_pdf<R: Runtime>(
    app: AppHandle<R>,
    pdf_state: State<'_, PdfiumState>,
    doc_id: String,
    local_path: String,
    bookmark_base64: String,
) -> Result<Option<String>, String> {
    // 1. Atomic temp write -> evict mmap -> rename -> re-open in doc_cache
    pdf_state
        .save_and_rebind_mmap(&doc_id, &local_path)
        .map_err(|e| format!("PDFium save failed: {e}"))?;

    // 2. Coordinated write-back to Google Drive / OneDrive / iCloud
    let res: SyncResponse = app
        .cloud_bridge()
        .0
        .run_mobile_plugin(
            "syncBackToCloud",
            SyncPayload {
                local_staged_path: local_path,
                bookmark_base64,
            },
        )
        .map_err(|e| format!("Cloud sync failed: {e}"))?;

    Ok(res.refreshed_bookmark)
}

#[tauri::command]
pub async fn close_cloud_pdf(
    pdf_state: State<'_, PdfiumState>,
    doc_id: String,
    local_path: String,
) -> Result<(), String> {
    // Evict from doc_cache first so mmap is released before deleting the file
    pdf_state.close_document(&doc_id);
    if std::path::Path::new(&local_path).exists() {
        std::fs::remove_file(&local_path)
            .map_err(|e| format!("Failed to clean staged file: {e}"))?;
    }
    Ok(())
}
