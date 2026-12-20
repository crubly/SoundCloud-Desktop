fn main() {
    // Tauri codegen only for the WebView shell; the native staticlib needs none.
    if std::env::var_os("CARGO_FEATURE_SHELL_TAURI").is_some() {
        tauri_build::build()
    }
}
