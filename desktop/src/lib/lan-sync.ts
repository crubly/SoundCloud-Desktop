import { listen } from '@tauri-apps/api/event';
import { create } from 'zustand';
import { useAuthStore } from '../stores/auth';
import { type Track, usePlayerStore } from '../stores/player';
import { api } from './api';
import { getCurrentTime, seek } from './audio';
import { trackedInvoke as invoke } from './diagnostics';

export interface LanPeer {
  deviceId: string;
  deviceName: string;
  platform: string;
  ip: string;
  lanPort: number;
  isPlaying: boolean;
  trackUrn: string | null;
  trackTitle: string | null;
  trackArtist: string | null;
  trackArtwork: string | null;
  positionMs: number;
  updatedAt: number;
}

interface LanSyncStore {
  peers: LanPeer[];
  activePeerId: string | null;
  setPeers: (peers: LanPeer[]) => void;
  setActivePeerId: (id: string | null) => void;
}

export const useLanSyncStore = create<LanSyncStore>((set) => ({
  peers: [],
  activePeerId: null,
  setPeers: (peers) => set({ peers }),
  setActivePeerId: (activePeerId) => set({ activePeerId }),
}));

let initialized = false;

function seekWhenReady(targetUrn: string, targetSec: number): void {
  if (targetSec <= 1.5) return;
  let attempts = 0;
  const timer = setInterval(() => {
    attempts += 1;
    const { currentTrack, isPlaying } = usePlayerStore.getState();
    if (currentTrack?.urn === targetUrn && isPlaying) {
      seek(targetSec);
      clearInterval(timer);
      return;
    }
    if (attempts >= 30) {
      clearInterval(timer);
    }
  }, 150);
}

async function pushLocalState(): Promise<void> {
  const userUrn = useAuthStore.getState().user?.urn ?? null;
  const { currentTrack, isPlaying } = usePlayerStore.getState();
  const positionMs = Math.max(0, Math.round(getCurrentTime() * 1000));
  await invoke('lan_set_state', {
    accountUrn: userUrn,
    isPlaying,
    positionMs,
    trackUrn: currentTrack?.urn ?? null,
    trackTitle: currentTrack?.title ?? null,
    trackArtist: currentTrack?.user?.username ?? null,
    trackArtwork: currentTrack?.artwork_url ?? null,
  }).catch(() => {});
}

export async function refreshLanPeers(): Promise<LanPeer[]> {
  const peers = await invoke<LanPeer[]>('lan_list_peers').catch(() => []);
  useLanSyncStore.getState().setPeers(peers);
  return peers;
}

export async function sendLanCommand(
  peer: Pick<LanPeer, 'ip' | 'lanPort'>,
  command: Record<string, unknown>,
): Promise<void> {
  await invoke('lan_send_command', {
    ip: peer.ip,
    port: peer.lanPort,
    command,
  });
}

export async function pullPlaybackFromPeer(peer: LanPeer): Promise<void> {
  if (!peer.trackUrn) return;
  const driftMs = peer.isPlaying ? Math.max(0, Date.now() - peer.updatedAt) : 0;
  const targetSec = (peer.positionMs + driftMs) / 1000;
  const track = await api<Track>(`/tracks/${encodeURIComponent(peer.trackUrn)}`);
  if (peer.isPlaying) {
    await sendLanCommand(peer, { action: 'pause' }).catch(() => {});
  }
  usePlayerStore.getState().play(track, [track]);
  seekWhenReady(track.urn, targetSec);
  useLanSyncStore.getState().setActivePeerId(null);
  void pushLocalState();
}

export async function transferPlaybackToPeer(peer: LanPeer): Promise<void> {
  const { currentTrack, isPlaying, queue } = usePlayerStore.getState();
  if (!currentTrack) return;
  const positionMs = Math.max(0, Math.round(getCurrentTime() * 1000));
  await sendLanCommand(peer, {
    action: 'transfer',
    track: currentTrack,
    queue: queue.slice(0, 30),
    positionMs,
    isPlaying,
  });
  if (isPlaying) {
    usePlayerStore.getState().pause();
  }
  useLanSyncStore.getState().setActivePeerId(peer.deviceId);
}

export function initLanSync(): void {
  if (initialized) return;
  initialized = true;

  void pushLocalState();
  const stateTimer = setInterval(() => {
    void pushLocalState();
  }, 1000);

  const peerTimer = setInterval(async () => {
    if (!useAuthStore.getState().user?.urn) return;
    await refreshLanPeers();
  }, 1000);

  usePlayerStore.subscribe((s, prev) => {
    if (s.currentTrack?.urn !== prev.currentTrack?.urn || s.isPlaying !== prev.isPlaying) {
      void pushLocalState();
    }
  });

  useAuthStore.subscribe((s, prev) => {
    if (s.user?.urn !== prev.user?.urn) {
      void pushLocalState();
    }
  });

  void listen<{
    action?: string;
    positionMs?: number;
    volume?: number;
    track?: Track;
    queue?: Track[];
  }>('lan:command', (event) => {
    const cmd = event.payload;
    if (!cmd?.action) return;
    const player = usePlayerStore.getState();
    switch (cmd.action) {
      case 'play':
        player.resume();
        break;
      case 'pause':
        player.pause();
        break;
      case 'toggle':
        player.togglePlay();
        break;
      case 'next':
        player.next();
        break;
      case 'prev':
        player.prev();
        break;
      case 'seek':
        if (typeof cmd.positionMs === 'number') {
          seek(cmd.positionMs / 1000);
        }
        break;
      case 'volume':
        if (typeof cmd.volume === 'number') {
          player.setVolume(cmd.volume);
        }
        break;
      case 'transfer':
        if (cmd.track) {
          useLanSyncStore.getState().setActivePeerId(null);
          player.play(cmd.track, cmd.queue?.length ? cmd.queue : [cmd.track]);
          if (typeof cmd.positionMs === 'number' && cmd.positionMs > 1500) {
            seekWhenReady(cmd.track.urn, cmd.positionMs / 1000);
          }
          void pushLocalState();
        }
        break;
    }
  });

  void stateTimer;
  void peerTimer;
}
