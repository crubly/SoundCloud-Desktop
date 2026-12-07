import { useFavoritesStore } from '../stores/favorites';
import { useListeningHistory } from '../stores/listening-history';
import { shuffleArray, type Track, usePlayerStore } from '../stores/player';
import { isUrnDisliked } from './dislikes';
import { setQueueContinuationSource } from './queue-continuation';
import { fetchRelatedTracks } from './related';

const MAX_SEEDS = 5;
const RELATED_PER_SEED = 20;
const DEFAULT_WAVE_LIMIT = 35;

function isPlayableCandidate(track: Track | null | undefined): track is Track {
  return Boolean(track?.urn && track.access !== 'blocked' && !isUrnDisliked(track.urn));
}

function getLocalLikedSnapshot(): { tracks: Track[]; urns: Set<string> } {
  const map = useFavoritesStore.getState().tracks;
  const urns = new Set<string>(Object.keys(map));
  const tracks = Object.values(map).filter((t): t is Track => t != null);
  return { tracks, urns };
}

/** Pick up to `max` diverse seeds across distinct artists from the candidate pool. */
function pickDiverseSeeds(candidates: Track[], max: number): Track[] {
  const pool = [...candidates].filter((t) => Boolean(t?.urn));
  shuffleArray(pool);

  const picked: Track[] = [];
  const seenUrns = new Set<string>();
  const seenArtists = new Set<string>();

  for (const tr of pool) {
    if (picked.length >= max) break;
    if (seenUrns.has(tr.urn)) continue;
    const artistKey = (tr.user?.urn || tr.user?.username || '').toLowerCase();
    if (artistKey && seenArtists.has(artistKey)) continue;
    seenUrns.add(tr.urn);
    if (artistKey) seenArtists.add(artistKey);
    picked.push(tr);
  }

  for (const tr of pool) {
    if (picked.length >= max) break;
    if (seenUrns.has(tr.urn)) continue;
    seenUrns.add(tr.urn);
    picked.push(tr);
  }

  return picked;
}

/** Spread tracks so the same artist never appears twice in a row. */
function interleaveByArtist(tracks: Track[]): Track[] {
  const remaining = [...tracks];
  const out: Track[] = [];
  let lastArtist = '';

  while (remaining.length > 0) {
    let idx = remaining.findIndex((t) => {
      const a = (t.user?.urn || t.user?.username || '').toLowerCase();
      return !a || a !== lastArtist;
    });
    if (idx === -1) idx = 0;
    const [next] = remaining.splice(idx, 1);
    out.push(next);
    lastArtist = (next.user?.urn || next.user?.username || '').toLowerCase();
  }

  return out;
}

export async function buildMyWaveTracks(opts?: {
  seedTracks?: Track[];
  likedTracks?: Track[];
  pureDiscovery?: boolean;
  limit?: number;
}): Promise<Track[]> {
  const limit = opts?.limit ?? DEFAULT_WAVE_LIMIT;
  const localLikes = getLocalLikedSnapshot();
  const likedUrns = new Set<string>(localLikes.urns);
  for (const t of opts?.likedTracks ?? []) {
    if (t?.urn) likedUrns.add(t.urn);
  }

  const historyTracks = useListeningHistory.getState().tracks;
  const currentTrack = usePlayerStore.getState().currentTrack;

  const seedPool: Track[] = [
    ...(opts?.seedTracks ?? []),
    ...(currentTrack ? [currentTrack] : []),
    ...historyTracks.slice(0, 12),
    ...(opts?.likedTracks ?? []),
    ...localLikes.tracks,
  ];

  const seeds = pickDiverseSeeds(seedPool, MAX_SEEDS);
  if (seeds.length === 0) return [];

  const seedUrns = new Set(seeds.map((s) => s.urn));
  const settled = await Promise.allSettled(
    seeds.map((s) => fetchRelatedTracks(s.urn, RELATED_PER_SEED)),
  );

  const scored = new Map<string, { track: Track; score: number }>();
  for (const res of settled) {
    if (res.status !== 'fulfilled') continue;
    for (const tr of res.value.collection ?? []) {
      if (!isPlayableCandidate(tr) || seedUrns.has(tr.urn)) continue;
      const existing = scored.get(tr.urn);
      if (existing) {
        existing.score += 1;
      } else {
        scored.set(tr.urn, { track: tr, score: 1 + Math.random() * 0.45 });
      }
    }
  }

  const ranked = [...scored.values()]
    .sort((a, b) => b.score - a.score)
    .map((entry) => entry.track);

  const fresh = interleaveByArtist(ranked.filter((t) => !likedUrns.has(t.urn)));
  const familiar = interleaveByArtist(ranked.filter((t) => likedUrns.has(t.urn)));

  if (opts?.pureDiscovery) {
    return (fresh.length > 0 ? fresh : familiar).slice(0, limit);
  }

  // "Моя волна": ~85% fresh discoveries + ~15% familiar liked tracks interleaved
  const mixed: Track[] = [];
  let fi = 0;
  let li = 0;
  while (mixed.length < limit && (fi < fresh.length || li < familiar.length)) {
    for (let k = 0; k < 5 && fi < fresh.length && mixed.length < limit; k++) {
      mixed.push(fresh[fi++]);
    }
    if (li < familiar.length && mixed.length < limit) {
      mixed.push(familiar[li++]);
    } else if (fi >= fresh.length && li < familiar.length) {
      mixed.push(familiar[li++]);
    }
  }

  return mixed;
}

export function armMyWaveContinuation(opts?: { pureDiscovery?: boolean }): void {
  setQueueContinuationSource({
    kind: 'my-wave',
    async next() {
      const { queue, currentTrack } = usePlayerStore.getState();
      const localLikes = getLocalLikedSnapshot();
      const inQueue = new Set(queue.map((t) => t.urn));

      const seeds: Track[] = [];
      const tail = queue[queue.length - 1] ?? currentTrack;
      if (tail?.urn) seeds.push(tail);
      if (localLikes.tracks.length > 0) {
        const rnd = localLikes.tracks[Math.floor(Math.random() * localLikes.tracks.length)];
        if (rnd?.urn && rnd.urn !== tail?.urn) seeds.push(rnd);
      }
      if (seeds.length === 0) return [];

      const settled = await Promise.allSettled(
        seeds.map((s) => fetchRelatedTracks(s.urn, RELATED_PER_SEED)),
      );
      const out: Track[] = [];
      const seen = new Set<string>(inQueue);

      for (const res of settled) {
        if (res.status !== 'fulfilled') continue;
        for (const tr of res.value.collection ?? []) {
          if (!isPlayableCandidate(tr) || seen.has(tr.urn)) continue;
          if ((opts?.pureDiscovery || Math.random() < 0.85) && localLikes.urns.has(tr.urn)) {
            continue;
          }
          seen.add(tr.urn);
          out.push(tr);
        }
      }

      shuffleArray(out);
      return interleaveByArtist(out).slice(0, 20);
    },
  });
}

export async function startMyWave(opts?: {
  seedTracks?: Track[];
  likedTracks?: Track[];
  pureDiscovery?: boolean;
  fallbackTracks?: Track[];
}): Promise<boolean> {
  let tracks = await buildMyWaveTracks(opts);
  if (tracks.length === 0 && opts?.fallbackTracks?.length) {
    const fb = opts.fallbackTracks.filter(isPlayableCandidate);
    shuffleArray(fb);
    tracks = fb;
  }
  if (tracks.length === 0) return false;

  usePlayerStore.getState().play(tracks[0], tracks);
  armMyWaveContinuation({ pureDiscovery: opts?.pureDiscovery });
  return true;
}
