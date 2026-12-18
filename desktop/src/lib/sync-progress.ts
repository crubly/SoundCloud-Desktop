import { create } from 'zustand';

interface LikesSyncState {
  syncing: boolean;
  loaded: number;
  setSyncing: (syncing: boolean, loaded?: number) => void;
}

export const useLikesSyncStore = create<LikesSyncState>((set) => ({
  syncing: false,
  loaded: 0,
  setSyncing: (syncing, loaded) =>
    set((s) => ({
      syncing,
      loaded: typeof loaded === 'number' ? loaded : s.loaded,
    })),
}));
