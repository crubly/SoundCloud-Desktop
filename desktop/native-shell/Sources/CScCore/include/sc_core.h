// C ABI of the Rust core (desktop/src-tauri, feature `native`).
// Implementation: desktop/src-tauri/src/native/ffi.rs
#pragma once

#include <stdbool.h>
#include <stdint.h>

typedef void (*sc_event_cb)(void *ctx, const char *event, const char *json);
typedef bool (*sc_webview_cb)(void *ctx, const char *op, const char *label, const char *arg_json);
typedef void (*sc_reply_cb)(void *ctx, uint64_t req_id, bool ok, const char *json);

typedef struct {
    void *ctx;
    sc_event_cb on_event;
    sc_webview_cb on_webview;
    sc_reply_cb on_reply;
} ScHostCallbacks;

/// Boot the core (dirs, runtime, local servers, audio engine, auth).
bool sc_core_start(const char *cache_dir, const char *data_dir, const char *log_dir,
                   ScHostCallbacks callbacks);

/// Run a command; result arrives through `on_reply(req_id, ok, json)`.
void sc_core_invoke(uint64_t req_id, const char *cmd, const char *args_json);

/// Webview notifications back into the core (`loaded`, `title`).
void sc_core_webview_event(const char *label, const char *kind, const char *payload);

/// Pull interleaved stereo 48kHz f32 PCM from the Rust mixer (macOS spatial audio).
/// Returns true if any non-silent audio was produced.
bool sc_audio_pull_pcm(float *out, uint32_t sample_count);

/// Report current queued-but-unplayed AVSampleBufferAudioRenderer latency in ms.
void sc_audio_set_latency_ms(uint32_t ms);
