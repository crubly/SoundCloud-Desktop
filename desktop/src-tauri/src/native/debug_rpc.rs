//! Dev-only loopback RPC for the native build: lets the original React UI run
//! in a browser against the same live core (design reference / side-by-side
//! comparison). Enabled only when `SC_DEBUG_RPC_PORT` is set.
//!
//! POST /invoke/{cmd}  (JSON args)  → JSON result | 500 "error"
//! GET  /events                     → SSE: `{"event": ..., "payload": ...}`
//! GET  /fs/{file}                  → raw file from the app data dir (read-only)
//! GET  /fetch?url=...              → passthrough GET (for plugin-http)

use std::convert::Infallible;
use std::sync::OnceLock;

use futures_util::StreamExt;
use serde_json::Value;
use tokio::sync::broadcast;
use warp::Filter;

use crate::host::{AppHandle, Manager};

static EVENTS: OnceLock<broadcast::Sender<String>> = OnceLock::new();

/// Mirror a core event to SSE listeners (no-op unless the server runs).
pub fn publish(event: &str, json: &str) {
    if let Some(tx) = EVENTS.get() {
        let payload: Value = serde_json::from_str(json).unwrap_or(Value::Null);
        let _ = tx.send(serde_json::json!({ "event": event, "payload": payload }).to_string());
    }
}

pub fn start_if_requested(app: AppHandle) {
    let Some(port) = std::env::var("SC_DEBUG_RPC_PORT").ok().and_then(|p| p.parse::<u16>().ok()) else {
        return;
    };
    let (tx, _) = broadcast::channel::<String>(512);
    let _ = EVENTS.set(tx);
    let data_dir = app.path().app_data_dir().unwrap_or_default();

    let app_inv = app.clone();
    let invoke = warp::post()
        .and(warp::path!("invoke" / String))
        .and(warp::body::bytes())
        .and_then(move |cmd: String, body: bytes::Bytes| {
            let app = app_inv.clone();
            async move {
                let args: Value = serde_json::from_slice(&body).unwrap_or(Value::Object(Default::default()));
                let (status, out) = match super::dispatch::dispatch(app, &cmd, args).await {
                    Ok(v) => (200, v.to_string()),
                    Err(e) => (500, Value::String(e).to_string()),
                };
                Ok::<_, Infallible>(
                    warp::http::Response::builder()
                        .status(status)
                        .header("Content-Type", "application/json")
                        .body(out)
                        .unwrap(),
                )
            }
        });

    let events = warp::get().and(warp::path!("events")).map(|| {
        let rx = EVENTS.get().expect("events").subscribe();
        let stream = tokio_stream_from(rx).map(|msg| Ok::<_, Infallible>(warp::sse::Event::default().data(msg)));
        warp::sse::reply(warp::sse::keep_alive().stream(stream))
    });

    let fs = warp::get().and(warp::path!("fs" / String)).map(move |name: String| {
        let safe = !name.contains('/') && !name.contains("..");
        match safe.then(|| std::fs::read(data_dir.join(&name)).ok()).flatten() {
            Some(bytes) => warp::http::Response::builder().status(200).body(bytes).unwrap(),
            None => warp::http::Response::builder().status(404).body(Vec::new()).unwrap(),
        }
    });

    let fetch = warp::get()
        .and(warp::path!("fetch"))
        .and(warp::query::<std::collections::HashMap<String, String>>())
        .and_then(|q: std::collections::HashMap<String, String>| async move {
            let url = q.get("url").cloned().unwrap_or_default();
            let res = async {
                let r = wreq::Client::new().get(&url).send().await.map_err(|e| e.to_string())?;
                let status = r.status().as_u16();
                let ct = r
                    .headers()
                    .get("content-type")
                    .and_then(|v| v.to_str().ok())
                    .unwrap_or("application/octet-stream")
                    .to_string();
                let body = r.bytes().await.map_err(|e| e.to_string())?;
                Ok::<_, String>((status, ct, body.to_vec()))
            }
            .await;
            let resp = match res {
                Ok((s, ct, b)) => warp::http::Response::builder().status(s).header("Content-Type", ct).body(b),
                Err(e) => warp::http::Response::builder().status(502).body(e.into_bytes()),
            };
            Ok::<_, Infallible>(resp.unwrap())
        });

    let cors = warp::cors().allow_any_origin().allow_methods(vec!["GET", "POST", "OPTIONS"]).allow_headers(vec!["content-type"]);
    let routes = invoke.or(events).or(fs).or(fetch).with(cors);
    crate::host::spawn(async move {
        warp::serve(routes).run(([127, 0, 0, 1], port)).await;
    });
}

fn tokio_stream_from(rx: broadcast::Receiver<String>) -> impl futures_util::Stream<Item = String> {
    futures_util::stream::unfold(rx, |mut rx| async move {
        loop {
            match rx.recv().await {
                Ok(m) => return Some((m, rx)),
                Err(broadcast::error::RecvError::Lagged(_)) => continue,
                Err(_) => return None,
            }
        }
    })
}
