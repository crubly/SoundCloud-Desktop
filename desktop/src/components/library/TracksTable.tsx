import { memo } from 'react';
import { useTranslation } from 'react-i18next';
import type { Track } from '../../stores/player';
import { VirtualList } from '../ui/VirtualList';
import { LibraryTrackRow } from './LibraryTrackRow';

export const TracksTable = memo(function TracksTable({
  tracks,
  onPlay,
}: {
  tracks: Track[];
  onPlay?: () => void;
}) {
  const { t } = useTranslation();
  return (
    <div className="@container">
      <div className="library-track-columns liquid-table-header gap-3 !px-2">
        <div />
        <div>{t('table.song')}</div>
        <div className="library-artist-column liquid-table-header-col">{t('table.artist')}</div>
        <div className="library-album-column liquid-table-header-col">{t('table.album')}</div>
        <div className="text-right">{t('table.time')}</div>
      </div>
      <VirtualList
        items={tracks}
        rowHeight={58}
        overscan={8}
        disabled={tracks.length < 40}
        getItemKey={(track) => track.urn}
        renderItem={(track, index) => (
          <LibraryTrackRow track={track} index={index} queue={tracks} onPlay={onPlay} />
        )}
      />
    </div>
  );
});
