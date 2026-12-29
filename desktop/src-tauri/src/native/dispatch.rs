//! Command table for the native shell: `invoke(cmd, args)` from Swift lands
//! here and is routed to the same functions the Tauri shell registers via
//! `generate_handler!`. Argument keys are camelCase, like Tauri's IPC.

use std::sync::Arc;

use serde::Serialize;
use serde::de::DeserializeOwned;
use serde_json::Value;

use crate::audio::AudioState;
use crate::auth::SessionStore;
use crate::discord::DiscordState;
use crate::host::{AppHandle, Manager};
use crate::network::server::ServerState;
use crate::track_cache::TrackCacheState;
use crate::yt::YtState;
use crate::{app, audio, auth, discord, lan_sync, network, track_cache, updater, yt};

fn arg<T: DeserializeOwned>(args: &Value, key: &str) -> Result<T, String> {
    let v = args.get(key).cloned().unwrap_or(Value::Null);
    serde_json::from_value(v).map_err(|e| format!("arg `{key}`: {e}"))
}

fn out<T: Serialize>(v: T) -> Result<Value, String> {
    serde_json::to_value(v).map_err(|e| e.to_string())
}

pub async fn dispatch(app: AppHandle, cmd: &str, args: Value) -> Result<Value, String> {
    macro_rules! a {
        ($k:literal) => {
            arg(&args, $k)?
        };
    }
    let audio = || app.state::<AudioState>();
    let cache = || app.state::<TrackCacheState>();
    let session = || app.state::<Arc<SessionStore>>();
    let discord_state = || app.state::<Arc<DiscordState>>();
    let yt_state = || app.state::<YtState>();

    match cmd {
        // ── server / diagnostics ──
        "get_server_ports" => {
            let s = app.state::<Arc<ServerState>>();
            out((s.static_port, s.proxy_port))
        }
        "get_local_ipc_token" => out(network::server::get_local_ipc_token()),
        "diagnostics_log" => out(app::diagnostics::diagnostics_log(
            app.clone(),
            a!("level"),
            a!("message"),
        )?),

        // ── discord ──
        "discord_connect" => out(discord::discord_connect(discord_state())?),
        "discord_disconnect" => out(discord::discord_disconnect(discord_state())),
        "discord_set_activity" => out(discord::discord_set_activity(
            discord_state(),
            a!("track"),
        )?),
        "discord_clear_activity" => out(discord::discord_clear_activity(discord_state())?),

        // ── audio ──
        "audio_load_file" => out(audio::audio_load_file(
            a!("path"),
            a!("cacheKey"),
            arg::<Option<bool>>(&args, "startPaused")?.unwrap_or(false),
            app.clone(),
            audio(),
        )
        .await?),
        "audio_load_url" => out(audio::audio_load_url(
            a!("url"),
            a!("sessionId"),
            a!("cachePath"),
            a!("cacheKey"),
            arg::<Option<bool>>(&args, "startPaused")?.unwrap_or(false),
            app.clone(),
            audio(),
        )
        .await?),
        "audio_play" => out(audio::audio_play(audio())),
        "audio_pause" => out(audio::audio_pause(audio())),
        "audio_stop" => out(audio::audio_stop(audio())),
        "audio_seek" => out(audio::audio_seek(a!("position"), audio())?),
        "audio_set_volume" => out(audio::audio_set_volume(a!("volume"), audio())),
        "audio_set_playback_rate" => out(audio::audio_set_playback_rate(a!("rate"), audio())),
        "audio_set_ab_loop" => out(audio::audio_set_ab_loop(a!("a"), a!("b"), audio())),
        "audio_get_position" => out(audio::audio_get_position(audio())),
        "audio_set_eq" => out(audio::audio_set_eq(a!("enabled"), a!("gains"), audio())),
        "audio_set_stereo" => out(audio::audio_set_stereo(a!("width"), audio())),
        "audio_set_visualizer" => out(audio::audio_set_visualizer(a!("enabled"), audio())),
        "audio_set_normalization" => {
            out(audio::audio_set_normalization(a!("enabled"), audio()))
        }
        "audio_is_playing" => out(audio::audio_is_playing(audio())),
        "audio_set_metadata" => out(audio::audio_set_metadata(
            a!("title"),
            a!("artist"),
            a!("coverUrl"),
            a!("durationSecs"),
            audio(),
        )),
        "audio_set_playback_state" => {
            out(audio::audio_set_playback_state(a!("playing"), audio()))
        }
        "audio_set_media_position" => {
            out(audio::audio_set_media_position(a!("position"), audio()))
        }
        "audio_list_devices" => out(audio::audio_list_devices()),
        "audio_switch_device" => out(audio::audio_switch_device(a!("deviceName"), audio())?),
        "audio_set_follow_default_output" => out(audio::audio_set_follow_default_output(
            a!("follow"),
            audio(),
        )),
        "audio_set_lyrics_timeline" => out(audio::audio_set_lyrics_timeline(
            app.clone(),
            a!("lines"),
            audio(),
        )),
        "audio_clear_lyrics_timeline" => {
            out(audio::audio_clear_lyrics_timeline(app.clone(), audio()))
        }
        "audio_set_comments_timeline" => {
            out(audio::audio_set_comments_timeline(a!("comments"), audio()))
        }
        "audio_clear_comments_timeline" => out(audio::audio_clear_comments_timeline(audio())),
        "audio_preview_play" => out(audio::audio_preview_play(
            a!("path"),
            a!("volume"),
            a!("gen"),
            audio(),
        )
        .await?),
        "audio_preview_stop" => out(audio::audio_preview_stop(a!("fadeMs"), a!("gen"), audio())),
        "save_track_to_path" => {
            out(audio::save_track_to_path(a!("cachePath"), a!("destPath")).await?)
        }
        "touchbar_set_enabled" => out(audio::touchbar_set_enabled(a!("enabled"))),
        "touchbar_set_config" => out(audio::touchbar_set_config(a!("config"))),
        "touchbar_supported" => out(audio::touchbar_supported()),
        "touchbar_reset_lyrics" => out(audio::touchbar_reset_lyrics()),

        // ── track cache ──
        "track_ensure_cached" => {
            out(track_cache::track_ensure_cached(a!("request"), cache()).await?)
        }
        "track_export" => out(track_cache::track_export(
            a!("request"),
            a!("destPath"),
            a!("coverUrl"),
            a!("options"),
            cache(),
        )
        .await?),
        "track_is_cached" => out(track_cache::track_is_cached(a!("urn"), cache())),
        "track_transcode_status" => out(track_cache::track_transcode_status(cache())),
        "track_get_cache_path" => out(track_cache::track_get_cache_path(a!("urn"), cache())),
        "track_get_cache_info" => out(track_cache::track_get_cache_info(a!("urn"), cache())),
        "track_preload" => out(track_cache::track_preload(a!("entries"), cache()).await?),
        "track_cache_size" => out(track_cache::track_cache_size(cache())),
        "track_liked_cache_size" => out(track_cache::track_liked_cache_size(cache())),
        "track_clear_cache" => out(track_cache::track_clear_cache(cache())),
        "track_clear_liked_cache" => out(track_cache::track_clear_liked_cache(cache())),
        "track_remove_cached" => out(track_cache::track_remove_cached(a!("urn"), cache())),
        "track_list_cached" => out(track_cache::track_list_cached(cache())),
        "track_cache_inventory" => out(track_cache::track_cache_inventory(cache())),
        "track_enforce_cache_limit" => {
            out(track_cache::track_enforce_cache_limit(a!("limitMb"), cache()))
        }
        "track_cache_likes" => out(track_cache::track_cache_likes(a!("entries"), cache()).await?),
        "track_cache_likes_running" => out(track_cache::track_cache_likes_running(cache())),
        "track_cancel_cache_likes" => out(track_cache::track_cancel_cache_likes(cache())),

        // ── youtube ──
        "yt_search" => out(yt::yt_search(a!("query"), a!("limit"), yt_state()).await?),
        "yt_resolve" => out(yt::yt_resolve(a!("url"), yt_state()).await?),
        "yt_ensure_audio" => out(yt::yt_ensure_audio(a!("id"), yt_state(), cache()).await?),

        // ── images ──
        "image_cache_size" => out(network::image_cache::image_cache_size().await),
        "image_cache_clear" => out(network::image_cache::image_cache_clear().await?),

        // ── auth ──
        "auth_status" => out(auth::auth_status(session()).await?),
        "auth_set_session" => {
            out(auth::auth_set_session(a!("token"), app.clone(), session()).await?)
        }
        "auth_logout" => out(auth::auth_logout(
            arg::<Option<String>>(&args, "apiBase")?.unwrap_or_default(),
            app.clone(),
            session(),
        )
        .await?),
        "auth_set_premium" => {
            out(auth::auth_set_premium(a!("premium"), app.clone(), session()).await?)
        }
        "sc_auth_open_browser_login" => {
            out(auth::sc_auth_open_browser_login(app.clone()).await?)
        }
        "sc_auth_import_cookies" => {
            out(auth::sc_auth_import_cookies(a!("input"), app.clone(), session()).await?)
        }
        "sc_auth_export_cookies" => {
            out(auth::sc_auth_export_cookies(a!("format"), session()).await?)
        }
        "sc_auth_save_cookies" => {
            out(auth::sc_auth_save_cookies(a!("path"), a!("format"), session()).await?)
        }

        // ── edge ──
        "edge_config" => out(network::edge::edge_config()),
        "edge_note" => out(network::edge::edge_note(a!("origin"), a!("tier"), a!("ok"))),

        // ── lan sync ──
        "lan_set_state" => out(lan_sync::lan_set_state(
            a!("accountUrn"),
            a!("isPlaying"),
            a!("positionMs"),
            a!("trackUrn"),
            a!("trackTitle"),
            a!("trackArtist"),
            a!("trackArtwork"),
        )
        .await?),
        "lan_list_peers" => out(lan_sync::lan_list_peers().await?),
        "lan_fetch_peer_lyrics" => out(lan_sync::lan_fetch_peer_lyrics(a!("urn")).await?),
        "lan_send_command" => out(lan_sync::lan_send_command(
            a!("ip"),
            a!("port"),
            a!("command"),
        )
        .await?),

        // ── updater ──
        "check_app_update" => out(updater::check_app_update(app.clone()).await?),
        "install_app_update" => out(updater::install_app_update(
            app.clone(),
            a!("downloadUrl"),
            a!("assetName"),
        )
        .await?),

        other => Err(format!("unknown command `{other}`")),
    }
}
