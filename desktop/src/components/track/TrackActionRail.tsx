import React from 'react';
import { useTranslation } from 'react-i18next';
import { ListPlus, MicVocal } from '../../lib/icons';
import { useLyricsStore } from '../../stores/lyrics';
import { type Track, usePlayerStore } from '../../stores/player';
import { AddToPlaylistDialog } from '../music/AddToPlaylistDialog';
import { SharingToggle } from '../music/SharingToggle';
import { CopyIconAction, DownloadButton, LikeBtn, PlayPill } from './actions';

export const TrackActionRail = React.memo(function TrackActionRail({
  track,
  isPlaying,
  isOwner,
  onPlay,
}: {
  track: Track;
  isPlaying: boolean;
  isOwner: boolean;
  onPlay: () => void;
}) {
  const { t } = useTranslation();
  const openLyrics = useLyricsStore((s) => s.openPanel);

  return (
    <div className="flex flex-wrap items-center justify-center gap-2 @min-[450px]:justify-start">
      <PlayPill isPlaying={isPlaying} onClick={onPlay} />
      <LikeBtn trackUrn={track.urn} count={track.favoritings_count ?? track.likes_count} />
      <button
        type="button"
        onClick={() => {
          if (usePlayerStore.getState().currentTrack?.urn !== track.urn) onPlay();
          openLyrics({ tab: 'lyrics', rightPanelOpen: true });
        }}
        className="inline-flex h-10 items-center gap-2 rounded-lg border border-white/10 px-3 text-sm font-medium text-white/85 transition-colors hover:bg-white/[0.08] active:scale-[0.98] cursor-pointer"
      >
        <MicVocal size={16} />
        {t('track.lyrics')}
      </button>
      <div className="flex items-center gap-0.5">
        <AddToPlaylistDialog tracks={[track]}>
          <button
            type="button"
            title={t('playlist.addToPlaylist')}
            aria-label={t('playlist.addToPlaylist')}
            className="inline-flex items-center justify-center size-10 rounded-lg text-white/65 hover:text-white hover:bg-white/[0.08] transition-colors active:scale-95 cursor-pointer"
          >
            <ListPlus size={16} />
          </button>
        </AddToPlaylistDialog>
        <CopyIconAction url={track.permalink_url} />
        <DownloadButton track={track} />
        {isOwner && <SharingToggle kind="track" urn={track.urn} sharing={track.sharing} />}
      </div>
    </div>
  );
});
