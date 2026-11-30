import { create } from 'zustand';
import { fetchWithAuthFallback, getSessionId } from '../lib/api';
import { applyAuthFromServer } from '../lib/auth-session';
import { trackedInvoke as invoke } from '../lib/diagnostics';
import { preferredControlBase } from '../lib/host-status';
import { queryClient } from '../lib/query-client';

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

export const useAuthStore = create<AuthState>()((set, get) => ({
  isAuthenticated: false,
  hasSession: false,
  user: null,

  setSession: async (token: string) => {
    await invoke('auth_set_session', { token });
    applyAuthFromServer(token);
  },

  loginWithSoundCloud: async () => {
    const ok = await invoke<boolean>('sc_auth_login');
    if (ok) {
      await get().fetchUser();
      void queryClient.invalidateQueries();
    }
    return ok;
  },

  importCookies: async (input: string) => {
    const state = await invoke<{ token: string | null }>('sc_auth_import_cookies', { input });
    applyAuthFromServer(state.token ?? null);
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
  },

  renewSession: async () => {
    await fetchWithAuthFallback('/auth/refresh', { method: 'POST' });
    await get().fetchUser();
  },

  logout: async () => {
    await invoke('auth_logout', { apiBase: preferredControlBase() });
    applyAuthFromServer(null);
  },
}));
