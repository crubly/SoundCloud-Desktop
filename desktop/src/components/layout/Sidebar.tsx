import { useQuery } from '@tanstack/react-query';
import { memo, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { NavLink, useNavigate } from 'react-router-dom';
import { changeAppLanguage } from '../../i18n';
import { api } from '../../lib/api';
import { art } from '../../lib/formatters';
import {
  Disc3,
  Download,
  Globe,
  Home,
  LayoutGrid,
  ListMusic,
  MicVocal,
  Music,
  PanelLeftClose,
  PanelLeftOpen,
  Plus,
  Radio,
  Search,
  Settings,
  Star,
  Users,
} from '../../lib/icons';
import { isMac } from '../../lib/platform';
import { useUpdaterStore } from '../../lib/updater';
import { useAuthStore } from '../../stores/auth';
import { useLocalPlaylists } from '../../stores/playlists';
import { useSettingsStore } from '../../stores/settings';
import { CreatePlaylistDialog } from '../music/CreatePlaylistDialog';

const mainLinks = [
  ['/home', Home, 'nav.home'],
  ['/new', LayoutGrid, 'sidebar.new'],
  ['/radio', Radio, 'sidebar.radio'],
  ['/search', Search, 'nav.search'],
] as const;

const libraryLinks = [
  ['/library/artists', MicVocal, 'sidebar.artists'],
  ['/library/albums', Disc3, 'sidebar.albums'],
  ['/library/songs', Music, 'sidebar.songs'],
  ['/offline', Download, 'nav.offline'],
] as const;

function SidebarLink({ to, label, icon }: { to: string; label: string; icon: ReactNode }) {
  return (
    <NavLink end to={to} title={label} aria-label={label} className="sidebar-link">
      <span className="sidebar-link-icon">{icon}</span>
      <span className="sidebar-label truncate">{label}</span>
    </NavLink>
  );
}

export const Sidebar = memo(function Sidebar() {
  const { t, i18n } = useTranslation();
  const navigate = useNavigate();
  const user = useAuthStore((state) => state.user);
  const collapsed = useSettingsStore((state) => state.sidebarCollapsed);
  const toggleSidebar = useSettingsStore((state) => state.toggleSidebar);
  const saved = useSettingsStore((state) => state.pinnedPlaylists);
  const local = useLocalPlaylists((state) => state.playlists);
  const userAvatar = art(user?.avatar_url, 'small');

  const { data: remotePlaylistsData } = useQuery({
    queryKey: ['me', 'playlists'],
    queryFn: () =>
      api<{
        collection: Array<{
          urn: string;
          title: string;
          artwork_url?: string | null;
          tracks?: Array<{ artwork_url?: string | null }>;
        }>;
      }>('/me/playlists?page=1&page_size=100'),
    enabled: Boolean(user?.urn),
    staleTime: 60_000,
  });

  const seenPlaylistUrns = new Set<string>();
  const playlistLinks = [
    ...(remotePlaylistsData?.collection ?? []).map((p) => ({
      urn: p.urn,
      title: p.title,
      artworkUrl: p.artwork_url ?? p.tracks?.find((t) => t.artwork_url)?.artwork_url ?? undefined,
    })),
    ...local.map(({ urn, title, tracks }) => ({
      urn,
      title,
      artworkUrl: tracks.find((track) => track.artwork_url)?.artwork_url,
    })),
    ...saved,
  ].filter((item) => {
    if (!item.urn || seenPlaylistUrns.has(item.urn)) return false;
    seenPlaylistUrns.add(item.urn);
    return true;
  });
  const collapseLabel = collapsed ? t('nav.expand') : t('nav.collapse');
  const { updateInfo, updating, startUpdate } = useUpdaterStore();

  return (
    <aside className="liquid-sidebar flex h-full shrink-0 flex-col overflow-hidden select-none">
      <div
        className={`sidebar-top flex h-13 shrink-0 items-center justify-end px-3 ${isMac() ? 'sidebar-top-mac' : ''}`}
        data-tauri-drag-region
      >
        <button
          type="button"
          className="sidebar-tool"
          onClick={toggleSidebar}
          title={collapseLabel}
          aria-label={collapseLabel}
        >
          {collapsed ? <PanelLeftOpen size={17} /> : <PanelLeftClose size={17} />}
        </button>
      </div>

      <div className="space-y-4 flex-1 overflow-y-auto overflow-x-hidden scrollbar-hide px-2.5 pb-3">
        <nav className="space-y-0.5">
          {updateInfo?.available && (
            <button
              type="button"
              disabled={updating}
              onClick={() => void startUpdate()}
              className="mb-1 flex w-full items-center gap-2.5 rounded-xl border border-blue-400/30 bg-blue-500/20 px-2.5 py-2 text-[13px] font-semibold text-blue-100 transition hover:bg-blue-500/30 disabled:opacity-50 cursor-pointer"
              title={`${t('common.update', 'Update')} v${updateInfo.latestVersion}`}
            >
              <Download size={17} className="shrink-0 text-blue-300" />
              {!collapsed && (
                <span className="truncate">
                  {t('common.update', 'Update')} v{updateInfo.latestVersion}
                </span>
              )}
            </button>
          )}
          {mainLinks.map(([to, Icon, key]) => (
            <SidebarLink key={to} to={to} label={t(key)} icon={<Icon size={17} />} />
          ))}
        </nav>

        <nav className="space-y-0.5" aria-label={t('nav.library')}>
          <p className="sidebar-label px-2.5 pb-1 text-xs font-medium text-white/50">
            {t('nav.library')}
          </p>
          {libraryLinks.map(([to, Icon, key]) => (
            <SidebarLink key={to} to={to} label={t(key)} icon={<Icon size={17} />} />
          ))}
        </nav>

        <nav className="space-y-0.5" aria-label={t('sidebar.playlists')}>
          <div className="sidebar-playlists-header flex min-h-7 items-center justify-between gap-1 pl-2.5">
            <p className="sidebar-label truncate text-xs font-medium text-white/50">
              {t('sidebar.playlists')}
            </p>
            <CreatePlaylistDialog
              onCreated={(urn) => navigate(`/playlist/${encodeURIComponent(urn)}`)}
            >
              <button
                type="button"
                className="sidebar-tool"
                title={t('playlist.newPlaylist')}
                aria-label={t('playlist.newPlaylist')}
              >
                <Plus size={17} />
              </button>
            </CreatePlaylistDialog>
          </div>
          <SidebarLink
            to="/library/playlists"
            label={t('sidebar.allPlaylists')}
            icon={<ListMusic size={17} />}
          />
          <SidebarLink
            to="/library/likes"
            label={t('sidebar.favouriteSongs')}
            icon={<Star size={17} />}
          />
          {playlistLinks.map(({ urn, title, artworkUrl }) => {
            const cover = art(artworkUrl, 'small');
            return (
              <SidebarLink
                key={urn}
                to={`/playlist/${encodeURIComponent(urn)}`}
                label={title}
                icon={
                  cover ? (
                    <img
                      src={cover}
                      alt=""
                      className="size-5 rounded object-cover"
                      loading="lazy"
                    />
                  ) : (
                    <ListMusic size={17} />
                  )
                }
              />
            );
          })}
        </nav>
      </div>

      <div className="sidebar-footer flex items-center justify-between gap-1 border-t border-white/[0.07] px-3 py-2.5">
        {user?.urn ? (
          <button
            type="button"
            className="sidebar-tool"
            onClick={() => navigate(`/user/${encodeURIComponent(user.urn)}`)}
            title={user.username}
            aria-label={user.username}
          >
            {userAvatar ? (
              <img src={userAvatar} alt="" className="size-6 rounded-full" />
            ) : (
              <Users size={16} />
            )}
          </button>
        ) : (
          <button
            type="button"
            className="sidebar-tool"
            onClick={() => void useAuthStore.getState().loginWithSoundCloud()}
            title={t('auth.signInSoundCloud', 'Sign in with SoundCloud')}
            aria-label={t('auth.signInSoundCloud', 'Sign in with SoundCloud')}
          >
            <Users size={16} />
          </button>
        )}
        <button
          type="button"
          onClick={() =>
            void changeAppLanguage(
              i18n.language === 'ru' ? 'pl' : i18n.language === 'pl' ? 'en' : 'ru',
            )
          }
          className="sidebar-tool"
          title={i18n.language.toUpperCase()}
          aria-label={i18n.language.toUpperCase()}
        >
          <Globe size={16} />
        </button>
        <NavLink
          to="/settings"
          className="sidebar-tool"
          title={t('nav.settings')}
          aria-label={t('nav.settings')}
        >
          <Settings size={16} />
        </NavLink>
      </div>
    </aside>
  );
});
