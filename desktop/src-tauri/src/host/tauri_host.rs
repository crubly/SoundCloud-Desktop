//! Tauri shell: thin re-exports so shared code stays shell-agnostic.

use std::future::Future;

pub use tauri::{Emitter, Manager, State};

pub type AppHandle = crate::rt::AppHandle;
pub type WebviewWindow = crate::rt::WebviewWindow;

/// Fire-and-forget task on the shell's async runtime.
pub fn spawn<F>(fut: F)
where
    F: Future<Output = ()> + Send + 'static,
{
    tauri::async_runtime::spawn(fut);
}

/// Run blocking work off the async threads.
pub async fn spawn_blocking<F, R>(f: F) -> Result<R, String>
where
    F: FnOnce() -> R + Send + 'static,
    R: Send + 'static,
{
    tauri::async_runtime::spawn_blocking(f)
        .await
        .map_err(|e| e.to_string())
}

/// Open a URL in the system browser.
pub fn open_url(app: &AppHandle, url: &str) -> Result<(), String> {
    use tauri_plugin_opener::OpenerExt;
    app.opener()
        .open_url(url, None::<&str>)
        .map_err(|e| e.to_string())
}
