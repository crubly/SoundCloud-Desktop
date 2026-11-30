import { useDeferredValue, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Link } from 'react-router-dom';
import { catalogGenres, useCatalogTracks, useSavedSongs } from '../../lib/catalog';
import { art } from '../../lib/formatters';
import { useInfiniteScroll, useSearchPlaylists, useSearchUsers } from '../../lib/hooks';
import { Disc3, MicVocal } from '../../lib/icons';
import { LibrarySearch } from './LibrarySearch';

interface Entry {
  id: string;
  name: string;
  artwork?: string | null;
  path: string;
  description?: string;
}

function CollectionGrid({ entries, kind }: { entries: Entry[]; kind: 'artists' | 'albums' }) {
  const Icon = kind === 'artists' ? MicVocal : Disc3;
  return (
    <div className="grid grid-cols-[repeat(auto-fit,minmax(min(100%,190px),1fr))] gap-3">
      {entries.map((entry) => {
        const cover = art(entry.artwork, 't200x200');
        return (
          <Link
            key={entry.id}
            to={entry.path}
            className="catalog-panel flex min-h-20 min-w-0 items-center gap-3 px-3 py-2 transition-colors hover:bg-[#1f1f22]"
          >
            <div
              className={`grid size-12 shrink-0 place-items-center overflow-hidden bg-white/[0.06] ${kind === 'artists' ? 'rounded-full' : 'rounded-md'}`}
            >
              {cover ? (
                <img src={cover} alt="" loading="lazy" className="size-full object-cover" />
              ) : (
                <Icon size={18} className="text-white/60" />
              )}
            </div>
            <div className="min-w-0">
              <div className="truncate text-sm font-semibold text-white/90">{entry.name}</div>
              {entry.description && (
                <div className="mt-0.5 truncate text-xs text-white/60">{entry.description}</div>
              )}
            </div>
          </Link>
        );
      })}
    </div>
  );
}

export function BrowseArtists() {
  const { t } = useTranslation();
  const [filter, setFilter] = useState('');
  const q = useDeferredValue(filter.trim());
  const songs = useSavedSongs();
  const chart = useCatalogTracks(catalogGenres[0], false, !q && songs.length === 0);
  const search = useSearchUsers(q);
  const artists = useMemo(() => {
    const users = new Map(
      (q ? search.users : (songs.length ? songs : chart.tracks).map((track) => track.user))
        .filter((user) => user?.urn && user.username)
        .map((user) => [user.urn, user]),
    );
    return [...users.values()].map((user) => ({
      id: user.urn,
      name: user.username,
      artwork: user.avatar_url,
      path: `/user/${encodeURIComponent(user.urn)}`,
    }));
  }, [q, search.users, songs, chart.tracks]);
  const sentinel = useInfiniteScroll(
    search.hasNextPage,
    search.isFetchingNextPage,
    search.fetchNextPage,
  );
  const loading = q ? search.isLoading : !songs.length && chart.isPending;
  const error = q ? search.isError : !songs.length && chart.isError;

  return (
    <section className="catalog-page space-y-5">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="catalog-title">{t('sidebar.artists')}</h1>
        <LibrarySearch value={filter} onChange={setFilter} label={t('library.searchArtists')} />
      </header>
      <CollectionGrid kind="artists" entries={artists} />
      {!artists.length && (
        <p role="status" className="text-sm text-white/65">
          {t(loading ? 'catalog.loading' : error ? 'catalog.loadError' : 'library.noMatches')}
        </p>
      )}
      {q && search.hasNextPage && <div className="h-8" ref={sentinel} />}
    </section>
  );
}

export function BrowseAlbums() {
  const { t } = useTranslation();
  const [filter, setFilter] = useState('');
  const q = useDeferredValue(filter.trim());
  const songs = useSavedSongs();
  const saved = useMemo(() => {
    const albums = new Map<string, Entry>();
    for (const song of songs) {
      const album = song.enrichment?.album;
      if (!album?.id || !album.title) continue;
      albums.set(album.id, {
        id: album.id,
        name: album.title,
        artwork: album.cover_url ?? song.artwork_url,
        path: `/album/${encodeURIComponent(album.id)}`,
        description: album.primary_artist?.name ?? song.user.username,
      });
    }
    return [...albums.values()];
  }, [songs]);
  const search = useSearchPlaylists(q || (!saved.length ? 'indie' : ''), true);
  const entries =
    !q && saved.length
      ? saved
      : search.playlists.map((album) => ({
          id: album.urn,
          name: album.title,
          artwork: album.artwork_url,
          path: `/playlist/${encodeURIComponent(album.urn)}`,
          description: album.user?.username,
        }));
  const sentinel = useInfiniteScroll(
    search.hasNextPage,
    search.isFetchingNextPage,
    search.fetchNextPage,
  );

  return (
    <section className="catalog-page space-y-5">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="catalog-title">{t('sidebar.albums')}</h1>
        <LibrarySearch value={filter} onChange={setFilter} label={t('library.searchAlbums')} />
      </header>
      <CollectionGrid kind="albums" entries={entries} />
      {!entries.length && (
        <p className="text-sm text-white/65" role="status">
          {t(
            search.isLoading
              ? 'catalog.loading'
              : search.isError
                ? 'catalog.loadError'
                : 'library.noMatches',
          )}
        </p>
      )}
      {search.hasNextPage && <div className="h-8" ref={sentinel} />}
    </section>
  );
}
