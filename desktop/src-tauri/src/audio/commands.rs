use crate::host::AppHandle;
use crate::host::{Manager, State};

use crate::audio::device;
use crate::audio::engine;
use crate::audio::state::AudioState;
use crate::audio::timing;
use crate::audio::types::{AudioLoadResult, AudioSink};

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn audio_load_file(
    path: String,
    cache_key: Option<String>,
    start_paused: bool,
    app: AppHandle,
    state: State<'_, AudioState>,
) -> Result<AudioLoadResult, String> {
    let normalization_cache_dir = app
        .path()
        .app_cache_dir()
        .ok()
        .map(|dir| dir.join("audio-normalization"));
    engine::load_file(
        path,
        normalization_cache_dir,
        cache_key,
        start_paused,
        state,
    )
    .await
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn audio_load_url(
    url: String,
    session_id: Option<String>,
    cache_path: Option<String>,
    cache_key: Option<String>,
    start_paused: bool,
    app: AppHandle,
    state: State<'_, AudioState>,
) -> Result<AudioLoadResult, String> {
    let normalization_cache_dir = app
        .path()
        .app_cache_dir()
        .ok()
        .map(|dir| dir.join("audio-normalization"));
    engine::load_url(
        url,
        session_id,
        cache_path,
        normalization_cache_dir,
        cache_key,
        start_paused,
        state,
    )
    .await
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_play(state: State<'_, AudioState>) {
    engine::play(state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_pause(state: State<'_, AudioState>) {
    engine::pause(state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_stop(state: State<'_, AudioState>) {
    engine::stop(state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_seek(position: f64, state: State<'_, AudioState>) -> Result<(), String> {
    engine::seek(position, state)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_volume(volume: f64, state: State<'_, AudioState>) {
    engine::set_volume(volume, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_playback_rate(rate: f64, state: State<'_, AudioState>) {
    engine::set_playback_rate(rate, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_ab_loop(a: Option<f64>, b: Option<f64>, state: State<'_, AudioState>) {
    engine::set_ab_loop(a, b, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_get_position(state: State<'_, AudioState>) -> f64 {
    engine::get_position(state)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_eq(enabled: bool, gains: Vec<f64>, state: State<'_, AudioState>) {
    engine::set_eq(enabled, gains, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_stereo(width: f64, state: State<'_, AudioState>) {
    engine::set_stereo(width, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_visualizer(enabled: bool, state: State<'_, AudioState>) {
    engine::set_visualizer(enabled, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_normalization(enabled: bool, state: State<'_, AudioState>) {
    engine::set_normalization(enabled, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_is_playing(state: State<'_, AudioState>) -> bool {
    engine::is_playing(state)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_metadata(
    title: String,
    artist: String,
    cover_url: Option<String>,
    duration_secs: f64,
    state: State<'_, AudioState>,
) {
    engine::set_metadata(title, artist, cover_url, duration_secs, state);
}

/// Enables/disables the native Touch Bar integration (karaoke lyrics +
/// transport). The frontend only sends this on macOS.
#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn touchbar_set_enabled(enabled: bool) {
    crate::touchbar::set_enabled(enabled);
}

/// Full touch-bar preference (mode / element order+visibility / always-lyrics).
#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn touchbar_set_config(config: crate::touchbar::TouchBarConfig) {
    crate::touchbar::set_config(config);
}

/// Whether this Mac has a physical Touch Bar. The frontend only calls this on
/// macOS; it gates the Touch Bar settings tab.
#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn touchbar_supported() -> bool {
    crate::touchbar::supported()
}

/// Hard-clear the karaoke line on the Touch Bar. Called the instant the track
/// changes so the previous song's lyrics never linger/attach to the new one,
/// even in the "always show lyrics" (hold) mode.
#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn touchbar_reset_lyrics() {
    crate::touchbar::reset_lyrics();
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_playback_state(playing: bool, state: State<'_, AudioState>) {
    engine::set_playback_state(playing, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_media_position(position: f64, state: State<'_, AudioState>) {
    engine::set_media_position(position, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_list_devices() -> Vec<AudioSink> {
    device::list_devices()
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_switch_device(
    device_name: Option<String>,
    state: State<'_, AudioState>,
) -> Result<(), String> {
    device::switch_device(state, device_name)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_follow_default_output(follow: bool, state: State<'_, AudioState>) {
    device::set_follow_default_output(state, follow);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn save_track_to_path(cache_path: String, dest_path: String) -> Result<String, String> {
    engine::save_track_to_path(cache_path, dest_path).await
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_lyrics_timeline(
    app: crate::host::AppHandle,
    lines: Vec<crate::audio::types::LyricsTimingLine>,
    state: State<'_, AudioState>,
) {
    timing::audio_set_lyrics_timeline(app, lines, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_clear_lyrics_timeline(
    app: crate::host::AppHandle,
    state: State<'_, AudioState>,
) {
    timing::audio_clear_lyrics_timeline(app, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_set_comments_timeline(
    comments: Vec<crate::audio::types::FloatingCommentEvent>,
    state: State<'_, AudioState>,
) {
    timing::audio_set_comments_timeline(comments, state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_clear_comments_timeline(state: State<'_, AudioState>) {
    timing::audio_clear_comments_timeline(state);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn audio_preview_play(
    path: String,
    volume: f64,
    r#gen: u64,
    state: State<'_, AudioState>,
) -> Result<(), String> {
    engine::preview_play(path, volume, r#gen, state).await
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn audio_preview_stop(fade_ms: u64, r#gen: u64, state: State<'_, AudioState>) {
    engine::preview_stop(fade_ms, r#gen, state);
}
