import { useTranslation } from 'react-i18next';
import { Search, X } from '../../lib/icons';

export function LibrarySearch({
  value,
  onChange,
  label,
}: {
  value: string;
  onChange: (value: string) => void;
  label: string;
}) {
  const { t } = useTranslation();
  return (
    <div className="catalog-search">
      <Search size={15} className="shrink-0" />
      <input
        type="text"
        value={value}
        onChange={(event) => onChange(event.target.value)}
        placeholder={label}
        aria-label={label}
      />
      {value && (
        <button
          type="button"
          onClick={() => onChange('')}
          aria-label={t('catalog.clearSearch')}
          className="shrink-0 cursor-pointer"
        >
          <X size={14} />
        </button>
      )}
    </div>
  );
}
