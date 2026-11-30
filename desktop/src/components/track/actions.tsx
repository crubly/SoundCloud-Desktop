import { useQueryClient } from '@tanstack/react-query';
import React, { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { toast } from 'sonner';
import { downloadTrack } from '../../lib/cache';
import { fc } from '../../lib/formatters';
import {
  Check,
  Download,
  Heart,
  LinkIcon,
  Loader2,
  pauseCurrent16,
  playCurrent16,
} from '../../lib/icons';
import { optimisticToggleLike, setLikedUrn, useLiked } from '../../lib/likes';
import { getTrackDisplay } from '../../lib/track-display';
import type { Track } from '../../stores/player';

const EngagementChip = React.memo(function EngagementChip({
  active,
  icon,
  count,
  label,
  onClick,
}: {
  active: boolean;
  icon: React.ReactNode;
  count: number;
  label: string;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      title={label}
      aria-label={label}
      aria-pressed={active}
      className={`inline-flex items-center gap-1.5 px-3 h-10 rounded-lg text-[12.5px] font-semibold tabular-nums border transition-colors cursor-pointer active:scale-[0.96] ${
        active
          ? 'bg-white/10 border-white/[0.16] text-white'
          : 'bg-white/[0.04] border-white/[0.07] text-white/65 hover:bg-white/[0.07] hover:text-white/90 hover:border-white/[0.12]'
      }`}
    >
      {icon}
      <span>{fc(count)}</span>
    </button>
  );
});

export const LikeBtn = React.memo(({ trackUrn, count }: { trackUrn: string; count?: number }) => {
  const { t } = useTranslation();
  const liked = useLiked(trackUrn);
  const [localCount, setLocalCount] = useState(count ?? 0);
  const qc = useQueryClient();

  useEffect(() => setLocalCount(count ?? 0), [count]);

  const toggle = () => {
    const next = !liked;
    setLocalCount((c) => c + (next ? 1 : -1));
    const cached = qc.getQueryData<Track>(['track', trackUrn]);
    if (cached) optimisticToggleLike(qc, cached, next);
    else setLikedUrn(trackUrn, next);
  };

  return (
    <EngagementChip
      active={liked}
      icon={<Heart size={15} fill={liked ? 'currentColor' : 'none'} />}
      count={localCount}
      label={t('track.likes')}
      onClick={toggle}
    />
  );
});

export const CopyIconAction = React.memo(function CopyIconAction({ url }: { url?: string }) {
  const { t } = useTranslation();
  const [copied, setCopied] = useState(false);

  if (!url) return null;

  const copy = () => {
    try {
      const u = new URL(url);
      for (const p of ['utm_medium', 'utm_campaign', 'utm_source']) u.searchParams.delete(p);
      navigator.clipboard.writeText(u.toString().replace(/\?$/, ''));
    } catch {
      navigator.clipboard.writeText(url);
    }
    setCopied(true);
    setTimeout(() => setCopied(false), 1600);
  };

  return (
    <button
      type="button"
      onClick={copy}
      title={copied ? t('auth.copied') : t('auth.copyLink')}
      aria-label={copied ? t('auth.copied') : t('auth.copyLink')}
      className={`inline-flex items-center justify-center size-10 rounded-lg transition-colors active:scale-95 cursor-pointer ${
        copied
          ? 'text-emerald-400 bg-emerald-500/12'
          : 'text-white/60 hover:text-white/95 hover:bg-white/[0.07]'
      }`}
    >
      {copied ? <Check size={16} /> : <LinkIcon size={16} />}
    </button>
  );
});

export const DownloadButton = React.memo(({ track }: { track: Track }) => {
  const { t } = useTranslation();
  const [loading, setLoading] = useState(false);

  const download = async () => {
    if (loading) return;
    setLoading(true);
    try {
      const display = getTrackDisplay(track);
      await downloadTrack(track.urn, display.artistLine || track.user.username, display.title, {
        artworkUrl: track.artwork_url,
        durationMs: track.duration,
      });
      toast.success(t('track.downloaded'));
    } catch (e: unknown) {
      if (e instanceof Error && e.message === 'cancelled') return;
      toast.error(String(e));
    } finally {
      setLoading(false);
    }
  };

  return (
    <button
      type="button"
      onClick={download}
      disabled={loading}
      title={t('track.download')}
      aria-label={t('track.download')}
      className="inline-flex items-center justify-center size-10 rounded-lg text-white/60 hover:text-white/95 hover:bg-white/[0.07] transition-colors active:scale-95 cursor-pointer disabled:opacity-50"
    >
      {loading ? <Loader2 size={16} className="animate-spin" /> : <Download size={16} />}
    </button>
  );
});

export const PlayPill = React.memo(function PlayPill({
  isPlaying,
  onClick,
}: {
  isPlaying: boolean;
  onClick: () => void;
}) {
  const { t } = useTranslation();
  return (
    <button
      type="button"
      onClick={onClick}
      className="inline-flex h-10 items-center gap-2 rounded-lg bg-[#f3f3f3] px-4 text-sm font-semibold text-[#111111] transition-colors hover:bg-white active:scale-[0.98] cursor-pointer"
    >
      {isPlaying ? pauseCurrent16 : playCurrent16}
      {isPlaying ? t('track.pause') : t('track.play')}
    </button>
  );
});
