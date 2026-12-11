import { create } from 'zustand';
import { api, fetchWithAuthFallback, getSessionId } from '../lib/api';
import { ApiError } from '../lib/api-client';
import { applyAuthFromServer } from '../lib/auth-session';
import { trackedInvoke as invoke } from '../lib/diagnostics';
import { preferredControlBase } from '../lib/host-status';
import { initLikedUrns } from '../lib/likes';
import { queryClient } from '../lib/query-client';
import { useFavoritesStore } from './favorites';
import type { Track } from './player';

interface User {
  id: number;
  urn: string;
  username: string;
  avatar_url: string;
  permalink_url: string;
  followers_count: number;
  followings_count: number;
  track_count: number;
  playlist_count: number;
  public_favorites_count?: number;
  likes_count?: number;
}

export type CookieExportFormat = 'header' | 'netscape' | 'json';

interface AuthState {
  /** Validated session — `/me` resolved. Gates auth-only UI. */
  isAuthenticated: boolean;
  /** Token present (Rust-owned). Lets the shell render before `/me` lands. */
  hasSession: boolean;
  user: User | null;
  setSession: (token: string) => Promise<void>;
  loginWithSoundCloud: () => Promise<boolean>;
  openBrowserLogin: () => Promise<string>;
  importCookies: (input: string) => Promise<void>;
  exportCookies: (format?: CookieExportFormat) => Promise<string>;
  saveCookiesToFile: (path: string, format?: CookieExportFormat) => Promise<void>;
  fetchUser: () => Promise<void>;
  renewSession: () => Promise<void>;
  logout: () => Promise<void>;
}

const LIKES_SYNC_INTERVAL_MS = 60 * 60 * 1000;
let syncedLikesForUserId: number | null = null;
let likesSyncTimer: ReturnType<typeof setInterval> | null = null;

async function syncLikesWithSoundCloud(): Promise<void> {
  try {
    const remote: Track[] = [];
    const remoteUrns = new Set<string>();
    for (let page = 1; page <= 20; page++) {
      const res = await api<{ collection?: Track[]; has_more?: boolean }>(
        `/me/likes/tracks?page=${page}&page_size=100`,
      );
      const batch = res?.collection ?? [];
      let added = 0;
      for (const t of batch) {
        if (!t?.urn || remoteUrns.has(t.urn)) continue;
        remoteUrns.add(t.urn);
        remote.push(t);
        added++;
      }
      if (!res?.has_more || added === 0) break;
    }
    if (remote.length > 0) {
      initLikedUrns(remote);
    }
    const localTracks = Object.values(useFavoritesStore.getState().tracks).filter(
      (t): t is Track => Boolean(t?.urn),
    );
    const toPush = localTracks.filter((t) => !remoteUrns.has(t.urn)).slice(0, 10);
    let pushed = 0;
    for (const t of toPush) {
      try {
        await api(`/likes/tracks/${encodeURIComponent(t.urn)}`, {
          method: 'PUT',
          silentStatuses: [403, 404],
        });
        pushed++;
        await new Promise((r) => setTimeout(r, 1500));
      } catch (err) {
        if (err instanceof ApiError && (err.status === 401 || err.status === 403)) {
          break;
        }
      }
    }
    if (pushed > 0 || remote.length > 0) {
      void queryClient.invalidateQueries({ queryKey: ['me', 'likes'] });
    }
  } catch {
    // ignore transient network errors; hourly timer will retry
  }
}

function startHourlyLikesSync(): void {
  if (likesSyncTimer !== null) return;
  likesSyncTimer = setInterval(() => {
    if (useAuthStore.getState().isAuthenticated) {
      void syncLikesWithSoundCloud();
    }
  }, LIKES_SYNC_INTERVAL_MS);
}

function stopHourlyLikesSync(): void {
  if (likesSyncTimer !== null) {
    clearInterval(likesSyncTimer);
    likesSyncTimer = null;
  }
}

export const useAuthStore = create<AuthState>()((set, get) => ({
  isAuthenticated: false,
  hasSession: false,
  user: null,

  setSession: async (token: string) => {
    await invoke('auth_set_session', { token });
    applyAuthFromServer(true);
  },

  loginWithSoundCloud: async () => {
    const ok = await invoke<boolean>('sc_auth_login');
    if (ok) {
      applyAuthFromServer(true);
      await get().fetchUser();
      void queryClient.invalidateQueries();
    }
    return ok;
  },

  openBrowserLogin: async () => {
    return invoke<string>('sc_auth_open_browser_login');
  },

  importCookies: async (input: string) => {
    const state = await invoke<{ authenticated: boolean; premium?: boolean }>(
      'sc_auth_import_cookies',
      { input },
    );
    applyAuthFromServer(Boolean(state.authenticated), state.premium);
    await get().fetchUser();
    void queryClient.invalidateQueries();
  },

  exportCookies: async (format: CookieExportFormat = 'header') => {
    return invoke<string>('sc_auth_export_cookies', { format });
  },

  saveCookiesToFile: async (path: string, format: CookieExportFormat = 'netscape') => {
    await invoke('sc_auth_save_cookies', { path, format });
  },

  fetchUser: async () => {
    const token = getSessionId();
    if (!token) return;
    const user = await fetchWithAuthFallback<User>('/me/cold');
    if (getSessionId() !== token) return;
    if (!user?.id) return;
    set({ user, isAuthenticated: true });
    startHourlyLikesSync();
    if (syncedLikesForUserId === user.id) return;
    syncedLikesForUserId = user.id;
    void syncLikesWithSoundCloud();
  },

  renewSession: async () => {
    await fetchWithAuthFallback('/auth/refresh', { method: 'POST' });
    await get().fetchUser();
  },

  logout: async () => {
    syncedLikesForUserId = null;
    stopHourlyLikesSync();
    await invoke('auth_logout', { apiBase: preferredControlBase() });
    applyAuthFromServer(false);
  },
}));
