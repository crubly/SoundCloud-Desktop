import React from 'react';
import { useTranslation } from 'react-i18next';
import { useShallow } from 'zustand/shallow';
import { ListMusic, Trash2, X } from '../../lib/icons';
import { usePlayerStore } from '../../stores/player';
import { NowPlayingCard } from './queue/NowPlayingCard';
import { QueueList } from './queue/QueueList';

export const QueuePanel = React.memo(
  ({ open, onClose }: { open: boolean; onClose: () => void }) => {
    const { t } = useTranslation();
    const { currentTrack, queueLength, queueIndex, isPlaying } = usePlayerStore(
      useShallow((s) => ({
        currentTrack: s.currentTrack,
        queueLength: s.queue.length,
        queueIndex: s.queueIndex,
        isPlaying: s.isPlaying,
      })),
    );

    const upNextCount = queueLength - queueIndex - 1;

    return (
      <>
        {/* Backdrop */}
        <div
          className={`fixed inset-0 bg-black/45 z-40 transition-opacity duration-200 motion-reduce:transition-none ${
            open ? 'opacity-100' : 'opacity-0 pointer-events-none'
          }`}
          onClick={onClose}
        />

        {/* Panel */}
        <div
          className="fixed inset-y-0 right-0 w-full max-w-[360px] z-50 border-l border-white/10 bg-[#121214] shadow-2xl shadow-black/50 transition-[transform,visibility] duration-300 ease-[var(--ease-apple)] motion-reduce:transition-none"
          style={{
            transform: open ? 'translateX(0)' : 'translateX(100%)',
            visibility: open ? 'visible' : 'hidden',
          }}
        >
          <div className="flex h-full min-h-0 flex-col">
            {/* Header */}
            <div
              className="flex items-center justify-between gap-3 border-b border-white/10 px-5 py-4"
              data-tauri-drag-region
            >
              <h2 className="text-[17px] font-semibold tracking-tight text-white/95">
                {t('player.queue')}
              </h2>
              <div className="flex items-center gap-1">
                {queueLength > 0 && (
                  <button
                    type="button"
                    onClick={() => usePlayerStore.getState().clearQueue()}
                    className="h-8 px-2.5 rounded-md text-xs text-white/60 hover:text-white hover:bg-white/[0.08] transition-colors active:scale-95 cursor-pointer flex items-center gap-1.5"
                  >
                    <Trash2 size={12} />
                    {t('player.clearQueue')}
                  </button>
                )}
                <button
                  type="button"
                  onClick={onClose}
                  title={t('common.close')}
                  className="size-8 rounded-md flex items-center justify-center text-white/60 hover:text-white hover:bg-white/[0.08] transition-colors active:scale-95 cursor-pointer"
                >
                  <X size={16} />
                </button>
              </div>
            </div>

            {/* Now Playing */}
            {currentTrack && (
              <div className="px-4 pt-4 pb-2">
                <p className="text-xs text-white/60 font-medium mb-2 px-1">
                  {t('player.nowPlaying')}
                </p>
                <NowPlayingCard />
              </div>
            )}

            {/* Up Next */}
            <div className="flex-1 min-h-0 overflow-y-auto overscroll-contain scrollbar-hide px-4 pb-4">
              {upNextCount > 0 && (
                <>
                  <p className="text-xs text-white/60 font-medium mb-2 mt-3 px-1 tabular-nums">
                    {t('player.upNext')} · {upNextCount}
                  </p>
                  <QueueList
                    startIndex={queueIndex + 1}
                    queueIndex={queueIndex}
                    isPlaying={isPlaying}
                  />
                </>
              )}

              {queueLength === 0 && (
                <div className="flex flex-col items-center justify-center h-full gap-3 text-center px-8">
                  <div className="size-12 rounded-xl bg-white/[0.06] flex items-center justify-center">
                    <ListMusic size={24} className="text-white/40" />
                  </div>
                  <div>
                    <p className="text-sm text-white/85 font-medium">{t('player.queueEmpty')}</p>
                    <p className="text-xs text-white/60 mt-1 leading-relaxed max-w-[200px]">
                      {t('player.queueEmptyHint')}
                    </p>
                  </div>
                </div>
              )}
            </div>
          </div>
        </div>
      </>
    );
  },
);
