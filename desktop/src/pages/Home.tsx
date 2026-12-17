import { useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { HomePlaylists } from '../components/home/HomePlaylists';
import { ArchiveStation } from '../components/home/river/ArchiveStation';
import { RIVER_KEYFRAMES } from '../components/home/river/keyframes';
import { RiverFlow } from '../components/home/river/RiverFlow';
import { RiverMasthead } from '../components/home/river/RiverMasthead';
import { WaveFrame } from '../components/home/WaveFrame';
import { useSoundprint } from '../components/library/useSoundprint';
import { SoundWaveLockOverlay } from '../components/music/soundwave';
import { useLikedTracks } from '../lib/hooks';
import { useUpdaterStore } from '../lib/updater';
import { useAuthStore } from '../stores/auth';

export function Home() {
  const { t } = useTranslation();
  const user = useAuthStore((s) => s.user);
  const { updateInfo, dismissed, startUpdate, dismiss } = useUpdaterStore();
  const likedTracksQuery = useLikedTracks(100);

  const [genre, setGenre] = useState<string | null>(null);
  const sound = useSoundprint(likedTracksQuery.tracks, genre);

  const likedShelfTracks = useMemo(
    () => likedTracksQuery.tracks.slice(0, 50),
    [likedTracksQuery.tracks],
  );

  return (
    <WaveFrame>
      <style>{RIVER_KEYFRAMES}</style>

      {updateInfo?.available && !dismissed && (
        <div className="mb-3 flex items-center justify-between gap-3 rounded-2xl border border-white/[0.1] bg-white/[0.06] px-4 py-2.5 backdrop-blur-md">
          <div className="text-xs font-medium text-white/85">
            v{updateInfo.latestVersion}
          </div>
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => void startUpdate()}
              className="rounded-xl bg-white px-3.5 py-1.5 text-xs font-semibold text-black transition hover:bg-white/90 active:scale-[0.98]"
            >
              {t('common.update', 'Update')}
            </button>
            <button
              type="button"
              onClick={dismiss}
              className="rounded-xl px-2 py-1.5 text-xs text-white/50 transition hover:bg-white/[0.08] hover:text-white/80"
              aria-label="Dismiss"
            >
              ✕
            </button>
          </div>
        </div>
      )}

      {/* Apple Music Tahoe Page Title */}
      <header className="pt-1">
        <h1 className="text-[34px] font-bold tracking-tight text-white leading-none">
          {t('nav.home')}
        </h1>
      </header>

      <HomePlaylists likedTracks={likedShelfTracks} />

      <div id="wave" className="pt-4 space-y-6">
        {user && <RiverMasthead user={user} sound={sound} selected={genre} onSelect={setGenre} />}

        <div className="relative">
          <RiverFlow tint={sound.tint} />
          <SoundWaveLockOverlay />
        </div>
      </div>

      <ArchiveStation likedTracks={likedShelfTracks} likedLoading={likedTracksQuery.isLoading} />
    </WaveFrame>
  );
}
