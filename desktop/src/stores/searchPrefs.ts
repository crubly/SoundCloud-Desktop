import { create } from 'zustand';
import { createJSONStorage, persist } from 'zustand/middleware';
import { tauriStorage } from '../lib/tauri-storage';

/**
 * `sc` — поиск в SoundCloud API.
 * `yt` — YouTube через yt-dlp (видео-превью 16:9, прослушивание через MP3-конвертацию).
 */
export type SearchSource = 'sc' | 'yt';
export type SearchMode = 'text' | 'vibe';

interface SearchPrefsState {
  source: SearchSource;
  setSource: (s: SearchSource) => void;
  mode: SearchMode;
  setMode: (m: SearchMode) => void;
}

export const useSearchPrefsStore = create<SearchPrefsState>()(
  persist(
    (set) => ({
      source: 'sc',
      setSource: (source) => set({ source }),
      mode: 'text',
      setMode: () => {},
    }),
    {
      name: 'sc-search-prefs',
      storage: createJSONStorage(() => tauriStorage),
      merge: (persisted, current) => {
        const p = persisted as Partial<SearchPrefsState> | undefined;
        return {
          ...current,
          source: p?.source === 'yt' ? 'yt' : 'sc',
        };
      },
    },
  ),
);
