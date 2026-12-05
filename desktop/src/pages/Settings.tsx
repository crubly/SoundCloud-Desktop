import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { SETTINGS_CATEGORIES, type SettingsCategoryId } from '../components/settings/registry';
import { SettingsFrame } from '../components/settings/SettingsFrame';
import { SettingsNav } from '../components/settings/SettingsNav';
import { useTouchBarSupported } from '../lib/touchbar';

export function Settings() {
  const { t } = useTranslation();
  const touchBarSupported = useTouchBarSupported();
  const [active, setActive] = useState<SettingsCategoryId>('general');
  // The Touch Bar tab only exists on hardware that actually has one.
  const categories = SETTINGS_CATEGORIES.filter((c) =>
    c.id === 'touchbar' ? touchBarSupported : true,
  );
  const category = categories.find((c) => c.id === active) ?? categories[0];
  const Body = category.Body;

  return (
    <SettingsFrame>
      <div className="mx-auto flex max-w-[1080px] flex-col gap-6 px-6 pt-10 pb-32 md:flex-row md:gap-8 md:px-8 md:pt-14">
        <SettingsNav categories={categories} active={active} onChange={setActive} />
        <div className="flex-1 min-w-0">
          <h1 className="text-[32px] font-bold tracking-tight leading-none text-white mb-7">
            {t(category.labelKey)}
          </h1>
          <div key={active} className="space-y-5 page-blur-enter">
            <Body />
          </div>
        </div>
      </div>
    </SettingsFrame>
  );
}
