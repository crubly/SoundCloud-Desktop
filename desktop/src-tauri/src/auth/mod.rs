//! Single source of truth for the SoundCloud auth session & exported cookies.
//!
//! Rust owns the `oauth_token` and exported `.soundcloud.com` cookies:
//! mutations (SoundCloud web login, cookie import, logout) flow through these
//! commands, the state is persisted atomically, propagated to `scapi` and
//! `track_cache` (`sc_anon`), and broadcast as `auth:changed` to all webviews.

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

use base64::Engine as _;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use crate::host::{Emitter, Manager, State};
#[cfg(feature = "shell-tauri")]
use tauri::{WebviewUrl, WebviewWindowBuilder};
use tokio::sync::RwLock;

use crate::app::diagnostics::log_native;
use crate::host::AppHandle;

const SESSION_FILE: &str = "auth_session.json";
const KEY_FILE: &str = "auth_key.bin";
const LEGACY_FILE: &str = "sc-auth.json";
const EVENT: &str = "auth:changed";
const LOGIN_WINDOW_LABEL: &str = "sc-login";
const SC_SIGNIN_URL: &str = "https://soundcloud.com/signin";
const SC_WEB_URL: &str = "https://soundcloud.com";
const SC_API_V2_URL: &str = "https://api-v2.soundcloud.com";

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct StoredCookie {
    pub name: String,
    pub value: String,
    pub domain: String,
    pub path: String,
    #[serde(default)]
    pub expires: Option<i64>,
    #[serde(default)]
    pub http_only: bool,
    #[serde(default)]
    pub secure: bool,
}

#[derive(Clone, Default, Serialize, Deserialize)]
pub struct AuthState {
    pub token: Option<String>,
    #[serde(default)]
    pub refresh_token: Option<String>,
    #[serde(default)]
    pub cookie_header: Option<String>,
    #[serde(default)]
    pub cookies: Vec<StoredCookie>,
    #[serde(default)]
    pub premium: bool,
}

#[derive(Clone, Default, Serialize, Deserialize)]
pub struct AuthPublicState {
    pub authenticated: bool,
    #[serde(default)]
    pub premium: bool,
}

#[derive(Clone, Default, Debug)]
pub struct ScAuth {
    pub oauth_token: Option<String>,
    pub cookie_header: Option<String>,
}

impl AuthState {
    pub fn to_public(&self) -> AuthPublicState {
        AuthPublicState {
            authenticated: self.to_sc_auth().is_some(),
            premium: self.premium,
        }
    }

    pub fn to_sc_auth(&self) -> Option<ScAuth> {
        let oauth_token = self.token.as_ref().filter(|t| is_usable(t)).cloned();
        let cookie_header = self
            .cookie_header
            .as_ref()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());
        if oauth_token.is_none() && cookie_header.is_none() {
            return None;
        }
        Some(ScAuth {
            oauth_token,
            cookie_header,
        })
    }
}

pub struct SessionStore {
    path: PathBuf,
    key: [u8; 32],
    state: RwLock<AuthState>,
    http: wreq::Client,
    #[allow(dead_code)]
    rt: tokio::runtime::Handle,
}

static SESSION_STORE: std::sync::OnceLock<Arc<SessionStore>> = std::sync::OnceLock::new();
static REFRESH_LOCK: std::sync::OnceLock<tokio::sync::Mutex<()>> = std::sync::OnceLock::new();

impl SessionStore {
    pub fn init(
        app_data_dir: PathBuf,
        http: wreq::Client,
        rt: tokio::runtime::Handle,
    ) -> Arc<Self> {
        let path = app_data_dir.join(SESSION_FILE);
        let key = load_or_create_key(&app_data_dir.join(KEY_FILE));
        let state = load_state(&path, &key)
            .or_else(|| migrate_legacy(&app_data_dir.join(LEGACY_FILE), &path, &key))
            .unwrap_or_default();
        sync_runtime_auth(state.to_sc_auth());
        let arc = Arc::new(Self {
            path,
            key,
            state: RwLock::new(state),
            http,
            rt,
        });
        let _ = SESSION_STORE.set(Arc::clone(&arc));
        arc
    }
}

fn decode_jwt_client_id(jwt: &str) -> Option<String> {
    use base64::Engine as _;
    let payload_b64 = jwt.split('.').nth(1)?;
    let bytes = base64::engine::general_purpose::URL_SAFE_NO_PAD
        .decode(payload_b64)
        .ok()?;
    let v: serde_json::Value = serde_json::from_slice(&bytes).ok()?;
    v.get("client_id")
        .and_then(|s| s.as_str())
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
}

/// Refreshes the SoundCloud `oauth_token` using the stored `refresh_token`.
/// Returns `Ok(true)` if a new token was obtained and persisted, `Ok(false)` if
/// no refresh_token is available or refresh failed.
pub async fn try_refresh_oauth(fallback_client_id: Option<&str>) -> bool {
    let Some(store) = SESSION_STORE.get() else {
        return false;
    };
    let lock = REFRESH_LOCK.get_or_init(|| tokio::sync::Mutex::new(()));
    let _guard = lock.lock().await;

    let (current_token, refresh_token) = {
        let st = store.state.read().await;
        (st.token.clone(), st.refresh_token.clone())
    };
    let Some(rt) = refresh_token.filter(|s| is_usable(s)) else {
        return false;
    };

    let client_id = current_token
        .as_deref()
        .and_then(decode_jwt_client_id)
        .or_else(|| fallback_client_id.map(|s| s.to_string()));
    let Some(client_id) = client_id else {
        return false;
    };

    let form = [
        ("grant_type", "refresh_token"),
        ("refresh_token", rt.as_str()),
        ("client_id", client_id.as_str()),
    ];

    let endpoints = [
        "https://secure.soundcloud.com/oauth/token",
        "https://api-auth.soundcloud.com/oauth/token",
    ];

    let mut new_access: Option<String> = None;
    let mut new_refresh: Option<String> = None;

    for url in endpoints {
        let resp = store
            .http
            .post(url)
            .header("Accept", "application/json; charset=utf-8")
            .header("Origin", SC_WEB_URL)
            .header("Referer", "https://soundcloud.com/")
            .form(&form)
            .timeout(Duration::from_secs(15))
            .send()
            .await;

        let Ok(resp) = resp else { continue };
        if !resp.status().is_success() {
            continue;
        }
        let Ok(v) = resp.json::<serde_json::Value>().await else {
            continue;
        };
        if let Some(at) = v
            .get("access_token")
            .and_then(|x| x.as_str())
            .filter(|s| is_usable(s))
        {
            new_access = Some(at.to_string());
            new_refresh = v
                .get("refresh_token")
                .and_then(|x| x.as_str())
                .filter(|s| is_usable(s))
                .map(|s| s.to_string());
            break;
        }
    }

    let Some(access_token) = new_access else {
        return false;
    };

    let updated = {
        let mut st = store.state.write().await;
        st.token = Some(access_token.clone());
        if let Some(nr) = new_refresh.clone() {
            st.refresh_token = Some(nr);
        }
        // Update stored cookies & cookie_header so both OAuth header and Cookie stay fresh.
        let mut replaced_oauth = false;
        let mut replaced_rt = false;
        for c in &mut st.cookies {
            if c.name == "oauth_token" {
                c.value = access_token.clone();
                replaced_oauth = true;
            } else if c.name == "refresh_token"
                && let Some(ref nr) = new_refresh
            {
                c.value = nr.clone();
                replaced_rt = true;
            }
        }
        if !replaced_oauth {
            st.cookies.push(StoredCookie {
                name: "oauth_token".into(),
                value: access_token.clone(),
                domain: ".soundcloud.com".into(),
                path: "/".into(),
                expires: None,
                http_only: false,
                secure: true,
            });
        }
        if let Some(nr) = new_refresh
            && !replaced_rt
        {
            st.cookies.push(StoredCookie {
                name: "refresh_token".into(),
                value: nr,
                domain: ".soundcloud.com".into(),
                path: "/".into(),
                expires: None,
                http_only: false,
                secure: true,
            });
        }
        st.cookie_header = build_cookie_header(&st.cookies);
        st.clone()
    };

    let _ = write_state(&store.path, &store.key, &updated);
    sync_runtime_auth(updated.to_sc_auth());
    true
}

fn sync_runtime_auth(auth: Option<ScAuth>) {
    crate::scapi::set_auth(auth.clone());
    crate::track_cache::set_sc_auth(auth);
}

fn is_usable(token: &str) -> bool {
    !token.is_empty() && token != "undefined" && token != "null"
}

#[derive(Serialize, Deserialize)]
struct EncryptedEnvelope {
    v: u8,
    nonce: String,
    mac: String,
    data: String,
}

fn random_bytes(out: &mut [u8]) {
    #[cfg(unix)]
    {
        use std::io::Read;
        if let Ok(mut f) = std::fs::File::open("/dev/urandom")
            && f.read_exact(out).is_ok()
        {
            return;
        }
    }
    use std::collections::hash_map::RandomState;
    use std::hash::{BuildHasher, Hasher};
    let mut offset = 0;
    while offset < out.len() {
        let mut h = Sha256::new();
        let mut s = RandomState::new().build_hasher();
        s.write_u64(offset as u64);
        h.update(s.finish().to_le_bytes());
        let digest: [u8; 32] = h.finalize().into();
        let take = (out.len() - offset).min(32);
        out[offset..offset + take].copy_from_slice(&digest[..take]);
        offset += take;
    }
}

fn set_owner_only_perms(path: &Path) {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600));
    }
    #[cfg(not(unix))]
    let _ = path;
}

#[cfg(target_os = "macos")]
const KEYCHAIN_SERVICE: &str = "com.soundcloud.desktop.auth";
#[cfg(target_os = "macos")]
const KEYCHAIN_ACCOUNT: &str = "master-key";

fn hex_encode(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        out.push(HEX[(b >> 4) as usize] as char);
        out.push(HEX[(b & 0x0f) as usize] as char);
    }
    out
}

#[cfg(target_os = "macos")]
fn hex_decode_32(s: &str) -> Option<[u8; 32]> {
    let trimmed = s.trim();
    if trimmed.len() != 64 {
        return None;
    }
    let mut out = [0u8; 32];
    for (i, chunk) in trimmed.as_bytes().chunks_exact(2).enumerate() {
        let hi = (chunk[0] as char).to_digit(16)? as u8;
        let lo = (chunk[1] as char).to_digit(16)? as u8;
        out[i] = (hi << 4) | lo;
    }
    Some(out)
}

#[cfg(target_os = "macos")]
fn keychain_read_key() -> Option<[u8; 32]> {
    let out = std::process::Command::new("/usr/bin/security")
        .args([
            "find-generic-password",
            "-s",
            KEYCHAIN_SERVICE,
            "-a",
            KEYCHAIN_ACCOUNT,
            "-w",
        ])
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8(out.stdout).ok()?;
    hex_decode_32(&text)
}

#[cfg(target_os = "macos")]
fn keychain_write_key(key: &[u8; 32]) -> bool {
    let hex = hex_encode(key);
    std::process::Command::new("/usr/bin/security")
        .args([
            "add-generic-password",
            "-U",
            "-s",
            KEYCHAIN_SERVICE,
            "-a",
            KEYCHAIN_ACCOUNT,
            "-w",
            &hex,
        ])
        .output()
        .is_ok_and(|o| o.status.success())
}

fn load_or_create_key(path: &Path) -> [u8; 32] {
    #[cfg(target_os = "macos")]
    {
        if let Some(key) = keychain_read_key() {
            return key;
        }
        if let Ok(bytes) = std::fs::read(path)
            && bytes.len() == 32
        {
            let mut key = [0u8; 32];
            key.copy_from_slice(&bytes);
            if keychain_write_key(&key) {
                let _ = std::fs::remove_file(path);
            }
            return key;
        }
        let mut key = [0u8; 32];
        random_bytes(&mut key);
        if keychain_write_key(&key) {
            return key;
        }
        if let Some(parent) = path.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        if std::fs::write(path, key).is_ok() {
            set_owner_only_perms(path);
        }
        return key;
    }

    #[cfg(not(target_os = "macos"))]
    {
        if let Ok(bytes) = std::fs::read(path)
            && bytes.len() == 32
        {
            let mut key = [0u8; 32];
            key.copy_from_slice(&bytes);
            return key;
        }
        let mut key = [0u8; 32];
        random_bytes(&mut key);
        if let Some(parent) = path.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        if std::fs::write(path, key).is_ok() {
            set_owner_only_perms(path);
        }
        key
    }
}

fn hmac_sha256(key: &[u8; 32], msg: &[u8]) -> [u8; 32] {
    let mut ipad = [0x36u8; 64];
    let mut opad = [0x5cu8; 64];
    for (i, &b) in key.iter().enumerate() {
        ipad[i] ^= b;
        opad[i] ^= b;
    }
    let mut inner = Sha256::new();
    inner.update(ipad);
    inner.update(msg);
    let inner_hash = inner.finalize();

    let mut outer = Sha256::new();
    outer.update(opad);
    outer.update(inner_hash);
    outer.finalize().into()
}

fn derive_subkey(master: &[u8; 32], label: &[u8]) -> [u8; 32] {
    let mut h = Sha256::new();
    h.update(master);
    h.update(label);
    h.finalize().into()
}

fn xor_keystream(enc_key: &[u8; 32], nonce: &[u8], data: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(data.len());
    for (idx, chunk) in data.chunks(32).enumerate() {
        let mut h = Sha256::new();
        h.update(enc_key);
        h.update(nonce);
        h.update((idx as u64).to_le_bytes());
        let stream: [u8; 32] = h.finalize().into();
        for (b, k) in chunk.iter().zip(stream.iter()) {
            out.push(b ^ k);
        }
    }
    out
}

fn ct_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut diff = 0u8;
    for (x, y) in a.iter().zip(b.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

fn encrypt_state(key: &[u8; 32], state: &AuthState) -> std::io::Result<Vec<u8>> {
    let plaintext = serde_json::to_vec(state).map_err(std::io::Error::other)?;
    let mut nonce = [0u8; 16];
    random_bytes(&mut nonce);
    let enc_key = derive_subkey(key, b"enc");
    let mac_key = derive_subkey(key, b"mac");
    let ciphertext = xor_keystream(&enc_key, &nonce, &plaintext);

    let mut mac_input = Vec::with_capacity(nonce.len() + ciphertext.len());
    mac_input.extend_from_slice(&nonce);
    mac_input.extend_from_slice(&ciphertext);
    let mac = hmac_sha256(&mac_key, &mac_input);

    let b64 = base64::engine::general_purpose::STANDARD;
    let env = EncryptedEnvelope {
        v: 2,
        nonce: b64.encode(nonce),
        mac: b64.encode(mac),
        data: b64.encode(ciphertext),
    };
    serde_json::to_vec(&env).map_err(std::io::Error::other)
}

fn decrypt_state(key: &[u8; 32], bytes: &[u8]) -> Option<(AuthState, bool)> {
    if let Ok(env) = serde_json::from_slice::<EncryptedEnvelope>(bytes)
        && env.v == 2
    {
        let b64 = base64::engine::general_purpose::STANDARD;
        let nonce = b64.decode(&env.nonce).ok()?;
        let mac = b64.decode(&env.mac).ok()?;
        let ciphertext = b64.decode(&env.data).ok()?;
        let mac_key = derive_subkey(key, b"mac");
        let mut mac_input = Vec::with_capacity(nonce.len() + ciphertext.len());
        mac_input.extend_from_slice(&nonce);
        mac_input.extend_from_slice(&ciphertext);
        let expected_mac = hmac_sha256(&mac_key, &mac_input);
        if !ct_eq(&mac, &expected_mac) {
            return None;
        }
        let enc_key = derive_subkey(key, b"enc");
        let plaintext = xor_keystream(&enc_key, &nonce, &ciphertext);
        let state = serde_json::from_slice::<AuthState>(&plaintext).ok()?;
        return Some((state, false));
    }

    // Legacy plaintext AuthState -> migrate to encrypted format.
    let state = serde_json::from_slice::<AuthState>(bytes).ok()?;
    Some((state, true))
}

fn load_state(path: &Path, key: &[u8; 32]) -> Option<AuthState> {
    let bytes = std::fs::read(path).ok()?;
    let (state, needs_reencrypt) = decrypt_state(key, &bytes)?;
    let valid = match &state.token {
        Some(t) if is_usable(t) => true,
        _ => state.cookie_header.as_deref().is_some_and(|s| !s.is_empty()),
    };
    if !valid {
        return None;
    }
    if needs_reencrypt {
        let _ = write_state(path, key, &state);
    }
    Some(state)
}

fn migrate_legacy(legacy: &Path, dest: &Path, key: &[u8; 32]) -> Option<AuthState> {
    let bytes = std::fs::read(legacy).ok()?;
    let v: serde_json::Value = serde_json::from_slice(&bytes).ok()?;
    let token = v.get("state")?.get("sessionId")?.as_str()?.to_string();
    if !is_usable(&token) {
        return None;
    }
    let state = AuthState {
        token: Some(token),
        refresh_token: None,
        cookie_header: None,
        cookies: Vec::new(),
        premium: false,
    };
    let _ = write_state(dest, key, &state);
    Some(state)
}

fn write_state(path: &Path, key: &[u8; 32], state: &AuthState) -> std::io::Result<()> {
    if state.token.is_none() && state.cookie_header.is_none() {
        return match std::fs::remove_file(path) {
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => Err(e),
            _ => Ok(()),
        };
    }
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let bytes = encrypt_state(key, state)?;
    let tmp = path.with_extension(format!("tmp-{}", std::process::id()));
    {
        use std::io::Write;
        let mut f = std::fs::File::create(&tmp)?;
        f.write_all(&bytes)?;
        f.sync_all()?;
    }
    set_owner_only_perms(&tmp);
    if let Err(e) = std::fs::rename(&tmp, path) {
        let _ = std::fs::remove_file(&tmp);
        return Err(e);
    }
    set_owner_only_perms(path);
    Ok(())
}

fn build_cookie_header(cookies: &[StoredCookie]) -> Option<String> {
    let mut seen = HashSet::new();
    let mut pairs = Vec::new();
    for c in cookies {
        if c.name.is_empty() || !seen.insert(c.name.as_str()) {
            continue;
        }
        pairs.push(format!("{}={}", c.name, c.value));
    }
    if pairs.is_empty() {
        None
    } else {
        Some(pairs.join("; "))
    }
}

async fn commit_auth_state(app: &AppHandle, store: &Arc<SessionStore>, new_state: AuthState) {
    sync_runtime_auth(new_state.to_sc_auth());
    let public = new_state.to_public();
    let mut guard = store.state.write().await;
    *guard = new_state;
    if let Err(e) = write_state(&store.path, &store.key, &guard) {
        log_native(app, "ERROR", format!("[auth] persist failed: {e}"));
    }
    app.emit(EVENT, public).ok();
}

#[cfg(feature = "shell-tauri")]
fn extract_cookies_from_webview(win: &crate::host::WebviewWindow) -> Option<AuthState> {
    let mut collected: Vec<StoredCookie> = Vec::new();
    let mut seen: HashSet<(String, String)> = HashSet::new();

    for raw_url in [SC_WEB_URL, SC_API_V2_URL] {
        let Ok(url) = raw_url.parse() else {
            continue;
        };
        let Ok(list) = win.cookies_for_url(url) else {
            continue;
        };
        for c in list {
            let domain = c
                .domain()
                .map(str::to_string)
                .unwrap_or_else(|| ".soundcloud.com".to_string());
            let key = (c.name().to_string(), domain.clone());
            if !seen.insert(key) {
                continue;
            }
            let expires = c.expires_datetime().map(|dt| dt.unix_timestamp());
            collected.push(StoredCookie {
                name: c.name().to_string(),
                value: c.value().to_string(),
                domain,
                path: c.path().unwrap_or("/").to_string(),
                expires,
                http_only: c.http_only().unwrap_or(false),
                secure: c.secure().unwrap_or(true),
            });
        }
    }

    let oauth_token = collected
        .iter()
        .find(|c| c.name == "oauth_token" && is_usable(&c.value))
        .map(|c| c.value.clone())?;

    let cookie_header = build_cookie_header(&collected);
    let refresh_token = collected
        .iter()
        .find(|c| c.name == "refresh_token" && is_usable(&c.value))
        .map(|c| c.value.clone());
    Some(AuthState {
        token: Some(oauth_token),
        refresh_token,
        cookie_header,
        cookies: collected,
        premium: false,
    })
}

fn parse_cookie_import(input: &str) -> Result<AuthState, String> {
    let trimmed = input.trim();
    if trimmed.is_empty() {
        return Err("Empty cookie input".into());
    }

    // 1. JSON array of cookies
    if trimmed.starts_with('[') {
        let cookies: Vec<StoredCookie> =
            serde_json::from_str(trimmed).map_err(|e| format!("Invalid JSON cookies: {e}"))?;
        let token = cookies
            .iter()
            .find(|c| c.name == "oauth_token" && is_usable(&c.value))
            .map(|c| c.value.clone());
        let cookie_header = build_cookie_header(&cookies);
        if token.is_none() && cookie_header.is_none() {
            return Err("No valid SoundCloud cookies found in JSON".into());
        }
        let refresh_token = cookies
            .iter()
            .find(|c| c.name == "refresh_token" && is_usable(&c.value))
            .map(|c| c.value.clone());
        return Ok(AuthState {
            token,
            refresh_token,
            cookie_header,
            cookies,
            premium: false,
        });
    }

    // 2. Netscape cookies.txt
    if trimmed.contains('\t') {
        let mut cookies = Vec::new();
        for line in trimmed.lines() {
            let line = line.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let cols: Vec<&str> = line.split('\t').collect();
            if cols.len() >= 7 {
                cookies.push(StoredCookie {
                    domain: cols[0].to_string(),
                    path: cols[2].to_string(),
                    secure: cols[3].eq_ignore_ascii_case("TRUE"),
                    expires: cols[4].parse::<i64>().ok().filter(|&v| v > 0),
                    name: cols[5].to_string(),
                    value: cols[6].to_string(),
                    http_only: false,
                });
            }
        }
        if !cookies.is_empty() {
            let token = cookies
                .iter()
                .find(|c| c.name == "oauth_token" && is_usable(&c.value))
                .map(|c| c.value.clone());
            let cookie_header = build_cookie_header(&cookies);
            let refresh_token = cookies
                .iter()
                .find(|c| c.name == "refresh_token" && is_usable(&c.value))
                .map(|c| c.value.clone());
            return Ok(AuthState {
                token,
                refresh_token,
                cookie_header,
                cookies,
                premium: false,
            });
        }
    }

    // 3. Raw Cookie header (`a=b; oauth_token=...`) or bare oauth_token
    if trimmed.contains('=') {
        let header_body = trimmed
            .strip_prefix("Cookie:")
            .or_else(|| trimmed.strip_prefix("cookie:"))
            .unwrap_or(trimmed)
            .trim();
        let mut cookies = Vec::new();
        for part in header_body.split([';', ',', '\n']) {
            let part = part.trim();
            if let Some((name, value)) = part.split_once('=') {
                let name = name.trim();
                let value = value.trim();
                if !name.is_empty() {
                    cookies.push(StoredCookie {
                        name: name.to_string(),
                        value: value.to_string(),
                        domain: ".soundcloud.com".to_string(),
                        path: "/".to_string(),
                        expires: None,
                        http_only: false,
                        secure: true,
                    });
                }
            }
        }
        let token = cookies
            .iter()
            .find(|c| c.name == "oauth_token" && is_usable(&c.value))
            .map(|c| c.value.clone());
        let cookie_header = build_cookie_header(&cookies);
        if token.is_none() && cookie_header.is_none() {
            return Err("No valid cookies parsed".into());
        }
        let refresh_token = cookies
            .iter()
            .find(|c| c.name == "refresh_token" && is_usable(&c.value))
            .map(|c| c.value.clone());
        return Ok(AuthState {
            token,
            refresh_token,
            cookie_header,
            cookies,
            premium: false,
        });
    }

    // 4. Bare oauth_token string
    if !is_usable(trimmed) {
        return Err("Invalid oauth_token".into());
    }
    let cookie = StoredCookie {
        name: "oauth_token".to_string(),
        value: trimmed.to_string(),
        domain: ".soundcloud.com".to_string(),
        path: "/".to_string(),
        expires: None,
        http_only: false,
        secure: true,
    };
    Ok(AuthState {
        token: Some(trimmed.to_string()),
        refresh_token: None,
        cookie_header: Some(format!("oauth_token={trimmed}")),
        cookies: vec![cookie],
        premium: false,
    })
}

fn format_cookies_export(state: &AuthState, format: &str) -> Result<String, String> {
    if state.cookies.is_empty() && state.cookie_header.is_none() && state.token.is_none() {
        return Err("No SoundCloud cookies stored".into());
    }
    match format {
        "json" => serde_json::to_string_pretty(&state.cookies).map_err(|e| e.to_string()),
        "netscape" => {
            let mut out = String::from("# Netscape HTTP Cookie File\n# Exported by SoundCloud Desktop\n\n");
            let list: Vec<StoredCookie> = if state.cookies.is_empty() {
                state
                    .token
                    .as_ref()
                    .map(|t| {
                        vec![StoredCookie {
                            name: "oauth_token".into(),
                            value: t.clone(),
                            domain: ".soundcloud.com".into(),
                            path: "/".into(),
                            expires: None,
                            http_only: false,
                            secure: true,
                        }]
                    })
                    .unwrap_or_default()
            } else {
                state.cookies.clone()
            };
            for c in list {
                let include_sub = if c.domain.starts_with('.') { "TRUE" } else { "FALSE" };
                let secure = if c.secure { "TRUE" } else { "FALSE" };
                let expires = c.expires.unwrap_or(0);
                out.push_str(&format!(
                    "{}\t{}\t{}\t{}\t{}\t{}\t{}\n",
                    c.domain, include_sub, c.path, secure, expires, c.name, c.value
                ));
            }
            Ok(out)
        }
        _ => Ok(state
            .cookie_header
            .clone()
            .or_else(|| state.token.as_ref().map(|t| format!("oauth_token={t}")))
            .unwrap_or_default()),
    }
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn auth_status(state: State<'_, Arc<SessionStore>>) -> Result<AuthPublicState, String> {
    Ok(state.state.read().await.to_public())
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn auth_set_session(
    token: String,
    app: AppHandle,
    state: State<'_, Arc<SessionStore>>,
) -> Result<(), String> {
    let new = parse_cookie_import(&token)?;
    commit_auth_state(&app, &state, new).await;
    Ok(())
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn auth_set_premium(
    premium: bool,
    app: AppHandle,
    state: State<'_, Arc<SessionStore>>,
) -> Result<(), String> {
    let mut guard = state.state.write().await;
    if guard.token.is_none() || guard.premium == premium {
        return Ok(());
    }
    guard.premium = premium;
    if let Err(e) = write_state(&state.path, &state.key, &guard) {
        log_native(&app, "ERROR", format!("[auth] premium persist failed: {e}"));
    }
    app.emit(EVENT, guard.to_public()).ok();
    Ok(())
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn auth_logout(
    _api_base: String,
    app: AppHandle,
    state: State<'_, Arc<SessionStore>>,
) -> Result<(), String> {
    sync_runtime_auth(None);
    {
        let mut guard = state.state.write().await;
        *guard = AuthState::default();
        if let Err(e) = write_state(&state.path, &state.key, &AuthState::default()) {
            log_native(&app, "ERROR", format!("[auth] clear failed: {e}"));
        }
        app.emit(EVENT, AuthPublicState::default()).ok();
    }
    if let Some(win) = app.get_webview_window(LOGIN_WINDOW_LABEL) {
        let _ = win.clear_all_browsing_data();
        let _ = win.close();
    }
    crate::scapi::reset_sc_bridge(&app);
    Ok(())
}

/// Opens a regular SoundCloud login WebView window, watches for the `oauth_token`
/// cookie, exports all `.soundcloud.com` cookies into `SessionStore`, and closes
/// the window automatically once signed in.
#[cfg(feature = "shell-tauri")]
#[tauri::command]
pub async fn sc_auth_login(
    app: AppHandle,
    state: State<'_, Arc<SessionStore>>,
) -> Result<bool, String> {
    if let Some(existing) = app.get_webview_window(LOGIN_WINDOW_LABEL) {
        let _ = existing.show();
        let _ = existing.set_focus();
        return Ok(false);
    }

    let url: tauri::Url = SC_SIGNIN_URL.parse().map_err(|e| format!("bad url: {e}"))?;
    #[cfg(target_os = "macos")]
    let login_ua = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15";
    #[cfg(not(target_os = "macos"))]
    let login_ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

    let win = WebviewWindowBuilder::new(&app, LOGIN_WINDOW_LABEL, WebviewUrl::External(url))
        .title("Sign in to SoundCloud")
        .inner_size(960.0, 740.0)
        .center()
        .user_agent(login_ua)
        .initialization_script(
            r#"
            try {
              Object.defineProperty(navigator, 'webdriver', { get: () => false });
            } catch (_) {}
            "#,
        )
        .on_new_window(|popup_url, _features| {
            if matches!(popup_url.scheme(), "https" | "http" | "about") {
                tauri::webview::NewWindowResponse::Allow
            } else {
                tauri::webview::NewWindowResponse::Deny
            }
        })
        .build()
        .map_err(|e| format!("failed to open login window: {e}"))?;

    let _ = &win;

    let store = Arc::clone(&*state);
    let app_handle = app.clone();
    let mut completed = false;

    // Poll until `oauth_token` cookie appears or user closes the login window.
    for _ in 0..850 {
        tokio::time::sleep(Duration::from_millis(700)).await;
        let Some(login_win) = app_handle.get_webview_window(LOGIN_WINDOW_LABEL) else {
            break;
        };
        if let Some(auth_state) = extract_cookies_from_webview(&login_win) {
            log_native(
                &app_handle,
                "INFO",
                format!(
                    "[auth] captured SoundCloud session ({} cookies)",
                    auth_state.cookies.len()
                ),
            );
            commit_auth_state(&app_handle, &store, auth_state).await;
            let _ = login_win.close();
            completed = true;
            break;
        }
    }

    Ok(completed)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn sc_auth_import_cookies(
    input: String,
    app: AppHandle,
    state: State<'_, Arc<SessionStore>>,
) -> Result<AuthPublicState, String> {
    let parsed = parse_cookie_import(&input)?;
    let public = parsed.to_public();
    commit_auth_state(&app, &state, parsed).await;
    Ok(public)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn sc_auth_export_cookies(
    format: Option<String>,
    state: State<'_, Arc<SessionStore>>,
) -> Result<String, String> {
    let guard = state.state.read().await;
    format_cookies_export(&guard, format.as_deref().unwrap_or("header"))
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn sc_auth_save_cookies(
    path: String,
    format: Option<String>,
    state: State<'_, Arc<SessionStore>>,
) -> Result<(), String> {
    let content = {
        let guard = state.state.read().await;
        format_cookies_export(&guard, format.as_deref().unwrap_or("netscape"))?
    };
    std::fs::write(&path, content).map_err(|e| format!("Failed to write cookies: {e}"))
}

static BROWSER_LOGIN_NONCE: std::sync::OnceLock<RwLock<Option<(String, std::time::Instant)>>> =
    std::sync::OnceLock::new();

fn browser_nonce_slot() -> &'static RwLock<Option<(String, std::time::Instant)>> {
    BROWSER_LOGIN_NONCE.get_or_init(|| RwLock::new(None))
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn sc_auth_open_browser_login(app: AppHandle) -> Result<String, String> {
    let mut raw = [0u8; 16];
    random_bytes(&mut raw);
    let nonce = hex_encode(&raw);
    {
        let mut guard = browser_nonce_slot().write().await;
        *guard = Some((nonce.clone(), std::time::Instant::now()));
    }
    crate::host::open_url(&app, SC_SIGNIN_URL)
        .map_err(|e| format!("Failed to open browser: {e}"))?;
    Ok(nonce)
}

pub async fn complete_browser_login(
    app: &AppHandle,
    nonce: &str,
    token_or_cookies: &str,
) -> Result<(), String> {
    let valid = {
        let mut guard = browser_nonce_slot().write().await;
        match guard.as_ref() {
            Some((expected, created))
                if ct_eq(expected.as_bytes(), nonce.as_bytes())
                    && created.elapsed() < Duration::from_secs(600) =>
            {
                *guard = None;
                true
            }
            _ => false,
        }
    };
    if !valid {
        return Err("Login session expired or invalid. Please start browser sign-in again.".into());
    }
    let parsed = parse_cookie_import(token_or_cookies)?;
    let store = app.state::<Arc<SessionStore>>();
    commit_auth_state(app, &store, parsed).await;
    if let Some(win) = app.get_webview_window(LOGIN_WINDOW_LABEL) {
        let _ = win.close();
    }
    log_native(
        app,
        "INFO",
        "[auth] completed SoundCloud session via system browser".to_string(),
    );
    Ok(())
}
