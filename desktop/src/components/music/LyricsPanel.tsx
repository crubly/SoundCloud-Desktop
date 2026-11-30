import React, { useEffect, useRef } from 'react';
import { useMountTransition } from '../../lib/hooks';
import { useLyricsStore } from '../../stores/lyrics';
import { usePlayerStore } from '../../stores/player';
import { useSettingsStore } from '../../stores/settings';
import { LyricsBackdrop } from './lyrics/LyricsBackdrop';
import { LyricsHeader } from './lyrics/LyricsHeader';
import { LyricsPane } from './lyrics/LyricsPane';
import { LyricsVisualizer } from './lyrics/LyricsVisualizer';
import { SplitDivider } from './lyrics/SplitDivider';
import { TimedCommentsRail } from './lyrics/TimedComments';
import { TrackColumn } from './lyrics/TrackColumn';

export const LyricsPanel = React.memo(() => {
  const open = useLyricsStore((s) => s.open);
  const close = useLyricsStore((s) => s.close);
  const tab = useLyricsStore((s) => s.tab);
  const setTab = useLyricsStore((s) => s.setTab);
  const rightPanelOpen = useLyricsStore((s) => s.rightPanelOpen);
  const setRightPanelOpen = useLyricsStore((s) => s.setRightPanelOpen);
  const toggleRightPanel = useLyricsStore((s) => s.toggleRightPanel);
  const splitRatio = useLyricsStore((s) => s.splitRatio);
  const setSplitRatio = useLyricsStore((s) => s.setSplitRatio);
  const track = usePlayerStore((s) => s.currentTrack);
  const splitLayoutRef = useRef<HTMLDivElement>(null);
  const visualizerEnabled = useSettingsStore((s) => s.lyricsVisualizer);
  const hideTuning = useSettingsStore((s) => s.fullscreenHideTuning);

  // Keep the panel mounted while the exit animation plays (260ms) so closing
  // fades out instead of cutting instantly.
  const { mounted, closing } = useMountTransition(open, 260);

  useEffect(() => {
    if (!open) return;
    const handler = (e: KeyboardEvent) => {
      if (e.key === 'Escape') close();
    };
    window.addEventListener('keydown', handler);
    return () => window.removeEventListener('keydown', handler);
  }, [open, close]);

  if (!mounted || !track) return null;

  const splitPercent = splitRatio * 100;

  return (
    <div
      className={`fixed inset-0 z-[60] flex flex-col overflow-hidden bg-[#09090a] lyrics-screen ${
        closing ? 'lyrics-panel-exit' : 'lyrics-panel-enter'
      }`}
      style={
        {
          '--color-accent': '#e7e7e7',
          '--color-accent-contrast': '#111111',
          '--color-accent-glow': 'transparent',
        } as React.CSSProperties
      }
    >
      <LyricsBackdrop />
      {visualizerEnabled && <LyricsVisualizer />}

      <LyricsHeader
        tab={tab}
        rightPanelOpen={rightPanelOpen}
        onSelectTab={(next) => {
          setTab(next);
          setRightPanelOpen(true);
        }}
        onTogglePanel={toggleRightPanel}
        onClose={close}
      />

      {rightPanelOpen ? (
        <div
          ref={splitLayoutRef}
          className="relative z-10 grid flex-1 min-h-0"
          style={{
            isolation: 'isolate',
            gridTemplateColumns: `${splitPercent}% ${100 - splitPercent}%`,
          }}
        >
          <div className="min-w-0 min-h-0">
            <TrackColumn track={track} hideTuning={hideTuning} />
          </div>

          <SplitDivider
            splitRatio={splitRatio}
            onChange={setSplitRatio}
            layoutRef={splitLayoutRef}
          />

          <div className="min-w-0 min-h-0 flex flex-col relative @container bg-[#121214]">
            {tab === 'comments' ? (
              <TimedCommentsRail trackUrn={track.urn} />
            ) : (
              <LyricsPane track={track} />
            )}
          </div>
        </div>
      ) : (
        <div
          className="relative z-10 flex-1 flex items-center justify-center min-h-0"
          style={{ isolation: 'isolate' }}
        >
          <TrackColumn track={track} layout="side" hideTuning={hideTuning} />
        </div>
      )}
    </div>
  );
});
