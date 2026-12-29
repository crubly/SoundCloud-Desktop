import type { LyricLine } from './lyrics';

export const PAUSE_MARKER = '♪♪♪';
const PAUSE_GAP_THRESHOLD = 4.0; // seconds between consecutive lyric starts
const MIN_PAUSE_SHOW = 2.0; // minimum remaining instrumental break to show ♪♪♪
const MIN_LINE_EST = 1.0;
const MAX_LINE_EST = 2.6;

export type DisplayLine = LyricLine & { pause?: boolean; duration?: number; end?: number };

function estimateSecPerChar(lines: LyricLine[]): number {
  const rates: number[] = [];
  for (let i = 0; i < lines.length - 1; i++) {
    const gap = (lines[i].end ?? lines[i + 1].time) - lines[i].time;
    const len = lines[i].text.trim().length;
    if (len >= 4 && gap >= 0.6 && gap <= 4.5) {
      rates.push(gap / len);
    }
  }
  if (rates.length === 0) return 0.065;
  rates.sort((a, b) => a - b);
  const median = rates[Math.floor(rates.length / 2)];
  return Math.min(0.12, Math.max(0.03, median));
}

export function buildDisplayLines(lines: LyricLine[]): DisplayLine[] {
  if (!lines.length) return [];
  const secPerChar = estimateSecPerChar(lines);
  const out: DisplayLine[] = [];

  if (lines[0].time >= PAUSE_GAP_THRESHOLD) {
    out.push({
      time: 0.05,
      text: PAUSE_MARKER,
      pause: true,
      duration: Math.max(0.5, lines[0].time - 0.1),
    });
  }

  for (let i = 0; i < lines.length; i++) {
    const cur = lines[i];
    const next = lines[i + 1];
    const estDur = Math.min(
      MAX_LINE_EST,
      Math.max(MIN_LINE_EST, cur.text.trim().length * secPerChar),
    );

    let lineEnd: number;
    if (cur.end != null && cur.end > cur.time) {
      lineEnd = next ? Math.min(cur.end, next.time) : cur.end;
    } else if (next) {
      const gap = next.time - cur.time;
      lineEnd = gap >= PAUSE_GAP_THRESHOLD ? Math.min(next.time, cur.time + estDur) : next.time;
    } else {
      lineEnd = cur.time + estDur;
    }

    out.push({ ...cur, end: lineEnd });

    if (next && next.time - lineEnd >= MIN_PAUSE_SHOW) {
      out.push({
        time: lineEnd,
        text: PAUSE_MARKER,
        pause: true,
        duration: Math.max(0.5, next.time - lineEnd),
      });
    }
  }

  return out;
}

export interface TimelineLine {
  timeSecs: number;
  text: string | null;
  endSecs: number | null;
  /** Instrumental-break marker (♪♪♪) — the Touch Bar holds the prev verse instead. */
  pause?: boolean;
}

/** The exact payload Rust's `audio_set_lyrics_timeline` expects. */
export function toTimelineLines(lines: LyricLine[]): TimelineLine[] {
  return buildDisplayLines(lines).map((line) => ({
    timeSecs: line.time,
    text: line.text ?? null,
    endSecs: line.end ?? null,
    pause: !!line.pause,
  }));
}
