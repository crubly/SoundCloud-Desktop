//! Tauri shell entry point (React UI in a WebView).

use tauri::Manager;

use crate::{app, macos_glass, rt};

#[cfg_attr(mobile, tauri::mobile_entry_point)]
#[cfg_attr(feature = "cef", tauri::cef_entry_point)]
pub fn run() {
    let builder = tauri::Builder::<rt::Rt>::new();

    builder
        .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            if let Some(w) = app.get_webview_window("main") {
                let _ = w.show();
                let _ = w.unminimize();
                let _ = w.set_focus();
            }
        }))
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_fs::init())
        .plugin(tauri_plugin_http::init())
        .plugin(tauri_plugin_dialog::init())
        .register_asynchronous_uri_scheme_protocol("scproxy", |_ctx, request, responder| {
            let Some(state) = crate::network::proxy::STATE.get() else {
                responder.respond(
                    http::Response::builder()
                        .status(503)
                        .body(b"not ready".to_vec())
                        .unwrap(),
                );
                return;
            };
            state.rt_handle.spawn(async move {
                responder.respond(crate::network::proxy::handle_uri(request).await);
            });
        })
        .setup(move |app| {
            crate::core::setup_core(app.handle());
            macos_glass::setup_window_glass(app.handle());
            app.manage(app::popover::TrayState::default());
            app::tray::setup_tray(app).expect("failed to setup tray");
            Ok(())
        })
        .on_window_event(|window, event| match event {
            tauri::WindowEvent::CloseRequested { api, .. } => {
                api.prevent_close();
                let _ = window.hide();
            }
            // Transient popover (tray left-click) dismisses on blur; a pinned one
            // (opened from the "Mini player" menu) stays put — closed only by its ✕.
            tauri::WindowEvent::Focused(false)
            if window.label() == app::popover::LABEL =>
                {
                    let st = window.app_handle().state::<app::popover::TrayState>();
                    if !st.is_pinned() {
                        let _ = window.hide();
                        st.mark_hidden();
                    }
                }
            _ => {}
        })
        .invoke_handler(tauri::generate_handler![
            crate::network::server::get_server_ports,
            crate::network::server::get_local_ipc_token,
            crate::app::diagnostics::diagnostics_log,
            crate::discord::discord_connect,
            crate::discord::discord_disconnect,
            crate::discord::discord_set_activity,
            crate::discord::discord_clear_activity,
            crate::audio::audio_load_file,
            crate::audio::audio_load_url,
            crate::audio::audio_play,
            crate::audio::audio_pause,
            crate::audio::audio_stop,
            crate::audio::audio_seek,
            crate::audio::audio_set_volume,
            crate::audio::audio_set_playback_rate,
            crate::audio::audio_set_ab_loop,
            crate::audio::audio_get_position,
            crate::audio::audio_set_eq,
            crate::audio::audio_set_stereo,
            crate::audio::audio_set_visualizer,
            crate::audio::audio_set_normalization,
            crate::audio::audio_is_playing,
            crate::audio::audio_set_metadata,
            crate::audio::audio_set_playback_state,
            crate::audio::audio_set_media_position,
            crate::audio::audio_list_devices,
            crate::audio::audio_switch_device,
            crate::audio::audio_set_follow_default_output,
            crate::audio::audio_set_lyrics_timeline,
            crate::audio::audio_clear_lyrics_timeline,
            crate::audio::touchbar_set_enabled,
            crate::audio::touchbar_set_config,
            crate::audio::touchbar_supported,
            crate::audio::touchbar_reset_lyrics,
            crate::audio::audio_set_comments_timeline,
            crate::audio::audio_clear_comments_timeline,
            crate::audio::audio_preview_play,
            crate::audio::audio_preview_stop,
            crate::audio::save_track_to_path,
            crate::track_cache::track_ensure_cached,
            crate::track_cache::track_export,
            crate::track_cache::track_is_cached,
            crate::track_cache::track_transcode_status,
            crate::track_cache::track_get_cache_path,
            crate::track_cache::track_get_cache_info,
            crate::track_cache::track_preload,
            crate::track_cache::track_cache_size,
            crate::track_cache::track_liked_cache_size,
            crate::track_cache::track_clear_cache,
            crate::track_cache::track_clear_liked_cache,
            crate::track_cache::track_remove_cached,
            crate::track_cache::track_list_cached,
            crate::track_cache::track_cache_inventory,
            crate::track_cache::track_enforce_cache_limit,
            crate::track_cache::track_cache_likes,
            crate::track_cache::track_cache_likes_running,
            crate::track_cache::track_cancel_cache_likes,
            crate::yt::yt_search,
            crate::yt::yt_resolve,
            crate::yt::yt_ensure_audio,
            crate::network::image_cache::image_cache_size,
            crate::network::image_cache::image_cache_clear,
            crate::auth::auth_status,
            crate::auth::auth_set_session,
            crate::auth::auth_logout,
            crate::auth::auth_set_premium,
            crate::auth::sc_auth_login,
            crate::auth::sc_auth_open_browser_login,
            crate::auth::sc_auth_import_cookies,
            crate::auth::sc_auth_export_cookies,
            crate::auth::sc_auth_save_cookies,
            crate::network::edge::edge_config,
            crate::network::edge::edge_note,
            crate::lan_sync::lan_set_state,
            crate::lan_sync::lan_list_peers,
            crate::lan_sync::lan_fetch_peer_lyrics,
            crate::updater::check_app_update,
            crate::updater::install_app_update,
            crate::lan_sync::lan_send_command,
        ])
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
