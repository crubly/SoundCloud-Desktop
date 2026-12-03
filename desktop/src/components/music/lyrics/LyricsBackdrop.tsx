import React from 'react';
import { getWallpaperUrl } from '../../../lib/cache';
import { art } from '../../../lib/formatters';
import { useSettingsStore } from '../../../stores/settings';

export const LyricsBackdrop = React.memo(({ artworkUrl }: { artworkUrl?: string | null }) => {
  const wallpaper = useSettingsStore((s) => s.backgroundImage);
  const image = art(artworkUrl, 't200x200') || (wallpaper ? getWallpaperUrl(wallpaper) : null);

  return (
    <div className="lyrics-backdrop" aria-hidden="true">
      {image && <img src={image} alt="" decoding="async" />}
    </div>
  );
});
