import { useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { TracksTable } from '../components/library/TracksTable';
import { catalogGenres, type CatalogGenre, useCatalogTracks } from '../lib/catalog';
import { scDateMs } from '../lib/formatters';

export function New() {
  const { t } = useTranslation();
  const [genre, setGenre] = useState<CatalogGenre>(catalogGenres[0]);
  const query = useCatalogTracks(genre, true);
  const tracks = useMemo(() => {
    const cutoff = Date.now() - 30 * 86_400_000;
    return query.tracks
      .map((track) => ({ track, date: scDateMs(track.created_at ?? track.release_date) }))
      .filter(({ date }) => date >= cutoff)
      .sort((a, b) => b.date - a.date)
      .map(({ track }) => track);
  }, [query.tracks]);

  return (
    <div className="catalog-page space-y-5">
      <header>
        <h1 className="catalog-title">{t('sidebar.new')}</h1>
        <p className="mt-2 text-sm text-white/60">{t('catalog.newDescription')}</p>
      </header>
      <div className="flex flex-wrap gap-2">
        {catalogGenres.map((item) => (
          <button
            key={item.id}
            type="button"
            className={genre.id === item.id ? 'catalog-primary' : 'catalog-action'}
            aria-pressed={genre.id === item.id}
            onClick={() => setGenre(item)}
          >
            {t(item.key)}
          </button>
        ))}
      </div>
      {tracks.length > 0 ? (
        <TracksTable tracks={tracks} />
      ) : (
        <div className="catalog-panel flex flex-wrap items-center gap-3 p-4 text-sm text-white/65">
          <p role="status">
            {t(
              query.isPending
                ? 'catalog.loading'
                : query.isError
                  ? 'catalog.loadError'
                  : 'catalog.empty',
            )}
          </p>
          {query.isError && (
            <button type="button" className="catalog-action" onClick={() => void query.refetch()}>
              {t('errors.retry')}
            </button>
          )}
        </div>
      )}
    </div>
  );
}
