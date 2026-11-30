import React from 'react';
import { useTranslation } from 'react-i18next';
import { Music, pauseBlack22, playBlack22 } from '../../lib/icons';

export const TrackCover = React.memo(function TrackCover({
  coverUrl,
  isPlaying,
  onToggle,
}: {
  coverUrl?: string;
  isPlaying: boolean;
  onToggle: () => void;
}) {
  const { t } = useTranslation();
  return (
    <button
      type="button"
      onClick={onToggle}
      aria-label={isPlaying ? t('track.pause') : t('track.play')}
      className="group/cover relative grid aspect-square w-[clamp(144px,17vw,210px)] shrink-0 place-items-center overflow-hidden rounded-xl bg-white/[0.05] ring-1 ring-white/10 cursor-pointer transition-transform active:scale-[0.98] motion-reduce:transition-none"
    >
      {coverUrl ? (
        <img src={coverUrl} alt="" decoding="async" className="size-full object-cover" />
      ) : (
        <Music size={36} className="text-white/45" />
      )}
      <span className="absolute inset-0 grid place-items-center bg-black/45 opacity-0 transition-opacity group-hover/cover:opacity-100 group-focus-visible/cover:opacity-100 motion-reduce:transition-none">
        <span className="grid size-12 place-items-center rounded-full bg-[#f3f3f3]">
          {isPlaying ? pauseBlack22 : playBlack22}
        </span>
      </span>
    </button>
  );
});
