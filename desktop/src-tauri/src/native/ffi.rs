//! C ABI for the SwiftUI shell. Header: `native-shell/Sources/CScCore/include/sc_core.h`.
//!
//! Swift owns the process (AppKit main loop); the core runs on its own tokio
//! runtime. All strings cross as NUL-terminated UTF-8; payloads are JSON.

use std::ffi::{CStr, CString, c_char, c_void};
use std::path::PathBuf;
use std::sync::{Arc, OnceLock};

use serde_json::Value;

use crate::host::{AppHandle, Dirs, ShellBridge};

pub type EventCb = extern "C" fn(ctx: *mut c_void, event: *const c_char, json: *const c_char);
pub type WebviewCb = extern "C" fn(
    ctx: *mut c_void,
    op: *const c_char,
    label: *const c_char,
    arg_json: *const c_char,
) -> bool;
pub type ReplyCb = extern "C" fn(ctx: *mut c_void, req_id: u64, ok: bool, json: *const c_char);

#[repr(C)]
#[derive(Clone, Copy)]
pub struct ScHostCallbacks {
    pub ctx: *mut c_void,
    pub on_event: EventCb,
    pub on_webview: WebviewCb,
    pub on_reply: ReplyCb,
}

// SAFETY: the Swift side guarantees `ctx` and the callbacks are thread-safe
// and live for the whole process.
unsafe impl Send for ScHostCallbacks {}
unsafe impl Sync for ScHostCallbacks {}

impl ScHostCallbacks {
    fn reply(&self, req_id: u64, ok: bool, json: &str) {
        let j = cstring(json);
        (self.on_reply)(self.ctx, req_id, ok, j.as_ptr());
    }
}

fn cstring(s: &str) -> CString {
    CString::new(s.replace('\0', "")).unwrap_or_default()
}

struct SwiftBridge(ScHostCallbacks);

impl ShellBridge for SwiftBridge {
    fn emit(&self, event: &str, json: &str) {
        let e = cstring(event);
        let j = cstring(json);
        (self.0.on_event)(self.0.ctx, e.as_ptr(), j.as_ptr());
        super::debug_publish(event, json);
    }

    fn webview(&self, op: &str, label: &str, arg_json: &str) -> bool {
        let o = cstring(op);
        let l = cstring(label);
        let a = cstring(arg_json);
        (self.0.on_webview)(self.0.ctx, o.as_ptr(), l.as_ptr(), a.as_ptr())
    }
}

struct Core {
    app: AppHandle,
    callbacks: ScHostCallbacks,
}

static CORE: OnceLock<Core> = OnceLock::new();

/// # Safety
/// Pointers must be valid NUL-terminated UTF-8 strings.
unsafe fn read_str(p: *const c_char) -> String {
    if p.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()
}

/// Boot the core. Returns `false` if it was already started.
///
/// # Safety
/// Directory pointers must be valid C strings; callbacks must stay valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sc_core_start(
    cache_dir: *const c_char,
    data_dir: *const c_char,
    log_dir: *const c_char,
    callbacks: ScHostCallbacks,
) -> bool {
    if CORE.get().is_some() {
        return false;
    }
    let dirs = unsafe {
        Dirs {
            cache: PathBuf::from(read_str(cache_dir)),
            data: PathBuf::from(read_str(data_dir)),
            log: PathBuf::from(read_str(log_dir)),
        }
    };
    for d in [&dirs.cache, &dirs.data, &dirs.log] {
        std::fs::create_dir_all(d).ok();
    }
    let app = AppHandle::new(dirs, Arc::new(SwiftBridge(callbacks)));
    crate::core::setup_core(&app);
    super::debug_rpc::start_if_requested(app.clone());
    CORE.set(Core { app, callbacks }).is_ok()
}

/// Run a command asynchronously; the result arrives via `on_reply(req_id, …)`.
///
/// # Safety
/// `cmd`/`args_json` must be valid C strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sc_core_invoke(req_id: u64, cmd: *const c_char, args_json: *const c_char) {
    let cmd = unsafe { read_str(cmd) };
    let raw = unsafe { read_str(args_json) };
    let Some(core) = CORE.get() else {
        return;
    };
    let cb = core.callbacks;
    let reply = move |ok: bool, json: String| cb.reply(req_id, ok, &json);
    let args: Value = if raw.trim().is_empty() {
        Value::Object(Default::default())
    } else {
        match serde_json::from_str(&raw) {
            Ok(v) => v,
            Err(e) => {
                reply(false, Value::String(format!("bad args: {e}")).to_string());
                return;
            }
        }
    };
    let app = core.app.clone();
    let rt = crate::host::runtime();
    rt.spawn(async move {
        let task = crate::host::runtime().spawn(async move {
            super::dispatch::dispatch(app, &cmd, args).await
        });
        match task.await {
            Ok(Ok(v)) => reply(true, v.to_string()),
            Ok(Err(e)) => reply(false, Value::String(e).to_string()),
            Err(e) => reply(false, Value::String(format!("command panicked: {e}")).to_string()),
        }
    });
}

/// Webview notifications from Swift (`loaded`, `title`).
///
/// # Safety
/// All pointers must be valid C strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sc_core_webview_event(
    label: *const c_char,
    kind: *const c_char,
    payload: *const c_char,
) {
    let (label, kind, payload) = unsafe { (read_str(label), read_str(kind), read_str(payload)) };
    if label == crate::scapi::BRIDGE_LABEL {
        match kind.as_str() {
            "loaded" => crate::scapi::on_bridge_page_loaded(),
            "title" => crate::scapi::on_bridge_title(&payload),
            _ => {}
        }
    }
}

#[cfg(target_os = "macos")]
pub fn emit_audio_event(event: &str, json: &str) {
    if let Some(core) = CORE.get() {
        let e = cstring(event);
        let j = cstring(json);
        (core.callbacks.on_event)(core.callbacks.ctx, e.as_ptr(), j.as_ptr());
    }
}

/// Pull interleaved stereo 48kHz f32 PCM from the Rust mixer (macOS spatial audio).
/// Returns true if any non-silent audio was produced.
///
/// # Safety
/// `out` must be a valid writable buffer of at least `sample_count` `f32` elements.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sc_audio_pull_pcm(out: *mut f32, sample_count: u32) -> bool {
    if out.is_null() || sample_count == 0 {
        return false;
    }
    let slice = unsafe { std::slice::from_raw_parts_mut(out, sample_count as usize) };
    #[cfg(target_os = "macos")]
    {
        crate::audio::state::pull_macos_pcm(slice)
    }
    #[cfg(not(target_os = "macos"))]
    {
        slice.fill(0.0);
        false
    }
}

/// Report current queued-but-unplayed `AVSampleBufferAudioRenderer` latency in ms.
#[unsafe(no_mangle)]
pub extern "C" fn sc_audio_set_latency_ms(ms: u32) {
    #[cfg(all(target_os = "macos", feature = "native"))]
    crate::audio::state::set_macos_latency_ms(ms);
    #[cfg(not(all(target_os = "macos", feature = "native")))]
    let _ = ms;
}
