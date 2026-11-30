import React, { useCallback, useMemo } from 'react';
import { useTranslation } from 'react-i18next';
import { AudioLines, Compass, Disc3, Headphones, playBlack14 } from '../../../lib/icons';
import { usePlayerStore } from '../../../stores/player';
import { useSettingsStore } from '../../../stores/settings';
import {
  type ClusterId,
  ClusterRow,
  ClusterSkeletonState,
  NeighborsRow,
  useClusterWave,
} from '../cluster';
import { useInfiniteWave } from './use-infinite-wave';

interface Props {
  trackUrn: string;
}

const CLUSTER_ORDER: ClusterId[] = [
  'wave',
  'same_artist',
  'same_vibe',
  'featured_with',
  'fans_also',
];

const CLUSTER_ICON: Partial<Record<ClusterId, React.ReactNode>> = {
  wave: <AudioLines size={14} />,
  same_artist: <Disc3 size={14} />,
  same_vibe: <AudioLines size={14} />,
  featured_with: <Compass size={14} />,
  fans_also: <Headphones size={14} />,
};

export const SoundWaveSimilarBlock = React.memo(function SoundWaveSimilarBlock({
  trackUrn,
}: Props) {
  const { t } = useTranslation();
  const trackId = useMemo(() => trackUrn.split(':').pop() ?? '', [trackUrn]);
  const hideListened = useSettingsStore((s) => s.soundwaveHideListened);

  const { data, isLoading } = useClusterWave({
    queryKey: ['cluster-wave', 'similar', trackId, hideListened],
    url: trackId
      ? `/recommendations/similar/${encodeURIComponent(trackId)}?hide_listened=${hideListened ? '1' : '0'}`
      : null,
  });

  const clusters = useMemo(() => data?.clusters ?? [], [data]);
  const allTracks = useMemo(() => data?.allTracks ?? [], [data]);

  const orderedClusters = useMemo(() => {
    const byId = new Map(clusters.map((c) => [c.id, c]));
    return CLUSTER_ORDER.map((id) => byId.get(id)).filter((c): c is NonNullable<typeof c> => !!c);
  }, [clusters]);

  const waveCluster = useMemo(
    () => orderedClusters.find((c) => c.id === 'wave') ?? null,
    [orderedClusters],
  );

  useInfiniteWave({
    enabled: !!trackId,
    seedKind: 'track',
    seedId: trackId,
    initialTracks: waveCluster?.tracks ?? [],
    initialCursor: null,
    hideListened,
  });

  const handlePlay = useCallback(() => {
    if (allTracks.length === 0) return;
    usePlayerStore.getState().play(allTracks[0], allTracks);
  }, [allTracks]);

  const showEmpty = !isLoading && orderedClusters.length === 0;
  const canPlay = allTracks.length > 0;

  return (
    <section className="space-y-5 rounded-xl border border-white/[0.07] bg-[#151517] p-5 sm:p-6">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="text-base font-semibold text-white/90">{t('soundwave.similar.title')}</h2>
        {canPlay && (
          <button
            type="button"
            onClick={handlePlay}
            className="flex h-9 items-center gap-2 rounded-md bg-[#f3f3f3] px-3 text-xs font-semibold text-[#111111] transition-colors hover:bg-white active:scale-[0.98] cursor-pointer"
          >
            {playBlack14}
            {t('soundwave.similar.playAll')}
          </button>
        )}
      </header>

      {isLoading ? (
        <ClusterSkeletonState rows={2} itemsPerRow={6} />
      ) : showEmpty ? (
        <p className="text-sm text-white/60">{t('soundwave.similar.emptyDesc')}</p>
      ) : (
        <div className="flex flex-col gap-6">
          {orderedClusters.map((c, idx) =>
            c.id === 'featured_with' && c.neighbors ? (
              <NeighborsRow
                key={c.id}
                title={t(`soundwave.similar.cluster.${c.id}`)}
                description={t(`soundwave.similar.cluster.${c.id}Desc`)}
                icon={CLUSTER_ICON[c.id]}
                index={idx}
                cluster={c}
                queue={c.tracks}
              />
            ) : (
              <ClusterRow
                key={c.id}
                clusterId={c.id}
                title={t(`soundwave.similar.cluster.${c.id}`)}
                description={t(`soundwave.similar.cluster.${c.id}Desc`)}
                icon={CLUSTER_ICON[c.id]}
                index={idx}
                tracks={c.tracks}
                queue={c.tracks}
              />
            ),
          )}
        </div>
      )}
    </section>
  );
});
