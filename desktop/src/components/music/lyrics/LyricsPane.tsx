import { useQuery } from '@tanstack/react-query';
import React, { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { invoke } from '@tauri-apps/api/core';
import { Loader2, Search } from '../../../lib/icons';
import { getLyricsForTrack, searchLyricsManual } from '../../../lib/lyrics';
import { getTrackDisplay } from '../../../lib/track-display';
import type { Track } from '../../../stores/player';
import { LyricsSourceBadge, PlainLyrics, SyncedLyrics } from './SyncedLyrics';

const ManualSearchPanel = React.memo(
  ({
    initialArtist,
    initialTitle,
    onCancel,
    onSubmit,
  }: {
    initialArtist: string;
    initialTitle: string;
    onCancel: () => void;
    onSubmit: (artist: string, title: string) => void;
  }) => {
    const { t } = useTranslation();
    const [artist, setArtist] = useState(initialArtist);
    const [title, setTitle] = useState(initialTitle);

    return (
      <div className="min-h-0 flex-1 overflow-y-auto px-4 py-6">
        <form
          onSubmit={(event) => {
            event.preventDefault();
            if (artist.trim() && title.trim()) onSubmit(artist.trim(), title.trim());
          }}
          className="mx-auto flex max-w-[360px] flex-col gap-4 rounded-xl border border-white/[0.07] bg-[#151517] p-4"
        >
          <h3 className="text-base font-semibold text-white/95">{t('track.manualSearch')}</h3>
          <label className="flex flex-col gap-1.5 text-xs text-white/65">
            {t('table.artist')}
            <input
              value={artist}
              onChange={(e) => setArtist(e.target.value)}
              className="h-10 rounded-lg border border-white/10 bg-[#09090a] px-3 text-sm text-white"
            />
          </label>
          <label className="flex flex-col gap-1.5 text-xs text-white/65">
            {t('table.song')}
            <input
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              className="h-10 rounded-lg border border-white/10 bg-[#09090a] px-3 text-sm text-white"
            />
          </label>
          <div className="flex flex-wrap justify-end gap-2">
            <button
              type="button"
              onClick={onCancel}
              className="h-9 rounded-md px-3 text-sm text-white/70 hover:bg-white/10 hover:text-white transition-colors active:scale-95 cursor-pointer"
            >
              {t('common.back')}
            </button>
            <button
              type="submit"
              disabled={!artist.trim() || !title.trim()}
              className="h-9 rounded-md bg-[#f3f3f3] px-4 text-sm font-semibold text-[#111111] active:scale-[0.98] cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed"
            >
              {t('track.search')}
            </button>
          </div>
        </form>
      </div>
    );
  },
);

export const LyricsPane = React.memo(({ track }: { track: Track }) => {
  const { t } = useTranslation();
  const [isEditing, setIsEditing] = useState(false);
  const [manualQuery, setManualQuery] = useState<{ artist: string; title: string } | null>(null);

  // biome-ignore lint/correctness/useExhaustiveDependencies: reset only on track switch
  useEffect(() => {
    setManualQuery(null);
    setIsEditing(false);
    void invoke('audio_clear_lyrics_timeline').catch(() => {});
  }, [track.urn]);

  const { data: lyrics, isLoading } = useQuery({
    queryKey: manualQuery
      ? ['lyrics', 'search', track.urn, manualQuery.artist, manualQuery.title, track.duration]
      : ['lyrics', 'track', track.urn],
    queryFn: () =>
      manualQuery
        ? searchLyricsManual(manualQuery.artist, manualQuery.title, track.duration, track.urn)
        : getLyricsForTrack(track),
    staleTime: Number.POSITIVE_INFINITY,
    retry: 1,
  });

  const startSearch = () => setIsEditing(true);

  if (isEditing) {
    const display = getTrackDisplay(track);
    const initialArtist = manualQuery?.artist || display.artistLine || track.user.username;
    const initialTitle = manualQuery?.title || display.title;
    return (
      <ManualSearchPanel
        initialArtist={initialArtist}
        initialTitle={initialTitle}
        onCancel={() => setIsEditing(false)}
        onSubmit={(artist, title) => {
          setManualQuery({ artist, title });
          setIsEditing(false);
        }}
      />
    );
  }

  if (isLoading) {
    return (
      <div className="flex flex-1 flex-col items-center justify-center gap-3 px-4 text-center">
        <Loader2 size={24} className="animate-spin text-white/55 motion-reduce:animate-none" />
        <p className="text-sm text-white/65">{t('track.lyricsLoading')}</p>
      </div>
    );
  }

  if (lyrics?.synced && lyrics.synced.length > 0) {
    return (
      <>
        <LyricsSourceBadge source={lyrics.source} onSearch={startSearch} />
        <SyncedLyrics key={track.urn} lines={lyrics.synced} />
      </>
    );
  }

  if (lyrics?.plain) {
    return (
      <>
        <LyricsSourceBadge source={lyrics.source} onSearch={startSearch} />
        <PlainLyrics text={lyrics.plain} />
      </>
    );
  }

  return (
    <div className="flex flex-1 flex-col items-center justify-center gap-3 px-4 text-center">
      <p className="text-base font-semibold text-white/90">{t('track.lyricsNotFound')}</p>
      <p className="max-w-[280px] text-sm leading-relaxed text-white/60">
        {t('track.lyricsNotFoundHint')}
      </p>
      <button
        type="button"
        onClick={startSearch}
        className="mt-1 inline-flex min-h-9 items-center gap-2 rounded-lg border border-white/10 px-3 text-sm text-white/85 transition-colors hover:bg-white/10 active:scale-[0.98] cursor-pointer"
      >
        <Search size={15} />
        {t('track.manualSearch')}
      </button>
    </div>
  );
});
