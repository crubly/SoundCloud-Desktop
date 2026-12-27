//! SoundCloud-only catalog API layer — no scnative.* hosts are ever contacted.
//!
//! Serves the app's catalog endpoints straight from the public
//! `api-v2.soundcloud.com` using a scraped `client_id` (the same technique as
//! the anonymous track downloader). Collections are wrapped into the paged
//! shape the frontend expects (`{collection, page, page_size, has_more}`);
//! SC-native JSON mostly already matches the app's Track/Playlist/User types.
//!
//! Custom premium-only services that only existed on the old backend
//! (discover, recommendations, lyrics, star, aura, history, events, QR-auth,
//! playlists/likes mutations) have no SoundCloud equivalent and return
//! conservative empty results / 404 instead of pinging dead hosts.

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicU8, Ordering};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

use serde_json::{json, Value};
use crate::host::Manager;
#[cfg(feature = "shell-tauri")]
use tauri::{WebviewUrl, WebviewWindowBuilder};
use tokio::sync::{Mutex, RwLock};
use warp::Filter;

use crate::app::diagnostics::log_native;
use crate::host::AppHandle;

const SC_API_V2: &str = "https://api-v2.soundcloud.com";
const SC_WEB: &str = "https://soundcloud.com";
const SC_BRIDGE_LABEL: &str = "sc-bridge";
const SC_BRIDGE_URL: &str = "https://soundcloud.com/";
#[cfg(target_os = "macos")]
const SC_USER_AGENT: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15";
#[cfg(not(target_os = "macos"))]
const SC_USER_AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

static BRIDGE_READY: AtomicBool = AtomicBool::new(false);
static BRIDGE_SEQ: AtomicU64 = AtomicU64::new(1);
static BRIDGE_PENDING: OnceLock<Mutex<HashMap<String, tokio::sync::oneshot::Sender<(u16, String)>>>> =
    OnceLock::new();

fn bridge_pending() -> &'static Mutex<HashMap<String, tokio::sync::oneshot::Sender<(u16, String)>>> {
    BRIDGE_PENDING.get_or_init(|| Mutex::new(HashMap::new()))
}

pub fn reset_sc_bridge(app: &AppHandle) {
    BRIDGE_READY.store(false, Ordering::Release);
    if let Some(win) = app.get_webview_window(SC_BRIDGE_LABEL) {
        let _ = win.clear_all_browsing_data();
        let _ = win.close();
    }
}

async fn ensure_sc_bridge(app: &AppHandle) -> Result<crate::host::WebviewWindow, String> {
    if let Some(win) = app.get_webview_window(SC_BRIDGE_LABEL) {
        if !BRIDGE_READY.load(Ordering::Acquire) {
            for _ in 0..80 {
                if BRIDGE_READY.load(Ordering::Acquire) {
                    break;
                }
                tokio::time::sleep(Duration::from_millis(50)).await;
            }
        }
        return Ok(win);
    }

    BRIDGE_READY.store(false, Ordering::Release);
    let win = open_sc_bridge(app)?;

    for _ in 0..100 {
        if BRIDGE_READY.load(Ordering::Acquire) {
            break;
        }
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
    Ok(win)
}

/// Hidden bridge page finished loading (called by either shell).
pub fn on_bridge_page_loaded() {
    BRIDGE_READY.store(true, Ordering::Release);
}

/// Bridge page title changed: responses come back as `__SCB:{id}:{status}:{body}`.
pub fn on_bridge_title(title: &str) {
    if let Some(rest) = title.strip_prefix("__SCB:") {
        let mut parts = rest.splitn(3, ':');
        if let (Some(id), Some(status_str), Some(body)) = (parts.next(), parts.next(), parts.next())
        {
            let status = status_str.parse::<u16>().unwrap_or(0);
            if let Ok(mut map) = bridge_pending().try_lock()
                && let Some(tx) = map.remove(id)
            {
                let _ = tx.send((status, body.to_string()));
            }
        }
    }
}

pub const BRIDGE_LABEL: &str = SC_BRIDGE_LABEL;

#[cfg(feature = "shell-tauri")]
fn open_sc_bridge(app: &AppHandle) -> Result<crate::host::WebviewWindow, String> {
    let url: tauri::Url = SC_BRIDGE_URL.parse().map_err(|e| format!("bad url: {e}"))?;
    WebviewWindowBuilder::new(app, SC_BRIDGE_LABEL, WebviewUrl::External(url))
        .title("sc-bridge")
        .inner_size(320.0, 240.0)
        .visible(false)
        .skip_taskbar(true)
        .focused(false)
        .user_agent(SC_USER_AGENT)
        .on_page_load(|_w, payload| {
            if matches!(payload.event(), tauri::webview::PageLoadEvent::Finished) {
                on_bridge_page_loaded();
            }
        })
        .on_document_title_changed(|_w, title| on_bridge_title(&title))
        .build()
        .map_err(|e| format!("bridge build: {e}"))
}

#[cfg(not(feature = "shell-tauri"))]
fn open_sc_bridge(app: &AppHandle) -> Result<crate::host::WebviewWindow, String> {
    crate::host::WebviewWindow::open(
        app,
        SC_BRIDGE_LABEL,
        json!({
            "url": SC_BRIDGE_URL,
            "userAgent": SC_USER_AGENT,
            "visible": false,
            "title": "sc-bridge",
            "width": 320,
            "height": 240,
        }),
    )
}

async fn sc_bridge_fetch(
    app: &AppHandle,
    method: &str,
    url: &str,
    oauth_token: Option<&str>,
    body: Option<&Value>,
) -> Result<(u16, String), String> {
    let win = ensure_sc_bridge(app).await?;
    let req_id = BRIDGE_SEQ.fetch_add(1, Ordering::Relaxed).to_string();
    let (tx, rx) = tokio::sync::oneshot::channel();
    bridge_pending().lock().await.insert(req_id.clone(), tx);

    let id_json = serde_json::to_string(&req_id).unwrap_or_default();
    let method_json = serde_json::to_string(method).unwrap_or_default();
    let url_json = serde_json::to_string(url).unwrap_or_default();
    let token_json = serde_json::to_string(&oauth_token).unwrap_or_else(|_| "null".into());
    let body_json = match body {
        Some(v) => serde_json::to_string(&serde_json::to_string(v).unwrap_or_default())
            .unwrap_or_else(|_| "null".into()),
        None => "null".into(),
    };

    let script = format!(
        r#"(async () => {{
  const id = {id_json};
  const method = {method_json};
  const url = {url_json};
  const token = {token_json};
  const rawBody = {body_json};
  try {{
    const headers = {{ "Accept": "application/json, text/javascript, */*; q=0.01" }};
    if (token) headers["Authorization"] = "OAuth " + token;
    if (rawBody !== null) headers["Content-Type"] = "application/json";
    const res = await fetch(url, {{
      method,
      headers,
      credentials: "include",
      body: rawBody !== null ? rawBody : undefined
    }});
    const txt = await res.text();
    document.title = "__SCB:" + id + ":" + res.status + ":" + txt.slice(0, 4096);
  }} catch (e) {{
    document.title = "__SCB:" + id + ":0:" + String(e);
  }}
}})();"#,
    );

    if let Err(e) = win.eval(&script) {
        bridge_pending().lock().await.remove(&req_id);
        return Err(format!("bridge eval: {e}"));
    }

    match tokio::time::timeout(Duration::from_secs(15), rx).await {
        Ok(Ok(res)) => Ok(res),
        Ok(Err(_)) => Err("bridge channel closed".into()),
        Err(_) => {
            bridge_pending().lock().await.remove(&req_id);
            Err("bridge timeout".into())
        }
    }
}

/// Open lyrics source — no key, CORS-open, returns LRC + plain text.
/// Matches the app's `BackendLyricsResponse` shape 1:1.
const LRCLIB_API: &str = "https://lrclib.net/api";

const REQUEST_TIMEOUT: Duration = Duration::from_secs(20);
const CLIENT_ID_MIN_REFRESH: Duration = Duration::from_secs(30);
/// Circuit breaker: stop hammering SC with a stale client_id after a burst.
const FAIL_THRESHOLD: u8 = 3;
const COOLDOWN_SECS: u64 = 300;
/// How long a fetched playlist detail can back the paged `/playlists/{id}/tracks`.
const PLAYLIST_CACHE_TTL: Duration = Duration::from_secs(120);

static AUTH: std::sync::RwLock<Option<crate::auth::ScAuth>> = std::sync::RwLock::new(None);

pub fn set_auth(auth: Option<crate::auth::ScAuth>) {
    if let Ok(mut guard) = AUTH.write() {
        *guard = auth;
    }
    if let Some(c) = CATALOG.get()
        && let Ok(mut id_guard) = c.me_id.try_write()
    {
        *id_guard = None;
    }
}

fn has_auth() -> bool {
    AUTH.read()
        .ok()
        .and_then(|g| g.as_ref().map(|a| a.oauth_token.is_some() || a.cookie_header.is_some()))
        .unwrap_or(false)
}

fn apply_auth(mut req: wreq::RequestBuilder) -> wreq::RequestBuilder {
    if let Ok(guard) = AUTH.read()
        && let Some(auth) = guard.as_ref()
    {
        if let Some(token) = auth.oauth_token.as_deref() {
            req = req.header("Authorization", format!("OAuth {token}"));
        }
        if let Some(cookies) = auth.cookie_header.as_deref() {
            req = req.header("Cookie", cookies);
        }
    }
    req
}

fn now_secs() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

pub struct ScCatalog {
    client: wreq::Client,
    client_id: RwLock<Option<String>>,
    me_id: RwLock<Option<String>>,
    refresh_gate: Mutex<Option<Instant>>,
    fail_count: AtomicU8,
    cooldown_until: std::sync::atomic::AtomicU64,
    app_handle: OnceLock<AppHandle>,
    playlist_cache: Mutex<HashMap<String, (Instant, Value)>>,
    likes_cursors: Mutex<HashMap<String, String>>,
}

impl ScCatalog {
    pub fn new(client: wreq::Client) -> Self {
        Self {
            client,
            client_id: RwLock::new(None),
            me_id: RwLock::new(None),
            refresh_gate: Mutex::new(None),
            fail_count: AtomicU8::new(0),
            cooldown_until: std::sync::atomic::AtomicU64::new(0),
            app_handle: OnceLock::new(),
            playlist_cache: Mutex::new(HashMap::new()),
            likes_cursors: Mutex::new(HashMap::new()),
        }
    }

    async fn me_id(&self) -> Result<String, String> {
        {
            let guard = self.me_id.read().await;
            if let Some(id) = guard.as_ref() {
                return Ok(id.clone());
            }
        }
        let me = self.get("/me", &[]).await?;
        let id = me
            .get("id")
            .and_then(|v| {
                v.as_u64()
                    .map(|n| n.to_string())
                    .or_else(|| v.as_str().map(str::to_string))
            })
            .ok_or_else(|| "missing user id in /me".to_string())?;
        *self.me_id.write().await = Some(id.clone());
        Ok(id)
    }

    pub fn set_app_handle(&self, handle: AppHandle) {
        let _ = self.app_handle.set(handle);
    }

    fn log(&self, level: &str, msg: String) {
        let line = format!("[ScApi] {msg}");
        if let Some(app) = self.app_handle.get() {
            log_native(app, level, &line);
        }
    }

    fn note_success(&self) {
        self.fail_count.store(0, Ordering::Relaxed);
        self.cooldown_until.store(0, Ordering::Relaxed);
    }

    fn note_failure(&self) {
        let count = self.fail_count.fetch_add(1, Ordering::Relaxed) + 1;
        if count >= FAIL_THRESHOLD {
            self.cooldown_until
                .store(now_secs() + COOLDOWN_SECS, Ordering::Relaxed);
            self.fail_count.store(0, Ordering::Relaxed);
            self.log("WARN", format!("circuit open — skipping SC api for {COOLDOWN_SECS}s"));
        }
    }

    fn in_cooldown(&self) -> bool {
        self.cooldown_until.load(Ordering::Relaxed) > now_secs()
    }

    async fn client_id(&self) -> Result<String, String> {
        {
            let cached = self.client_id.read().await;
            if let Some(id) = cached.as_ref() {
                return Ok(id.clone());
            }
        }
        self.refresh_client_id().await
    }

    async fn refresh_client_id(&self) -> Result<String, String> {
        let mut gate = self.refresh_gate.lock().await;
        if let Some(last) = *gate
            && last.elapsed() < CLIENT_ID_MIN_REFRESH
            && let Some(id) = self.client_id.read().await.clone()
        {
            return Ok(id);
        }
        let id = self.fetch_client_id().await?;
        *self.client_id.write().await = Some(id.clone());
        *gate = Some(Instant::now());
        self.log("INFO", "refreshed public SoundCloud client_id".into());
        Ok(id)
    }

    async fn fetch_client_id(&self) -> Result<String, String> {
        // Fetch soundcloud.com anonymously: sending logged-in cookies can return
        // a personalized shell or challenge without the public apiClient hydration.
        let resp = self
            .client
            .get(SC_WEB)
            .header("User-Agent", SC_USER_AGENT)
            .timeout(REQUEST_TIMEOUT)
            .send()
            .await
            .map_err(|e| format!("fetch soundcloud.com: {e}"))?;
        let html = resp
            .text()
            .await
            .map_err(|e| format!("read soundcloud.com body: {e}"))?;
        if let Some(id) = extract_client_id_from_hydration(&html) {
            return Ok(id);
        }
        // Fallback: scan SoundCloud asset bundles for client_id:"..."
        if let Ok(js_re) = regex::Regex::new(r#"https://a-v2\.sndcdn\.com/assets/[A-Za-z0-9_-]+\.js"#)
            && let Ok(cid_re) = regex::Regex::new(r#"client_id\s*:\s*"([A-Za-z0-9]{32})""#)
        {
            for m in js_re.find_iter(&html).take(6) {
                if let Ok(r) = self
                    .client
                    .get(m.as_str())
                    .header("User-Agent", SC_USER_AGENT)
                    .timeout(REQUEST_TIMEOUT)
                    .send()
                    .await
                    && let Ok(body) = r.text().await
                    && let Some(caps) = cid_re.captures(&body)
                    && let Some(id) = caps.get(1)
                {
                    return Ok(id.as_str().to_string());
                }
            }
        }
        Err("Failed to extract SoundCloud client_id".to_string())
    }

    async fn get_json(&self, url: &str) -> Result<Value, String> {
        let req = apply_auth(
            self.client
                .get(url)
                .header("User-Agent", SC_USER_AGENT)
                .timeout(REQUEST_TIMEOUT),
        );
        let resp = req
            .send()
            .await
            .map_err(|e| format!("request: {e}"))?;
        let status = resp.status();
        if !status.is_success() {
            return Err(format!("HTTP {status}"));
        }
        resp.json::<Value>()
            .await
            .map_err(|e| format!("decode: {e}"))
    }

    async fn mutate_json_body(
        &self,
        method: &warp::http::Method,
        path: &str,
        body: Option<Value>,
    ) -> Result<Value, String> {
        let cid = self.client_id().await?;
        let url = build_sc_url(path, &cid, &[]);
        let builder = match *method {
            warp::http::Method::PUT => self.client.put(&url),
            warp::http::Method::DELETE => self.client.delete(&url),
            _ => self.client.post(&url),
        };
        let mut req = apply_auth(
            builder
                .header("User-Agent", SC_USER_AGENT)
                .header("Origin", SC_WEB)
                .header("Referer", "https://soundcloud.com/")
                .timeout(REQUEST_TIMEOUT),
        );
        req = match body {
            Some(ref v) => req.header("Content-Type", "application/json").json(v),
            None => req.header("Content-Length", "0"),
        };
        let resp = req.send().await.map_err(|e| format!("request: {e}"))?;
        let status = resp.status();
        if status.as_u16() == 403
            && let Some(app) = self.app_handle.get()
        {
            let oauth_token = AUTH
                .read()
                .ok()
                .and_then(|g| g.as_ref().and_then(|a| a.oauth_token.clone()));
            let (b_status, b_text) = sc_bridge_fetch(
                app,
                method.as_str(),
                &url,
                oauth_token.as_deref(),
                body.as_ref(),
            )
            .await?;
            if (200..300).contains(&b_status) {
                if b_text.trim().is_empty() {
                    return Ok(json!({ "ok": true }));
                }
                return Ok(serde_json::from_str(&b_text).unwrap_or_else(|_| json!({ "ok": true })));
            }
            self.log("WARN", format!("sc-bridge {method} {path} HTTP {b_status}: {b_text}"));
            return Err(format!("HTTP {b_status}"));
        }
        if !status.is_success() {
            return Err(format!("HTTP {status}"));
        }
        let text = resp.text().await.unwrap_or_default();
        if text.trim().is_empty() {
            Ok(json!({ "ok": true }))
        } else {
            Ok(serde_json::from_str(&text).unwrap_or_else(|_| json!({ "ok": true })))
        }
    }

    async fn mutate_json(&self, method: &warp::http::Method, path: &str) -> Result<Value, String> {
        self.mutate_json_body(method, path, None).await
    }

    /// Perform a GET against api-v2.soundcloud.com with a fresh `client_id`.
    /// Retries once after refreshing the client_id on failure.
    pub async fn get(&self, path: &str, params: &[(&str, String)]) -> Result<Value, String> {
        if self.in_cooldown() {
            return Err("scapi: circuit open (no client_id)".into());
        }
        let cid = match self.client_id().await {
            Ok(id) => id,
            Err(e) => {
                self.note_failure();
                return Err(e);
            }
        };
        let url = build_sc_url(path, &cid, params);
        match self.get_json(&url).await {
            Ok(v) => {
                self.note_success();
                Ok(v)
            }
            Err(first) => {
                // Definitive client error (404/400/…) — SoundCloud is fine, there's
                // just nothing here. Don't burn a client_id refresh and DON'T trip
                // the circuit breaker on it (that was opening the breaker over
                // "no comments"/"no favoriters" and 502-ing the whole app).
                if let Some(status) = http_status_of(&first) {
                    if status == 401
                        && crate::auth::try_refresh_oauth(Some(&cid)).await
                        && let Ok(v) = self.get_json(&url).await
                    {
                        self.note_success();
                        return Ok(v);
                    }
                    if (400..=500).contains(&status) {
                        return Err(first);
                    }
                }
                if let Ok(new_id) = self.refresh_client_id().await {
                    let retry = build_sc_url(path, &new_id, params);
                    match self.get_json(&retry).await {
                        Ok(v) => {
                            self.note_success();
                            return Ok(v);
                        }
                        Err(second) => {
                            self.note_failure();
                            return Err(format!("{first}; retry: {second}"));
                        }
                    }
                }
                self.note_failure();
                Err(first)
            }
        }
    }
}

/// Pull `HTTP <status>` out of a `get_json` error string (e.g. "HTTP 404"),
/// so callers can distinguish definitive 4xx client errors from 5xx/network.
fn http_status_of(err: &str) -> Option<u16> {
    let rest = err.strip_prefix("HTTP ")?;
    let digits: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
    digits.parse().ok()
}

impl ScCatalog {
    /// SC playlist detail, cached briefly so the paged `/playlists/{id}/tracks`
    /// slice doesn't refetch the whole set on every page.
    async fn playlist(&self, raw_id: &str) -> Result<Value, String> {
        let decoded = urlencoding::decode(raw_id)
            .unwrap_or(std::borrow::Cow::Borrowed(raw_id))
            .into_owned();
        let cache_key = if decoded.starts_with("soundcloud:system-playlists:") {
            decoded.clone()
        } else {
            strip_urn(&decoded)
        };
        {
            let guard = self.playlist_cache.lock().await;
            if let Some((at, value)) = guard.get(&cache_key)
                && at.elapsed() < PLAYLIST_CACHE_TTL
            {
                return Ok(value.clone());
            }
        }
        let endpoint = if decoded.starts_with("soundcloud:system-playlists:") {
            format!("/system-playlists/{decoded}")
        } else {
            format!("/playlists/{cache_key}")
        };
        let mut value = self.get(&endpoint, &[]).await?;
        // Hydrate stub tracks returned by SC /playlists/{id} and /system-playlists/{urn}
        if let Some(tracks) = value.get("tracks").and_then(|v| v.as_array()).cloned() {
            let stub_ids: Vec<u64> = tracks
                .iter()
                .filter(|t| {
                    t.get("title").and_then(|x| x.as_str()).is_none()
                        || t.get("user").and_then(|x| x.as_object()).is_none()
                })
                .filter_map(|t| t.get("id").and_then(|x| x.as_u64()))
                .collect();

            let mut hydrated: HashMap<u64, Value> = HashMap::new();
            for chunk in stub_ids.chunks(50) {
                let csv = chunk
                    .iter()
                    .map(|id| id.to_string())
                    .collect::<Vec<_>>()
                    .join(",");
                if let Ok(Value::Array(items)) = self.get("/tracks", &[("ids", csv)]).await {
                    for item in items {
                        if let Some(id) = item.get("id").and_then(|x| x.as_u64()) {
                            hydrated.insert(id, item);
                        }
                    }
                }
            }

            let merged: Vec<Value> = tracks
                .into_iter()
                .filter_map(|t| {
                    let has_meta = t.get("title").and_then(|x| x.as_str()).is_some()
                        && t.get("user").and_then(|x| x.as_object()).is_some();
                    if has_meta {
                        return Some(t);
                    }
                    let id = t.get("id").and_then(|x| x.as_u64())?;
                    let full = hydrated.remove(&id)?;
                    if full.get("title").and_then(|x| x.as_str()).is_some()
                        && full.get("user").and_then(|x| x.as_object()).is_some()
                    {
                        Some(full)
                    } else {
                        None
                    }
                })
                .collect();
            if let Some(obj) = value.as_object_mut() {
                obj.insert("tracks".to_string(), Value::Array(merged));
            }
        }
        if value.get("user").and_then(|v| v.as_object()).is_none()
            && let Some(obj) = value.as_object_mut()
        {
            obj.insert(
                "user".to_string(),
                json!({
                    "id": 0,
                    "urn": "soundcloud:users:0",
                    "username": "SoundCloud",
                    "avatar_url": Value::Null,
                }),
            );
        }
        self.playlist_cache
            .lock()
            .await
            .insert(cache_key, (Instant::now(), value.clone()));
        Ok(value)
    }
}

/// Map an LRCLIB result onto the app's `BackendLyricsResponse` shape.
fn lyrics_from_lrclib(value: &Value) -> Value {
    json!({
        "scTrackId": "",
        "syncedLrc": value.get("syncedLyrics").and_then(|v| v.as_str()).map(str::to_string),
        "plainText": value.get("plainLyrics").and_then(|v| v.as_str()).map(str::to_string),
        "source": "lrclib",
        "language": value.get("language").and_then(|v| v.as_str()).map(str::to_string),
        "languageConfidence": value.get("languageConfidence").and_then(|v| v.as_f64()),
    })
}

impl ScCatalog {
    /// Fetch lyrics from the open LRCLIB API (LRC + plain text). Returns the
    /// `none` shape when nothing is found so the frontend renders its
    /// "not found" panel instead of surfacing error toasts.
    async fn lyrics(&self, artist: &str, title: &str, duration_ms: Option<u64>) -> Result<Value, String> {
        let artist = artist.trim();
        let title = title.trim();
        if artist.is_empty() || title.is_empty() {
            return Ok(lyrics_none());
        }
        let duration_secs = duration_ms.map(|ms| (ms / 1000).max(1));

        // Exact hit: artist + title + duration.
        if let Some(secs) = duration_secs {
            let url = format!(
                "{LRCLIB_API}/get?artist_name={}&track_name={}&duration={}",
                urlencoding::encode(artist),
                urlencoding::encode(title),
                secs
            );
            if let Ok(v) = self.fetch_lrclib(&url).await {
                return Ok(lyrics_from_lrclib(&v));
            }
        }

        // Fallback: search and take the first result.
        let url = format!(
            "{LRCLIB_API}/search?artist_name={}&track_name={}",
            urlencoding::encode(artist),
            urlencoding::encode(title)
        );
        let v = self.fetch_lrclib(&url).await?;
        let first = v
            .as_array()
            .and_then(|a| a.first())
            .cloned()
            .unwrap_or_default();
        Ok(lyrics_from_lrclib(&first))
    }

    async fn fetch_lrclib(&self, url: &str) -> Result<Value, String> {
        let resp = self
            .client
            .get(url)
            .header("User-Agent", SC_USER_AGENT)
            .header("Accept", "application/json")
            .timeout(REQUEST_TIMEOUT)
            .send()
            .await
            .map_err(|e| format!("lrclib request: {e}"))?;
        let status = resp.status();
        if !status.is_success() {
            return Err(format!("lrclib HTTP {status}"));
        }
        resp.json::<Value>()
            .await
            .map_err(|e| format!("lrclib decode: {e}"))
    }
}

fn build_sc_url(path: &str, client_id: &str, params: &[(&str, String)]) -> String {
    let mut url = format!("{SC_API_V2}{path}?client_id={client_id}");
    for (k, v) in params {
        if !v.is_empty() {
            url.push('&');
            url.push_str(&format!("{k}={}", urlencoding::encode(v)));
        }
    }
    url
}

/// Pull `client_id` out of `window.__sc_hydration` on the SC homepage.
fn extract_client_id_from_hydration(html: &str) -> Option<String> {
    static PATTERN: &str =
        r#""hydratable"\s*:\s*"apiClient"\s*,\s*"data"\s*:\s*\{\s*"id"\s*:\s*"([^"]+)""#;
    let re = regex::Regex::new(PATTERN).ok()?;
    let caps = re.captures(html)?;
    caps.get(1).map(|m| m.as_str().to_string())
}

pub static CATALOG: OnceLock<Arc<ScCatalog>> = OnceLock::new();

// ─── local HTTP surface ─────────────────────────────────────

type ScReply = warp::http::Response<warp::hyper::Body>;

fn ok_json(value: Value) -> ScReply {
    let body = serde_json::to_vec(&value).unwrap_or_default();
    warp::http::Response::builder()
        .status(200)
        .header("Content-Type", "application/json")
        .header("Access-Control-Allow-Origin", "*")
        .body(warp::hyper::Body::from(body))
        .unwrap()
}

fn err_json(status: u16, message: &str) -> ScReply {
    let body = serde_json::to_vec(&json!({ "message": message })).unwrap_or_default();
    warp::http::Response::builder()
        .status(status)
        .header("Content-Type", "application/json")
        .header("Access-Control-Allow-Origin", "*")
        .body(warp::hyper::Body::from(body))
        .unwrap()
}

/// Wrap an SC collection response (`{collection, next_href, ...}`) into the
/// app's paged shape `{collection, page, page_size, has_more}`.
fn wrap_page(value: Value, page: usize, page_size: usize) -> Value {
    let has_more = value
        .get("next_href")
        .or_else(|| value.get("next_offset"))
        .map(|v| !v.is_null() && v.as_str().map(|s| !s.is_empty()).unwrap_or(true))
        .unwrap_or(false);
    let collection = value.get("collection").cloned().unwrap_or(json!([]));
    json!({
        "collection": collection,
        "page": page,
        "page_size": page_size,
        "has_more": has_more,
    })
}

fn empty_page(page: usize, page_size: usize) -> Value {
    json!({
        "collection": [],
        "page": page,
        "page_size": page_size,
        "has_more": false,
    })
}

/// Minimal local user shape so artist pages degrade gracefully when SoundCloud
/// is unreachable instead of surfacing an error.
fn default_user() -> Value {
    json!({
        "id": null,
        "kind": "user",
        "urn": "",
        "username": "",
        "full_name": "",
        "permalink": "",
        "permalink_url": null,
        "avatar_url": null,
        "description": null,
        "country": null,
        "city": null,
        "website": null,
        "followers_count": 0,
        "followings_count": 0,
        "track_count": 0,
        "playlist_count": 0,
        "likes_count": 0,
        "verified": false,
        "created_at": null,
        "web_profiles": [],
    })
}

fn default_playlist() -> Value {
    json!({
        "id": null,
        "kind": "playlist",
        "urn": "",
        "title": "",
        "description": null,
        "artwork_url": null,
        "duration": 0,
        "track_count": 0,
        "tracks": [],
        "user": default_user(),
        "permalink_url": null,
        "created_at": null,
        "release_date": null,
        "display_date": null,
        "genre": "",
        "tag_list": "",
        "likes_count": 0,
        "playback_count": 0,
        "public": true,
        "sharing": "public",
    })
}

/// Лирики на SoundCloud-only билде нет — фронт ловит `result null` и не
/// показывает панель. Отдаём 200, чтобы не сыпались error-тосты.
fn lyrics_none() -> Value {
    json!({
        "scTrackId": "",
        "syncedLrc": null,
        "plainText": null,
        "source": "none",
        "language": null,
    })
}

fn strip_urn(id: &str) -> String {
    let decoded = urlencoding::decode(id).unwrap_or(std::borrow::Cow::Borrowed(id));
    decoded.rsplit(':').next().unwrap_or(&decoded).to_string()
}

/// SC titles often lead with "<artist> - <title>"; LRCLIB indexes the clean
/// title, so drop the artist prefix when it matches the resolved artist.
fn strip_artist_prefix(title: &str, artist: &str) -> String {
    let t = title.trim();
    let a = artist.trim();
    if a.is_empty() {
        return t.to_string();
    }
    for sep in [" - ", " – "] {
        let prefix = format!("{a}{sep}");
        if let Some(rest) = t.strip_prefix(&prefix) {
            let rest = rest.trim();
            if !rest.is_empty() {
                return rest.to_string();
            }
        }
    }
    t.to_string()
}

fn page_params(q: &HashMap<String, String>) -> (usize, usize) {
    let page = q
        .get("page")
        .and_then(|p| p.parse::<usize>().ok())
        .unwrap_or(1)
        .max(1);
    let size = q
        .get("page_size")
        .or_else(|| q.get("limit"))
        .and_then(|v| v.parse::<usize>().ok())
        .unwrap_or(50)
        .clamp(1, 200);
    (page, size)
}

async fn chart_tracks(c: &ScCatalog, genre: &str, size: usize) -> Result<Vec<Value>, String> {
    let chart = c
        .get(
            "/charts",
            &[
                ("kind".into(), "trending".into()),
                ("genre".into(), format!("soundcloud:genres:{genre}")),
                ("limit".into(), size.to_string()),
                ("linked_partitioning".into(), "true".into()),
            ],
        )
        .await?;

    Ok(chart
        .get("collection")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|item| item.get("track").or_else(|| item.get("urn").map(|_| item)))
        .cloned()
        .collect())
}

async fn route_catalog(
    c: &ScCatalog,
    method: &warp::http::Method,
    path: &str,
    q: &HashMap<String, String>,
    body: &[u8],
) -> Result<Value, String> {
    let trimmed = path.trim_end_matches('/').trim_start_matches('/');
    let segments: Vec<&str> = trimmed.split('/').filter(|s| !s.is_empty()).collect();
    if segments.is_empty() {
        return Ok(json!({ "ok": true, "service": "scapi" }));
    }

    // Paged collection "home" fetches without q/ids fall through to SC /tracks.
    let (page, size) = page_params(q);

    match segments.as_slice() {
        // ── Tracks ──
        ["tracks"] => {
            if let Some(ids) = q.get("ids").filter(|s| !s.is_empty()) {
                let ids: Vec<String> = ids.split(',').map(strip_urn).collect();
                c.get("/tracks", &[("ids".into(), ids.join(","))]).await
            } else if let Some(query) = q.get("q").filter(|s| !s.is_empty()) {
                let offset = ((page - 1) * size).to_string();
                let mut params = vec![
                    ("q", query.clone()),
                    ("limit", size.to_string()),
                    ("offset", offset),
                    ("linked_partitioning", "true".into()),
                    ("access", "playable".into()),
                ];
                if q.get("recent").is_some_and(|value| value == "1") {
                    params.push(("filter.created_at", "last_month".into()));
                }
                let v = c.get("/search/tracks", &params).await?;
                Ok(wrap_page(v, page, size))
            } else {
                let offset = ((page - 1) * size).to_string();
                let v = c
                    .get(
                        "/tracks",
                        &[
                            ("limit".into(), size.to_string()),
                            ("offset".into(), offset),
                            ("linked_partitioning".into(), "true".into()),
                        ],
                    )
                    .await?;
                Ok(v)
            }
        }
        ["tracks", id] => {
            let id = strip_urn(id);
            Ok(c.get(&format!("/tracks/{id}"), &[]).await?)
        }
        ["tracks", id, "related"] => {
            let id = strip_urn(id);
            match c.get(&format!("/tracks/{id}/related"), &[]).await {
                Ok(v) => Ok(v),
                Err(_) => Ok(json!({ "collection": [] })),
            }
        }
        ["tracks", id, "comments"] => {
            let id = strip_urn(id);
            if *method == warp::http::Method::POST {
                if !has_auth() {
                    return Err("requires SoundCloud sign-in".into());
                }
                let payload: Value = serde_json::from_slice(body).unwrap_or_else(|_| json!({}));
                let comment_body = payload
                    .get("comment")
                    .and_then(|c| c.get("body"))
                    .or_else(|| payload.get("body"))
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .trim();
                if comment_body.is_empty() {
                    return Err("HTTP 400".into());
                }
                let timestamp = payload
                    .get("comment")
                    .and_then(|c| c.get("timestamp"))
                    .or_else(|| payload.get("timestamp"))
                    .and_then(Value::as_i64)
                    .unwrap_or(0);
                let sc_body = json!({
                    "comment": {
                        "body": comment_body,
                        "timestamp": timestamp,
                    }
                });
                return c
                    .mutate_json_body(method, &format!("/tracks/{id}/comments"), Some(sc_body))
                    .await;
            }
            let offset = ((page - 1) * size).to_string();
            let v = c
                .get(
                    &format!("/tracks/{id}/comments"),
                    &[
                        ("limit".into(), size.to_string()),
                        ("offset".into(), offset),
                        ("linked_partitioning".into(), "true".into()),
                        ("threaded".into(), "0".into()),
                        ("filter_replies".into(), "0".into()),
                    ],
                )
                .await;
            // SC 4xx on comments (disabled/no comments) is a normal outcome.
            match v {
                Ok(v) => Ok(wrap_page(v, page, size)),
                Err(_) => Ok(empty_page(page, size)),
            }
        }
        ["tracks", id, "favoriters"] => {
            let id = strip_urn(id);
            let offset = ((page - 1) * size).to_string();
            let v = c
                .get(
                    &format!("/tracks/{id}/favoriters"),
                    &[
                        ("limit".into(), size.to_string()),
                        ("offset".into(), offset),
                        ("linked_partitioning".into(), "true".into()),
                    ],
                )
                .await;
            match v {
                Ok(v) => Ok(wrap_page(v, page, size)),
                Err(_) => Ok(empty_page(page, size)),
            }
        }

        // ── Playlists ──
        ["playlists"] => {
            if let Some(query) = q.get("q").filter(|s| !s.is_empty()) {
                let offset = ((page - 1) * size).to_string();
                let params = [
                    ("q", query.clone()),
                    ("limit", size.to_string()),
                    ("offset", offset),
                    ("linked_partitioning", "true".into()),
                    ("access", "playable".into()),
                ];
                let albums = q.get("kind").is_some_and(|kind| kind == "album");
                let v = if albums {
                    match c.get("/search/albums", &params).await {
                        Ok(albums) => albums,
                        Err(_) => {
                            let mut playlists = c.get("/search/playlists", &params).await?;
                            if let Some(collection) =
                                playlists.get_mut("collection").and_then(Value::as_array_mut)
                            {
                                collection.retain(|item| {
                                    item.get("is_album").and_then(Value::as_bool) == Some(true)
                                        || item.get("kind").and_then(Value::as_str) == Some("album")
                                        || matches!(
                                            item.get("set_type").and_then(Value::as_str),
                                            Some("album" | "ep" | "single" | "compilation")
                                        )
                                });
                            }
                            playlists
                        }
                    }
                } else {
                    c.get("/search/playlists", &params).await?
                };
                Ok(wrap_page(v, page, size))
            } else {
                Err("playlists list requires ?q=".into())
            }
        }
        ["playlists", id] => {
            Ok(c.playlist(id).await?)
        }
        ["playlists", id, "tracks"] => {
            // SC отдаёт весь set одним разом — пейджим локально из кеша.
            let playlist = c.playlist(id).await?;
            let all = playlist
                .get("tracks")
                .and_then(|v| v.as_array())
                .cloned()
                .unwrap_or_default();
            let offset = (page - 1) * size;
            let slice: Vec<Value> = all.iter().skip(offset).take(size).cloned().collect();
            let has_more = offset + slice.len() < all.len();
            Ok(json!({
                "collection": slice,
                "page": page,
                "page_size": size,
                "has_more": has_more,
            }))
        }

        // ── Users ──
        ["users"] => {
            if let Some(query) = q.get("q").filter(|s| !s.is_empty()) {
                let offset = ((page - 1) * size).to_string();
                let v = c
                    .get(
                        "/search/users",
                        &[
                            ("q".into(), query.clone()),
                            ("limit".into(), size.to_string()),
                            ("offset".into(), offset),
                            ("linked_partitioning".into(), "true".into()),
                        ],
                    )
                    .await?;
                Ok(wrap_page(v, page, size))
            } else {
                Err("users list requires ?q=".into())
            }
        }
        ["users", id] => {
            let id = strip_urn(id);
            Ok(c.get(&format!("/users/{id}"), &[]).await?)
        }
        ["users", id, "tracks"] => {
            let id = strip_urn(id);
            let v = fetch_cursor_page(
                c,
                &format!("utr:{id}"),
                &format!("/users/{id}/tracks"),
                page,
                size,
            )
            .await?;
            Ok(wrap_page(v, page, size))
        }
        ["users", id, "playlists"] => {
            let id = strip_urn(id);
            let v = fetch_cursor_page(
                c,
                &format!("upl:{id}"),
                &format!("/users/{id}/playlists"),
                page,
                size,
            )
            .await?;
            Ok(wrap_page(v, page, size))
        }
        ["users", id, "likes", "tracks"] | ["users", id, "likes"] => {
            let id = strip_urn(id);
            let mut v = fetch_cursor_page(
                c,
                &format!("ulikes:{id}"),
                &format!("/users/{id}/track_likes"),
                page,
                size,
            )
            .await?;
            unwrap_collection_field(&mut v, "track");
            Ok(wrap_page(v, page, size))
        }
        ["users", id, "followings"] => {
            let id = strip_urn(id);
            let offset = ((page - 1) * size).to_string();
            let v = c
                .get(
                    &format!("/users/{id}/followings"),
                    &[
                        ("limit".into(), size.to_string()),
                        ("offset".into(), offset),
                        ("linked_partitioning".into(), "true".into()),
                    ],
                )
                .await?;
            Ok(wrap_page(v, page, size))
        }
        ["users", id, "followers"] => {
            let id = strip_urn(id);
            let offset = ((page - 1) * size).to_string();
            let v = c
                .get(
                    &format!("/users/{id}/followers"),
                    &[
                        ("limit".into(), size.to_string()),
                        ("offset".into(), offset),
                        ("linked_partitioning".into(), "true".into()),
                    ],
                )
                .await?;
            Ok(wrap_page(v, page, size))
        }
        ["users", id, "web-profiles"] => {
            let id = strip_urn(id);
            match c.get(&format!("/users/soundcloud:users:{id}/web-profiles"), &[]).await {
                Ok(v) => Ok(v),
                Err(_) => Ok(json!([])),
            }
        }
        ["users", _id, "followings", _target] => Ok(json!({ "following": false })),
        ["users", _id, "aura"] => Ok(json!({ "aura_id": null, "custom_hex": null })),
        ["users", _id, "subscription"] => Ok(json!({ "premium": false })),

        // ── Artists (SC users — albums/covers have no cheap SC equivalent) ──
        ["artists", id] => {
            let id = strip_urn(id);
            match c.get(&format!("/users/{id}"), &[]).await {
                Ok(mut v) => {
                    if let Some(obj) = v.as_object_mut() {
                        let tc = obj.get("track_count").and_then(|x| x.as_u64()).unwrap_or(0);
                        let pc = obj.get("playlist_count").and_then(|x| x.as_u64()).unwrap_or(0);
                        obj.entry("track_count_primary").or_insert_with(|| json!(tc));
                        obj.entry("track_count_featured").or_insert_with(|| json!(0));
                        obj.entry("album_count").or_insert_with(|| json!(pc));
                        obj.entry("related_artists").or_insert_with(|| json!([]));
                    }
                    Ok(v)
                }
                Err(_) => Ok(default_user()),
            }
        }
        ["artists", id, "tracks"] => {
            let id = strip_urn(id);
            let offset = ((page - 1) * size).to_string();
            match c
                .get(
                    &format!("/users/{id}/tracks"),
                    &[
                        ("limit".into(), size.to_string()),
                        ("offset".into(), offset),
                        ("linked_partitioning".into(), "true".into()),
                        ("access".into(), "playable".into()),
                    ],
                )
                .await
            {
                Ok(v) => Ok(wrap_page(v, page, size)),
                Err(_) => Ok(empty_page(page, size)),
            }
        }
        ["artists", _id, "albums"] => Ok(json!([])),
        ["artists", _id, "covers"] => Ok(empty_page(page, size)),
        ["artists", _id, "star"] => Ok(json!({ "star": 0 })),

        // ── Albums (SC playlists with kind=album) ──
        ["albums", id] => {
            let v = c.playlist(id).await?;
            let user = v.get("user").cloned().unwrap_or_else(|| json!({}));
            let user_id = user
                .get("urn")
                .and_then(|x| x.as_str())
                .map(str::to_string)
                .or_else(|| user.get("id").and_then(|x| x.as_u64()).map(|n| format!("soundcloud:users:{n}")))
                .unwrap_or_default();
            let primary_artist = if !user_id.is_empty() {
                Some(json!({
                    "id": user_id,
                    "name": user.get("username").and_then(|x| x.as_str()).unwrap_or("Unknown"),
                    "role": "primary",
                    "avatar_url": user.get("avatar_url").cloned().unwrap_or(Value::Null),
                }))
            } else {
                None
            };
            let artists = primary_artist
                .as_ref()
                .map(|a| vec![a.clone()])
                .unwrap_or_default();
            let tracks = v
                .get("tracks")
                .and_then(|x| x.as_array())
                .cloned()
                .unwrap_or_default();
            let cover_url = v
                .get("artwork_url")
                .and_then(|x| x.as_str())
                .or_else(|| {
                    tracks
                        .first()
                        .and_then(|t| t.get("artwork_url"))
                        .and_then(|x| x.as_str())
                })
                .map(|u| u.replace("-large.", "-t500x500."));
            let release_year = v
                .get("release_date")
                .or_else(|| v.get("created_at"))
                .and_then(|x| x.as_str())
                .and_then(|s| s.get(0..4))
                .and_then(|y| y.parse::<u32>().ok());
            let album_type = v
                .get("set_type")
                .and_then(|x| x.as_str())
                .filter(|s| !s.is_empty())
                .unwrap_or("album");
            Ok(json!({
                "id": v.get("urn").and_then(|x| x.as_str()).unwrap_or(id),
                "title": v.get("title").and_then(|x| x.as_str()).unwrap_or(""),
                "type": album_type,
                "release_year": release_year,
                "cover_url": cover_url,
                "confidence": 1.0,
                "primary_artist": primary_artist,
                "artists": artists,
                "tracks": tracks,
            }))
        }

        // ── Resolve ──
        ["resolve"] => {
            if let Some(url) = q.get("url").filter(|s| !s.is_empty()) {
                Ok(c.get("/resolve", &[("url".into(), url.clone())]).await?)
            } else {
                Err("resolve requires ?url=".into())
            }
        }

        // ── Featured ──
        ["charts"] => {
            let genre = q.get("genre").map(String::as_str).unwrap_or("all-music");
            if !matches!(
                genre,
                "all-music" | "hiphoprap" | "electronic" | "house" | "pop" | "alternativerock"
            ) {
                return Err("not found".into());
            }
            let tracks = chart_tracks(c, genre, size).await?;
            Ok(json!({ "collection": tracks, "page": 1, "page_size": size, "has_more": false }))
        }
        ["featured"] => {
            let data = chart_tracks(c, "all-music", 1).await?.into_iter().next();
            Ok(json!({ "type": "track", "data": data }))
        }

        // ── Likes & Followings (authenticated when SoundCloud cookies are set) ──
        ["likes", "tracks", id] => {
            let id = strip_urn(id);
            if has_auth() && (*method == warp::http::Method::PUT || *method == warp::http::Method::DELETE) {
                let me_id = c.me_id().await?;
                return c.mutate_json(method, &format!("/users/{me_id}/track_likes/{id}")).await;
            }
            Ok(json!({ "liked": false }))
        }
        ["likes", "playlists", id] => {
            let id = strip_urn(id);
            if has_auth() && (*method == warp::http::Method::PUT || *method == warp::http::Method::DELETE) {
                let me_id = c.me_id().await?;
                return c.mutate_json(method, &format!("/users/{me_id}/playlist_likes/{id}")).await;
            }
            Ok(json!({ "liked": false }))
        }
        ["dislikes", "status", _id] => Ok(json!({ "disliked": false })),
        ["dislikes", "ids"] => Ok(json!({ "ids": [] })),
        ["dislikes", _id] => Ok(json!({ "ok": true })),
        ["recommendations"] => Ok(json!({ "clusters": [] })),
        ["recommendations", "wave", ..] => Ok(json!({ "tracks": [], "cursor": null })),
        ["recommendations", "similar", _id] => Ok(json!({ "clusters": [] })),
        ["recommendations", "feedback"] => Ok(json!({ "ok": true })),
        ["search", "db", _item] | ["search", "db", _item, ..] => Ok(empty_page(page, size)),
        ["search", "vibe", ..] => Ok(json!({
            "items": [],
            "atmosphere": { "topGenres": [] },
            "status": "ready"
        })),
        ["search", "lyrics", ..] | ["lyrics", "search"] => {
            let artist = q.get("artist").cloned().unwrap_or_default();
            let title = q.get("title").cloned().unwrap_or_default();
            let duration = q.get("duration").and_then(|v| v.parse::<u64>().ok());
            Ok(c.lyrics(&artist, &title, duration).await?)
        }
        ["lyrics", id] => {
            let id = strip_urn(id);
            // SC track lookup may legitimately fail (or the breaker be open) —
            // degrade to a 200 "none" instead of 502 so the lyrics pane shows
            // its "not found" state rather than an error toast.
            let track = match c.get(&format!("/tracks/{id}"), &[]).await {
                Ok(t) => t,
                Err(_) => {
                    let mut none = lyrics_none();
                    none["scTrackId"] = json!(id);
                    return Ok(none);
                }
            };
            let artist = track
                .get("user")
                .and_then(|u| u.get("username"))
                .and_then(|v| v.as_str())
                .map(str::to_string)
                .or_else(|| {
                    track
                        .get("publisher_metadata")
                        .and_then(|m| m.get("artist"))
                        .and_then(|v| v.as_str())
                        .map(str::to_string)
                })
                .unwrap_or_default();
            let raw_title = track
                .get("title")
                .and_then(|v| v.as_str())
                .unwrap_or_default();
            let title = strip_artist_prefix(raw_title, &artist);
            let duration = track.get("duration").and_then(|v| v.as_u64());
            let mut result = c.lyrics(&artist, &title, duration).await.unwrap_or_else(|_| lyrics_none());
            result["scTrackId"] = json!(id);
            Ok(result)
        }
        ["tracks", _id, "sharing"] | ["playlists", _id, "sharing"] => Ok(json!({ "ok": true })),
        ["discover", ..] => Ok(empty_page(page, size)),
        ["mixed-selections"] => {
            c.get(
                "/mixed-selections",
                &[("limit", "12".into()), ("variant", "home".into())],
            )
            .await
        }
        ["indexing", "stats"] => Ok(json!({ "indexed": 0, "pending": 0 })),
        ["history", ..] => {
            if *method == warp::http::Method::POST
                && has_auth()
                && let Ok(payload) = serde_json::from_slice::<Value>(body)
                && let Some(track_urn) = payload.get("scTrackId").and_then(Value::as_str)
            {
                let track_urn = track_urn.to_string();
                tokio::spawn(async move {
                    if let Some(cat) = CATALOG.get() {
                        let _ = cat
                            .mutate_json_body(
                                &warp::http::Method::POST,
                                "/me/play-history",
                                Some(json!({ "track_urn": track_urn })),
                            )
                            .await;
                    }
                });
            }
            Ok(empty_page(page, size))
        }
        ["events", ..] => Ok(json!({ "ok": true })),

        // ── "My" endpoints — backed by SoundCloud cookies + oauth_token when signed in ──
        ["me", "playlists"] => {
            if !has_auth() {
                return Ok(empty_page(page, size));
            }
            let me_id = c.me_id().await?;
            let v = fetch_cursor_page(
                c,
                &format!("mepl:{me_id}"),
                &format!("/users/{me_id}/playlists"),
                page,
                size,
            )
            .await?;
            Ok(wrap_page(v, page, size))
        }
        ["me", "playlists", id, "tracks"] => {
            let id = strip_urn(id);
            if !has_auth() {
                return Err("requires auth".into());
            }
            if *method != warp::http::Method::PUT && *method != warp::http::Method::POST {
                return Err("not found".into());
            }
            let payload: Value =
                serde_json::from_slice(body).map_err(|e| format!("invalid json: {e}"))?;
            let add_ids: Vec<u64> = payload
                .get("trackIds")
                .and_then(Value::as_array)
                .into_iter()
                .flatten()
                .filter_map(|v| v.as_u64())
                .collect();
            let playlist = c.get(&format!("/playlists/{id}"), &[]).await?;
            let mut merged: Vec<u64> = playlist
                .get("tracks")
                .and_then(Value::as_array)
                .into_iter()
                .flatten()
                .filter_map(|t| t.get("id").and_then(Value::as_u64))
                .collect();
            for tid in add_ids {
                if !merged.contains(&tid) {
                    merged.push(tid);
                }
            }
            let body_json = json!({ "playlist": { "tracks": merged } });
            let res = c
                .mutate_json_body(&warp::http::Method::PUT, &format!("/playlists/{id}"), Some(body_json))
                .await?;
            c.playlist_cache.lock().await.remove(&id);
            Ok(res)
        }
        ["me", "likes", "playlists"] => {
            if !has_auth() {
                return Ok(empty_page(page, size));
            }
            let me_id = c.me_id().await?;
            let mut v = fetch_cursor_page(
                c,
                &format!("pl:{me_id}"),
                &format!("/users/{me_id}/playlist_likes"),
                page,
                size,
            )
            .await?;
            unwrap_collection_field(&mut v, "playlist");
            Ok(wrap_page(v, page, size))
        }
        ["me", "likes", "tracks"] => {
            if !has_auth() {
                return Ok(empty_page(page, size));
            }
            let me_id = c.me_id().await?;
            let mut v = fetch_cursor_page(
                c,
                &format!("tr:{me_id}"),
                &format!("/users/{me_id}/track_likes"),
                page,
                size,
            )
            .await?;
            unwrap_collection_field(&mut v, "track");
            Ok(wrap_page(v, page, size))
        }
        ["me", "followings"] => {
            if !has_auth() {
                return Ok(empty_page(page, size));
            }
            let me_id = c.me_id().await?;
            let offset = ((page - 1) * size).to_string();
            let v = c
                .get(
                    &format!("/users/{me_id}/followings"),
                    &[
                        ("limit", size.to_string()),
                        ("offset", offset),
                        ("linked_partitioning", "true".into()),
                    ],
                )
                .await?;
            Ok(wrap_page(v, page, size))
        }
        ["me", "followings", "tracks"] => {
            if !has_auth() {
                return Ok(empty_page(page, size));
            }
            let offset = ((page - 1) * size).to_string();
            let mut v = c
                .get(
                    "/stream",
                    &[
                        ("limit", size.to_string()),
                        ("offset", offset),
                        ("linked_partitioning", "true".into()),
                    ],
                )
                .await?;
            unwrap_collection_field(&mut v, "track");
            Ok(wrap_page(v, page, size))
        }
        ["me", "followings", id] => {
            let id = strip_urn(id);
            if !has_auth() {
                return Ok(json!({ "following": false }));
            }
            if *method == warp::http::Method::PUT || *method == warp::http::Method::DELETE {
                return c.mutate_json(method, &format!("/me/followings/{id}")).await;
            }
            match c.get(&format!("/me/followings/{id}"), &[]).await {
                Ok(_) => Ok(json!({ "following": true })),
                Err(_) => Ok(json!({ "following": false })),
            }
        }
        ["me", "aura"] => Ok(json!({ "aura_id": null, "custom_hex": null })),
        ["me", "subscription"] => Ok(json!({ "premium": false })),
        ["me", "cold"] | ["me"] => {
            if !has_auth() {
                return Ok(json!({ "id": null, "username": null }));
            }
            match c.get("/me", &[]).await {
                Ok(v) => Ok(v),
                Err(e) if e.contains("HTTP 401") => Err(e),
                Err(_) => Ok(json!({ "id": null, "username": null })),
            }
        }
        ["auth", "refresh"] => {
            let cid = c.client_id().await.ok();
            if crate::auth::try_refresh_oauth(cid.as_deref()).await {
                Ok(json!({ "authenticated": true }))
            } else if has_auth() {
                // Verify whether current token is still accepted by SoundCloud.
                match c.get("/me", &[]).await {
                    Ok(_) => Ok(json!({ "authenticated": true })),
                    Err(e) => Err(e),
                }
            } else {
                Err("HTTP 401".into())
            }
        }
        ["auth", ..] => Ok(json!({ "authenticated": has_auth() })),
        ["subscription", ..] => Ok(json!({ "premium": false })),
        ["me", ..] => Ok(json!({})),

        _ => Err("not found".into()),
    }
}

fn reply_for(result: Result<Value, String>) -> ScReply {
    match result {
        Ok(v) => ok_json(v),
        Err(msg) => {
            if msg == "not found" || msg.contains("HTTP 404") {
                err_json(404, &msg)
            } else if msg.contains("HTTP 401") {
                err_json(401, &msg)
            } else if msg.contains("HTTP 403") {
                err_json(403, &msg)
            } else if msg.contains("HTTP 400") {
                err_json(400, &msg)
            } else if msg.contains("HTTP 4") {
                err_json(404, &msg)
            } else if msg.starts_with("requires") {
                err_json(401, &msg)
            } else {
                err_json(502, &msg)
            }
        }
    }
}

async fn fetch_cursor_page(
    c: &ScCatalog,
    scope: &str,
    path: &str,
    page: usize,
    size: usize,
) -> Result<Value, String> {
    let mut params = vec![
        ("limit", size.to_string()),
        ("linked_partitioning", "1".into()),
    ];
    if page > 1 {
        let key = format!("{scope}:{page}");
        let cursor = c.likes_cursors.lock().await.get(&key).cloned();
        match cursor {
            Some(offset) => params.push(("offset", offset)),
            None => return Ok(json!({ "collection": [], "next_href": null })),
        }
    }
    let v = c.get(path, &params).await?;
    if let Some(next_href) = v.get("next_href").and_then(Value::as_str)
        && let Ok(parsed) = url::Url::parse(next_href)
        && let Some((_, offset_val)) = parsed.query_pairs().find(|(k, _)| k == "offset")
    {
        let next_key = format!("{scope}:{}", page + 1);
        c.likes_cursors
            .lock()
            .await
            .insert(next_key, offset_val.into_owned());
    }
    Ok(v)
}

fn unwrap_collection_field(v: &mut Value, field: &str) {
    if let Some(arr) = v.get_mut("collection").and_then(Value::as_array_mut) {
        let extracted: Vec<Value> = arr
            .iter()
            .filter_map(|item| item.get(field).cloned().or_else(|| item.get("urn").map(|_| item.clone())))
            .collect();
        *arr = extracted;
    }
}

fn html_reply(status: u16, body: &str) -> ScReply {
    warp::http::Response::builder()
        .status(status)
        .header("content-type", "text/html; charset=utf-8")
        .body(warp::hyper::Body::from(body.to_string()))
        .unwrap()
}

pub async fn handle(
    method: warp::http::Method,
    full: warp::path::FullPath,
    q: HashMap<String, String>,
    local_auth: Option<String>,
    body: bytes::Bytes,
) -> Result<ScReply, warp::Rejection> {
    if method == warp::http::Method::GET && full.as_str() == "/auth/browser-token" {
        let nonce = q.get("nonce").map(String::as_str).unwrap_or("");
        let token = q.get("t").map(String::as_str).unwrap_or("");
        let Some(app) = CATALOG.get().and_then(|c| c.app_handle.get()) else {
            return Ok(html_reply(503, "<h2>App not ready</h2>"));
        };
        return match crate::auth::complete_browser_login(app, nonce, token).await {
            Ok(()) => Ok(html_reply(
                200,
                "<!doctype html><html><body style='background:#0d0d10;color:#fff;font-family:-apple-system,sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0'><div style='text-align:center'><h2>Signed in to SoundCloud Desktop</h2><p style='opacity:.65'>You can close this tab and return to the app.</p></div></body></html>",
            )),
            Err(e) => Ok(html_reply(
                400,
                &format!(
                    "<!doctype html><html><body style='background:#0d0d10;color:#fff;font-family:-apple-system,sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0'><div style='text-align:center'><h2>Sign-in failed</h2><p style='opacity:.65'>{e}</p></div></body></html>"
                ),
            )),
        };
    }
    if !crate::network::server::verify_local_ipc_token(local_auth.as_deref()) {
        return Ok(err_json(401, "unauthorized"));
    }
    if body.len() > 256 * 1024 {
        return Ok(err_json(413, "payload too large"));
    }
    let Some(c) = CATALOG.get() else {
        return Ok(err_json(503, "scapi not ready"));
    };
    let path = full.as_str();
    if path.starts_with("/p/") || path.starts_with("/img/") {
        return Ok(err_json(404, "not found"));
    }
    Ok(reply_for(route_catalog(c, &method, path, &q, &body).await))
}

pub fn routes() -> impl Filter<Extract = impl warp::Reply, Error = warp::Rejection> + Clone {
    warp::method()
        .and(warp::path::full())
        .and(warp::query::<HashMap<String, String>>())
        .and(warp::header::optional::<String>("x-local-auth"))
        .and(warp::body::bytes())
        .and_then(handle)
}