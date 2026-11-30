import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Link, useNavigate } from 'react-router-dom';
import { useDebouncedValue } from '../discover/useDebouncedValue';
import { art } from '../../lib/formatters';
import { useSearchTracks } from '../../lib/hooks';
import { ListMusic, Play, Plus, Search, Shuffle, Trash2 } from '../../lib/icons';
import { useLocalFavorites } from '../../stores/favorites';
import { shuffleArray, type Track, usePlayerStore } from '../../stores/player';
import {
  deleteLocalPlaylist,
  editLocalPlaylistTracks,
  useLocalPlaylists,
  useLocalPlaylistsReady,
} from '../../stores/playlists';
import { TrackTitleArtist } from '../music/TrackTitleArtist';
import { Modal, ModalContent, ModalTitle, ModalTrigger } from '../ui/Modal';
import { SequenceList } from './SequenceList';

function PlaylistTrackPicker({ urn, tracks }: { urn: string; tracks: Track[] }) {
  const { t } = useTranslation();
  const [query, setQuery] = useState('');
  const search = useSearchTracks(useDebouncedValue(query.trim(), 240));
  const liked = useLocalFavorites();
  const choices = (query.trim() ? search.tracks : liked).slice(0, 20);
  const existing = new Set(tracks.map((track) => track.urn));

  return (
    <div className="catalog-panel space-y-3 p-4">
      <label className="catalog-search">
        <Search size={15} />
        <input
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          placeholder={t('library.searchSongs')}
        />
      </label>
      <div className="max-h-[45vh] space-y-1 overflow-y-auto">
        {choices.map((track) => (
          <div
            key={track.urn}
            className="flex items-center gap-3 rounded-lg px-2 py-1.5 hover:bg-white/5"
          >
            <TrackTitleArtist track={track} />
            <button
              type="button"
              className="catalog-action ml-auto shrink-0"
              disabled={existing.has(track.urn)}
              onClick={() => void editLocalPlaylistTracks(urn, (current) => [...current, track])}
            >
              {existing.has(track.urn) ? t('playlist.alreadyAdded') : t('playlist.addTrack')}
            </button>
          </div>
        ))}
        {choices.length === 0 && (
          <p className="p-2 text-sm text-white/60" role="status">
            {query.trim()
              ? search.isLoading
                ? t('catalog.loading')
                : t('library.noMatches')
              : t('library.noLikedTracks')}
          </p>
        )}
      </div>
    </div>
  );
}

export function LocalPlaylistPage({ urn }: { urn: string }) {
  const { t } = useTranslation();
  const navigate = useNavigate();
  const playlist = useLocalPlaylists((state) => state.playlists.find((item) => item.urn === urn));
  const hydrated = useLocalPlaylistsReady();
  const [picking, setPicking] = useState(false);
  const [deleting, setDeleting] = useState(false);

  if (!playlist) {
    return hydrated ? (
      <div className="catalog-page space-y-4">
        <p className="text-sm text-white/65">{t('playlist.noPlaylists')}</p>
        <Link className="catalog-action" to="/library/playlists">
          {t('sidebar.allPlaylists')}
        </Link>
      </div>
    ) : null;
  }

  const { tracks, title } = playlist;
  const cover = art(tracks.find((track) => track.artwork_url)?.artwork_url);
  const play = (shuffle = false) => {
    const queue = shuffle ? [...tracks] : tracks;
    if (shuffle) shuffleArray(queue);
    if (queue.length) usePlayerStore.getState().play(queue[0], queue);
  };

  return (
    <div className="catalog-page space-y-5">
      <header className="catalog-panel flex flex-wrap items-center gap-5 p-5">
        <div className="grid size-24 shrink-0 place-items-center overflow-hidden rounded-lg bg-white/5 sm:size-32">
          {cover ? (
            <img src={cover} alt="" className="size-full object-cover" />
          ) : (
            <ListMusic size={32} className="text-white/45" />
          )}
        </div>
        <div className="min-w-0 flex-1 space-y-3">
          <div>
            <h1 className="catalog-title break-words">{title}</h1>
            <p className="mt-1 text-sm text-white/60 tabular-nums">
              {t('playlist.tracks', { count: tracks.length })}
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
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
            <button
              type="button"
              className="catalog-action"
              aria-expanded={picking}
              onClick={() => setPicking(!picking)}
            >
              <Plus size={16} />
              {t('playlist.addTracks')}
            </button>
            <Modal open={deleting} onOpenChange={setDeleting}>
              <ModalTrigger asChild>
                <button
                  type="button"
                  className="catalog-action"
                  aria-label={t('playlist.delete')}
                  title={t('playlist.delete')}
                >
                  <Trash2 size={15} />
                </button>
              </ModalTrigger>
              <ModalContent size="sm" className="space-y-4 p-5">
                <ModalTitle>{t('playlist.delete')}</ModalTitle>
                <p className="text-sm text-white/70">{t('playlist.deleteConfirm', { title })}</p>
                <div className="flex justify-end gap-2">
                  <button
                    type="button"
                    className="catalog-action"
                    onClick={() => setDeleting(false)}
                  >
                    {t('common.back')}
                  </button>
                  <button
                    type="button"
                    className="catalog-primary"
                    onClick={async () => {
                      await deleteLocalPlaylist(urn);
                      navigate('/library/playlists', { replace: true });
                    }}
                  >
                    {t('playlist.delete')}
                  </button>
                </div>
              </ModalContent>
            </Modal>
          </div>
        </div>
      </header>

      {picking && <PlaylistTrackPicker urn={urn} tracks={tracks} />}

      <SequenceList
        tracks={tracks}
        isOwner
        onDragEnd={({ active, over }) => {
          if (!over || active.id === over.id) return;
          void editLocalPlaylistTracks(urn, (current) => {
            const from = current.findIndex((track) => track.urn === active.id);
            const to = current.findIndex((track) => track.urn === over.id);
            if (from < 0 || to < 0) return current;
            const next = [...current];
            const [moved] = next.splice(from, 1);
            next.splice(to, 0, moved);
            return next;
          });
        }}
        onRemove={(trackUrn) =>
          void editLocalPlaylistTracks(urn, (current) =>
            current.filter((track) => track.urn !== trackUrn),
          )
        }
        sentinelRef={null}
        hasNextPage={false}
        isFetchingNextPage={false}
      />
    </div>
  );
}
