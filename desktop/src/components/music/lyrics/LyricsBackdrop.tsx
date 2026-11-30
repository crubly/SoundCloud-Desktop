import React from 'react';
import { getWallpaperUrl } from '../../../lib/cache';
import { useSettingsStore } from '../../../stores/settings';

export const LyricsBackdrop = React.memo(() => {
  const wallpaper = useSettingsStore((s) => s.backgroundImage);
  const wallpaperUrl = wallpaper ? getWallpaperUrl(wallpaper) : null;
  if (!wallpaperUrl) return null;

  return (
    <img
      src={wallpaperUrl}
      alt=""
      aria-hidden="true"
      decoding="async"
      className="pointer-events-none absolute inset-0 size-full object-cover opacity-[0.09] grayscale"
    />
  );
});
