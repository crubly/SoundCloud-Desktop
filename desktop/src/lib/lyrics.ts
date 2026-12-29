import { invoke } from '@tauri-apps/api/core';
import { api } from './api';
import { getCachedLyrics, saveLyricsToCache } from './lyrics-cache';
import type { Track } from '../stores/player';
import { isYouTubeUrn } from './youtube';

export type LyricsSource =
  | 'lrclib'
  | 'musixmatch'
  | 'genius'
  | 'netease'
  | 'self_gen'
  | 'none'
  | 'cache'
  | 'custom';

export interface LyricSpan {
  start: number;
  end: number;
  text: string;
}

export interface LyricLine {
  time: number;
  text: string;
  /** Optional explicit end time (e.g. from Enhanced LRC or empty `[mm:ss.xx]` stop-marker). */
  end?: number;
  /** Optional Enhanced LRC (`<mm:ss.xx>`) syllable/word timing spans. */
  spans?: LyricSpan[];
}

export interface LyricsResult {
  plain: string | null;
  synced: LyricLine[] | null;
  source: LyricsSource;
  language: string | null;
}

interface BackendLyricsResponse {
  scTrackId: string;
  syncedLrc: string | null;
  plainText: string | null;
  source: LyricsSource;
  language: string | null;
  languageConfidence: number | null;
}

/** Parse LRC format: supports [m:ss.xx], [mm:ss.xxx], [mm:ss:xx], [mm:ss],
 *  multiple timestamps per line, [offset:ms], CRLF, UTF-8 BOM, empty stop-timestamps,
 *  and Enhanced LRC `<mm:ss.xx>` syllable/word spans. */
export function parseLRC(lrc: string): LyricLine[] {
  const cleaned = lrc.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
  const entries: {
    time: number;
    text: string;
    end?: number;
    spans?: LyricSpan[];
    order: number;
  }[] = [];
  let offsetSec = 0;
  let order = 0;

  const parseTagTime = (mm: string, ss: string, frac?: string) =>
    Number(mm) * 60 + Number(ss) + (frac ? Number(frac.padEnd(3, '0')) / 1000 : 0);

  for (const raw of cleaned.split('\n')) {
    const line = raw.trim();
    if (!line) continue;

    const om = line.match(/^\[offset:\s*([+-]?\d+)\s*\]$/i);
    if (om) {
      offsetSec = Number(om[1]) / 1000;
      continue;
    }

    const times: number[] = [];
    let rest = line;
    while (true) {
      const m = rest.match(/^\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]/);
      if (!m) break;
      times.push(parseTagTime(m[1], m[2], m[3]));
      rest = rest.slice(m[0].length);
    }
    if (times.length === 0) continue;

    const wordTagRe = /<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>/g;
    const wordMatches = Array.from(rest.matchAll(wordTagRe));

    if (wordMatches.length > 0) {
      const parsedSpans: { start: number; end?: number; text: string }[] = [];
      let pos = 0;
      let currentStart = Math.max(0, times[0] - offsetSec);
      let trailingEnd: number | undefined;

      for (const wm of wordMatches) {
        const idx = wm.index ?? 0;
        const tagTime = Math.max(0, parseTagTime(wm[1], wm[2], wm[3]) - offsetSec);
        if (idx > pos) {
          const seg = rest.slice(pos, idx);
          if (seg) {
            parsedSpans.push({ start: currentStart, end: Math.max(currentStart, tagTime), text: seg });
          }
        }
        currentStart = tagTime;
        trailingEnd = tagTime;
        pos = idx + wm[0].length;
      }
      if (pos < rest.length) {
        const tail = rest.slice(pos);
        if (tail.trim()) {
          parsedSpans.push({ start: currentStart, end: undefined, text: tail });
          trailingEnd = undefined;
        }
      }

      const joined = parsedSpans
        .map((s) => s.text)
        .join('')
        .trim();
      const finalSpans: LyricSpan[] = parsedSpans.map((s) => ({
        start: s.start,
        end: s.end ?? s.start + 0.35,
        text: s.text,
      }));
      const baseTime = Math.max(0, times[0] - offsetSec);

      for (const t of times) {
        const adjTime = Math.max(0, t - offsetSec);
        const delta = adjTime - baseTime;
        entries.push({
          time: adjTime,
          text: joined,
          end: trailingEnd != null ? Math.max(adjTime, trailingEnd + delta) : undefined,
          spans:
            finalSpans.length > 0
              ? finalSpans.map((s) => ({
                  start: Math.max(0, s.start + delta),
                  end: Math.max(0, s.end + delta),
                  text: s.text,
                }))
              : undefined,
          order: order++,
        });
      }
    } else {
      const text = rest.trim();
      for (const t of times) {
        entries.push({ time: Math.max(0, t - offsetSec), text, order: order++ });
      }
    }
  }

  entries.sort((a, b) => (a.time === b.time ? a.order - b.order : a.time - b.time));
  const out: LyricLine[] = [];
  for (const e of entries) {
    if (!e.text) {
      const prev = out[out.length - 1];
      if (prev && prev.end == null && e.time > prev.time) {
        prev.end = e.time;
      }
      continue;
    }
    out.push({
      time: e.time,
      text: e.text,
      ...(e.end != null ? { end: e.end } : {}),
      ...(e.spans ? { spans: e.spans } : {}),
    });
  }
  return out;
}

export function importLrcLyrics(scTrackId: string, rawText: string): LyricsResult | null {
  const trimmed = rawText.replace(/^\uFEFF/, '').trim();
  if (!trimmed) return null;
  const synced = parseLRC(trimmed);
  const result: LyricsResult =
    synced.length > 0
      ? {
          plain: synced.map((l) => l.text).join('\n'),
          synced,
          source: 'custom',
          language: null,
        }
      : {
          plain: trimmed,
          synced: null,
          source: 'custom',
          language: null,
        };
  saveLyricsToCache(scTrackId, result, { custom: true });
  return result;
}

function toResult(data: BackendLyricsResponse | null): LyricsResult | null {
  if (!data) return null;
  const synced = data.syncedLrc ? parseLRC(data.syncedLrc) : null;
  return {
    plain: data.plainText,
    synced: synced && synced.length > 0 ? synced : null,
    source: data.source,
    language: data.language,
  };
}

interface LanLyricsEntry {
  result?: LyricsResult;
  custom?: boolean;
}

async function fetchLyricsFromLanPeers(scTrackId: string): Promise<LyricsResult | null> {
  try {
    const entry = await invoke<LanLyricsEntry | null>('lan_fetch_peer_lyrics', { urn: scTrackId });
    if (!entry?.result) return null;
    const isCustom = entry.custom === true || entry.result.source === 'custom';
    const hasSynced = Array.isArray(entry.result.synced) && entry.result.synced.length > 0;
    const hasPlain = Boolean(entry.result.plain?.trim());
    if (!hasSynced && !hasPlain) return null;
    const res: LyricsResult = {
      plain: entry.result.plain ?? null,
      synced: hasSynced ? entry.result.synced : null,
      source: isCustom ? 'custom' : 'cache',
      language: entry.result.language ?? null,
    };
    saveLyricsToCache(scTrackId, res, { custom: isCustom });
    return res;
  } catch {
    return null;
  }
}

/** Load lyrics by track URN/id. Backend resolves artist/title itself and writes to cache. */
export async function getLyricsByTrack(scTrackId: string): Promise<LyricsResult | null> {
  const cached = getCachedLyrics(scTrackId);
  if (cached?.source === 'custom') return cached;
  const fromPeer = await fetchLyricsFromLanPeers(scTrackId);
  if (fromPeer) return fromPeer;
  if (cached) return cached;
  const data = await api<BackendLyricsResponse>(
    `/lyrics/${encodeURIComponent(scTrackId)}`,
    undefined,
    180_000,
  ).catch(() => null);
  const result = toResult(data);
  if (result) saveLyricsToCache(scTrackId, result);
  return result;
}

/* ── YouTube ────────────────────────────────────────────────── */

/** «Artist — Title (Official Video)» → чистые artist/title для LRCLIB. */
function youtubeArtistTitle(track: Track): { artist: string; title: string } {
  const clean = (s: string) =>
    s
      .replace(
        /\s*[([][^\])]*(official|video|audio|lyrics?|hd|hq|4k|m\/?v|visuali[sz]er|premiere)[^\])]*[\])]/gi,
        ' ',
      )
      .replace(/\s{2,}/g, ' ')
      .trim();
  const channel = track.user.username.replace(/\s*-\s*Topic$/i, '').replace(/VEVO$/i, '').trim();
  const parts = track.title.split(' - ');
  if (parts.length >= 2 && parts[0].trim().length > 0 && parts[0].length <= 60) {
    return { artist: clean(parts[0]) || channel, title: clean(parts.slice(1).join(' - ')) };
  }
  return { artist: channel, title: clean(track.title) };
}

/** Единая точка входа для панели лирики. Для youtube: URN серверный резолвер
 *  по URN бессилен — идём в ручной поиск по artist/title, кэш тот же. */
export async function getLyricsForTrack(track: Track): Promise<LyricsResult | null> {
  if (!isYouTubeUrn(track.urn)) return getLyricsByTrack(track.urn);
  const cached = getCachedLyrics(track.urn);
  if (cached?.source === 'custom') return cached;
  const fromPeer = await fetchLyricsFromLanPeers(track.urn);
  if (fromPeer) return fromPeer;
  if (cached) return cached;
  const { artist, title } = youtubeArtistTitle(track);
  if (!title) return null;
  return searchLyricsManual(artist, title, track.duration, track.urn);
}

/** Manual search — preview only. Backend does NOT read or write cache.
 *  When the result is displayed for a track (`scTrackId`), it is written to the
 *  local custom-lyrics cache so the track keeps it on the next visit. */
export async function searchLyricsManual(
  artist: string,
  title: string,
  durationMs?: number,
  scTrackId?: string,
): Promise<LyricsResult | null> {
  const params = new URLSearchParams({ artist, title });
  if (durationMs && Number.isFinite(durationMs) && durationMs > 0) {
    params.set('duration', String(Math.round(durationMs)));
  }
  const data = await api<BackendLyricsResponse>(
    `/lyrics/search?${params}`,
    undefined,
    180_000,
  ).catch(() => null);
  const result = toResult(data);
  if (result && scTrackId) saveLyricsToCache(scTrackId, result);
  return result;
}
