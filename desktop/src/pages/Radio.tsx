import { useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { catalogGenres, type CatalogGenre, fetchCatalogTracks } from '../lib/catalog';
import { isUrnDisliked } from '../lib/dislikes';
import { Loader2, Play, Radio as RadioIcon, Sparkles } from '../lib/icons';
import { buildMyWaveTracks, armMyWaveContinuation } from '../lib/my-wave';
import { fetchRelatedTracks } from '../lib/related';
import { useListeningHistory } from '../stores/listening-history';
import { type Track, usePlayerStore } from '../stores/player';

export function Radio() {
  const { t } = useTranslation();
  const historyTrack = useListeningHistory((state) => state.tracks[0]);
  const current = usePlayerStore((state) => state.currentTrack);
  const seed = current ?? historyTrack;
  const [loading, setLoading] = useState<string | null>(null);
  const [error, setError] = useState(false);
  const busy = useRef(false);

  const start = async (id: string, load: () => Promise<Track[]>) => {
    if (busy.current) return;
    busy.current = true;
    setLoading(id);
    setError(false);
    try {
      const tracks = (await load()).filter(
        (track) => track.access !== 'blocked' && !isUrnDisliked(track.urn),
      );
      if (!tracks.length) {
        setError(true);
        return;
      }
      usePlayerStore.getState().play(tracks[0], tracks);
    } catch {
      setError(true);
    } finally {
      busy.current = false;
      setLoading(null);
    }
  };

  const startGenre = (genre: CatalogGenre) => start(genre.id, () => fetchCatalogTracks(genre));
  const startFromTrack = (track: Track) =>
    start('track', async () => {
      const { collection } = await fetchRelatedTracks(track.urn, 30);
      return collection.filter((item) => item.urn !== track.urn);
    });

  const startMyWaveStation = () =>
    start('my-wave', async () => {
      const tracks = await buildMyWaveTracks({ pureDiscovery: false });
      if (tracks.length > 0) armMyWaveContinuation({ pureDiscovery: false });
      return tracks;
    });

  return (
    <div className="catalog-page space-y-6">
      <header>
        <h1 className="catalog-title">{t('sidebar.radio')}</h1>
        <p className="mt-2 text-sm text-white/60">{t('catalog.radioDescription')}</p>
      </header>
      <section className="catalog-panel flex flex-wrap items-center gap-4 p-4">
        <Sparkles size={25} className="text-accent shrink-0" />
        <div className="min-w-0 flex-1">
          <h2 className="font-semibold text-white/95">{t('home.discoveryStation')}</h2>
          <p className="truncate text-sm text-white/55">{t('home.madeForYou')}</p>
        </div>
        <button
          type="button"
          className="catalog-primary"
          onClick={() => void startMyWaveStation()}
          disabled={loading !== null}
        >
          {loading === 'my-wave' ? (
            <Loader2 size={14} className="animate-spin" />
          ) : (
            <Play size={14} fill="currentColor" />
          )}
          {t(loading === 'my-wave' ? 'catalog.loading' : 'track.play')}
        </button>
      </section>
      {seed && (
        <section className="catalog-panel flex flex-wrap items-center gap-4 p-4">
          <RadioIcon size={25} className="text-white/70" />
          <div className="min-w-0 flex-1">
            <h2 className="font-semibold text-white/90">{t('catalog.trackRadio')}</h2>
            <p className="truncate text-sm text-white/60">{seed.title}</p>
          </div>
          <button
            type="button"
            className="catalog-primary"
            onClick={() => void startFromTrack(seed)}
            disabled={loading !== null}
          >
            <Play size={14} fill="currentColor" />
            {t(loading === 'track' ? 'catalog.loading' : 'track.play')}
          </button>
        </section>
      )}
      <div className="grid grid-cols-[repeat(auto-fit,minmax(min(100%,210px),1fr))] gap-3">
        {catalogGenres.map((genre) => (
          <button
            type="button"
            key={genre.id}
            className="catalog-panel flex min-h-20 items-center gap-3 p-4 text-left text-white/90 transition-colors hover:bg-[#1f1f22] active:scale-[0.98] cursor-pointer disabled:cursor-default"
            onClick={() => void startGenre(genre)}
            disabled={loading !== null}
          >
            <RadioIcon size={20} className="shrink-0 text-white/60" />
            <span className="flex-1 text-sm font-semibold">
              {t(loading === genre.id ? 'catalog.loading' : genre.key)}
            </span>
            <Play size={15} className="shrink-0 text-white/75" fill="currentColor" />
          </button>
        ))}
      </div>
      {error && (
        <p className="text-sm text-white/70" role="alert">
          {t('catalog.stationUnavailable')}
        </p>
      )}
    </div>
  );
}
