import { create } from 'zustand';
import { persist } from 'zustand/middleware';
import { createThrottledJsonStorage } from '../lib/tauri-storage';
import type { Track } from './player';

const MAX_RECENT_TRACKS = 14;

interface ListeningHistoryState {
  tracks: Track[];
}

export const useListeningHistory = create<ListeningHistoryState>()(
  persist<ListeningHistoryState>(() => ({ tracks: [] }), {
    name: 'sc-listening-history',
    storage: createThrottledJsonStorage(),
    skipHydration: true,
  }),
);

const historyReady = useListeningHistory.persist.rehydrate();

export async function recordRecentTrack(track: Track): Promise<void> {
  await historyReady;
  useListeningHistory.setState(({ tracks }) => ({
    tracks: [track, ...tracks.filter((entry) => entry.urn !== track.urn)].slice(
      0,
      MAX_RECENT_TRACKS,
    ),
  }));
}
