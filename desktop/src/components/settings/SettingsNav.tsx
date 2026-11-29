import { useTranslation } from 'react-i18next';
import type { SettingsCategory, SettingsCategoryId } from './registry';

export function SettingsNav({
  categories,
  active,
  onChange,
}: {
  categories: SettingsCategory[];
  active: SettingsCategoryId;
  onChange: (id: SettingsCategoryId) => void;
}) {
  const { t } = useTranslation();
  return (
    <nav className="min-w-0 md:w-[196px] md:shrink-0">
      <div className="flex gap-1 overflow-x-auto scrollbar-hide md:sticky md:top-14 md:flex-col">
        {categories.map((c) => {
          const on = c.id === active;
          return (
            <button
              key={c.id}
              type="button"
              aria-current={on ? 'true' : undefined}
              onClick={() => onChange(c.id)}
              className={`flex h-10 shrink-0 items-center gap-2.5 rounded-lg px-3 text-left text-sm transition-colors active:scale-[0.98] cursor-pointer ${
                on
                  ? 'bg-white/10 font-semibold text-white'
                  : 'text-white/65 hover:bg-white/5 hover:text-white'
              }`}
            >
              <span className="flex size-5 shrink-0 items-center justify-center">{c.icon}</span>
              <span className="truncate">{t(c.labelKey)}</span>
            </button>
          );
        })}
      </div>
    </nav>
  );
}
