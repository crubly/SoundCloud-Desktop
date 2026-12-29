use std::collections::HashMap;
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use crate::host::{AppHandle, Emitter, Manager};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, UdpSocket};
use tokio::sync::RwLock;

use crate::app::diagnostics::log_native;

const DISCOVERY_PORT: u16 = 45871;
const MULTICAST_ADDR: Ipv4Addr = Ipv4Addr::new(239, 255, 45, 87);
const PEER_TTL: Duration = Duration::from_secs(10);

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LanPeer {
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub ip: String,
    pub lan_port: u16,
    pub is_playing: bool,
    pub track_urn: Option<String>,
    pub track_title: Option<String>,
    pub track_artist: Option<String>,
    pub track_artwork: Option<String>,
    pub position_ms: u64,
    pub updated_at: u64,
    #[serde(skip)]
    pub account_hash: String,
    #[serde(skip)]
    pub last_seen: Option<Instant>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalLanState {
    pub account_hash: String,
    pub is_playing: bool,
    pub position_ms: u64,
    pub track_urn: Option<String>,
    pub track_title: Option<String>,
    pub track_artist: Option<String>,
    pub track_artwork: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct DiscoveryBeacon {
    v: u8,
    device_id: String,
    device_name: String,
    platform: String,
    account_hash: String,
    lan_port: u16,
    is_playing: bool,
    track_urn: Option<String>,
    track_title: Option<String>,
    track_artist: Option<String>,
    track_artwork: Option<String>,
    position_ms: u64,
    updated_at: u64,
}

pub struct LanSyncState {
    pub device_id: String,
    pub device_name: String,
    pub lan_port: u16,
    pub local: RwLock<LocalLanState>,
    pub peers: RwLock<HashMap<String, LanPeer>>,
}

static LAN_STATE: OnceLock<Arc<LanSyncState>> = OnceLock::new();

fn hash_account(urn: &str) -> String {
    let trimmed = urn.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    let mut h = Sha256::new();
    h.update(b"sc-lan-sync-v1:");
    h.update(trimmed.as_bytes());
    let digest = h.finalize();
    let mut out = String::with_capacity(16);
    for b in &digest[..8] {
        out.push_str(&format!("{b:02x}"));
    }
    out
}

fn now_unix_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

fn get_device_name() -> String {
    std::env::var("COMPUTERNAME")
        .or_else(|_| std::env::var("HOSTNAME"))
        .ok()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| {
            #[cfg(target_os = "macos")]
            {
                std::process::Command::new("scutil")
                    .args(["--get", "ComputerName"])
                    .output()
                    .ok()
                    .and_then(|o| String::from_utf8(o.stdout).ok())
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty())
                    .unwrap_or_else(|| "Mac".to_string())
            }
            #[cfg(not(target_os = "macos"))]
            {
                "Desktop".to_string()
            }
        })
}

fn current_platform() -> &'static str {
    #[cfg(target_os = "macos")]
    {
        "macos"
    }
    #[cfg(target_os = "windows")]
    {
        "windows"
    }
    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        "linux"
    }
}

pub fn init(app: AppHandle) {
    if LAN_STATE.get().is_some() {
        return;
    }

    let device_id = format!(
        "{:08x}{:08x}",
        std::process::id(),
        (now_unix_ms() & 0xffff_ffff) as u32
    );
    let device_name = get_device_name();

    crate::host::spawn(async move {
        let tcp = match TcpListener::bind("0.0.0.0:0").await {
            Ok(l) => l,
            Err(_) => return,
        };
        let lan_port = tcp.local_addr().map(|a| a.port()).unwrap_or(0);
        if lan_port == 0 {
            return;
        }

        let state = Arc::new(LanSyncState {
            device_id,
            device_name,
            lan_port,
            local: RwLock::new(LocalLanState::default()),
            peers: RwLock::new(HashMap::new()),
        });
        let _ = LAN_STATE.set(Arc::clone(&state));

        // 1. TCP control server for incoming remote commands & LAN LRC lyrics sync
        let tcp_state = Arc::clone(&state);
        let tcp_app = app.clone();
        crate::host::spawn(async move {
            loop {
                let Ok((mut stream, _addr)) = tcp.accept().await else {
                    continue;
                };
                let st = Arc::clone(&tcp_state);
                let ap = tcp_app.clone();
                crate::host::spawn(async move {
                    let Some((path, body)) = read_http_post(&mut stream).await else {
                        let _ = stream
                            .write_all(b"HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n")
                            .await;
                        return;
                    };
                    let Ok(payload) = serde_json::from_str::<Value>(&body) else {
                        let _ = stream
                            .write_all(b"HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n")
                            .await;
                        return;
                    };
                    let incoming_hash = payload
                        .get("accountHash")
                        .and_then(|v| v.as_str())
                        .unwrap_or("");
                    let my_hash = st.local.read().await.account_hash.clone();
                    if my_hash.is_empty() || incoming_hash != my_hash {
                        let _ = stream
                            .write_all(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n")
                            .await;
                        return;
                    }
                    if path.starts_with("/lan/lyrics") {
                        let urn = payload.get("urn").and_then(|v| v.as_str()).unwrap_or("");
                        let resp_body = match read_local_lyrics_entry(&ap, urn).await {
                            Some(entry) => json!({ "found": true, "entry": entry }).to_string(),
                            None => "{\"found\":false}".to_string(),
                        };
                        let resp = format!(
                            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{resp_body}",
                            resp_body.len()
                        );
                        let _ = stream.write_all(resp.as_bytes()).await;
                        return;
                    }
                    let _ = ap.emit("lan:command", payload);
                    let _ = stream
                        .write_all(
                            b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 11\r\nConnection: close\r\n\r\n{\"ok\":true}",
                        )
                        .await;
                });
            }
        });

        // 2. UDP discovery listener + broadcaster (multicast + subnet broadcast + 255.255.255.255)
        let udp_socket = match bind_udp_discovery().await {
            Ok(s) => Arc::new(s),
            Err(e) => {
                log_native(&app, "WARN", format!("[LanSync] UDP bind failed: {e}"));
                return;
            }
        };
        log_native(
            &app,
            "INFO",
            format!("[LanSync] listening on UDP:{DISCOVERY_PORT}, TCP:{}", state.lan_port),
        );

        let recv_sock = Arc::clone(&udp_socket);
        let recv_state = Arc::clone(&state);
        let recv_app = app.clone();
        crate::host::spawn(async move {
            let mut buf = [0u8; 4096];
            loop {
                let Ok((n, from)) = recv_sock.recv_from(&mut buf).await else {
                    continue;
                };
                let Ok(beacon) = serde_json::from_slice::<DiscoveryBeacon>(&buf[..n]) else {
                    continue;
                };
                if beacon.v != 1 || beacon.device_id == recv_state.device_id {
                    continue;
                }
                let ip = match from.ip() {
                    IpAddr::V4(v4) => v4.to_string(),
                    IpAddr::V6(v6) => v6.to_string(),
                };
                let peer = LanPeer {
                    device_id: beacon.device_id.clone(),
                    device_name: beacon.device_name.clone(),
                    platform: beacon.platform,
                    ip: ip.clone(),
                    lan_port: beacon.lan_port,
                    is_playing: beacon.is_playing,
                    track_urn: beacon.track_urn,
                    track_title: beacon.track_title,
                    track_artist: beacon.track_artist,
                    track_artwork: beacon.track_artwork,
                    position_ms: beacon.position_ms,
                    updated_at: beacon.updated_at,
                    account_hash: beacon.account_hash,
                    last_seen: Some(Instant::now()),
                };
                let mut peers = recv_state.peers.write().await;
                let is_new = !peers.contains_key(&beacon.device_id);
                peers.insert(beacon.device_id, peer);
                if is_new {
                    log_native(
                        &recv_app,
                        "INFO",
                        format!("[LanSync] discovered peer {} ({ip}:{})", beacon.device_name, beacon.lan_port),
                    );
                }
            }
        });

        let bcast_addr: SocketAddr = format!("255.255.255.255:{DISCOVERY_PORT}")
            .parse()
            .unwrap();
        let mcast_addr: SocketAddr = SocketAddr::new(IpAddr::V4(MULTICAST_ADDR), DISCOVERY_PORT);
        let mut logged_send_err = false;
        loop {
            {
                let mut peers = state.peers.write().await;
                peers.retain(|_, p| {
                    p.last_seen
                        .is_some_and(|t| t.elapsed() < PEER_TTL)
                });
            }

            let local = state.local.read().await.clone();
            if !local.account_hash.is_empty() {
                let beacon = DiscoveryBeacon {
                    v: 1,
                    device_id: state.device_id.clone(),
                    device_name: state.device_name.clone(),
                    platform: current_platform().to_string(),
                    account_hash: local.account_hash,
                    lan_port: state.lan_port,
                    is_playing: local.is_playing,
                    track_urn: local.track_urn,
                    track_title: local.track_title,
                    track_artist: local.track_artist,
                    track_artwork: local.track_artwork,
                    position_ms: local.position_ms,
                    updated_at: now_unix_ms(),
                };
                if let Ok(bytes) = serde_json::to_vec(&beacon) {
                    if let Err(e) = udp_socket.send_to(&bytes, mcast_addr).await
                        && !logged_send_err
                    {
                        logged_send_err = true;
                        log_native(&app, "WARN", format!("[LanSync] multicast send failed: {e}"));
                    }
                    let _ = udp_socket.send_to(&bytes, bcast_addr).await;
                    if let Some(subnet_bcast) = detect_subnet_broadcast(DISCOVERY_PORT) {
                        let _ = udp_socket.send_to(&bytes, subnet_bcast).await;
                    }
                }
            }

            tokio::time::sleep(Duration::from_secs(2)).await;
        }
    });
}

async fn bind_udp_discovery() -> std::io::Result<UdpSocket> {
    let sock = UdpSocket::bind(format!("0.0.0.0:{DISCOVERY_PORT}")).await?;
    sock.set_broadcast(true)?;
    let _ = sock.join_multicast_v4(MULTICAST_ADDR, Ipv4Addr::UNSPECIFIED);
    let _ = sock.set_multicast_loop_v4(false);
    Ok(sock)
}

fn detect_subnet_broadcast(port: u16) -> Option<SocketAddr> {
    let probe = std::net::UdpSocket::bind("0.0.0.0:0").ok()?;
    probe.connect("8.8.8.8:80").ok()?;
    let IpAddr::V4(local_ip) = probe.local_addr().ok()?.ip() else {
        return None;
    };
    let [a, b, c, _] = local_ip.octets();
    Some(SocketAddr::new(IpAddr::V4(Ipv4Addr::new(a, b, c, 255)), port))
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn lan_set_state(
    account_urn: Option<String>,
    is_playing: bool,
    position_ms: u64,
    track_urn: Option<String>,
    track_title: Option<String>,
    track_artist: Option<String>,
    track_artwork: Option<String>,
) -> Result<(), String> {
    let Some(state) = LAN_STATE.get() else {
        return Ok(());
    };
    let account_hash = account_urn.as_deref().map(hash_account).unwrap_or_default();
    let mut guard = state.local.write().await;
    *guard = LocalLanState {
        account_hash,
        is_playing,
        position_ms,
        track_urn,
        track_title,
        track_artist,
        track_artwork,
    };
    Ok(())
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn lan_list_peers() -> Result<Vec<LanPeer>, String> {
    let Some(state) = LAN_STATE.get() else {
        return Ok(Vec::new());
    };
    let my_hash = state.local.read().await.account_hash.clone();
    if my_hash.is_empty() {
        return Ok(Vec::new());
    }
    let peers = state.peers.read().await;
    let mut matching: Vec<LanPeer> = peers
        .values()
        .filter(|p| {
            p.account_hash == my_hash
                && p.last_seen.is_some_and(|t| t.elapsed() < PEER_TTL)
        })
        .cloned()
        .collect();
    matching.sort_by(|a, b| {
        b.is_playing
            .cmp(&a.is_playing)
            .then_with(|| a.device_name.cmp(&b.device_name))
    });
    Ok(matching)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn lan_send_command(
    ip: String,
    port: u16,
    mut command: Value,
) -> Result<(), String> {
    let Some(state) = LAN_STATE.get() else {
        return Err("LAN sync not ready".into());
    };
    let my_hash = state.local.read().await.account_hash.clone();
    if my_hash.is_empty() {
        return Err("Not authenticated".into());
    }
    if let Some(obj) = command.as_object_mut() {
        obj.insert("accountHash".to_string(), json!(my_hash));
    }
    let body = serde_json::to_string(&command).map_err(|e| e.to_string())?;
    let mut stream = tokio::time::timeout(
        Duration::from_secs(2),
        tokio::net::TcpStream::connect((ip.as_str(), port)),
    )
    .await
    .map_err(|_| "Device connection timed out".to_string())?
    .map_err(|e| format!("Failed to reach device: {e}"))?;

    let req = format!(
        "POST /lan/command HTTP/1.1\r\nHost: {ip}:{port}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
        body.len()
    );
    stream
        .write_all(req.as_bytes())
        .await
        .map_err(|e| format!("Send failed: {e}"))?;
    Ok(())
}

async fn read_http_post(stream: &mut tokio::net::TcpStream) -> Option<(String, String)> {
    let mut buf = Vec::with_capacity(4096);
    let mut tmp = [0u8; 4096];
    let mut header_end: Option<usize> = None;
    let mut content_len: usize = 0;

    loop {
        let n = tokio::time::timeout(Duration::from_secs(2), stream.read(&mut tmp))
            .await
            .ok()?
            .ok()?;
        if n == 0 {
            break;
        }
        buf.extend_from_slice(&tmp[..n]);
        if buf.len() > 256 * 1024 {
            return None;
        }
        if header_end.is_none()
            && let Some(pos) = buf.windows(4).position(|w| w == b"\r\n\r\n")
        {
            header_end = Some(pos + 4);
            let head = String::from_utf8_lossy(&buf[..pos]);
            for line in head.lines() {
                if let Some((k, v)) = line.split_once(':')
                    && k.trim().eq_ignore_ascii_case("content-length")
                {
                    content_len = v.trim().parse::<usize>().unwrap_or(0);
                }
            }
        }
        if let Some(end) = header_end
            && buf.len() >= end + content_len
        {
            break;
        }
    }

    let end = header_end?;
    let head = String::from_utf8_lossy(&buf[..end]);
    let path = head
        .lines()
        .next()?
        .split_whitespace()
        .nth(1)?
        .to_string();
    let body_slice = if content_len > 0 && end + content_len <= buf.len() {
        &buf[end..end + content_len]
    } else {
        &buf[end..]
    };
    let body = String::from_utf8_lossy(body_slice).to_string();
    Some((path, body))
}

async fn read_local_lyrics_entry(app: &AppHandle, urn: &str) -> Option<Value> {
    if urn.trim().is_empty() {
        return None;
    }
    let data_dir = app.path().app_data_dir().ok()?;
    let path = data_dir.join("sc-lyrics-cache.json");
    let raw = tokio::fs::read_to_string(&path).await.ok()?;
    let doc: Value = serde_json::from_str(&raw).ok()?;
    let entry = doc
        .get("state")?
        .get("entries")?
        .get(urn)?
        .clone();
    let result = entry.get("result")?;
    let has_synced = result
        .get("synced")
        .and_then(|v| v.as_array())
        .is_some_and(|arr| !arr.is_empty());
    let has_plain = result
        .get("plain")
        .and_then(|v| v.as_str())
        .is_some_and(|s| !s.trim().is_empty());
    let is_custom = entry.get("custom").and_then(|v| v.as_bool()) == Some(true)
        || result.get("source").and_then(|v| v.as_str()) == Some("custom");
    if has_synced || (is_custom && has_plain) {
        Some(entry)
    } else {
        None
    }
}

async fn query_peer_lyrics(ip: &str, port: u16, account_hash: &str, urn: &str) -> Option<Value> {
    let body = json!({
        "accountHash": account_hash,
        "urn": urn,
    })
    .to_string();
    let mut stream = tokio::time::timeout(
        Duration::from_millis(1200),
        tokio::net::TcpStream::connect((ip, port)),
    )
    .await
    .ok()?
    .ok()?;
    let req = format!(
        "POST /lan/lyrics HTTP/1.1\r\nHost: {ip}:{port}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
        body.len()
    );
    tokio::time::timeout(Duration::from_millis(1200), stream.write_all(req.as_bytes()))
        .await
        .ok()?
        .ok()?;
    let mut resp_buf = Vec::with_capacity(8192);
    let _ = tokio::time::timeout(Duration::from_millis(1500), stream.read_to_end(&mut resp_buf))
        .await
        .ok()?;
    let pos = resp_buf.windows(4).position(|w| w == b"\r\n\r\n")?;
    let resp_body = &resp_buf[pos + 4..];
    let parsed: Value = serde_json::from_slice(resp_body).ok()?;
    if parsed.get("found").and_then(|v| v.as_bool()) == Some(true) {
        parsed.get("entry").cloned()
    } else {
        None
    }
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn lan_fetch_peer_lyrics(urn: String) -> Result<Option<Value>, String> {
    if urn.trim().is_empty() {
        return Ok(None);
    }
    let Some(state) = LAN_STATE.get() else {
        return Ok(None);
    };
    let my_hash = state.local.read().await.account_hash.clone();
    if my_hash.is_empty() {
        return Ok(None);
    }
    let matching: Vec<(String, u16)> = {
        let peers = state.peers.read().await;
        peers
            .values()
            .filter(|p| {
                p.account_hash == my_hash
                    && p.last_seen.is_some_and(|t| t.elapsed() < PEER_TTL)
            })
            .map(|p| (p.ip.clone(), p.lan_port))
            .collect()
    };
    if matching.is_empty() {
        return Ok(None);
    }

    let mut fallback: Option<Value> = None;
    for (ip, port) in matching {
        let Some(entry) = query_peer_lyrics(&ip, port, &my_hash, &urn).await else {
            continue;
        };
        let is_custom = entry.get("custom").and_then(|v| v.as_bool()) == Some(true)
            || entry
                .get("result")
                .and_then(|r| r.get("source"))
                .and_then(|v| v.as_str())
                == Some("custom");
        if is_custom {
            return Ok(Some(entry));
        }
        if fallback.is_none() {
            fallback = Some(entry);
        }
    }
    Ok(fallback)
}
