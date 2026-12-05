import type { QueryClient } from '@tanstack/react-query';
import { useAuthStore } from '../stores/auth';
import { useFavoritesStore } from '../stores/favorites';
import type { Track } from '../stores/player';
import { api } from './api';
import { isUrnDisliked, setDislikedUrn } from './dislikes';

/* ── Favorites — local store + SoundCloud account sync ─────
 *  Likes are persisted locally for instant offline UI, and synced with
 *  SoundCloud (`/likes/tracks/:urn`) whenever a SoundCloud session is active. */

/** React hook — is a track URN liked? */
export function useLiked(urn: string): boolean {
  return useFavoritesStore((s) => s.tracks[urn] !== undefined);
}

/** Check if a track URN is liked (outside React) */
export function isUrnLiked(urn: string): boolean {
  return useFavoritesStore.getState().tracks[urn] !== undefined;
}

/** Set like status for a track URN (no track payload — only removes, or marks urn-only) */
export function setLikedUrn(urn: string, liked: boolean) {
  useFavoritesStore.getState().set(urn, null, liked);
}

/** Set like status with a full track payload (used to seed / save into Library) */
export function setLikedTrack(track: Track, liked: boolean) {
  useFavoritesStore.getState().set(track.urn, track, liked);
}

/** Seed local favorites from SoundCloud liked tracks without wiping local likes */
export function initLikedUrns(tracks: Track[]) {
  const store = useFavoritesStore.getState();
  for (const track of tracks) {
    if (track?.urn) {
      store.set(track.urn, track, true);
    }
  }
}

/* ── Liked-tracks counter (server/account-derived, legacy) ─ */

interface UserLikeCounters {
  likes_count?: number | null;
  public_favorites_count?: number | null;
}

export function likedTracksCount(user: UserLikeCounters | null | undefined): number | undefined {
  return user?.likes_count ?? user?.public_favorites_count ?? undefined;
}

/* ── Optimistic toggle (local + TanStack Query + SoundCloud) ── */

export function optimisticToggleLike(qc: QueryClient, track: Track, nowLiked: boolean) {
  setLikedTrack(track, nowLiked);
  if (nowLiked && isUrnDisliked(track.urn)) {
    setDislikedUrn(track.urn, false);
  }

  qc.setQueryData<Track>(['track', track.urn], (old) => {
    if (!old) return old;
    return { ...old, user_favorite: nowLiked };
  });

  if (!useAuthStore.getState().isAuthenticated) return;

  void api(`/likes/tracks/${encodeURIComponent(track.urn)}`, {
    method: nowLiked ? 'PUT' : 'DELETE',
    silentStatuses: [403, 404],
  })
    .then(() => {
      void qc.invalidateQueries({ queryKey: ['me', 'likes'] });
    })
    .catch(() => {
      // Keep local favorite state even if SoundCloud returns 404/403/network error,
      // so deleted or rate-limited tracks can always be removed/liked locally.
    });
}
