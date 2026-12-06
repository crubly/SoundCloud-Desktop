import { useEffect, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useParams } from 'react-router-dom';
import { IdentityHub } from '../components/user/IdentityHub';
import type { TabId } from '../components/user/TabDock';
import { UserSearchBox } from '../components/user/UserSearchBox';
import {
  UserConnectionsTab,
  UserLikesTab,
  UserPlaylistsTab,
  UserPopularTab,
  UserSearchPlaylistsTab,
  UserSearchTracksTab,
  UserTracksTab,
} from '../components/user/UserTabs';
import { useEditableUserAura, useUserAura } from '../components/user/useUserAura';
import { fc } from '../lib/formatters';
import { useUser, useUserWebProfiles } from '../lib/hooks';
import { Loader2 } from '../lib/icons';
import { likedTracksCount } from '../lib/likes';
import { useAuthStore } from '../stores/auth';

/**
 * Какие табы поддерживают inline-поиск по контенту юзера. На followers/
 * following/likes контент принадлежит другим людям / SC owns it — локальный
 * trgm-поиск там не имеет смысла. На popular/tracks/playlists скоуп — наш.
 */
function isSearchableScope(tab: TabId): boolean {
  return tab === 'popular' || tab === 'tracks' || tab === 'playlists';
}

function searchableScopeLabelKey(tab: TabId): string {
  if (tab === 'playlists') return 'playlists';
  return 'tracks';
}

export function UserPage() {
  const { urn } = useParams<{ urn: string }>();
  const { t } = useTranslation();
  const currentUser = useAuthStore((s) => s.user);

  const [activeTab, setActiveTab] = useState<TabId>('popular');
  // Inline-поиск по контенту юзера. Debounce 350ms — баланс между "не лагает
  // на каждый символ" и "ощущается отзывчиво". Поиск работает только в
  // tracks/popular/playlists скоупах — в followers/following/likes контент
  // принадлежит другим юзерам/SC API, локальный фильтр там бессмысленен.
  const [searchInput, setSearchInput] = useState('');
  const [debouncedSearch, setDebouncedSearch] = useState('');
  useEffect(() => {
    const handler = setTimeout(() => setDebouncedSearch(searchInput.trim()), 350);
    return () => clearTimeout(handler);
  }, [searchInput]);
  // При смене таба чистим поиск — иначе при переходе followers→tracks инпут
  // покажет старую строку, у которой уже был отдельный контекст. activeTab —
  // именно триггер эффекта, тело его не читает.
  // biome-ignore lint/correctness/useExhaustiveDependencies: activeTab is the trigger
  useEffect(() => {
    setSearchInput('');
    setDebouncedSearch('');
  }, [activeTab]);

  const { data: user, isLoading: userLoading } = useUser(urn);
  const { data: webProfiles } = useUserWebProfiles(urn);

  const isOwnProfile = !!user && currentUser?.urn === user.urn;

  const readonly = useUserAura(urn, false);
  const editable = useEditableUserAura(urn, false);

  const aura = isOwnProfile ? editable.aura : readonly.aura;

  const tabs = useMemo(() => {
    if (!user) return [] as const;
    return [
      { id: 'popular' as const, label: t('user.popular'), count: undefined },
      { id: 'tracks' as const, label: t('user.tracks'), count: user.track_count },
      { id: 'playlists' as const, label: t('user.playlists'), count: user.playlist_count },
      { id: 'likes' as const, label: t('user.likes'), count: likedTracksCount(user) },
      { id: 'followers' as const, label: t('user.followers'), count: user.followers_count },
      { id: 'following' as const, label: t('user.following'), count: user.followings_count },
    ] as const;
  }, [user, t]);

  if (userLoading || !user) {
    return (
      <div className="relative w-full min-h-screen flex items-center justify-center">
        <Loader2 size={28} className="text-white/30 animate-spin" />
      </div>
    );
  }

  return (
    <div className="relative w-full min-h-screen">
      <div className="relative z-10 w-full max-w-[1480px] mx-auto px-4 md:px-8 pt-8 md:pt-12 pb-32">
        <IdentityHub
          user={user}
          webProfiles={webProfiles}
          aura={aura}
          isOwnProfile={isOwnProfile}
        />

        <div className="mt-8 mb-5 flex flex-col md:flex-row md:items-center md:justify-between gap-3">
          <div className="inline-flex items-center gap-1 p-1 rounded-[var(--radius-ui)] bg-white/[0.04] border border-white/[0.07] overflow-x-auto max-w-full [&::-webkit-scrollbar]:hidden [scrollbar-width:none]">
            {tabs.map((tab) => {
              const isActive = tab.id === activeTab;
              return (
                <button
                  key={tab.id}
                  type="button"
                  onClick={() => setActiveTab(tab.id)}
                  className={`inline-flex items-center gap-1.5 px-3 py-1.5 rounded-[var(--radius-ui)] text-[12.5px] font-medium whitespace-nowrap transition-colors duration-200 cursor-pointer ${
                    isActive
                      ? 'bg-white/[0.11] text-white'
                      : 'text-white/55 hover:text-white/85'
                  }`}
                >
                  <span>{tab.label}</span>
                  {tab.count != null && (
                    <span className="text-[11px] tabular-nums text-white/35">{fc(tab.count)}</span>
                  )}
                </button>
              );
            })}
          </div>
          <div className="md:max-w-sm md:w-72 w-full">
            <UserSearchBox
              value={searchInput}
              onChange={setSearchInput}
              scopeLabel={t(`user.${searchableScopeLabelKey(activeTab)}`)}
              disabled={!isSearchableScope(activeTab)}
            />
          </div>
        </div>

        <div className="rounded-[var(--radius-ui)] border border-white/[0.06] bg-white/[0.02] p-2 md:p-4">
            {(() => {
              const searching = !!debouncedSearch && isSearchableScope(activeTab);
              if (searching && (activeTab === 'tracks' || activeTab === 'popular')) {
                return <UserSearchTracksTab urn={urn!} aura={aura} query={debouncedSearch} />;
              }
              if (searching && activeTab === 'playlists') {
                return <UserSearchPlaylistsTab urn={urn!} query={debouncedSearch} />;
              }
              if (activeTab === 'popular') return <UserPopularTab urn={urn!} aura={aura} />;
              if (activeTab === 'tracks') return <UserTracksTab urn={urn!} aura={aura} />;
              if (activeTab === 'playlists') return <UserPlaylistsTab urn={urn!} />;
              if (activeTab === 'likes') return <UserLikesTab urn={urn!} aura={aura} />;
              if (activeTab === 'followers')
                return <UserConnectionsTab urn={urn!} mode="followers" />;
              if (activeTab === 'following')
                return <UserConnectionsTab urn={urn!} mode="followings" />;
              return null;
            })()}
        </div>
      </div>
    </div>
  );
}
