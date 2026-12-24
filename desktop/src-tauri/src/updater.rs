use serde::{Deserialize, Serialize};
use crate::host::{AppHandle, Emitter};
use tokio::io::AsyncWriteExt;

const RELEASES_LATEST_URL: &str =
    "https://api.github.com/repos/crubly/SoundCloud-Desktop/releases/latest";

#[derive(Debug, Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct AppUpdateInfo {
    pub available: bool,
    pub current_version: String,
    pub latest_version: String,
    pub download_url: Option<String>,
    pub asset_name: Option<String>,
}

#[derive(Debug, Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct UpdateProgressEvent {
    pub stage: String,
    pub percent: u8,
}

#[derive(Debug, Deserialize)]
struct GithubAsset {
    name: String,
    browser_download_url: String,
}

#[derive(Debug, Deserialize)]
struct GithubRelease {
    tag_name: String,
    assets: Vec<GithubAsset>,
}

fn parse_semver(raw: &str) -> Option<(u64, u64, u64)> {
    let trimmed = raw.trim().trim_start_matches('v');
    let core = trimmed.split('-').next()?;
    let mut parts = core.split('.');
    let major = parts.next()?.parse::<u64>().ok()?;
    let minor = parts.next().unwrap_or("0").parse::<u64>().ok()?;
    let patch = parts.next().unwrap_or("0").parse::<u64>().ok()?;
    Some((major, minor, patch))
}

fn is_newer(latest: &str, current: &str) -> bool {
    match (parse_semver(latest), parse_semver(current)) {
        (Some(l), Some(c)) => l > c,
        _ => false,
    }
}

fn pick_asset_for_platform(assets: &[GithubAsset]) -> Option<&GithubAsset> {
    #[cfg(all(target_os = "macos", target_arch = "aarch64"))]
    let suffix = "_aarch64.dmg";
    #[cfg(all(target_os = "macos", target_arch = "x86_64"))]
    let suffix = "_x64.dmg";
    #[cfg(target_os = "windows")]
    let suffix = "_x64-setup.exe";
    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    let suffix = ".AppImage";

    assets.iter().find(|a| a.name.ends_with(suffix))
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn check_app_update(app: AppHandle) -> Result<AppUpdateInfo, String> {
    let current_version = app.package_info().version.to_string();

    let client = wreq::Client::builder()
        .timeout(std::time::Duration::from_secs(12))
        .build()
        .map_err(|e| format!("http client error: {e}"))?;

    let resp = client
        .get(RELEASES_LATEST_URL)
        .header("User-Agent", "SoundCloud-Desktop-Updater")
        .header("Accept", "application/vnd.github+json")
        .send()
        .await
        .map_err(|e| format!("release check failed: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("github api status: {}", resp.status()));
    }

    let release: GithubRelease = resp
        .json()
        .await
        .map_err(|e| format!("invalid release json: {e}"))?;

    let latest_version = release.tag_name.trim_start_matches('v').to_string();
    let available = is_newer(&latest_version, &current_version);
    let asset = if available {
        pick_asset_for_platform(&release.assets)
    } else {
        None
    };

    Ok(AppUpdateInfo {
        available: available && asset.is_some(),
        current_version,
        latest_version,
        download_url: asset.map(|a| a.browser_download_url.clone()),
        asset_name: asset.map(|a| a.name.clone()),
    })
}

fn emit_progress(app: &AppHandle, stage: &str, percent: u8) {
    let _ = app.emit(
        "updater:progress",
        UpdateProgressEvent {
            stage: stage.to_string(),
            percent: percent.min(100),
        },
    );
}

#[cfg_attr(feature = "shell-tauri", tauri::command)]
pub async fn install_app_update(
    app: AppHandle,
    download_url: String,
    asset_name: String,
) -> Result<(), String> {
    emit_progress(&app, "downloading", 0);

    let temp_dir = std::env::temp_dir().join("soundcloud-desktop-update");
    tokio::fs::create_dir_all(&temp_dir)
        .await
        .map_err(|e| format!("temp dir error: {e}"))?;
    let dest_path = temp_dir.join(&asset_name);

    let client = wreq::Client::builder()
        .redirect(wreq::redirect::Policy::limited(10))
        .timeout(std::time::Duration::from_secs(300))
        .build()
        .map_err(|e| format!("http client error: {e}"))?;

    let mut resp = client
        .get(&download_url)
        .header("User-Agent", "SoundCloud-Desktop-Updater")
        .send()
        .await
        .map_err(|e| format!("download failed: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("download status: {}", resp.status()));
    }

    let total = resp.content_length().unwrap_or(0);
    let mut file = tokio::fs::File::create(&dest_path)
        .await
        .map_err(|e| format!("file create error: {e}"))?;

    let mut downloaded: u64 = 0;
    let mut last_pct: u8 = 0;

    while let Some(chunk) = resp
        .chunk()
        .await
        .map_err(|e| format!("stream error: {e}"))?
    {
        file.write_all(&chunk)
            .await
            .map_err(|e| format!("write error: {e}"))?;
        downloaded += chunk.len() as u64;
        if total > 0 {
            let pct = ((downloaded as f64 / total as f64) * 85.0).round() as u8;
            if pct > last_pct {
                last_pct = pct;
                emit_progress(&app, "downloading", pct);
            }
        }
    }

    file.flush()
        .await
        .map_err(|e| format!("flush error: {e}"))?;
    drop(file);

    emit_progress(&app, "installing", 88);

    #[cfg(target_os = "macos")]
    {
        let mount_point = temp_dir.join("mnt");
        let _ = tokio::fs::create_dir_all(&mount_point).await;

        let attach_out = tokio::process::Command::new("hdiutil")
            .args([
                "attach",
                "-nobrowse",
                "-quiet",
                "-mountpoint",
                &mount_point.to_string_lossy(),
                &dest_path.to_string_lossy(),
            ])
            .output()
            .await
            .map_err(|e| format!("hdiutil attach failed: {e}"))?;

        if !attach_out.status.success() {
            return Err(format!(
                "hdiutil attach error: {}",
                String::from_utf8_lossy(&attach_out.stderr)
            ));
        }

        emit_progress(&app, "installing", 92);

        let src_app = mount_point.join("SoundCloud.app");
        let dst_app = std::path::PathBuf::from("/Applications/SoundCloud.app");
        let dst_backup = std::path::PathBuf::from("/Applications/SoundCloud.app.bak");

        let _ = tokio::fs::remove_dir_all(&dst_backup).await;
        if dst_app.exists() {
            tokio::fs::rename(&dst_app, &dst_backup)
                .await
                .map_err(|e| format!("backup existing app failed: {e}"))?;
        }

        let copy_out = tokio::process::Command::new("ditto")
            .args([&src_app, &dst_app])
            .output()
            .await
            .map_err(|e| format!("ditto failed: {e}"))?;

        if !copy_out.status.success() {
            if dst_backup.exists() {
                let _ = tokio::fs::rename(&dst_backup, &dst_app).await;
            }
            let _ = tokio::process::Command::new("hdiutil")
                .args(["detach", "-quiet", &mount_point.to_string_lossy()])
                .output()
                .await;
            return Err(format!(
                "ditto error: {}",
                String::from_utf8_lossy(&copy_out.stderr)
            ));
        }

        let _ = tokio::fs::remove_dir_all(&dst_backup).await;
        let _ = tokio::process::Command::new("xattr")
            .args(["-cr", "/Applications/SoundCloud.app"])
            .output()
            .await;

        let _ = tokio::process::Command::new("hdiutil")
            .args(["detach", "-quiet", &mount_point.to_string_lossy()])
            .output()
            .await;
        let _ = tokio::fs::remove_file(&dest_path).await;

        emit_progress(&app, "relaunching", 100);
        tokio::time::sleep(std::time::Duration::from_millis(350)).await;

        let _ = std::process::Command::new("open")
            .args(["-n", "/Applications/SoundCloud.app"])
            .spawn();
        app.exit(0);
        return Ok(());
    }

    #[cfg(target_os = "windows")]
    {
        emit_progress(&app, "relaunching", 100);
        tokio::time::sleep(std::time::Duration::from_millis(350)).await;

        let exe_path = std::env::current_exe()
            .ok()
            .map(|p| p.to_string_lossy().to_string())
            .unwrap_or_default();
        let installer = dest_path.to_string_lossy().to_string();
        let script = if exe_path.is_empty() {
            format!("Start-Process -FilePath '{}' -ArgumentList '/S' -Wait", installer.replace('\'', "''"))
        } else {
            format!(
                "Start-Process -FilePath '{}' -ArgumentList '/S' -Wait; Start-Process -FilePath '{}'",
                installer.replace('\'', "''"),
                exe_path.replace('\'', "''")
            )
        };
        std::process::Command::new("powershell")
            .args(["-NoProfile", "-WindowStyle", "Hidden", "-Command", &script])
            .spawn()
            .map_err(|e| format!("installer launch failed: {e}"))?;
        app.exit(0);
        return Ok(());
    }

    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        Err("self-update is only supported on macOS and Windows".to_string())
    }
}
