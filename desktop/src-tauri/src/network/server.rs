use std::collections::hash_map::RandomState;
use std::hash::{BuildHasher, Hasher};
use std::path::PathBuf;
use std::sync::OnceLock;

use sha2::{Digest, Sha256};

static LOCAL_IPC_TOKEN: OnceLock<String> = OnceLock::new();

fn generate_random_32() -> [u8; 32] {
    #[cfg(unix)]
    {
        use std::io::Read;
        if let Ok(mut f) = std::fs::File::open("/dev/urandom") {
            let mut buf = [0u8; 32];
            if f.read_exact(&mut buf).is_ok() {
                return buf;
            }
        }
    }
    let mut hasher = Sha256::new();
    for _ in 0..8 {
        let mut s = RandomState::new().build_hasher();
        s.write_u64(std::process::id() as u64);
        hasher.update(s.finish().to_le_bytes());
    }
    hasher.finalize().into()
}

pub fn local_ipc_token() -> &'static str {
    LOCAL_IPC_TOKEN.get_or_init(|| hex::encode(generate_random_32()))
}

pub fn verify_local_ipc_token(candidate: Option<&str>) -> bool {
    let Some(cand) = candidate else {
        return false;
    };
    let expected = local_ipc_token().as_bytes();
    let got = cand.as_bytes();
    if expected.len() != got.len() {
        return false;
    }
    let mut diff = 0u8;
    for (a, b) in expected.iter().zip(got.iter()) {
        diff |= a ^ b;
    }
    diff == 0
}

pub struct ServerState {
    pub static_port: u16,
    pub proxy_port: u16,
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn get_server_ports(state: crate::host::State<'_, std::sync::Arc<ServerState>>) -> (u16, u16) {
    (state.static_port, state.proxy_port)
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub fn get_local_ipc_token() -> String {
    local_ipc_token().to_string()
}

pub fn cors() -> warp::cors::Builder {
    warp::cors()
        .allow_origins([
            "http://localhost:1420",
            "http://127.0.0.1:1420",
            "tauri://localhost",
            "http://tauri.localhost",
            "https://tauri.localhost",
        ])
        .allow_methods(vec![
            "GET", "POST", "PUT", "DELETE", "PATCH", "HEAD", "OPTIONS",
        ])
        .allow_headers(vec![
            "range",
            "content-type",
            "accept",
            "authorization",
            "accept-encoding",
            "x-local-auth",
            "x-session-id",
        ])
        .expose_headers(vec!["content-range", "content-length", "accept-ranges"])
}

pub async fn start_all(wallpapers_dir: PathBuf) -> (u16, u16) {
    let _ = local_ipc_token();
    let static_port = crate::network::static_server::start(wallpapers_dir).await;
    let proxy_port = crate::network::proxy_server::start().await;
    (static_port, proxy_port)
}
