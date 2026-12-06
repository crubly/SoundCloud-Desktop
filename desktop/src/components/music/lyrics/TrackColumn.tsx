import React, { useEffect, useState } from 'react';
import { createPortal } from 'react-dom';
import { useTranslation } from 'react-i18next';
import { art } from '../../../lib/formatters';
import { Eye, MicVocal, X } from '../../../lib/icons';
import { useArtistDisplay, useArtistLinkItems, useDisplayTitle } from '../../../lib/track-display';
import type { Track } from '../../../stores/player';
import {
  ControlVolumeBtn,
  PlaybackRateSlider,
  ProgressSlider,
  ProgressTime,
  VolumeLabel,
  VolumeSlider,
} from '../../layout/NowPlayingBar';
import { ArtistNameLinks } from '../ArtistNameLinks';
import { Controls } from './LyricsControls';

const ArtworkViewModal = React.memo(
  ({
    src,
    title,
    subtitle,
    onClose,
  }: {
    src: string;
    title: string;
    subtitle: string;
    onClose: () => void;
  }) => {
    const { t } = useTranslation();
    useEffect(() => {
      const onKey = (e: KeyboardEvent) => {
        if (e.key === 'Escape') {
          e.stopPropagation();
          onClose();
        }
      };
      window.addEventListener('keydown', onKey, true);
      return () => window.removeEventListener('keydown', onKey, true);
    }, [onClose]);

    if (typeof document === 'undefined') return null;

    return createPortal(
      <div className="fixed inset-0 z-[220] flex items-center justify-center bg-black/95 p-8 sm:p-12">
        <div className="absolute inset-0 cursor-pointer" onClick={onClose} />
        <button
          type="button"
          onClick={onClose}
          aria-label={t('common.close')}
          className="absolute right-6 top-6 z-10 flex h-11 w-11 items-center justify-center rounded-lg bg-[#232327] text-white transition-colors hover:bg-white/20 active:scale-95 cursor-pointer"
        >
          <X size={20} />
        </button>
        <div
          className="relative z-10 aspect-square w-[min(calc(100vw-4rem),calc(100vh-4rem))] max-w-full max-h-full sm:w-[min(calc(100vw-6rem),calc(100vh-6rem))]"
          onClick={(e) => e.stopPropagation()}
        >
          <div className="h-full w-full overflow-hidden rounded-xl border border-white/10 bg-[#151517]">
            <img
              src={src}
              alt={title}
              loading="eager"
              decoding="async"
              className="h-full w-full motion-safe:animate-zoom-in rounded-xl object-cover"
            />
          </div>
        </div>
        <div className="pointer-events-none absolute bottom-8 left-1/2 z-10 w-[min(560px,calc(100vw-3rem))] -translate-x-1/2 px-3">
          <div className="mx-auto flex w-fit max-w-full flex-col items-center gap-0.5 rounded-lg bg-[#151517] px-4 py-2.5 text-center">
            <p className="max-w-[min(480px,calc(100vw-6rem))] truncate text-lg font-bold text-white/95">
              {title}
            </p>
            <p className="max-w-[min(440px,calc(100vw-6rem))] truncate text-sm text-white/50">
              {subtitle}
            </p>
          </div>
        </div>
      </div>,
      document.body,
    );
  },
);

export const TrackColumn = React.memo(
  ({
    track,
    layout = 'stack',
    hideTuning = false,
  }: {
    track: Track;
    layout?: 'stack' | 'side';
    hideTuning?: boolean;
  }) => {
    const { t } = useTranslation();
    const artwork500 = art(track.artwork_url, 't500x500');
    const artistDisplay = useArtistDisplay(track);
    const artistLinks = useArtistLinkItems(track);
    const displayTitle = useDisplayTitle(track);
    const [showFullArt, setShowFullArt] = useState<string | null>(null);

    const artworkBlock = (
      <div
        className="relative grid aspect-square w-full place-items-center overflow-hidden rounded-xl bg-black/20 shadow-[0_12px_42px_rgba(0,0,0,0.22)]"
      >
        {artwork500 ? (
          <button
            type="button"
            onClick={() => setShowFullArt(track.urn)}
            aria-label={t('track.viewArtwork')}
            className="group/art relative size-full cursor-pointer"
          >
            <img
              key={artwork500}
              src={artwork500}
              alt=""
              decoding="async"
              className="size-full object-cover artwork-blur-swap"
            />
            <span className="absolute inset-0 grid place-items-center bg-black/45 opacity-0 transition-opacity duration-300 ease-[var(--ease-apple)] group-hover/art:opacity-100 group-focus-visible/art:opacity-100 motion-reduce:transition-none">
              <Eye size={24} className="text-white" />
            </span>
          </button>
        ) : (
          <MicVocal size={40} className="text-white/35" />
        )}

        {showFullArt === track.urn && artwork500 && (
          <ArtworkViewModal
            src={artwork500}
            title={displayTitle}
            subtitle={artistDisplay.primary}
            onClose={() => setShowFullArt(null)}
          />
        )}
      </div>
    );

    const infoBlock = (
      <>
        <div key={track.urn} className="lyrics-content-enter min-w-0 space-y-0.5">
          <div className="flex min-w-0 items-center gap-2">
            <p className="text-lg font-semibold text-white/95 truncate">{displayTitle}</p>
            {track.access === 'preview' && (
              <span className="shrink-0 text-[9px] font-semibold uppercase tracking-wide bg-amber-500/20 text-amber-400/90 px-1.5 py-px rounded">
                {t('track.previewOnly')}
              </span>
            )}
          </div>
          <p className="text-sm text-white/60 truncate">
            <ArtistNameLinks
              items={artistLinks}
              linkClassName="cursor-pointer transition-colors hover:text-white"
            />
          </p>
        </div>

        <div>
          <ProgressSlider />
          <div className="mt-1 flex">
            <ProgressTime />
          </div>
        </div>

        <Controls track={track}>
          {!hideTuning && (
            <div className="mt-2 flex flex-col gap-2 border-t border-white/10 px-2 pt-2">
              <div className="flex items-center gap-2">
                <ControlVolumeBtn size="sm" />
                <VolumeSlider className="flex-1" />
                <VolumeLabel />
              </div>
              <PlaybackRateSlider />
            </div>
          )}
        </Controls>
      </>
    );

    if (layout === 'side') {
      return (
        <div className="flex h-full min-h-0 w-full flex-row items-center justify-center gap-[clamp(16px,4vw,48px)] overflow-y-auto overscroll-contain scrollbar-hide px-4 py-5">
          <div className="w-[min(44vw,60vh)] max-w-[620px] shrink-0">{artworkBlock}</div>
          <div className="flex w-full max-w-[360px] min-w-0 flex-col gap-3">
            {infoBlock}
          </div>
        </div>
      );
    }

    return (
      <div className="flex h-full min-h-0 justify-center overflow-y-auto overscroll-contain scrollbar-hide">
        <div className="my-auto flex w-full max-w-[clamp(132px,53vh,460px)] min-w-0 flex-col gap-[clamp(8px,1.6vh,18px)] px-1 py-4">
          {artworkBlock}
          {infoBlock}
        </div>
      </div>
    );
  },
);
