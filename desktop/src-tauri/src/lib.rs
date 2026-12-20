mod app;
mod audio;
mod auth;
mod core;
mod discord;
mod host;
mod lan_sync;
#[cfg(feature = "shell-tauri")]
mod macos_glass;
mod network;
#[cfg(feature = "shell-tauri")]
mod rt;
mod scapi;
mod shared;
#[cfg(feature = "shell-tauri")]
mod shell_tauri;
mod touchbar;
mod track_cache;
mod updater;
mod yt;

#[cfg(not(feature = "shell-tauri"))]
pub mod native;

#[cfg(feature = "shell-tauri")]
pub use shell_tauri::run;
