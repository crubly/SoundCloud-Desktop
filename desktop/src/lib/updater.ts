import { invoke } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';
import { create } from 'zustand';

export interface AppUpdateInfo {
  available: boolean;
  currentVersion: string;
  latestVersion: string;
  downloadUrl: string | null;
  assetName: string | null;
}

interface UpdateProgressPayload {
  stage: string;
  percent: number;
}

interface UpdaterState {
  updateInfo: AppUpdateInfo | null;
  checking: boolean;
  updating: boolean;
  stage: string;
  percent: number;
  error: string | null;
  dismissed: boolean;
  check: () => Promise<void>;
  startUpdate: () => Promise<void>;
  dismiss: () => void;
}

let unlistenProgress: (() => void) | null = null;

export const useUpdaterStore = create<UpdaterState>((set, get) => ({
  updateInfo: null,
  checking: false,
  updating: false,
  stage: 'downloading',
  percent: 0,
  error: null,
  dismissed: false,

  check: async () => {
    if (get().checking || get().updating) return;
    set({ checking: true });
    try {
      const info = await invoke<AppUpdateInfo>('check_app_update');
      set({ updateInfo: info, checking: false });
    } catch {
      set({ checking: false });
    }
  },

  startUpdate: async () => {
    const info = get().updateInfo;
    if (!info?.available || !info.downloadUrl || !info.assetName || get().updating) {
      return;
    }

    set({ updating: true, stage: 'downloading', percent: 0, error: null });

    if (unlistenProgress) {
      unlistenProgress();
      unlistenProgress = null;
    }

    unlistenProgress = await listen<UpdateProgressPayload>('updater:progress', (event) => {
      set({
        stage: event.payload.stage,
        percent: event.payload.percent,
      });
    });

    try {
      await invoke('install_app_update', {
        downloadUrl: info.downloadUrl,
        assetName: info.assetName,
      });
    } catch (e) {
      set({
        updating: false,
        error: e instanceof Error ? e.message : String(e),
      });
      if (unlistenProgress) {
        unlistenProgress();
        unlistenProgress = null;
      }
    }
  },

  dismiss: () => set({ dismissed: true }),
}));
