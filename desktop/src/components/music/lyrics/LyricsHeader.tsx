import React from 'react';
import { useTranslation } from 'react-i18next';
import { PanelLeftClose, PanelLeftOpen, X } from '../../../lib/icons';
import type { LyricsPanelTab } from '../../../stores/lyrics';

const TabButton = React.memo(
  ({
    active,
    children,
    onClick,
  }: {
    active: boolean;
    children: React.ReactNode;
    onClick: () => void;
  }) => (
    <button
      type="button"
      onClick={onClick}
      aria-pressed={active}
      className={`h-8 rounded-md px-3 text-xs font-semibold transition-colors active:scale-95 cursor-pointer ${
        active ? 'bg-white/10 text-white' : 'text-white/65 hover:text-white'
      }`}
    >
      {children}
    </button>
  ),
);

const headerButton =
  'grid size-9 place-items-center rounded-lg text-white/65 hover:text-white hover:bg-white/[0.08] transition-colors active:scale-95 cursor-pointer';

interface LyricsHeaderProps {
  tab: LyricsPanelTab;
  rightPanelOpen: boolean;
  onSelectTab: (tab: LyricsPanelTab) => void;
  onTogglePanel: () => void;
  onClose: () => void;
}

export const LyricsHeader = React.memo(
  ({ tab, rightPanelOpen, onSelectTab, onTogglePanel, onClose }: LyricsHeaderProps) => {
    const { t } = useTranslation();
    return (
      <div
        className="relative z-20 flex h-14 shrink-0 items-center justify-end border-b border-white/10 bg-[#121214] px-3 sm:px-5"
        data-tauri-drag-region
      >
        <div className="absolute left-1/2 -translate-x-1/2 inline-flex items-center gap-0.5 rounded-lg bg-[#09090a] p-0.5">
          <TabButton
            active={rightPanelOpen && tab === 'lyrics'}
            onClick={() => onSelectTab('lyrics')}
          >
            {t('track.lyrics')}
          </TabButton>
          <TabButton
            active={rightPanelOpen && tab === 'comments'}
            onClick={() => onSelectTab('comments')}
          >
            {t('track.comments')}
          </TabButton>
        </div>

        <div className="flex items-center gap-1">
          <button
            type="button"
            onClick={onTogglePanel}
            aria-expanded={rightPanelOpen}
            title={rightPanelOpen ? t('track.hidePanel') : t('track.showPanel')}
            className={headerButton}
          >
            {rightPanelOpen ? <PanelLeftClose size={17} /> : <PanelLeftOpen size={17} />}
          </button>
          <button
            type="button"
            onClick={onClose}
            title={t('common.close')}
            className={headerButton}
          >
            <X size={18} />
          </button>
        </div>
      </div>
    );
  },
);
