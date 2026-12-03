import { Cloud, Sparkles, Type } from 'lucide-react';
import { memo, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { Youtube } from '../../lib/icons';
import { useSearchPrefsStore } from '../../stores/searchPrefs';

export const SearchControls = memo(function SearchControls({
  showSources,
  children,
}: {
  showSources: boolean;
  children: ReactNode;
}) {
  const { t } = useTranslation();
  const mode = useSearchPrefsStore((s) => s.mode);
  const setMode = useSearchPrefsStore((s) => s.setMode);
  const source = useSearchPrefsStore((s) => s.source);
  const setSource = useSearchPrefsStore((s) => s.setSource);

  const pickMode = (next: 'text' | 'vibe') => {
    setMode(next);
    setSource('db');
  };

  return (
    <div className="flex min-w-0 items-center gap-1">
      {showSources && (
        <>
          <div className="mr-1 flex shrink-0 items-center gap-0.5">
            <SearchOption
              active={mode === 'text' && source === 'db'}
              onClick={() => pickMode('text')}
              icon={<Type size={14} />}
              label={t('search.mode.text')}
            />
            <SearchOption
              active={mode === 'vibe' && source === 'db'}
              onClick={() => pickMode('vibe')}
              icon={<Sparkles size={14} />}
              label={t('search.mode.vibe')}
            />
          </div>
          <SearchOption
            active={source === 'sc'}
            onClick={() => setSource(source === 'sc' ? 'db' : 'sc')}
            icon={<Cloud size={15} />}
            label={t('search.source.sc')}
            showLabel
          />
        </>
      )}
      {children}
      {showSources && (
        <SearchOption
          active={source === 'yt'}
          onClick={() => setSource(source === 'yt' ? 'db' : 'yt')}
          icon={<Youtube size={15} />}
          label={t('search.source.yt')}
          showLabel
        />
      )}
    </div>
  );
});

function SearchOption({
  active,
  onClick,
  icon,
  label,
  showLabel = false,
}: {
  active: boolean;
  onClick: () => void;
  icon: ReactNode;
  label: string;
  showLabel?: boolean;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={label}
      title={label}
      aria-pressed={active}
      className="inline-flex h-8 shrink-0 cursor-pointer items-center justify-center gap-1.5 rounded-lg px-2 text-xs font-medium text-white/60 transition-colors hover:bg-white/10 hover:text-white aria-pressed:bg-white/15 aria-pressed:text-white"
    >
      {icon}
      {showLabel && <span className="hidden @min-[760px]:inline">{label}</span>}
    </button>
  );
}
