import React from 'react';
import { getWallpaperUrl } from '../../../lib/cache';
import { art } from '../../../lib/formatters';
import { usePlayerStore } from '../../../stores/player';
import { useSettingsStore } from '../../../stores/settings';

export const LyricsBackdrop = React.memo(({ artworkUrl }: { artworkUrl?: string | null }) => {
  const wallpaper = useSettingsStore((s) => s.backgroundImage);
  const isPlaying = usePlayerStore((s) => s.isPlaying);
  const image = art(artworkUrl, 't200x200') || (wallpaper ? getWallpaperUrl(wallpaper) : null);

  return (
    <div
      className="lyrics-backdrop"
      data-playing={isPlaying ? 'true' : 'false'}
      aria-hidden="true"
    >
      {image && (
        <div key={image} className="lyrics-backdrop-stage">
          <img
            src={image}
            alt=""
            decoding="async"
            className="lyrics-backdrop-img lyrics-backdrop-a"
          />
          <img
            src={image}
            alt=""
            decoding="async"
            className="lyrics-backdrop-img lyrics-backdrop-b"
          />
        </div>
      )}
    </div>
  );
});
