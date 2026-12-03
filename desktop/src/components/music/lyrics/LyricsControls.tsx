import * as Popover from '@radix-ui/react-popover';
import { useQueryClient } from '@tanstack/react-query';
import React from 'react';
import { useTranslation } from 'react-i18next';
import { useNavigate } from 'react-router-dom';
import { useShallow } from 'zustand/shallow';
import { handlePrev } from '../../../lib/audio';
import { purgeDislikedFromQueue, toggleDislike, useDislikeStatus } from '../../../lib/dislikes';
import {
  ExternalLink,
  Heart,
  ListPlus,
  MoreHorizontal,
  Pause,
  Play,
  repeat1Icon16,
  repeatIcon16,
  SkipBack,
  SkipForward,
  shuffleIcon16,
  ThumbsDown,
} from '../../../lib/icons';
import { isUrnLiked, optimisticToggleLike, useLiked } from '../../../lib/likes';
import { useLyricsStore } from '../../../stores/lyrics';
import { type Track, usePlayerStore } from '../../../stores/player';
import { AddToPlaylistDialog } from '../AddToPlaylistDialog';

const controlButton =
  'grid size-8 shrink-0 place-items-center rounded-md text-white/65 hover:text-white hover:bg-white/[0.08] aria-pressed:bg-white/10 aria-pressed:text-white transition-colors active:scale-95 cursor-pointer';

const FullscreenLikeButton = React.memo(({ track }: { track: Track }) => {
  const { t } = useTranslation();
  const liked = useLiked(track.urn);
  const qc = useQueryClient();

  const toggle = () => {
    optimisticToggleLike(qc, track, !liked);
  };

  return (
    <button
      type="button"
      onClick={toggle}
      aria-label={t('track.likes')}
      aria-pressed={liked}
      className={controlButton}
    >
      <Heart size={17} fill={liked ? 'currentColor' : 'none'} />
    </button>
  );
});

const FullscreenDislikeButton = React.memo(({ track }: { track: Track }) => {
  const { t } = useTranslation();
  const qc = useQueryClient();
  const disliked = useDislikeStatus(track.urn);

  const toggle = async () => {
    const nowDisliked = !disliked;
    if (nowDisliked && isUrnLiked(track.urn)) {
      optimisticToggleLike(qc, track, false);
    }
    if (nowDisliked) purgeDislikedFromQueue(track.urn);
    await toggleDislike(qc, track, nowDisliked);
  };

  return (
    <button
      type="button"
      onClick={toggle}
      title={disliked ? t('track.removeDislike') : t('track.dislike')}
      aria-pressed={disliked}
      className={controlButton}
    >
      <ThumbsDown size={17} fill={disliked ? 'currentColor' : 'none'} />
    </button>
  );
});

const FullscreenOpenTrackButton = React.memo(({ track }: { track: Track }) => {
  const { t } = useTranslation();
  const navigate = useNavigate();
  const closeLyrics = useLyricsStore((s) => s.close);
  return (
    <button
      type="button"
      onClick={() => {
        closeLyrics();
        navigate(`/track/${encodeURIComponent(track.urn)}`);
      }}
      title={t('track.openTrackPage')}
      className={controlButton}
    >
      <ExternalLink size={17} />
    </button>
  );
});

export const Controls = React.memo(({ track, children }: { track: Track; children?: React.ReactNode }) => {
  const { t } = useTranslation();
  const { isPlaying, next, repeat, shuffle, togglePlay, toggleRepeat, toggleShuffle } =
    usePlayerStore(
      useShallow((s) => ({
        isPlaying: s.isPlaying,
        next: s.next,
        repeat: s.repeat,
        shuffle: s.shuffle,
        togglePlay: s.togglePlay,
        toggleRepeat: s.toggleRepeat,
        toggleShuffle: s.toggleShuffle,
      })),
    );
  const liked = useLiked(track.urn);

  return (
    <div className="flex w-full items-center justify-between gap-2">
      <div className="flex items-center gap-1">
        <button
          type="button"
          aria-label={t('player.previous')}
          onClick={handlePrev}
          className={controlButton}
        >
          <SkipBack size={18} fill="currentColor" />
        </button>
        <button
          type="button"
          aria-label={isPlaying ? t('track.pause') : t('track.play')}
          onClick={togglePlay}
          className={`${controlButton} size-10 text-white`}
        >
          {isPlaying ? (
            <Pause size={23} fill="currentColor" strokeWidth={0} />
          ) : (
            <Play size={23} fill="currentColor" strokeWidth={0} />
          )}
        </button>
        <button
          type="button"
          aria-label={t('player.next')}
          onClick={next}
          className={controlButton}
        >
          <SkipForward size={18} fill="currentColor" />
        </button>
      </div>
      <Popover.Root>
        <Popover.Trigger asChild>
          <button type="button" aria-label={t('track.showMore')} className={controlButton}>
            <MoreHorizontal size={19} />
          </button>
        </Popover.Trigger>
        <Popover.Portal>
          <Popover.Content
            side="top"
            align="end"
            sideOffset={8}
            collisionPadding={12}
            className="liquid-pill z-[80] w-60 rounded-xl p-2 shadow-xl"
          >
            <div className="flex flex-wrap items-center justify-between">
              <button
                type="button"
                aria-label={t('player.shuffle')}
                aria-pressed={shuffle}
                onClick={toggleShuffle}
                className={controlButton}
              >
                {shuffleIcon16}
              </button>
              <button
                type="button"
                aria-label={t('player.repeat')}
                aria-pressed={repeat !== 'off'}
                onClick={toggleRepeat}
                className={controlButton}
              >
                {repeat === 'one' ? repeat1Icon16 : repeatIcon16}
              </button>
              <AddToPlaylistDialog tracks={[track]}>
                <button type="button" aria-label={t('playlist.addToPlaylist')} className={controlButton}>
                  <ListPlus size={17} />
                </button>
              </AddToPlaylistDialog>
              <FullscreenLikeButton track={track} />
              {!liked && <FullscreenDislikeButton track={track} />}
              <FullscreenOpenTrackButton track={track} />
            </div>
            {children}
          </Popover.Content>
        </Popover.Portal>
      </Popover.Root>
    </div>
  );
});
