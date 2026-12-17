import appIcon from '../../../src-tauri/icons/icon.png';
import { useUpdaterStore } from '../../lib/updater';

export function UpdateOverlay() {
  const { updating, percent, error } = useUpdaterStore();

  if (!updating && !error) return null;

  return (
    <div
      className="fixed inset-0 z-[9999] flex flex-col items-center justify-between bg-[#08080a] px-8 py-12 select-none"
      data-tauri-drag-region
    >
      <div />

      <div className="flex flex-col items-center gap-5">
        <img
          src={appIcon}
          alt="SoundCloud"
          className="h-24 w-24 rounded-[22px] shadow-2xl shadow-black/60"
          draggable={false}
        />
        {error && (
          <div className="max-w-md rounded-xl border border-red-500/25 bg-red-500/10 px-4 py-3 text-center text-xs text-red-200">
            {error}
          </div>
        )}
      </div>

      <div className="w-full max-w-sm space-y-2.5">
        <div className="h-1.5 w-full overflow-hidden rounded-full bg-white/[0.1]">
          <div
            className="h-full rounded-full bg-white transition-[width] duration-200 ease-out"
            style={{ width: `${Math.max(2, Math.min(100, percent))}%` }}
          />
        </div>
        <div className="text-center text-xs font-medium tabular-nums text-white/60">
          {percent}%
        </div>
      </div>
    </div>
  );
}
