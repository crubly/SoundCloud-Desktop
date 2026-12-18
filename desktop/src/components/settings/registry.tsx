import type { ReactNode } from 'react';
import { Database, Globe, Headphones, Laptop, Link, Sparkles } from '../../lib/icons';
import { AccountCard } from './cards/AccountCard';
import { AudioDeviceCard } from './cards/AudioDeviceCard';
import { BarCard } from './cards/BarCard';
import { CacheCard } from './cards/CacheCard';
import { DiscordCard } from './cards/DiscordCard';
import { EffectsCard } from './cards/EffectsCard';
import { LanguageCard } from './cards/LanguageCard';
import { PerformanceCard } from './cards/PerformanceCard';
import { PlaybackCard } from './cards/PlaybackCard';
import { SoundForgeCard } from './cards/SoundForgeCard';
import { StartupCard } from './cards/StartupCard';
import { UpdatesCard } from './cards/UpdatesCard';
import { ThemeCard } from './cards/ThemeCard';
import { TouchBarCard } from './cards/TouchBarCard';

export type SettingsCategoryId =
  | 'general'
  | 'appearance'
  | 'audio'
  | 'integrations'
  | 'storage'
  | 'touchbar';

export interface SettingsCategory {
  id: SettingsCategoryId;
  labelKey: string;
  icon: ReactNode;
  Body: () => ReactNode;
}

/** The settings map — one entry per left-rail category, each composing small cards.
 *  (No account / connection categories — this build has no auth or backend.) */
export const SETTINGS_CATEGORIES: SettingsCategory[] = [
  {
    id: 'general',
    labelKey: 'settings.catGeneral',
    icon: <Globe size={17} />,
    Body: () => (
      <>
        <AccountCard />
        <LanguageCard />
        <StartupCard />
        <UpdatesCard />
      </>
    ),
  },
  {
    id: 'appearance',
    labelKey: 'settings.catAppearance',
    icon: <Sparkles size={17} />,
    Body: () => (
      <>
        <ThemeCard />
        <PerformanceCard />
        <BarCard />
      </>
    ),
  },
  {
    id: 'audio',
    labelKey: 'settings.catAudio',
    icon: <Headphones size={17} />,
    Body: () => (
      <>
        <PlaybackCard />
        <EffectsCard />
        <AudioDeviceCard />
      </>
    ),
  },
  {
    id: 'integrations',
    labelKey: 'settings.catIntegrations',
    icon: <Link size={17} />,
    Body: () => (
      <>
        <DiscordCard />
      </>
    ),
  },
  {
    id: 'storage',
    labelKey: 'settings.catStorage',
    icon: <Database size={17} />,
    Body: () => (
      <>
        <SoundForgeCard />
        <CacheCard />
      </>
    ),
  },
  {
    id: 'touchbar',
    labelKey: 'settings.catTouchBar',
    icon: <Laptop size={17} />,
    Body: () => <TouchBarCard />,
  },
];
