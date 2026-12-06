import React, { useEffect } from 'react';
import { useMountTransition } from '../../lib/hooks';
import { useLyricsStore } from '../../stores/lyrics';
import { usePlayerStore } from '../../stores/player';
import { useSettingsStore } from '../../stores/settings';
import { LyricsBackdrop } from './lyrics/LyricsBackdrop';
import { LyricsHeader } from './lyrics/LyricsHeader';
import { LyricsPane } from './lyrics/LyricsPane';
import { LyricsVisualizer } from './lyrics/LyricsVisualizer';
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
  const track = usePlayerStore((s) => s.currentTrack);
  const visualizerEnabled = useSettingsStore((s) => s.lyricsVisualizer);
  const hideTuning = useSettingsStore((s) => s.fullscreenHideTuning);

  // Keep the panel mounted while the exit animation plays (380ms) so closing
  // fades out instead of cutting instantly.
  const { mounted, closing } = useMountTransition(open, 380);

  useEffect(() => {
    if (!open) return;
    const handler = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && !e.defaultPrevented) close();
    };
    window.addEventListener('keydown', handler);
    return () => window.removeEventListener('keydown', handler);
  }, [open, close]);

  if (!mounted || !track) return null;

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
      <LyricsBackdrop artworkUrl={track.artwork_url} />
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
          key="split"
          className="lyrics-content-enter relative z-10 isolate mx-auto grid min-h-0 w-full max-w-[1640px] flex-1 grid-cols-[minmax(0,4fr)_minmax(0,6fr)] gap-[clamp(20px,4vw,70px)] px-[clamp(24px,6vw,104px)]"
        >
          <div className="min-w-0 min-h-0">
            <TrackColumn track={track} hideTuning={hideTuning} />
          </div>

          <div className="relative @container flex min-h-0 min-w-0 flex-col">
            <div key={tab} className="lyrics-content-enter flex min-h-0 flex-1 flex-col">
              {tab === 'comments' ? (
                <TimedCommentsRail trackUrn={track.urn} />
              ) : (
                <LyricsPane track={track} />
              )}
            </div>
          </div>
        </div>
      ) : (
        <div
          key="solo"
          className="lyrics-content-enter relative z-10 flex-1 flex items-center justify-center min-h-0"
          style={{ isolation: 'isolate' }}
        >
          <TrackColumn track={track} layout="side" hideTuning={hideTuning} />
        </div>
      )}
    </div>
  );
});
