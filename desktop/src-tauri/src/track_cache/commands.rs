use crate::host::State;

use crate::track_cache::state::{
    CacheInventoryEntry, CacheRequest, LikeCacheEntry, TrackCacheEntry, TrackCacheState,
    TranscodeStatus,
};

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EnsureCachedRequest {
    pub urn: String,
    #[serde(default)]
    pub url: Option<String>,
    #[serde(default)]
    pub urls: Option<Vec<String>>,
    #[serde(default)]
    pub download_urls: Option<Vec<String>>,
    #[serde(default)]
    pub storage_urls: Option<Vec<String>>,
    #[serde(default)]
    pub session_id: Option<String>,
    #[serde(default)]
    pub hq: bool,
    /// API-reported track length (ms) for truncated-download detection.
    #[serde(default)]
    pub duration_ms: Option<u64>,
}

impl EnsureCachedRequest {
    /// Resolve the ordered `/stream` fallback URLs (`urls` preferred, else `url`).
    fn fallback_urls(&self) -> Option<Vec<String>> {
        match (&self.urls, &self.url) {
            (Some(u), _) if !u.is_empty() => Some(u.clone()),
            (_, Some(u)) => Some(vec![u.clone()]),
            _ => None,
        }
    }
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PreloadEntry {
    pub urn: String,
    pub url: Option<String>,
    pub urls: Option<Vec<String>>,
    #[serde(default)]
    pub download_urls: Option<Vec<String>>,
    pub storage_urls: Option<Vec<String>>,
    pub session_id: Option<String>,
    #[serde(default)]
    pub hq: bool,
    #[serde(default)]
    pub duration_ms: Option<u64>,
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn track_ensure_cached(
    request: EnsureCachedRequest,
    state: State<'_, TrackCacheState>,
) -> Result<TrackCacheEntry, String> {
    let fallback_urls = request
        .fallback_urls()
        .ok_or_else(|| "no stream URL provided".to_string())?;
    let storage_urls = request.storage_urls.unwrap_or_default();
    let download_urls = request.download_urls.unwrap_or_default();
    state
        .ensure_cached(CacheRequest {
            urn: &request.urn,
            urls: &fallback_urls,
            download_urls: &download_urls,
            storage_urls: &storage_urls,
            session_id: request.session_id.as_deref(),
            hq: request.hq,
            liked: false,
            expected_duration_ms: request.duration_ms,
        })
        .await
}

#[derive(serde::Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ExportOptionsPayload {
    pub format: Option<String>,
    pub speed: Option<f64>,
    pub eq_gains: Option<Vec<f64>>,
    pub crop_cover_square: Option<bool>,
}

/// Download-to-file. Pulls from the clean m4a cache, transcoding raw bytes or
/// fetching from streaming as needed, applies optional speed/EQ DSP and format,
/// and embeds `cover_url` when possible.
#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn track_export(
    request: EnsureCachedRequest,
    dest_path: String,
    cover_url: Option<String>,
    options: Option<ExportOptionsPayload>,
    state: State<'_, TrackCacheState>,
) -> Result<String, String> {
    let fallback_urls = request
        .fallback_urls()
        .ok_or_else(|| "no stream URL provided".to_string())?;
    let storage_urls = request.storage_urls.unwrap_or_default();
    let download_urls = request.download_urls.unwrap_or_default();
    let opts = options.unwrap_or_default();
    state
        .export_track(
            CacheRequest {
                urn: &request.urn,
                urls: &fallback_urls,
                download_urls: &download_urls,
                storage_urls: &storage_urls,
                session_id: request.session_id.as_deref(),
                hq: request.hq,
                liked: false,
                expected_duration_ms: request.duration_ms,
            },
            dest_path,
            cover_url,
            super::transcode::ExportAudioOptions {
                format: opts.format.unwrap_or_else(|| "m4a".to_string()),
                speed: opts.speed,
                eq_gains: opts.eq_gains,
                crop_cover_square: opts
                    .crop_cover_square
                    .unwrap_or_else(|| request.urn.starts_with("youtube:tracks:")),
            },
        )
        .await
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_is_cached(urn: String, state: State<'_, TrackCacheState>) -> bool {
    state.is_cached(&urn)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_transcode_status(state: State<'_, TrackCacheState>) -> TranscodeStatus {
    state.transcode_status()
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_get_cache_path(urn: String, state: State<'_, TrackCacheState>) -> Option<String> {
    state.get_cache_path(&urn)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_get_cache_info(
    urn: String,
    state: State<'_, TrackCacheState>,
) -> Option<TrackCacheEntry> {
    state.get_cache_entry(&urn)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn track_preload(
    entries: Vec<PreloadEntry>,
    state: State<'_, TrackCacheState>,
) -> Result<(), String> {
    let mut queued = 0u32;
    for entry in entries {
        if state.is_cached(&entry.urn) {
            continue;
        }

        let Some(permit) = state.try_acquire_preload_slot() else {
            continue;
        };

        queued += 1;
        let state = state.inner().clone();
        let urn = entry.urn;
        let fallback_urls: Vec<String> = match (entry.urls, entry.url) {
            (Some(u), _) if !u.is_empty() => u,
            (_, Some(u)) => vec![u],
            _ => continue,
        };
        let storage_urls = entry.storage_urls.unwrap_or_default();
        let download_urls = entry.download_urls.unwrap_or_default();
        let session_id = entry.session_id;
        let hq = entry.hq;
        let duration_ms = entry.duration_ms;

        tokio::spawn(async move {
            let _permit = permit;
            println!("[TrackCache] preloading {urn}");
            if let Err(err) = state
                .ensure_cached(CacheRequest {
                    urn: &urn,
                    urls: &fallback_urls,
                    download_urls: &download_urls,
                    storage_urls: &storage_urls,
                    session_id: session_id.as_deref(),
                    hq,
                    liked: false,
                    expected_duration_ms: duration_ms,
                })
                .await
            {
                eprintln!("[TrackCache] preload {urn}: {err}");
            }
        });
    }
    if queued > 0 {
        println!("[TrackCache] queued {queued} preloads");
    }
    Ok(())
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_cache_size(state: State<'_, TrackCacheState>) -> u64 {
    state.cache_size()
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_liked_cache_size(state: State<'_, TrackCacheState>) -> u64 {
    state.liked_cache_size()
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_clear_cache(state: State<'_, TrackCacheState>) {
    state.clear_cache();
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_remove_cached(urn: String, state: State<'_, TrackCacheState>) -> bool {
    state.remove_cached(&urn)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_clear_liked_cache(state: State<'_, TrackCacheState>) {
    state.clear_liked_cache();
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_list_cached(state: State<'_, TrackCacheState>) -> Vec<String> {
    state.list_cached_urns()
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_cache_inventory(state: State<'_, TrackCacheState>) -> Vec<CacheInventoryEntry> {
    state.cache_inventory()
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_enforce_cache_limit(limit_mb: u64, state: State<'_, TrackCacheState>) {
    state.enforce_limit(limit_mb);
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn track_cache_likes(
    entries: Vec<LikeCacheEntry>,
    state: State<'_, TrackCacheState>,
) -> Result<(), String> {
    let state = state.inner().clone();
    tokio::spawn(async move {
        if let Err(err) = state.cache_likes(entries).await {
            eprintln!("[TrackCache] cache_likes error: {err}");
        }
    });
    Ok(())
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_cache_likes_running(state: State<'_, TrackCacheState>) -> bool {
    state.cache_likes_running()
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn track_cancel_cache_likes(state: State<'_, TrackCacheState>) {
    state.cancel_cache_likes();
}
