import { useQuery } from '@tanstack/react-query';
import { useMemo } from 'react';
import { useLocalFavorites } from '../stores/favorites';
import { useDislikedUrns } from './dislikes';
import type { Track } from '../stores/player';
import { useLocalPlaylists } from '../stores/playlists';
import { api } from './api';
import { dedupeByUrn, type PagedResponse } from './hooks';

export const catalogGenres = [
  { id: 'all-music', key: 'catalog.allMusic', query: 'music' },
  { id: 'hiphoprap', key: 'catalog.hipHop', query: 'hip hop' },
  { id: 'electronic', key: 'catalog.electronic', query: 'electronic' },
  { id: 'house', key: 'catalog.house', query: 'house' },
  { id: 'pop', key: 'catalog.pop', query: 'pop' },
  { id: 'alternativerock', key: 'catalog.alternative', query: 'alternative rock' },
] as const;

export type CatalogGenre = (typeof catalogGenres)[number];

export async function fetchCatalogTracks(genre: CatalogGenre, recent = false): Promise<Track[]> {
  const search = new URLSearchParams({ q: genre.query, limit: '50' });
  if (recent) {
    search.set('recent', '1');
    const fresh = await api<PagedResponse<Track>>(`/tracks?${search}`, {
      silentStatuses: [404, 502],
    }).catch(() => null);
    if (fresh?.collection.length) return dedupeByUrn(fresh.collection);
    search.delete('recent');
  }

  const chart = await api<PagedResponse<Track>>(`/charts?genre=${genre.id}&limit=50`, {
    silentStatuses: [404, 502],
  }).catch(() => null);
  if (chart?.collection.length) return dedupeByUrn(chart.collection);

  const fallback = await api<PagedResponse<Track>>(`/tracks?${search}`);
  return dedupeByUrn(fallback.collection);
}

export function useCatalogTracks(genre: CatalogGenre, recent = false, enabled = true) {
  const disliked = useDislikedUrns();
  const query = useQuery({
    queryKey: ['catalog', genre.id, recent],
    queryFn: () => fetchCatalogTracks(genre, recent),
    staleTime: 5 * 60_000,
    enabled,
    retry: false,
  });

  const tracks = useMemo(
    () => (query.data ?? []).filter((track) => track.access !== 'blocked' && !disliked[track.urn]),
    [query.data, disliked],
  );
  return { ...query, tracks };
}

export function useSavedSongs(): Track[] {
  const favorites = useLocalFavorites();
  const playlists = useLocalPlaylists((state) => state.playlists);
  return useMemo(
    () => dedupeByUrn([...favorites, ...playlists.flatMap((playlist) => playlist.tracks)]),
    [favorites, playlists],
  );
}
