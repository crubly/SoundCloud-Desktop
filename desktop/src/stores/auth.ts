import { create } from 'zustand';
import { api, fetchWithAuthFallback, getSessionId } from '../lib/api';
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
  importCookies: (input: string) => Promise<void>;
  exportCookies: (format?: CookieExportFormat) => Promise<string>;
  saveCookiesToFile: (path: string, format?: CookieExportFormat) => Promise<void>;
  fetchUser: () => Promise<void>;
  renewSession: () => Promise<void>;
  logout: () => Promise<void>;
}

let syncedLikesForUserId: number | null = null;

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
    if (syncedLikesForUserId === user.id) return;
    syncedLikesForUserId = user.id;
    void api<{ collection?: Track[] }>('/me/likes/tracks?page=1&page_size=100')
      .then(async (res) => {
        const remote = res?.collection ?? [];
        const remoteUrns = new Set(remote.map((t) => t.urn).filter(Boolean));
        if (remote.length) {
          initLikedUrns(remote);
        }
        const localTracks = Object.values(useFavoritesStore.getState().tracks).filter(
          (t): t is Track => Boolean(t?.urn),
        );
        const toPush = localTracks.filter((t) => !remoteUrns.has(t.urn)).slice(0, 50);
        let pushed = 0;
        for (const t of toPush) {
          try {
            await api(`/likes/tracks/${encodeURIComponent(t.urn)}`, {
              method: 'PUT',
              silentStatuses: [403, 404],
            });
            pushed++;
          } catch {
            // Stop syncing on first error (e.g. 403) instead of spamming 50 requests.
            break;
          }
        }
        if (pushed > 0) {
          void queryClient.invalidateQueries({ queryKey: ['me', 'likes'] });
        }
      })
      .catch(() => {});
  },

  renewSession: async () => {
    await fetchWithAuthFallback('/auth/refresh', { method: 'POST' });
    await get().fetchUser();
  },

  logout: async () => {
    syncedLikesForUserId = null;
    await invoke('auth_logout', { apiBase: preferredControlBase() });
    applyAuthFromServer(false);
  },
}));
