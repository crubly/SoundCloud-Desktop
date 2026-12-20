//! Native (Swift) shell: a minimal stand-in for the slice of the Tauri API the
//! core uses. Events and webview operations are forwarded to the Swift side
//! through a `ShellBridge` installed by `native::ffi`.

use std::any::{Any, TypeId};
use std::collections::HashMap;
use std::future::Future;
use std::ops::Deref;
use std::path::PathBuf;
use std::sync::{Arc, OnceLock, RwLock};

use serde::Serialize;
use serde_json::json;

/// Callbacks into the shell (implemented in Swift, wired in `native::ffi`).
pub trait ShellBridge: Send + Sync {
    /// Deliver an event (`audio:tick`, `auth:changed`, …) with a JSON payload.
    fn emit(&self, event: &str, json: &str);
    /// Webview operation: `open` / `eval` / `close` / `exists` / `show`.
    fn webview(&self, op: &str, label: &str, arg_json: &str) -> bool;
}

#[derive(Clone, Debug)]
pub struct Dirs {
    pub cache: PathBuf,
    pub data: PathBuf,
    pub log: PathBuf,
}

struct Inner {
    states: RwLock<HashMap<TypeId, &'static (dyn Any + Send + Sync)>>,
    dirs: Dirs,
    bridge: Arc<dyn ShellBridge>,
}

#[derive(Clone)]
pub struct AppHandle(Arc<Inner>);

impl AppHandle {
    pub fn new(dirs: Dirs, bridge: Arc<dyn ShellBridge>) -> Self {
        Self(Arc::new(Inner {
            states: RwLock::new(HashMap::new()),
            dirs,
            bridge,
        }))
    }

    /// Run `f` on the AppKit main thread (libdispatch main queue).
    pub fn run_on_main_thread<F: FnOnce() + Send + 'static>(&self, f: F) -> Result<(), String> {
        main_queue::dispatch(f);
        Ok(())
    }

    pub fn package_info(&self) -> PackageInfo {
        PackageInfo {
            version: env!("CARGO_PKG_VERSION").to_string(),
        }
    }

    pub fn exit(&self, code: i32) {
        std::process::exit(code);
    }

    pub(crate) fn bridge(&self) -> &Arc<dyn ShellBridge> {
        &self.0.bridge
    }
}

pub struct PackageInfo {
    pub version: String,
}

/// Borrowed managed state — mirrors `tauri::State`.
pub struct State<'a, T: Send + Sync + 'static>(&'a T);

impl<'a, T: Send + Sync + 'static> State<'a, T> {
    pub fn inner(&self) -> &'a T {
        self.0
    }
}

impl<T: Send + Sync + 'static> Clone for State<'_, T> {
    fn clone(&self) -> Self {
        *self
    }
}
impl<T: Send + Sync + 'static> Copy for State<'_, T> {}

impl<T: Send + Sync + 'static> Deref for State<'_, T> {
    type Target = T;
    fn deref(&self) -> &T {
        self.0
    }
}

pub trait Emitter {
    fn emit<S: Serialize>(&self, event: &str, payload: S) -> Result<(), String>;
}

impl Emitter for AppHandle {
    fn emit<S: Serialize>(&self, event: &str, payload: S) -> Result<(), String> {
        let json = serde_json::to_string(&payload).map_err(|e| e.to_string())?;
        self.0.bridge.emit(event, &json);
        Ok(())
    }
}

pub struct PathResolver<'a>(&'a Dirs);

impl PathResolver<'_> {
    pub fn app_cache_dir(&self) -> Result<PathBuf, String> {
        Ok(self.0.cache.clone())
    }
    pub fn app_data_dir(&self) -> Result<PathBuf, String> {
        Ok(self.0.data.clone())
    }
    pub fn app_log_dir(&self) -> Result<PathBuf, String> {
        Ok(self.0.log.clone())
    }
}

pub trait Manager {
    fn manage<T: Send + Sync + 'static>(&self, value: T) -> bool;
    fn try_state<T: Send + Sync + 'static>(&self) -> Option<State<'static, T>>;
    fn state<T: Send + Sync + 'static>(&self) -> State<'static, T> {
        self.try_state::<T>().unwrap_or_else(|| {
            panic!("state not managed: {}", std::any::type_name::<T>())
        })
    }
    fn path(&self) -> PathResolver<'_>;
    fn get_webview_window(&self, label: &str) -> Option<WebviewWindow>;
}

impl Manager for AppHandle {
    fn manage<T: Send + Sync + 'static>(&self, value: T) -> bool {
        let mut map = self.0.states.write().unwrap();
        let id = TypeId::of::<T>();
        if map.contains_key(&id) {
            return false;
        }
        // Managed states live for the whole process, like in Tauri.
        let leaked: &'static T = Box::leak(Box::new(value));
        map.insert(id, leaked);
        true
    }

    fn try_state<T: Send + Sync + 'static>(&self) -> Option<State<'static, T>> {
        let map = self.0.states.read().unwrap();
        let any: &'static (dyn Any + Send + Sync) = *map.get(&TypeId::of::<T>())?;
        any.downcast_ref::<T>().map(State)
    }

    fn path(&self) -> PathResolver<'_> {
        PathResolver(&self.0.dirs)
    }

    fn get_webview_window(&self, label: &str) -> Option<WebviewWindow> {
        if self.0.bridge.webview("exists", label, "null") {
            Some(WebviewWindow {
                label: label.to_string(),
                app: self.clone(),
            })
        } else {
            None
        }
    }
}

/// Handle to a webview owned by the Swift shell (hidden SoundCloud bridge,
/// login window). Mirrors the few `tauri::WebviewWindow` calls the core makes.
#[derive(Clone)]
pub struct WebviewWindow {
    label: String,
    app: AppHandle,
}

impl WebviewWindow {
    /// Ask the shell to create a webview. `opts` is free-form JSON
    /// (`url`, `userAgent`, `visible`, `title`, `width`, `height`).
    pub fn open(app: &AppHandle, label: &str, opts: serde_json::Value) -> Result<Self, String> {
        if app.bridge().webview("open", label, &opts.to_string()) {
            Ok(Self {
                label: label.to_string(),
                app: app.clone(),
            })
        } else {
            Err(format!("shell refused to open webview `{label}`"))
        }
    }

    pub fn label(&self) -> &str {
        &self.label
    }

    pub fn eval(&self, js: &str) -> Result<(), String> {
        let arg = serde_json::to_string(js).map_err(|e| e.to_string())?;
        if self.app.bridge().webview("eval", &self.label, &arg) {
            Ok(())
        } else {
            Err("webview gone".into())
        }
    }

    pub fn show(&self) -> Result<(), String> {
        self.app.bridge().webview("show", &self.label, "null");
        Ok(())
    }

    pub fn set_focus(&self) -> Result<(), String> {
        self.show()
    }

    pub fn close(&self) -> Result<(), String> {
        self.app
            .bridge()
            .webview("close", &self.label, &json!({ "clearData": false }).to_string());
        Ok(())
    }

    pub fn clear_all_browsing_data(&self) -> Result<(), String> {
        self.app
            .bridge()
            .webview("clear", &self.label, "null");
        Ok(())
    }
}

// ─── Runtime ─────────────────────────────────────────────────

static RUNTIME: OnceLock<tokio::runtime::Handle> = OnceLock::new();

pub fn set_runtime(handle: tokio::runtime::Handle) {
    let _ = RUNTIME.set(handle);
}

pub fn runtime() -> &'static tokio::runtime::Handle {
    RUNTIME.get().expect("core runtime not started")
}

pub fn spawn<F>(fut: F)
where
    F: Future<Output = ()> + Send + 'static,
{
    runtime().spawn(fut);
}

pub async fn spawn_blocking<F, R>(f: F) -> Result<R, String>
where
    F: FnOnce() -> R + Send + 'static,
    R: Send + 'static,
{
    runtime()
        .spawn_blocking(f)
        .await
        .map_err(|e| e.to_string())
}

pub fn open_url(_app: &AppHandle, url: &str) -> Result<(), String> {
    #[cfg(target_os = "macos")]
    let cmd = "open";
    #[cfg(target_os = "linux")]
    let cmd = "xdg-open";
    #[cfg(target_os = "windows")]
    let cmd = "explorer";
    std::process::Command::new(cmd)
        .arg(url)
        .spawn()
        .map(|_| ())
        .map_err(|e| e.to_string())
}

// ─── Main queue ──────────────────────────────────────────────

#[cfg(target_os = "macos")]
mod main_queue {
    use std::ffi::c_void;

    #[repr(C)]
    struct DispatchQueue {
        _private: [u8; 0],
    }

    unsafe extern "C" {
        static _dispatch_main_q: DispatchQueue;
        fn dispatch_async_f(
            queue: *const DispatchQueue,
            context: *mut c_void,
            work: extern "C" fn(*mut c_void),
        );
    }

    extern "C" fn trampoline(ctx: *mut c_void) {
        // SAFETY: `ctx` is the Box leaked in `dispatch`, consumed exactly once.
        let f: Box<Box<dyn FnOnce() + Send>> = unsafe { Box::from_raw(ctx.cast()) };
        f();
    }

    pub fn dispatch<F: FnOnce() + Send + 'static>(f: F) {
        let boxed: Box<Box<dyn FnOnce() + Send>> = Box::new(Box::new(f));
        // SAFETY: main queue is a process-wide static; trampoline frees the box.
        unsafe {
            dispatch_async_f(
                &raw const _dispatch_main_q,
                Box::into_raw(boxed).cast(),
                trampoline,
            );
        }
    }
}

#[cfg(not(target_os = "macos"))]
mod main_queue {
    pub fn dispatch<F: FnOnce() + Send + 'static>(f: F) {
        std::thread::spawn(f);
    }
}
