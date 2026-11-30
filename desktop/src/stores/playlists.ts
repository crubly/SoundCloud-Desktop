import { useSyncExternalStore } from 'react';
import { create } from 'zustand';
import { persist } from 'zustand/middleware';
import { createThrottledJsonStorage } from '../lib/tauri-storage';
import type { Track } from './player';

export interface LocalPlaylist {
  urn: string;
  title: string;
  tracks: Track[];
}

interface LocalPlaylistsState {
  playlists: LocalPlaylist[];
}

export const useLocalPlaylists = create<LocalPlaylistsState>()(
  persist<LocalPlaylistsState>(() => ({ playlists: [] }), {
    name: 'sc-local-playlists',
    storage: createThrottledJsonStorage(),
    skipHydration: true,
  }),
);

const ready = Promise.resolve(useLocalPlaylists.persist.rehydrate());
export function useLocalPlaylistsReady(): boolean {
  return useSyncExternalStore(
    useLocalPlaylists.persist.onFinishHydration,
    useLocalPlaylists.persist.hasHydrated,
  );
}

export function isLocalPlaylist(urn: string | undefined): boolean {
  return urn?.startsWith('local:playlist:') ?? false;
}

function distinctTracks(tracks: Track[]): Track[] {
  return [...new Map(tracks.map((track) => [track.urn, track])).values()];
}

export async function createLocalPlaylist(name: string, tracks: Track[] = []): Promise<string> {
  const title = name.trim();
  if (!title) throw new Error('Empty playlist title');
  await ready;
  const id = Array.from(crypto.getRandomValues(new Uint8Array(16)), (byte) =>
    byte.toString(16).padStart(2, '0'),
  ).join('');
  const urn = `local:playlist:${id}`;
  useLocalPlaylists.setState(({ playlists }) => ({
    playlists: [...playlists, { urn, title, tracks: distinctTracks(tracks) }],
  }));
  return urn;
}

export async function editLocalPlaylistTracks(
  urn: string,
  edit: (tracks: Track[]) => Track[],
): Promise<void> {
  await ready;
  useLocalPlaylists.setState(({ playlists }) => ({
    playlists: playlists.map((playlist) =>
      playlist.urn === urn
        ? { ...playlist, tracks: distinctTracks(edit(playlist.tracks)) }
        : playlist,
    ),
  }));
}

export async function deleteLocalPlaylist(urn: string): Promise<void> {
  await ready;
  useLocalPlaylists.setState(({ playlists }) => ({
    playlists: playlists.filter((playlist) => playlist.urn !== urn),
  }));
}
