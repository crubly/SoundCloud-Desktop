import { useQuery } from '@tanstack/react-query';
import { useDeferredValue, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Link, useNavigate } from 'react-router-dom';
import { api } from '../../lib/api';
import { art } from '../../lib/formatters';
import { ListMusic, Plus } from '../../lib/icons';
import { useAuthStore } from '../../stores/auth';
import { useLocalPlaylists } from '../../stores/playlists';
import { useSettingsStore } from '../../stores/settings';
import { CreatePlaylistDialog } from '../music/CreatePlaylistDialog';
import { LibrarySearch } from './LibrarySearch';

interface RemotePlaylist {
  urn: string;
  title: string;
  artwork_url?: string | null;
  track_count?: number;
  tracks?: Array<{ artwork_url?: string | null }>;
}

export function PlaylistsTab() {
  const { t } = useTranslation();
  const navigate = useNavigate();
  const [filter, setFilter] = useState('');
  const q = useDeferredValue(filter.trim().toLowerCase());
  const isAuthenticated = useAuthStore((s) => s.isAuthenticated);
  const local = useLocalPlaylists((state) => state.playlists);
  const saved = useSettingsStore((state) => state.pinnedPlaylists);

  const { data: remoteData } = useQuery({
    queryKey: ['me', 'playlists'],
    queryFn: () => api<{ collection: RemotePlaylist[] }>('/me/playlists?page=1&page_size=100'),
    enabled: isAuthenticated,
  });

  const { data: likedPlaylistsData } = useQuery({
    queryKey: ['me', 'likes', 'playlists'],
    queryFn: () => api<{ collection: RemotePlaylist[] }>('/me/likes/playlists?page=1&page_size=100'),
    enabled: isAuthenticated,
  });

  const seen = new Set<string>();
  const merged = [
    ...(remoteData?.collection ?? []).map((p) => ({
      urn: p.urn,
      title: p.title,
      artworkUrl: p.artwork_url ?? p.tracks?.find((t) => t.artwork_url)?.artwork_url ?? undefined,
      trackCount: p.track_count ?? p.tracks?.length,
    })),
    ...(likedPlaylistsData?.collection ?? []).map((p) => ({
      urn: p.urn,
      title: p.title,
      artworkUrl: p.artwork_url ?? p.tracks?.find((t) => t.artwork_url)?.artwork_url ?? undefined,
      trackCount: p.track_count ?? p.tracks?.length,
    })),
    ...local.map(({ urn, title, tracks }) => ({
      urn,
      title,
      artworkUrl: tracks.find((track) => track.artwork_url)?.artwork_url,
      trackCount: tracks.length,
    })),
    ...saved.map((item) => ({ ...item, trackCount: undefined })),
  ].filter((item) => {
    if (!item.urn || seen.has(item.urn)) return false;
    seen.add(item.urn);
    return item.title.toLowerCase().includes(q);
  });

  return (
    <section className="catalog-page space-y-5">
      <header className="flex flex-wrap items-center gap-3">
        <h1 className="catalog-title flex-1">{t('sidebar.allPlaylists')}</h1>
        <LibrarySearch value={filter} onChange={setFilter} label={t('library.filter')} />
        <CreatePlaylistDialog onCreated={(urn) => navigate(`/playlist/${encodeURIComponent(urn)}`)}>
          <button type="button" className="catalog-primary">
            <Plus size={16} />
            {t('playlist.newPlaylist')}
          </button>
        </CreatePlaylistDialog>
      </header>
      <div className="grid grid-cols-[repeat(auto-fit,minmax(min(100%,210px),1fr))] gap-3">
        {merged.map(({ urn, title, artworkUrl, trackCount }) => {
          const cover = art(artworkUrl, 't200x200');
          return (
            <Link
              key={urn}
              to={`/playlist/${encodeURIComponent(urn)}`}
              className="catalog-panel flex min-w-0 items-center gap-3 p-3 hover:bg-[#1f1f22]"
            >
              <span className="grid size-12 shrink-0 place-items-center overflow-hidden rounded-md bg-white/[0.05] text-white/55">
                {cover ? (
                  <img src={cover} alt="" className="size-full object-cover" />
                ) : (
                  <ListMusic size={20} />
                )}
              </span>
              <span className="min-w-0">
                <span className="block truncate text-sm font-semibold text-white/90">{title}</span>
                {trackCount !== undefined && (
                  <span className="text-xs text-white/60 tabular-nums">
                    {t('playlist.tracks', { count: trackCount })}
                  </span>
                )}
              </span>
            </Link>
          );
        })}
      </div>
      {!merged.length && (
        <p className="text-sm text-white/60">
          {t(q ? 'library.noMatches' : 'library.noPlaylists')}
        </p>
      )}
    </section>
  );
}
