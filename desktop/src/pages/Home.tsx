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
import { useLikesSyncStore } from '../lib/sync-progress';
import { useAuthStore } from '../stores/auth';

export function Home() {
  const { t } = useTranslation();
  const user = useAuthStore((s) => s.user);
  const { syncing, loaded } = useLikesSyncStore();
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

      {/* Apple Music Tahoe Page Title */}
      <header className="pt-1 flex items-center justify-between gap-3">
        <h1 className="text-[34px] font-bold tracking-tight text-white leading-none">
          {t('nav.home')}
        </h1>
        {syncing && (
          <div className="flex items-center gap-2 rounded-full border border-white/[0.08] bg-white/[0.05] px-3 py-1 text-[11.5px] text-white/70 tabular-nums">
            <span className="size-2 rounded-full bg-white/70 animate-pulse" />
            <span>{loaded}</span>
          </div>
        )}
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
