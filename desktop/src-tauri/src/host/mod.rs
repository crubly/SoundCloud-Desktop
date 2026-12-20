//! Host abstraction: the core runs either inside the Tauri shell (React UI in a
//! WebView) or inside the native Swift shell (`native` feature, linked as a
//! staticlib). Modules import `AppHandle`/`State`/`Emitter`/`Manager` from here
//! instead of `tauri::` so the same code compiles for both shells.

#[cfg(feature = "shell-tauri")]
mod tauri_host;
#[cfg(feature = "shell-tauri")]
pub use tauri_host::*;

#[cfg(not(feature = "shell-tauri"))]
mod native_host;
#[cfg(not(feature = "shell-tauri"))]
pub use native_host::*;
