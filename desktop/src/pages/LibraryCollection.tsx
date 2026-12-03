import { useDeferredValue, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Navigate, useParams } from 'react-router-dom';
import { BrowseAlbums, BrowseArtists } from '../components/library/BrowseCollections';
import { LibrarySearch } from '../components/library/LibrarySearch';
import { PlaylistsTab } from '../components/library/PlaylistsTab';
import { TracksTable } from '../components/library/TracksTable';
import { useSavedSongs } from '../lib/catalog';
import { Play, Shuffle } from '../lib/icons';
import { armLikesContinuation } from '../lib/queue-continuation';
import { useLocalFavorites } from '../stores/favorites';
import { shuffleArray, usePlayerStore } from '../stores/player';

function Songs({ favorites }: { favorites: boolean }) {
  const { t } = useTranslation();
  const [filter, setFilter] = useState('');
  const q = useDeferredValue(filter.trim().toLowerCase());
  const all = useSavedSongs();
  const liked = useLocalFavorites();
  const songs = favorites ? liked : all;
  const tracks = useMemo(
    () =>
      songs.filter(
        (track) =>
          !q ||
          track.title.toLowerCase().includes(q) ||
          track.user.username.toLowerCase().includes(q),
      ),
    [songs, q],
  );
  const continuation = favorites && !q ? armLikesContinuation : undefined;

  const play = (shuffle = false) => {
    if (!tracks.length) return;
    const queue = shuffle ? [...tracks] : tracks;
    if (shuffle) shuffleArray(queue);
    usePlayerStore.getState().play(queue[0], queue);
    continuation?.();
  };

  return (
    <section className="catalog-page space-y-5">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="catalog-title">
          {t(favorites ? 'sidebar.favouriteSongs' : 'sidebar.songs')}
        </h1>
        <LibrarySearch value={filter} onChange={setFilter} label={t('library.searchSongs')} />
      </header>
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          className="catalog-primary"
          disabled={!tracks.length}
          onClick={() => play()}
        >
          <Play size={14} fill="currentColor" />
          {t('track.play')}
        </button>
        <button
          type="button"
          className="catalog-action"
          disabled={!tracks.length}
          onClick={() => play(true)}
        >
          <Shuffle size={15} />
          {t('playlist.shuffle')}
        </button>
      </div>
      {tracks.length ? (
        <TracksTable tracks={tracks} onPlay={continuation} showLike={!favorites} />
      ) : (
        <p className="text-sm text-white/60">
          {t(q ? 'library.noMatches' : favorites ? 'library.noLikedTracks' : 'library.noSongs')}
        </p>
      )}
    </section>
  );
}

export function LibraryCollection() {
  const { section } = useParams<{ section: string }>();
  switch (section) {
    case 'artists':
      return <BrowseArtists />;
    case 'albums':
      return <BrowseAlbums />;
    case 'playlists':
      return <PlaylistsTab />;
    case 'likes':
      return <Songs key="likes" favorites />;
    case 'songs':
      return <Songs key="songs" favorites={false} />;
    default:
      return <Navigate to="/library/songs" replace />;
  }
}
