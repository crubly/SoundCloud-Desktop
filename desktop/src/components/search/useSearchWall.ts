import { useMemo } from 'react';
import { useNavigate } from 'react-router-dom';
import { art } from '../../lib/formatters';
import { useSearchPlaylists, useSearchTracks, useSearchUsers } from '../../lib/hooks';
import { useSmartWave, useWaveBoard } from '../../lib/soundwave';
import type { Track } from '../../stores/player';
import type { SearchSource } from '../../stores/searchPrefs';
import { useSettingsStore } from '../../stores/settings';
import type { EntityItem } from './EntityStrip';
import { isHeroPos, type WallItem } from './utils';

export interface DiveSeed {
  urn: string;
  title: string;
}

export interface SearchWallResult {
  items: WallItem[];
  entities: EntityItem[];
  atmosphere: { tint: string[]; energy: number };
  isLoading: boolean;
  preparing: boolean;
  hasMore: boolean;
  isFetchingMore: boolean;
  entitiesLoading: boolean;
  loadMore: () => void;
}

const MIN_LEN = 2;

function toTiles(tracks: Track[], kind: WallItem['kind']): WallItem[] {
  return tracks.filter((t) => t?.urn).map((track, i) => ({ track, kind, hero: isHeroPos(i) }));
}

export function useSearchWall(
  query: string,
  source: SearchSource,
  dive: DiveSeed | null,
): SearchWallResult {
  const navigate = useNavigate();
  const trimmed = query.trim();
  const hasQuery = trimmed.length >= MIN_LEN;
  const landing = !hasQuery && !dive;
  const scMode = hasQuery && source !== 'yt' && !dive;

  const hideListened = useSettingsStore((s) => s.soundwaveHideListened);
  const wave = useWaveBoard({ enabled: landing, hideListened });

  const scQ = scMode ? trimmed : '';
  const scTracks = useSearchTracks(scQ);
  const scPlaylists = useSearchPlaylists(scQ);
  const scUsers = useSearchUsers(scQ);

  const diveSeedId = dive?.urn ? (dive.urn.split(':').pop() ?? dive.urn) : undefined;
  const diveWave = useSmartWave({
    seedKind: 'track',
    seedId: diveSeedId,
    enabled: !!dive,
    limit: 32,
    hideListened,
  });

  const items = useMemo<WallItem[]>(() => {
    if (dive) return toTiles(diveWave.data?.tracks ?? [], 'vibe');
    if (landing) return toTiles(wave.tracks, 'wave');
    if (scMode) return toTiles(scTracks.items, 'lexical');
    return [];
  }, [dive, diveWave.data?.tracks, landing, wave.tracks, scMode, scTracks.items]);

  const entities = useMemo<EntityItem[]>(() => {
    const out: EntityItem[] = [];
    if (scMode) {
      for (const p of scPlaylists.items.slice(0, 6)) {
        out.push({
          key: `scp-${p.urn}`,
          label: p.title,
          sub: p.user?.username,
          image: art(p.artwork_url, 't120x120'),
          round: false,
          onClick: () => navigate(`/playlist/${encodeURIComponent(p.urn)}`),
        });
      }
      for (const u of scUsers.items.slice(0, 6)) {
        out.push({
          key: `scu-${u.urn}`,
          label: u.username,
          image: art(u.avatar_url, 't120x120'),
          round: true,
          onClick: () => navigate(`/user/${encodeURIComponent(u.urn)}`),
        });
      }
    }
    return out;
  }, [scMode, scPlaylists.items, scUsers.items, navigate]);

  const atmosphere = useMemo(() => ({ tint: [] as string[], energy: 0.5 }), []);

  if (dive) {
    return {
      items,
      entities,
      atmosphere,
      preparing: false,
      isLoading: diveWave.isLoading,
      hasMore: false,
      isFetchingMore: false,
      entitiesLoading: false,
      loadMore: () => {},
    };
  }
  if (landing) {
    return {
      items,
      entities,
      atmosphere,
      preparing: false,
      isLoading: wave.isLoading,
      hasMore: wave.hasNextPage,
      isFetchingMore: wave.isFetchingNextPage,
      entitiesLoading: false,
      loadMore: () => void wave.fetchNextPage(),
    };
  }
  return {
    items,
    entities,
    atmosphere,
    preparing: false,
    isLoading: scTracks.isLoading && items.length === 0,
    hasMore: scTracks.hasNextPage,
    isFetchingMore: scTracks.isFetchingNextPage,
    entitiesLoading: (scPlaylists.isLoading || scUsers.isLoading) && entities.length === 0,
    loadMore: () => scTracks.fetchNextPage(),
  };
}
