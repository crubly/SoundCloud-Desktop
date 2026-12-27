import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { toast } from 'sonner';
import { getEffectivePlaybackRate } from '../../lib/audio';
import { downloadTrack } from '../../lib/cache';
import { EQ_PRESETS } from '../../lib/equalizer';
import { Check, Download, Loader2 } from '../../lib/icons';
import { useTrackDisplay } from '../../lib/track-display';
import { type Track, usePlayerStore } from '../../stores/player';
import { useSettingsStore } from '../../stores/settings';
import { Modal, ModalContent, ModalDescription, ModalTitle } from '../ui/Modal';

const FORMAT_STORAGE_KEY = 'sc-download-format';

function readSavedFormat(): 'm4a' | 'mp3' {
  try {
    return localStorage.getItem(FORMAT_STORAGE_KEY) === 'mp3' ? 'mp3' : 'm4a';
  } catch {
    return 'm4a';
  }
}

export function DownloadTrackModal({
  track,
  open,
  onOpenChange,
}: {
  track: Track;
  open: boolean;
  onOpenChange: (v: boolean) => void;
}) {
  const { t, i18n } = useTranslation();
  const isRu = i18n.language.startsWith('ru');
  const display = useTrackDisplay(track);

  const playbackRate = usePlayerStore((s) => s.playbackRate);
  const pitchControlMode = usePlayerStore((s) => s.pitchControlMode);
  const pitchSemitones = usePlayerStore((s) => s.pitchSemitones);
  const audioEffect = useSettingsStore((s) => s.audioEffect);
  const eqEnabled = useSettingsStore((s) => s.eqEnabled);
  const eqGains = useSettingsStore((s) => s.eqGains);
  const eqPreset = useSettingsStore((s) => s.eqPreset);

  const effectiveRate = getEffectivePlaybackRate();
  const hasSpeedOrPitch = Math.abs(effectiveRate - 1) > 0.005;
  const hasActiveEq = eqEnabled && eqGains.some((g) => Math.abs(g) > 0.05);

  const [format, setFormat] = useState<'m4a' | 'mp3'>(readSavedFormat);
  const [applySpeed, setApplySpeed] = useState(hasSpeedOrPitch);
  const [applyEq, setApplyEq] = useState(hasActiveEq);
  const [cropCoverSquare, setCropCoverSquare] = useState(track.urn.startsWith('youtube:tracks:'));
  const [exporting, setExporting] = useState(false);

  useEffect(() => {
    if (!open) return;
    setApplySpeed(Math.abs(getEffectivePlaybackRate() - 1) > 0.005);
    const s = useSettingsStore.getState();
    setApplyEq(s.eqEnabled && s.eqGains.some((g) => Math.abs(g) > 0.05));
    setCropCoverSquare(track.urn.startsWith('youtube:tracks:'));
  }, [open, track.urn]);

  const selectFormat = (next: 'm4a' | 'mp3') => {
    setFormat(next);
    try {
      localStorage.setItem(FORMAT_STORAGE_KEY, next);
    } catch {
      // ignore storage errors
    }
  };

  const speedSummary = (() => {
    const parts: string[] = [`${effectiveRate.toFixed(2).replace(/\.?0+$/, '')}x`];
    if (pitchControlMode === 'manual' && Math.abs(pitchSemitones) > 0.05) {
      parts.push(`${pitchSemitones > 0 ? '+' : ''}${pitchSemitones.toFixed(1)} st`);
    }
    if (audioEffect !== 'off') {
      parts.push(audioEffect);
    }
    if (!hasSpeedOrPitch) {
      parts.push(isRu ? 'без изменений' : 'normal');
    }
    return parts.join(' · ');
  })();

  const eqSummary = (() => {
    if (!eqEnabled) return isRu ? 'выключен' : 'off';
    const presetObj = EQ_PRESETS[eqPreset];
    if (presetObj) return isRu ? presetObj.labelRu : presetObj.label;
    return isRu ? 'Пользовательский' : 'Custom';
  })();

  const handleDownload = async () => {
    if (exporting) return;
    setExporting(true);
    try {
      await downloadTrack(
        track.urn,
        display.artistLine || track.user?.username || 'Unknown',
        display.title,
        {
          artworkUrl: track.artwork_url,
          durationMs: track.duration,
          format,
          speed: applySpeed && hasSpeedOrPitch ? effectiveRate : undefined,
          eqGains: applyEq && hasActiveEq ? eqGains : undefined,
          cropCoverSquare,
        },
      );
      toast.success(t('track.downloaded'));
      onOpenChange(false);
    } catch (e: unknown) {
      if (!(e instanceof Error && e.message === 'cancelled')) {
        toast.error(String(e));
      }
    } finally {
      setExporting(false);
    }
  };

  return (
    <Modal open={open} onOpenChange={(v) => !exporting && onOpenChange(v)}>
      <ModalContent size="sm" className="p-6">
        <ModalTitle className="text-[17px] font-bold text-white tracking-tight">
          {isRu ? 'Скачать трек' : t('track.download')}
        </ModalTitle>
        <ModalDescription className="mt-1 text-[12.5px] text-white/50 truncate">
          {display.artistLine || track.user?.username} — {display.title}
        </ModalDescription>

        <div className="mt-5 flex flex-col gap-3">
          {/* Format selector */}
          <div className="flex items-center justify-between gap-3 rounded-[var(--radius-ui)] border border-white/[0.08] bg-white/[0.03] px-3.5 py-2.5">
            <span className="text-[13px] font-medium text-white/85">
              {isRu ? 'Формат файла' : 'Format'}
            </span>
            <div className="inline-flex items-center gap-1 rounded-[var(--radius-ui)] border border-white/[0.08] bg-white/[0.04] p-0.5">
              {(['m4a', 'mp3'] as const).map((fmt) => (
                <button
                  key={fmt}
                  type="button"
                  onClick={() => selectFormat(fmt)}
                  className={`px-3 py-1 rounded-[10px] text-[12px] font-semibold uppercase transition-colors cursor-pointer ${
                    format === fmt
                      ? 'bg-white/[0.15] text-white'
                      : 'text-white/50 hover:text-white/85'
                  }`}
                >
                  {fmt}
                </button>
              ))}
            </div>
          </div>

          {/* Speed & pitch toggle */}
          <button
            type="button"
            onClick={() => setApplySpeed((v) => !v)}
            className="flex items-center justify-between gap-3 rounded-[var(--radius-ui)] border border-white/[0.08] bg-white/[0.03] px-3.5 py-2.5 text-left transition-colors hover:bg-white/[0.05] cursor-pointer"
          >
            <div className="min-w-0">
              <p className="text-[13px] font-medium text-white/85">
                {isRu ? 'Применить замедление и питч' : 'Apply speed & pitch'}
              </p>
              <p className="text-[11.5px] text-white/45 truncate">
                {playbackRate !== 1 || Math.abs(pitchSemitones) > 0.05 || audioEffect !== 'off'
                  ? speedSummary
                  : isRu
                    ? '1.0x · без изменений'
                    : '1.0x · normal'}
              </p>
            </div>
            <span
              className={`size-5 shrink-0 rounded-[6px] border flex items-center justify-center transition-colors ${
                applySpeed
                  ? 'bg-accent border-accent text-[var(--color-accent-contrast)]'
                  : 'border-white/20 bg-white/[0.04] text-transparent'
              }`}
            >
              <Check size={13} strokeWidth={2.5} />
            </span>
          </button>

          {/* Equalizer toggle */}
          <button
            type="button"
            onClick={() => setApplyEq((v) => !v)}
            className="flex items-center justify-between gap-3 rounded-[var(--radius-ui)] border border-white/[0.08] bg-white/[0.03] px-3.5 py-2.5 text-left transition-colors hover:bg-white/[0.05] cursor-pointer"
          >
            <div className="min-w-0">
              <p className="text-[13px] font-medium text-white/85">
                {isRu ? 'Применить эквалайзер' : 'Apply equalizer'}
              </p>
              <p className="text-[11.5px] text-white/45 truncate">{eqSummary}</p>
            </div>
            <span
              className={`size-5 shrink-0 rounded-[6px] border flex items-center justify-center transition-colors ${
                applyEq
                  ? 'bg-accent border-accent text-[var(--color-accent-contrast)]'
                  : 'border-white/20 bg-white/[0.04] text-transparent'
              }`}
            >
              <Check size={13} strokeWidth={2.5} />
            </span>
          </button>

          {/* Square cover crop toggle */}
          <button
            type="button"
            onClick={() => setCropCoverSquare((v) => !v)}
            className="flex items-center justify-between gap-3 rounded-[var(--radius-ui)] border border-white/[0.08] bg-white/[0.03] px-3.5 py-2.5 text-left transition-colors hover:bg-white/[0.05] cursor-pointer"
          >
            <div className="min-w-0">
              <p className="text-[13px] font-medium text-white/85">
                {isRu ? 'Обрезать обложку в квадрат 1:1' : 'Crop cover to 1:1 square'}
              </p>
              <p className="text-[11.5px] text-white/45 truncate">
                {isRu
                  ? 'Убирает чёрные полосы у превью YouTube'
                  : 'Removes letterboxing on YouTube thumbnails'}
              </p>
            </div>
            <span
              className={`size-5 shrink-0 rounded-[6px] border flex items-center justify-center transition-colors ${
                cropCoverSquare
                  ? 'bg-accent border-accent text-[var(--color-accent-contrast)]'
                  : 'border-white/20 bg-white/[0.04] text-transparent'
              }`}
            >
              <Check size={13} strokeWidth={2.5} />
            </span>
          </button>
        </div>

        <div className="mt-6 flex items-center justify-end gap-2">
          <button
            type="button"
            disabled={exporting}
            onClick={() => onOpenChange(false)}
            className="h-9 px-3.5 rounded-[var(--radius-ui)] text-[13px] font-medium text-white/60 hover:text-white hover:bg-white/[0.07] transition-colors cursor-pointer disabled:opacity-40"
          >
            {t('common.cancel', isRu ? 'Отмена' : 'Cancel')}
          </button>
          <button
            type="button"
            disabled={exporting}
            onClick={() => void handleDownload()}
            className="inline-flex h-9 items-center gap-2 px-4 rounded-[var(--radius-ui)] bg-accent text-[var(--color-accent-contrast)] text-[13px] font-semibold hover:opacity-90 transition-opacity cursor-pointer disabled:opacity-60"
          >
            {exporting ? <Loader2 size={14} className="animate-spin" /> : <Download size={14} />}
            {isRu ? 'Скачать' : t('track.download')}
          </button>
        </div>
      </ModalContent>
    </Modal>
  );
}
