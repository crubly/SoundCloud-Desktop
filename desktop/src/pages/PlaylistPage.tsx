import type { DragEndEvent } from '@dnd-kit/core';
import * as Dialog from '@radix-ui/react-dialog';
import React, { useCallback, useDeferredValue, useEffect, useMemo, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useNavigate, useParams } from 'react-router-dom';
import { toast } from 'sonner';
import { useShallow } from 'zustand/shallow';
import { PLAYLIST_KEYFRAMES } from '../components/playlist/keyframes';
import { LocalPlaylistPage } from '../components/playlist/LocalPlaylistPage';
import { MoreCrates } from '../components/playlist/MoreCrates';
import { PlaylistHero } from '../components/playlist/PlaylistHero';
import { SequenceList } from '../components/playlist/SequenceList';
import { usePlaylistAura } from '../components/playlist/usePlaylistAura';
import {
  useDeletePlaylist,
  useInfiniteScroll,
  usePlaylist,
  usePlaylistTracks,
  useUpdatePlaylistTracks,
} from '../lib/hooks';
import { AlertCircle, Search as SearchIcon, X } from '../lib/icons';
import { rawPlaylistCover } from '../lib/playlist-cover';
import { armPlaylistContinuation } from '../lib/queue-continuation';
import { useAuthStore } from '../stores/auth';
import { type Track, usePlayerStore } from '../stores/player';
import { isLocalPlaylist } from '../stores/playlists';
import { useSettingsStore } from '../stores/settings';

function HeroSkeleton() {
  return (
    <div className="flex flex-col sm:flex-row gap-8 py-4">
      <div className="w-[228px] h-[228px] rounded-[18px] skeleton-shimmer shrink-0" />
      <div className="flex-1 flex flex-col justify-between py-2 space-y-4">
        <div className="space-y-3 my-auto">
          <div className="h-9 w-2/3 rounded-xl skeleton-shimmer" />
          <div className="h-4 w-40 rounded-lg skeleton-shimmer" />
        </div>
        <div className="flex gap-3">
          <div className="w-10 h-10 rounded-full skeleton-shimmer" />
          <div className="w-28 h-10 rounded-full skeleton-shimmer" />
          <div className="w-10 h-10 rounded-full skeleton-shimmer" />
        </div>
      </div>
    </div>
  );
}

export function PlaylistPage() {
  const { urn } = useParams<{ urn: string }>();
  return urn && isLocalPlaylist(urn) ? (
    <LocalPlaylistPage key={urn} urn={urn} />
  ) : (
    <PublicPlaylistPage key={urn} urn={urn} />
  );
}

const PublicPlaylistPage = React.memo(function PublicPlaylistPage({ urn }: { urn?: string }) {
  const { t } = useTranslation();
  const navigate = useNavigate();
  const myUrn = useAuthStore((s) => s.user?.urn);

  const { data: playlist, isLoading: playlistLoading } = usePlaylist(urn);
  const {
    tracks: playlistTracks,
    isLoading: tracksLoading,
    hasNextPage,
    isFetchingNextPage,
    fetchNextPage,
  } = usePlaylistTracks(urn);
  const updateTracks = useUpdatePlaylistTracks(urn);
  const deletePlaylist = useDeletePlaylist();
  const [showDeleteConfirm, setShowDeleteConfirm] = useState(false);
  const [filter, setFilter] = useState('');
  const deferredFilter = useDeferredValue(filter);

  const { pinnedPlaylists, pinPlaylist, unpinPlaylist } = useSettingsStore(
    useShallow((s) => ({
      pinnedPlaylists: s.pinnedPlaylists,
      pinPlaylist: s.pinPlaylist,
      unpinPlaylist: s.unpinPlaylist,
    })),
  );

  const isLoading = playlistLoading || tracksLoading;
  const isOwner = !!playlist && !!myUrn && playlist.user.urn === myUrn;
  const isPinned = pinnedPlaylists.some((item) => item.urn === playlist?.urn);

  const serverTracks: Track[] = useMemo(() => {
    if (isLoading || !playlist) return [];
    return playlistTracks.length > 0 ? playlistTracks : (playlist.tracks ?? []);
  }, [isLoading, playlist, playlistTracks]);

  const [localTracks, setLocalTracks] = useState<Track[]>([]);
  const pendingMutationRef = useRef(false);
  useEffect(() => {
    if (!pendingMutationRef.current) setLocalTracks(serverTracks);
  }, [serverTracks]);

  const debounceTimerRef = useRef<ReturnType<typeof setTimeout>>(null!);
  const debouncedUpdate = useCallback(
    (next: Track[], successMsg?: string) => {
      pendingMutationRef.current = true;
      clearTimeout(debounceTimerRef.current);
      debounceTimerRef.current = setTimeout(() => {
        updateTracks.mutate(
          next.map((tr) => tr.urn),
          {
            onSuccess: () => {
              pendingMutationRef.current = false;
              if (successMsg) toast.success(successMsg);
            },
            onError: () => {
              pendingMutationRef.current = false;
              setLocalTracks(serverTracks);
            },
          },
        );
      }, 600);
    },
    [updateTracks, serverTracks],
  );

  useEffect(() => () => clearTimeout(debounceTimerRef.current), []);

  const tracks = isOwner ? localTracks : serverTracks;
  const filteredTracks = useMemo(() => {
    if (!deferredFilter.trim()) return tracks;
    const q = deferredFilter.toLowerCase();
    return tracks.filter(
      (tr) =>
        tr.title.toLowerCase().includes(q) ||
        tr.user?.username?.toLowerCase().includes(q) ||
        tr.genre?.toLowerCase().includes(q),
    );
  }, [tracks, deferredFilter]);

  const trackUrnSet = useMemo(() => new Set(tracks.map((tr) => tr.urn)), [tracks]);
  const { isPausedFromThis, isPlayingFromThis } = usePlayerStore(
    useShallow((s) => ({
      isPlayingFromThis:
        s.isPlaying && s.currentTrack != null && trackUrnSet.has(s.currentTrack.urn),
      isPausedFromThis:
        !s.isPlaying && s.currentTrack != null && trackUrnSet.has(s.currentTrack.urn),
    })),
  );

  const aura = usePlaylistAura(tracks, playlist?.genre);
  const scrollRef = useInfiniteScroll(hasNextPage ?? false, isFetchingNextPage, fetchNextPage);

  const handleDragEnd = useCallback(
    (event: DragEndEvent) => {
      const { active, over } = event;
      if (!over || active.id === over.id) return;
      const oldIndex = localTracks.findIndex((tr) => tr.urn === active.id);
      const newIndex = localTracks.findIndex((tr) => tr.urn === over.id);
      if (oldIndex === -1 || newIndex === -1) return;
      const next = [...localTracks];
      const [moved] = next.splice(oldIndex, 1);
      next.splice(newIndex, 0, moved);
      setLocalTracks(next);
      debouncedUpdate(next, t('playlist.reordered'));
    },
    [localTracks, debouncedUpdate, t],
  );

  const handleRemoveTrack = useCallback(
    (trackUrn: string) => {
      const next = localTracks.filter((tr) => tr.urn !== trackUrn);
      setLocalTracks(next);
      debouncedUpdate(next, t('playlist.trackRemoved'));
    },
    [localTracks, debouncedUpdate, t],
  );

  const armContinuation = useCallback(() => {
    if (urn) armPlaylistContinuation(urn);
  }, [urn]);

  const handlePlayAll = useCallback(() => {
    if (tracks.length === 0) return;
    const { play, pause, resume } = usePlayerStore.getState();
    if (isPlayingFromThis) pause();
    else if (isPausedFromThis) resume();
    else {
      play(tracks[0], tracks);
      armContinuation();
    }
  }, [tracks, isPlayingFromThis, isPausedFromThis, armContinuation]);

  const handleShuffle = useCallback(() => {
    if (tracks.length === 0) return;
    const st = usePlayerStore.getState();
    if (!st.shuffle) usePlayerStore.setState({ shuffle: true });
    st.play(tracks[Math.floor(Math.random() * tracks.length)], tracks);
    armContinuation();
  }, [tracks, armContinuation]);

  const handleTogglePin = useCallback(() => {
    if (!playlist) return;
    if (isPinned) {
      unpinPlaylist(playlist.urn);
      toast.success(t('sidebar.unpinned'));
      return;
    }
    pinPlaylist({
      urn: playlist.urn,
      title: playlist.title,
      artworkUrl: rawPlaylistCover(playlist.artwork_url, tracks),
    });
    toast.success(t('sidebar.pinned'));
  }, [playlist, isPinned, unpinPlaylist, pinPlaylist, tracks, t]);

  const handleDelete = useCallback(() => {
    if (!playlist) return;
    deletePlaylist.mutate(playlist.urn, {
      onSuccess: () => {
        toast.success(t('playlist.deleted'));
        navigate(-1);
      },
    });
  }, [playlist, deletePlaylist, navigate, t]);

  if (isLoading || !playlist) {
    return (
      <div className="relative min-h-full w-full">
        <style>{PLAYLIST_KEYFRAMES}</style>
        <div
          className="relative z-10 max-w-[1320px] mx-auto px-4 md:px-8 pt-5 pb-10"
          style={{ isolation: 'isolate' }}
        >
          <HeroSkeleton />
        </div>
      </div>
    );
  }

  const trackCount = playlist.track_count || tracks.length;

  return (
    <div className="relative min-h-full w-full">
      <style>{PLAYLIST_KEYFRAMES}</style>

      <div
        className="relative z-10 max-w-[1320px] mx-auto px-4 md:px-8 pt-4 pb-10 space-y-6"
        style={{ isolation: 'isolate' }}
      >
        {/* Top-Right Inline Filter Pill ("Find in Playlist" — Reference Image 3) */}
        <div className="flex justify-end">
          <div className="liquid-pill relative flex items-center gap-2 h-8 w-[220px] focus-within:w-[270px] pl-3 pr-2 rounded-full transition-[width] duration-200">
            <SearchIcon size={13} className="text-white/45 shrink-0" />
            <input
              type="text"
              value={filter}
              onChange={(e) => setFilter(e.target.value)}
              placeholder={t('playlist.findInPlaylist')}
              className="flex-1 min-w-0 bg-transparent text-white/90 placeholder:text-white/40 text-[12.5px] outline-none select-text"
            />
            {filter && (
              <button
                type="button"
                onClick={() => setFilter('')}
                className="w-4 h-4 flex items-center justify-center rounded-full text-white/40 hover:text-white cursor-pointer"
              >
                <X size={12} />
              </button>
            )}
          </div>
        </div>

        <PlaylistHero
          playlist={playlist}
          tracks={tracks}
          aura={aura}
          isOwner={isOwner}
          isPlaying={isPlayingFromThis}
          isPinned={isPinned}
          trackCount={trackCount}
          onPlayAll={handlePlayAll}
          onShuffle={handleShuffle}
          onTogglePin={handleTogglePin}
          onDelete={() => setShowDeleteConfirm(true)}
        />

        <SequenceList
          tracks={filteredTracks}
          isOwner={isOwner && !deferredFilter}
          onDragEnd={handleDragEnd}
          onRemove={handleRemoveTrack}
          onPlay={armContinuation}
          sentinelRef={scrollRef}
          hasNextPage={hasNextPage ?? false}
          isFetchingNextPage={isFetchingNextPage}
        />

        <MoreCrates
          curatorUrn={playlist.user.urn}
          curatorName={playlist.user?.username ?? 'SoundCloud'}
          excludeUrn={playlist.urn}
        />
      </div>

      <Dialog.Root open={showDeleteConfirm} onOpenChange={setShowDeleteConfirm}>
        <Dialog.Portal>
          <Dialog.Overlay className="fixed inset-0 bg-black/60 backdrop-blur-sm z-50 animate-fade-in" />
          <Dialog.Content className="fixed top-1/2 left-1/2 -translate-x-1/2 -translate-y-1/2 z-50 w-[380px] rounded-2xl glass border border-white/[0.08] shadow-2xl animate-fade-in-up p-6 space-y-4">
            <div className="flex items-center gap-3">
              <div className="w-10 h-10 rounded-full bg-red-500/10 flex items-center justify-center shrink-0">
                <AlertCircle size={20} className="text-red-400" />
              </div>
              <Dialog.Title className="text-[15px] font-bold text-white/90">
                {t('playlist.delete')}
              </Dialog.Title>
              <Dialog.Close className="ml-auto w-7 h-7 rounded-lg flex items-center justify-center text-white/30 hover:text-white/70 hover:bg-white/[0.08] transition-all">
                <X size={14} />
              </Dialog.Close>
            </div>
            <p className="text-[13px] text-white/50 leading-relaxed">
              {t('playlist.deleteConfirm', { title: playlist.title })}
            </p>
            <div className="flex items-center justify-end gap-2.5 pt-1">
              <Dialog.Close className="px-4 py-2 rounded-xl text-[13px] font-medium text-white/50 hover:text-white/80 hover:bg-white/[0.06] transition-all cursor-pointer">
                {t('common.cancel')}
              </Dialog.Close>
              <button
                type="button"
                onClick={handleDelete}
                disabled={deletePlaylist.isPending}
                className="px-4 py-2 rounded-xl text-[13px] font-semibold bg-red-500/15 text-red-400 hover:bg-red-500/25 border border-red-500/20 transition-all cursor-pointer disabled:opacity-50"
              >
                {deletePlaylist.isPending ? t('common.loading') : t('playlist.delete')}
              </button>
            </div>
          </Dialog.Content>
        </Dialog.Portal>
      </Dialog.Root>
    </div>
  );
});
