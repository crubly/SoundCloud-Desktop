//! Shell-agnostic bootstrap of the core: directories, the shared tokio
//! runtime, local HTTP servers, catalog, track cache, audio engine, auth.
//! Called from the Tauri `setup` hook and from the native (Swift) entry point.

use std::sync::{Arc, Mutex};

use crate::discord::DiscordState;
use crate::host::{AppHandle, Manager};
use crate::network::server::ServerState;
use crate::{app, audio, auth, lan_sync, network, scapi, touchbar, track_cache, yt};

pub fn setup_core(handle: &AppHandle) {
    let cache_dir = handle
        .path()
        .app_cache_dir()
        .expect("failed to resolve app cache dir");
    let data_dir = handle
        .path()
        .app_data_dir()
        .expect("failed to resolve app data dir");

    let audio_dir = cache_dir.join("audio");
    std::fs::create_dir_all(&audio_dir).ok();

    let liked_audio_dir = cache_dir.join("audio_liked");
    std::fs::create_dir_all(&liked_audio_dir).ok();

    // Raw staging ("А") for freshly downloaded bytes pending transcode
    // into the clean m4a caches ("Б" = audio_dir / audio_liked).
    let incoming_audio_dir = cache_dir.join("audio_incoming");
    std::fs::create_dir_all(&incoming_audio_dir).ok();

    let assets_dir = cache_dir.join("assets");
    std::fs::create_dir_all(&assets_dir).ok();

    let wallpapers_dir = cache_dir.join("wallpapers");
    std::fs::create_dir_all(&wallpapers_dir).ok();

    let images_dir = data_dir.join("images");
    std::fs::create_dir_all(&images_dir).ok();

    network::edge::init(data_dir.clone());

    let http_client = wreq::Client::builder()
        .build()
        .expect("failed to build HTTP client");
    let auth_http_client = http_client.clone();
    let rt = tokio::runtime::Runtime::new().expect("failed to create tokio runtime");

    #[cfg(not(feature = "shell-tauri"))]
    crate::host::set_runtime(rt.handle().clone());

    network::proxy::STATE
        .set(network::proxy::State {
            assets_dir,
            http_client: http_client.clone(),
            rt_handle: rt.handle().clone(),
        })
        .ok();

    network::image_cache::STATE
        .set(network::image_cache::ImageCache {
            dir: images_dir,
            http_client: http_client.clone(),
        })
        .ok();

    let (static_port, proxy_port) = rt.block_on(network::server::start_all(wallpapers_dir));
    let rt_handle = rt.handle().clone();

    std::thread::spawn(move || {
        rt.block_on(std::future::pending::<()>());
    });

    handle.manage(Arc::new(ServerState {
        static_port,
        proxy_port,
    }));
    app::diagnostics::mark_session_started(handle);
    app::diagnostics::start_linux_fd_monitor(handle);

    let catalog = Arc::new(scapi::ScCatalog::new(http_client.clone()));
    catalog.set_app_handle(handle.clone());
    scapi::CATALOG.set(catalog).ok();

    handle.manage(Arc::new(DiscordState {
        client: Mutex::new(None),
    }));

    let ffmpeg_dir = cache_dir.join("ffmpeg");
    std::fs::create_dir_all(&ffmpeg_dir).ok();

    let yt_dir = cache_dir.join("yt");
    std::fs::create_dir_all(&yt_dir).ok();
    let mut yt_state = yt::init(audio_dir.clone(), yt_dir);
    yt_state.set_app_handle(handle.clone());
    let yt_warm = yt_state.clone();
    handle.manage(yt_state);
    rt_handle.spawn(async move {
        yt_warm.binary().await;
    });

    let mut track_cache_state = track_cache::init(audio_dir, liked_audio_dir, incoming_audio_dir);
    lan_sync::init(handle.clone());
    track_cache_state.set_app_handle(handle.clone());
    let recovery_state = track_cache_state.clone();
    handle.manage(track_cache_state);
    // Acquire ffmpeg (system PATH or one-time download) in the background,
    // then sweep interrupted temps and resume transcoding raw files left
    // by a previous crash/close.
    rt_handle.spawn(async move {
        recovery_state.init_ffmpeg(ffmpeg_dir).await;
        recovery_state.recover_incoming().await;
    });

    let audio_state = audio::init();
    let analyser_buffer = audio_state.analyser_buffer.clone();
    handle.manage(audio_state);
    audio::start_tick_emitter(handle);
    audio::start_media_controls(handle);
    audio::start_default_output_monitor(handle);
    audio::start_fft_thread(handle.clone(), analyser_buffer);
    touchbar::start_touchbar(handle);

    let auth_state = auth::SessionStore::init(data_dir, auth_http_client, rt_handle);
    handle.manage(auth_state);
}
