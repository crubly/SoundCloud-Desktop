import { listen } from '@tauri-apps/api/event';
import React, { useEffect, useMemo, useRef } from 'react';
import { useTranslation } from 'react-i18next';
import { getCurrentTime, seek } from '../../../lib/audio';
import { trackedInvoke as invoke } from '../../../lib/diagnostics';
import { Music, Search } from '../../../lib/icons';
import type { LyricLine, LyricsSource } from '../../../lib/lyrics';
import { buildDisplayLines } from '../../../lib/lyrics-timeline';
import { usePerfMode } from '../../../lib/perf';
import { usePlayerStore } from '../../../stores/player';
import { useSettingsStore } from '../../../stores/settings';

const SOURCE_LABELS: Record<LyricsSource, string> = {
  lrclib: 'LRCLib',
  musixmatch: 'Musixmatch',
  genius: 'Genius',
  netease: 'NetEase',
  self_gen: 'AI',
  none: '',
  cache: '',
};

interface CharCell {
  ch: string;
  animated: boolean;
}

function clamp01(v: number) {
  return v < 0 ? 0 : v > 1 ? 1 : v;
}

function isAnimatedChar(ch: string) {
  return !/^\s$/u.test(ch);
}

function splitChars(text: string): CharCell[] {
  // Use Array.from to handle surrogate pairs / emoji as single grapheme-ish units.
  return Array.from(text).map((ch) => ({ ch, animated: isAnimatedChar(ch) }));
}

function splitWordsForChars(cells: CharCell[]): CharCell[][] {
  // Group consecutive cells of same kind (animated vs whitespace) so words stay together
  // and don't break across lines mid-word.
  const groups: CharCell[][] = [];
  let cur: CharCell[] = [];
  let curKind: boolean | null = null;
  for (const c of cells) {
    if (c.animated !== curKind) {
      if (cur.length) groups.push(cur);
      cur = [c];
      curKind = c.animated;
    } else {
      cur.push(c);
    }
  }
  if (cur.length) groups.push(cur);
  return groups;
}

export const SyncedLyrics = React.memo(({ lines }: { lines: LyricLine[] }) => {
  const perf = usePerfMode();
  const perChar = perf.mode !== 'light';
  const displayLines = useMemo(() => buildDisplayLines(lines), [lines]);
  const containerRef = useRef<HTMLDivElement>(null);
  const activeRef = useRef(-1);
  const linesRef = useRef(displayLines);
  const lineElsRef = useRef<HTMLElement[]>([]);
  const lineCharElsRef = useRef<HTMLElement[][]>([]);
  const pauseBarsRef = useRef<Array<HTMLElement | null>>([]);
  const manualScrollRef = useRef(false);
  const lastScrollTsRef = useRef(0);
  linesRef.current = displayLines;

  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;

    const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
    lineElsRef.current = Array.from(container.querySelectorAll<HTMLElement>('.lyric-line'));
    lineCharElsRef.current = lineElsRef.current.map((el) =>
      Array.from(el.querySelectorAll<HTMLElement>('[data-char-index]')),
    );
    pauseBarsRef.current = lineElsRef.current.map((el) =>
      el.querySelector<HTMLElement>('.lyric-pause-bar'),
    );
    activeRef.current = -1;
    manualScrollRef.current = false;

    // Per-index karaoke progress (a verse and the ♪♪♪ marker filling through an
    // instrumental break both animate at once, so smoothing is per line).
    const lineProgress = Array.from({ length: displayLines.length }, () => 0);

    const markManual = () => {
      manualScrollRef.current = true;
    };
    container.addEventListener('wheel', markManual, { passive: true });
    container.addEventListener('touchstart', markManual, { passive: true });
    container.addEventListener('pointerdown', markManual);

    void invoke('audio_set_lyrics_timeline', {
      lines: displayLines.map((line) => ({
        timeSecs: line.time,
        text: line.text ?? null,
        endSecs: line.end ?? null,
        pause: !!line.pause,
      })),
    });

    /** Per-char "head" sweeps left-to-right across the line.
     *  Each char's local progress is `head - charIndex`, smoothed.
     *  Slight forward leak (`+SOFT_LEAD`) so the leading char visibly lights up
     *  before becoming the active char — mimics the karaoke-style sweep. */
    const SOFT_LEAD = 0.6;
    const SOFT_TAIL = 1.4;

    const writeLineProgress = (i: number, p: number) => {
      const el = lineElsRef.current[i];
      if (!el) return;
      const value = clamp01(p);

      const chars = lineCharElsRef.current[i];
      if (!reducedMotion.matches && chars && chars.length > 0) {
        const total = chars.length;
        const head = value * total;
        for (let c = 0; c < total; c++) {
          const local = clamp01((head - c + SOFT_LEAD) / SOFT_TAIL);
          // smoothstep
          const eased = local * local * (3 - 2 * local);
          chars[c].style.setProperty('--char-progress', eased.toFixed(4));
        }
      }

      const line = linesRef.current[i];
      const bar = pauseBarsRef.current[i];
      if (bar && line.pause) {
        bar.style.width = `${(value * 100).toFixed(2)}%`;
      }
    };

    const setLineState = (i: number, state: string) => {
      const el = lineElsRef.current[i];
      if (!el || el.dataset.state === state) return;
      el.dataset.state = state;
      if (state === 'active') el.setAttribute('aria-current', 'true');
      else el.removeAttribute('aria-current');

      if (state === 'past' || state === 'past-near') {
        writeLineProgress(i, 1);
      } else if (state === 'next' || state === 'next-near') {
        writeLineProgress(i, 0);
      }
    };

    const unlistenPromise = listen<number | null>('lyrics:active_line', (event) => {
      const lineEls = lineElsRef.current;
      if (!container || lineEls.length === 0) return;

      const idx = typeof event.payload === 'number' ? event.payload : -1;
      if (idx === activeRef.current) return;

      const prev = activeRef.current;
      activeRef.current = idx;
      if (idx >= 0) lineProgress[idx] = 0;

      // While an instrumental break (♪♪♪) is active the verse right before it
      // HOLDS its karaoke progress instead of being forced to past/completed —
      // it only counts as sung once the next verse actually starts.
      const activeIsPause = idx >= 0 ? !!linesRef.current[idx]?.pause : false;
      for (let i = 0; i < lineEls.length; i++) {
        let state: string;
        if (i === idx) state = 'active';
        else if (activeIsPause && i === idx - 1) state = 'hold';
        else if (activeIsPause) {
          state = i === idx + 1 ? 'next-near' : i < idx ? 'past' : 'next';
        } else if (i === idx - 1) state = 'past-near';
        else if (i === idx + 1) state = 'next-near';
        else if (idx >= 0 && i < idx) state = 'past';
        else state = 'next';
        setLineState(i, state);
      }

      if (idx >= 0 && idx < lineEls.length && !manualScrollRef.current) {
        const el = lineEls[idx];
        const top = el.offsetTop - container.clientHeight / 2 + el.clientHeight / 2;
        const now = performance.now();
        const behavior =
          reducedMotion.matches ||
          now - lastScrollTsRef.current < 220 ||
          prev === -1 ||
          Math.abs(idx - prev) > 2
            ? 'auto'
            : 'smooth';
        container.scrollTo({ top, behavior });
        lastScrollTsRef.current = now;
      }
    });

    let rafId = 0;
    let lastTickTs = 0;
    const FRAME_BUDGET_MS = 33; // ~30fps — sweep is per-char so 30fps still looks smooth
    const tick = (ts: number) => {
      // Park the rAF entirely while hidden; visibilitychange restarts it.
      if (document.visibilityState === 'hidden') {
        rafId = 0;
        return;
      }
      rafId = requestAnimationFrame(tick);
      if (ts - lastTickTs < FRAME_BUDGET_MS) return;
      lastTickTs = ts;

      const idx = activeRef.current;
      if (idx < 0 || idx >= linesRef.current.length) return;

      const driveLine = (li: number) => {
        const line = linesRef.current[li];
        if (!line) return;
        const next = linesRef.current[li + 1];
        // Karaoke span is the gap to the NEXT VERSE (line.end, markers skipped):
        // the verse preceding an instrumental break fills across the whole break
        // and completes exactly when the next verse starts — never "in 0.5s".
        const dur = Math.max(0.4, (line.end ?? next?.time ?? line.time + 2.6) - line.time);
        const target = clamp01((getCurrentTime() - line.time) / dur);
        const prev = lineProgress[li] ?? 0;
        const diff = target - prev;
        const smoothed =
          diff < 0 ? target : prev + diff * (diff > 0.18 || target > 0.92 ? 0.7 : 0.32);
        lineProgress[li] = smoothed;
        writeLineProgress(li, smoothed);
      };

      driveLine(idx);

      // While an instrumental break is active, keep the verse before ♪♪♪ filling
      // so it isn't stuck at the low progress it had when the marker took over.
      const active = linesRef.current[idx];
      if (active?.pause && idx > 0) driveLine(idx - 1);
    };
    rafId = requestAnimationFrame(tick);

    const onVisibility = () => {
      if (document.visibilityState !== 'hidden' && !rafId) {
        lastTickTs = 0;
        rafId = requestAnimationFrame(tick);
      }
    };
    document.addEventListener('visibilitychange', onVisibility);

    const applyPaused = (paused: boolean) => {
      container.classList.toggle('lyrics-paused', paused);
    };
    applyPaused(!usePlayerStore.getState().isPlaying);
    const unsubPlayer = usePlayerStore.subscribe((s, prev) => {
      if (s.isPlaying !== prev.isPlaying) applyPaused(!s.isPlaying);
    });

    return () => {
      cancelAnimationFrame(rafId);
      document.removeEventListener('visibilitychange', onVisibility);
      container.removeEventListener('wheel', markManual);
      container.removeEventListener('touchstart', markManual);
      container.removeEventListener('pointerdown', markManual);
      // "Lyrics always" keeps the Touch Bar karaoke running even when the panel
      // closes — only blank it when the user disabled that preference.
      if (!useSettingsStore.getState().touchBarLyricsAlways) {
        void invoke('audio_clear_lyrics_timeline');
      }
      unlistenPromise.then((unlisten) => unlisten());
      unsubPlayer();
    };
  }, [displayLines, perChar]);

  return (
    <div
      ref={containerRef}
      className="relative flex-1 overflow-y-auto overscroll-contain scrollbar-hide px-[clamp(12px,5cqi,44px)] pt-[clamp(20px,9vh,64px)]"
      style={{
        maskImage: 'linear-gradient(transparent, black 14px, black calc(100% - 18px), transparent)',
      }}
    >
      <div className="mx-auto flex max-w-[680px] flex-col gap-1.5">
        {displayLines.map((line, i) => {
          if (line.pause) {
            return (
              <div key={`p-${line.time}-${i}`} className="lyric-line lyric-pause">
                <Music size={16} aria-hidden="true" />
                <div className="lyric-pause-track">
                  <div className="lyric-pause-bar" />
                </div>
              </div>
            );
          }
          const groups = perChar ? splitWordsForChars(splitChars(line.text)) : null;
          // animatedIndex must be stable across whole line (chars-only count) so
          // CSS sweep aligns with visible glyphs only, ignoring whitespace.
          let animatedIndex = 0;
          return (
            <button
              key={`${line.time}-${i}`}
              type="button"
              className="lyric-line"
              onClick={() => {
                manualScrollRef.current = false;
                seek(line.time);
              }}
            >
              <span className="lyric-fill">
                {groups
                  ? groups.map((group, gi) => {
                      if (group.length === 0) return null;
                      const isWhitespace = !group[0].animated;
                      if (isWhitespace) {
                        return <span key={gi}>{group.map((c) => c.ch).join('')}</span>;
                      }
                      return (
                        <span key={gi} className="lyric-word">
                          {group.map((c, ci) => {
                            const idx = animatedIndex++;
                            return (
                              <span key={ci} className="lyric-char" data-char-index={idx}>
                                {c.ch}
                              </span>
                            );
                          })}
                        </span>
                      );
                    })
                  : line.text}
              </span>
            </button>
          );
        })}
      </div>
      <div className="h-[40vh]" />
    </div>
  );
});

export const PlainLyrics = React.memo(({ text }: { text: string }) => (
  <div className="flex-1 overflow-y-auto overscroll-contain scrollbar-hide px-[clamp(16px,6cqi,48px)] py-8">
    <div className="selectable mx-auto max-w-[680px] whitespace-pre-wrap break-words text-[clamp(16px,5.5cqi,23px)] leading-relaxed text-white/85">
      {text}
    </div>
  </div>
));

export const LyricsSourceBadge = React.memo(
  ({ source, onSearch }: { source: LyricsSource; onSearch: () => void }) => {
    const { t } = useTranslation();
    const label =
      source === 'self_gen'
        ? t('track.selfGenerated')
        : source === 'cache'
          ? t('track.cachedLyrics')
          : SOURCE_LABELS[source];
    return (
      <div className="flex min-h-12 shrink-0 items-center justify-between gap-2 border-b border-white/[0.07] px-4">
        {label ? <span className="text-xs text-white/60">{label}</span> : <span />}
        <button
          type="button"
          onClick={onSearch}
          className="ml-auto grid size-8 place-items-center rounded-md text-white/65 hover:text-white hover:bg-white/10 transition-colors active:scale-95 cursor-pointer"
          aria-label={t('track.manualSearch')}
          title={t('track.manualSearch')}
        >
          <Search size={14} />
        </button>
      </div>
    );
  },
);
