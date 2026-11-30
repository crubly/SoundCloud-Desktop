import { lazy, type ReactNode, Suspense, useEffect } from 'react';
import { useTranslation } from 'react-i18next';
import { BrowserRouter, Navigate, Route, Routes, useSearchParams } from 'react-router-dom';
import { Toaster } from 'sonner';
import { ErrorBoundary } from './components/ErrorBoundary';
import { HostStatusBanner } from './components/host-status/HostStatusBanner';
import { HostStatusModal } from './components/host-status/HostStatusModal';
import { AppShell } from './components/layout/AppShell';
import { ThemeProvider } from './components/ThemeProvider';
import { useAppStatusStore } from './stores/app-status';
import { type StartupPage, useSettingsStore } from './stores/settings';

const Home = lazy(() => import('./pages/Home').then((module) => ({ default: module.Home })));
const Library = lazy(() =>
  import('./pages/Library').then((module) => ({ default: module.Library })),
);
const LibraryCollection = lazy(() =>
  import('./pages/LibraryCollection').then((module) => ({ default: module.LibraryCollection })),
);
const PlaylistPage = lazy(() =>
  import('./pages/PlaylistPage').then((module) => ({ default: module.PlaylistPage })),
);
const OfflinePage = lazy(() =>
  import('./pages/OfflinePage').then((module) => ({ default: module.OfflinePage })),
);
const Search = lazy(() => import('./pages/Search').then((module) => ({ default: module.Search })));
const Settings = lazy(() =>
  import('./pages/Settings').then((module) => ({ default: module.Settings })),
);
const TrackPage = lazy(() =>
  import('./pages/TrackPage').then((module) => ({ default: module.TrackPage })),
);
const UserPage = lazy(() =>
  import('./pages/UserPage').then((module) => ({ default: module.UserPage })),
);
const ArtistPage = lazy(() =>
  import('./pages/ArtistPage').then((module) => ({ default: module.ArtistPage })),
);
const AlbumPage = lazy(() =>
  import('./pages/AlbumPage').then((module) => ({ default: module.AlbumPage })),
);
const New = lazy(() => import('./pages/New').then((module) => ({ default: module.New })));
const Radio = lazy(() => import('./pages/Radio').then((module) => ({ default: module.Radio })));
const NewsToast = lazy(() =>
  import('./components/NewsToast').then((module) => ({ default: module.NewsToast })),
);

const STARTUP_PAGE_ROUTES: Record<StartupPage, string> = {
  home: '/home',
  search: '/search',
  library: '/library',
  settings: '/settings',
};

function StartPageRedirect() {
  const startupPage = useSettingsStore((s) => s.startupPage);
  return <Navigate to={STARTUP_PAGE_ROUTES[startupPage] ?? '/home'} replace />;
}

function LegacyDiscoverRedirect() {
  const [params] = useSearchParams();
  const tab = params.get('tab');
  return (
    <Navigate to={tab === 'artists' || tab === 'albums' ? `/library/${tab}` : '/new'} replace />
  );
}

export default function App() {
  // SoundCloud-only build: no login, no account, no subscription. The shell is
  // always rendered and works against the public SoundCloud API.

  useEffect(() => {
    const syncOnline = () => {
      const online = navigator.onLine;
      const appStatus = useAppStatusStore.getState();
      appStatus.setNavigatorOnline(online);
      if (online) {
        appStatus.setBackendReachable(true);
      }
    };

    syncOnline();
    window.addEventListener('online', syncOnline);
    window.addEventListener('offline', syncOnline);
    return () => {
      window.removeEventListener('online', syncOnline);
      window.removeEventListener('offline', syncOnline);
    };
  }, []);

  return (
    <ThemeProvider>
      <Toaster
        theme="dark"
        position="top-right"
        offset={48}
        toastOptions={{
          style: {
            background: 'rgba(30, 30, 34, 0.9)',
            backdropFilter: 'blur(20px)',
            border: '1px solid rgba(255,255,255,0.08)',
            color: 'rgba(255,255,255,0.85)',
            fontSize: '13px',
          },
        }}
      />
      <BrowserRouter>
        {/* Внутри Router ради navigate('/offline'). */}
        <HostStatusModal />
        <HostStatusBanner />
        <Suspense fallback={null}>
          <NewsToast />
        </Suspense>
        <Routes>
          <Route element={<AppShell />}>
            <Route index element={<StartPageRedirect />} />
            <Route
              path="home"
              element={
                <RouteLoader>
                  <Home />
                </RouteLoader>
              }
            />
            <Route
              path="search"
              element={
                <RouteLoader>
                  <Search />
                </RouteLoader>
              }
            />
            <Route
              path="library"
              element={
                <RouteLoader>
                  <Library />
                </RouteLoader>
              }
            />
            <Route
              path="library/:section"
              element={
                <RouteLoader>
                  <LibraryCollection />
                </RouteLoader>
              }
            />
            <Route
              path="offline"
              element={
                <RouteLoader>
                  <OfflinePage />
                </RouteLoader>
              }
            />
            <Route
              path="track/:urn"
              element={
                <RouteLoader>
                  <TrackPage />
                </RouteLoader>
              }
            />
            <Route
              path="playlist/:urn"
              element={
                <RouteLoader>
                  <PlaylistPage />
                </RouteLoader>
              }
            />
            <Route
              path="user/:urn"
              element={
                <RouteLoader>
                  <UserPage />
                </RouteLoader>
              }
            />
            <Route
              path="artist/:id"
              element={
                <RouteLoader>
                  <ArtistPage />
                </RouteLoader>
              }
            />
            <Route
              path="album/:id"
              element={
                <RouteLoader>
                  <AlbumPage />
                </RouteLoader>
              }
            />
            <Route path="discover" element={<LegacyDiscoverRedirect />} />
            <Route
              path="new"
              element={
                <RouteLoader>
                  <New />
                </RouteLoader>
              }
            />
            <Route
              path="radio"
              element={
                <RouteLoader>
                  <Radio />
                </RouteLoader>
              }
            />
            <Route
              path="settings"
              element={
                <RouteLoader>
                  <Settings />
                </RouteLoader>
              }
            />
          </Route>
        </Routes>
      </BrowserRouter>
    </ThemeProvider>
  );
}

function RouteLoader({ children }: { children: ReactNode }) {
  return (
    <Suspense fallback={<AppLoadingScreen />}>
      <ErrorBoundary>{children}</ErrorBoundary>
    </Suspense>
  );
}

function AppLoadingScreen({ fullscreen = false }: { fullscreen?: boolean }) {
  const { t } = useTranslation();

  return (
    <div
      className={`flex items-center justify-center px-6 py-8 ${fullscreen ? 'h-screen' : 'min-h-[42vh]'}`}
    >
      <div className="flex items-center gap-3 rounded-[24px] border border-white/8 bg-white/[0.035] px-4 py-3 shadow-[0_18px_44px_rgba(0,0,0,0.24)] backdrop-blur-[28px]">
        <div className="flex size-10 items-center justify-center rounded-[16px] border border-accent/18 bg-accent/[0.10]">
          <div className="size-4 rounded-full border-2 border-accent border-t-transparent animate-spin" />
        </div>
        <div className="min-w-0">
          <div className="text-[10px] font-semibold uppercase tracking-[0.22em] text-white/28">
            SoundCloud
          </div>
          <div className="mt-0.5 text-[13px] font-medium text-white/62">{t('common.loading')}</div>
        </div>
      </div>
    </div>
  );
}
