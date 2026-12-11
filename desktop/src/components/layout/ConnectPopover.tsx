import * as Popover from '@radix-ui/react-popover';
import React, { useEffect } from 'react';
import { useTranslation } from 'react-i18next';
import { toast } from 'sonner';
import { Cast, Laptop, Pause, Play, SkipBack, SkipForward } from '../../lib/icons';
import {
  initLanSync,
  type LanPeer,
  pullPlaybackFromPeer,
  refreshLanPeers,
  sendLanCommand,
  transferPlaybackToPeer,
  useLanSyncStore,
} from '../../lib/lan-sync';
import { usePlayerStore } from '../../stores/player';

export const ConnectBtn = React.memo(function ConnectBtn({
  btnClass,
}: {
  btnClass: (active: boolean, size: 'default' | 'sm') => string;
}) {
  const { i18n } = useTranslation();
  const isRu = i18n.language.startsWith('ru');
  const peers = useLanSyncStore((s) => s.peers);
  const activePeerId = useLanSyncStore((s) => s.activePeerId);
  const currentTrack = usePlayerStore((s) => s.currentTrack);

  useEffect(() => {
    initLanSync();
  }, []);

  const hasPlayingPeer = peers.some((p) => p.isPlaying);
  const isActive = Boolean(activePeerId) || hasPlayingPeer;

  const onAction = async (peer: LanPeer, action: 'toggle' | 'next' | 'prev') => {
    try {
      await sendLanCommand(peer, { action });
      setTimeout(() => void refreshLanPeers(), 250);
    } catch (e) {
      toast.error(String(e));
    }
  };

  const onTransfer = async (peer: LanPeer) => {
    try {
      await transferPlaybackToPeer(peer);
      toast.success(
        isRu
          ? `Воспроизведение перенесено на ${peer.deviceName}`
          : `Transferred playback to ${peer.deviceName}`,
      );
    } catch (e) {
      toast.error(String(e));
    }
  };

  const onPull = async (peer: LanPeer) => {
    try {
      await pullPlaybackFromPeer(peer);
      toast.success(
        isRu
          ? `Подключено к ${peer.deviceName}`
          : `Joined playback from ${peer.deviceName}`,
      );
    } catch (e) {
      toast.error(String(e));
    }
  };

  return (
    <Popover.Root onOpenChange={(open) => open && void refreshLanPeers()}>
      <Popover.Trigger asChild>
        <button
          type="button"
          title={isRu ? 'Устройства в сети' : 'Connect to a device'}
          aria-label={isRu ? 'Устройства в сети' : 'Connect to a device'}
          className={btnClass(isActive, 'sm')}
        >
          <Cast size={15} />
        </button>
      </Popover.Trigger>
      <Popover.Portal>
        <Popover.Content
          side="top"
          align="end"
          sideOffset={10}
          collisionPadding={12}
          className="z-[200] w-[310px] origin-bottom-right rounded-[18px] border border-white/[0.10] bg-[#101012]/96 p-3 shadow-[0_18px_60px_rgba(0,0,0,0.55)] backdrop-blur-xl outline-none data-[state=open]:animate-fade-in-up"
        >
          <div className="flex items-center justify-between px-1 pb-2.5">
            <div className="flex items-center gap-2">
              <div className="flex h-7 w-7 items-center justify-center rounded-full border border-white/[0.08] bg-white/[0.04] text-accent">
                <Cast size={14} />
              </div>
              <div>
                <p className="text-[11px] font-semibold uppercase tracking-[0.08em] text-white/75">
                  {isRu ? 'Устройства рядом' : 'Devices in LAN'}
                </p>
                <p className="text-[10px] text-white/35">
                  {isRu ? 'Один аккаунт · локальная сеть' : 'Same account · local network'}
                </p>
              </div>
            </div>
          </div>

          <div className="space-y-1.5">
            {/* This device */}
            <div className="flex items-center gap-2.5 rounded-[12px] border border-white/[0.08] bg-white/[0.04] px-3 py-2">
              <Laptop size={15} className="text-accent shrink-0" />
              <div className="min-w-0 flex-1">
                <p className="text-[12.5px] font-semibold text-white truncate">
                  {isRu ? 'Это устройство' : 'This device'}
                </p>
                <p className="text-[11px] text-white/45 truncate">
                  {currentTrack?.title ?? (isRu ? 'Ничего не играет' : 'Idle')}
                </p>
              </div>
            </div>

            {/* Discovered LAN peers */}
            {peers.length === 0 ? (
              <p className="px-2 py-3 text-center text-[11.5px] text-white/40">
                {isRu
                  ? 'Другие устройства с вашим аккаунтом не найдены'
                  : 'No other devices with your account found'}
              </p>
            ) : (
              peers.map((peer) => (
                <div
                  key={peer.deviceId}
                  className="rounded-[12px] border border-white/[0.07] bg-white/[0.03] px-3 py-2 space-y-2"
                >
                  <div className="flex items-center gap-2.5">
                    <Laptop
                      size={15}
                      className={`shrink-0 ${peer.isPlaying ? 'text-accent' : 'text-white/55'}`}
                    />
                    <div className="min-w-0 flex-1">
                      <p className="text-[12.5px] font-semibold text-white truncate">
                        {peer.deviceName}
                      </p>
                      <p className="text-[11px] text-white/45 truncate">
                        {peer.trackTitle
                          ? `${peer.trackArtist ? `${peer.trackArtist} — ` : ''}${peer.trackTitle}`
                          : isRu
                            ? 'В сети'
                            : 'Online'}
                      </p>
                    </div>
                  </div>

                  <div className="flex items-center justify-between gap-1.5">
                    <div className="flex items-center gap-1">
                      <button
                        type="button"
                        onClick={() => void onAction(peer, 'prev')}
                        className="p-1.5 rounded-lg text-white/60 hover:text-white hover:bg-white/[0.08] cursor-pointer"
                        title="Prev"
                      >
                        <SkipBack size={13} />
                      </button>
                      <button
                        type="button"
                        onClick={() => void onAction(peer, 'toggle')}
                        className="p-1.5 rounded-lg text-white/80 hover:text-white hover:bg-white/[0.1] cursor-pointer"
                        title={peer.isPlaying ? 'Pause' : 'Play'}
                      >
                        {peer.isPlaying ? <Pause size={13} /> : <Play size={13} />}
                      </button>
                      <button
                        type="button"
                        onClick={() => void onAction(peer, 'next')}
                        className="p-1.5 rounded-lg text-white/60 hover:text-white hover:bg-white/[0.08] cursor-pointer"
                        title="Next"
                      >
                        <SkipForward size={13} />
                      </button>
                    </div>

                    <div className="flex items-center gap-1.5">
                      {peer.trackUrn && (
                        <button
                          type="button"
                          onClick={() => void onPull(peer)}
                          className="px-2 py-1 rounded-lg text-[11px] font-medium bg-white/[0.06] text-white/80 hover:bg-white/[0.12] cursor-pointer"
                        >
                          {isRu ? 'Слушать тут' : 'Play here'}
                        </button>
                      )}
                      {currentTrack && (
                        <button
                          type="button"
                          onClick={() => void onTransfer(peer)}
                          className="px-2 py-1 rounded-lg text-[11px] font-semibold bg-accent text-[var(--color-accent-contrast)] hover:opacity-90 cursor-pointer"
                        >
                          {isRu ? 'Туда' : 'Transfer'}
                        </button>
                      )}
                    </div>
                  </div>
                </div>
              ))
            )}
          </div>
        </Popover.Content>
      </Popover.Portal>
    </Popover.Root>
  );
});
