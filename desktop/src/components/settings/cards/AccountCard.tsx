import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { toast } from 'sonner';
import { art } from '../../../lib/formatters';
import { preferredControlBase } from '../../../lib/host-status';
import { ClipboardCopy, Download, Globe, KeyRound, Loader2, User } from '../../../lib/icons';
import { type CookieExportFormat, useAuthStore } from '../../../stores/auth';
import { Card } from '../primitives';

export function AccountCard() {
  const { t } = useTranslation();
  const user = useAuthStore((s) => s.user);
  const hasSession = useAuthStore((s) => s.hasSession);
  const loginWithSoundCloud = useAuthStore((s) => s.loginWithSoundCloud);
  const openBrowserLogin = useAuthStore((s) => s.openBrowserLogin);
  const importCookies = useAuthStore((s) => s.importCookies);
  const exportCookies = useAuthStore((s) => s.exportCookies);
  const saveCookiesToFile = useAuthStore((s) => s.saveCookiesToFile);
  const logout = useAuthStore((s) => s.logout);

  const [signingIn, setSigningIn] = useState(false);
  const [browserNonce, setBrowserNonce] = useState<string | null>(null);
  const [importOpen, setImportOpen] = useState(false);
  const [cookieInput, setCookieInput] = useState('');
  const [refreshTokenInput, setRefreshTokenInput] = useState('');
  const [importing, setImporting] = useState(false);
  const [exportFormat, setExportFormat] = useState<CookieExportFormat>('netscape');

  const handleSignIn = async () => {
    setSigningIn(true);
    try {
      const ok = await loginWithSoundCloud();
      if (ok) {
        toast.success(t('auth.signedInToast', 'Signed in to SoundCloud'));
      }
    } catch (e) {
      toast.error(String(e));
    } finally {
      setSigningIn(false);
    }
  };

  const handleBrowserSignIn = async () => {
    try {
      const nonce = await openBrowserLogin();
      setBrowserNonce(nonce);
      setImportOpen(true);
      toast.info(
        t(
          'auth.browserSignInOpened',
          'Browser opened. Sign in with Passkey or Google, then transfer your session.',
        ),
      );
    } catch (e) {
      toast.error(String(e));
    }
  };

  const handleCopyBookmarklet = async () => {
    if (!browserNonce) return;
    const base = preferredControlBase();
    const snippet = `javascript:location.href='${base}/auth/browser-token?nonce=${browserNonce}&t='+encodeURIComponent(document.cookie||'')`;
    await navigator.clipboard.writeText(snippet);
    toast.success(
      t(
        'auth.bookmarkletCopied',
        'Link copied! Paste it into the SoundCloud browser address bar (or bookmark) and press Enter.',
      ),
    );
  };

  const handleCopyCookies = async () => {
    try {
      const data = await exportCookies(exportFormat);
      await navigator.clipboard.writeText(data);
      toast.success(t('auth.cookiesCopied', 'SoundCloud cookies copied'));
    } catch (e) {
      toast.error(String(e));
    }
  };

  const handleSaveCookies = async () => {
    try {
      const { save } = await import('@tauri-apps/plugin-dialog');
      const ext = exportFormat === 'json' ? 'json' : 'txt';
      const defaultPath = exportFormat === 'json' ? 'soundcloud-cookies.json' : 'soundcloud-cookies.txt';
      const path = await save({
        defaultPath,
        filters: [{ name: 'Cookies', extensions: [ext] }],
      });
      if (!path) return;
      await saveCookiesToFile(path, exportFormat);
      toast.success(t('auth.cookiesSaved', 'SoundCloud cookies saved'));
    } catch (e) {
      toast.error(String(e));
    }
  };

  const handleImport = async () => {
    const main = cookieInput.trim();
    const rt = refreshTokenInput.trim();
    if (!main && !rt) return;
    let combined: string;
    if (!rt) {
      combined = main;
    } else if (!main) {
      combined = `refresh_token=${rt}`;
    } else if (main.includes('=')) {
      combined = `${main}; refresh_token=${rt}`;
    } else {
      combined = `oauth_token=${main}; refresh_token=${rt}`;
    }
    setImporting(true);
    try {
      await importCookies(combined);
      setCookieInput('');
      setRefreshTokenInput('');
      setImportOpen(false);
      toast.success(t('auth.cookiesImported', 'SoundCloud cookies imported'));
    } catch (e) {
      toast.error(String(e));
    } finally {
      setImporting(false);
    }
  };

  const avatar = art(user?.avatar_url, 'small');

  return (
    <Card title={t('settings.account')} icon={<User size={17} />}>
      <div className="flex flex-col gap-3.5">
        {hasSession ? (
          <>
            <div className="flex items-center justify-between gap-3 rounded-xl border border-white/[0.06] bg-white/[0.03] px-3.5 py-2.5">
              <div className="flex items-center gap-3 min-w-0">
                {avatar ? (
                  <img src={avatar} alt="" className="size-9 rounded-full object-cover shrink-0" />
                ) : (
                  <div className="size-9 rounded-full bg-white/[0.08] flex items-center justify-center shrink-0">
                    <User size={16} className="text-white/60" />
                  </div>
                )}
                <div className="min-w-0">
                  <p className="text-[13px] font-semibold text-white/90 truncate">
                    {user?.username ?? t('auth.sessionActive', 'SoundCloud Session Active')}
                  </p>
                  <p className="text-[11px] text-white/45 truncate">
                    {t('auth.cookieAuthDesc', 'Requests use exported SoundCloud cookies & OAuth token')}
                  </p>
                </div>
              </div>
              <button
                type="button"
                onClick={() => void logout()}
                className="shrink-0 px-3.5 py-1.5 rounded-lg text-[12px] font-semibold bg-red-500/10 text-red-400 hover:bg-red-500/20 border border-red-500/15 transition-all duration-200 cursor-pointer"
              >
                {t('auth.signOut')}
              </button>
            </div>

            <div className="flex flex-wrap items-center gap-2">
              <div className="flex items-center rounded-xl border border-white/[0.06] bg-white/[0.03] p-0.5">
                {(['netscape', 'header', 'json'] as const).map((fmt) => (
                  <button
                    key={fmt}
                    type="button"
                    onClick={() => setExportFormat(fmt)}
                    className={`px-2.5 py-1 rounded-lg text-[11px] font-medium transition-colors cursor-pointer ${
                      exportFormat === fmt
                        ? 'bg-white/[0.12] text-white'
                        : 'text-white/45 hover:text-white/75'
                    }`}
                  >
                    {fmt === 'netscape' ? 'cookies.txt' : fmt === 'header' ? 'Header' : 'JSON'}
                  </button>
                ))}
              </div>
              <button
                type="button"
                onClick={() => void handleCopyCookies()}
                className="flex items-center gap-1.5 px-3.5 py-2 rounded-xl text-[12px] font-semibold bg-white/[0.05] text-white/80 hover:bg-white/[0.1] border border-white/[0.07] transition-all duration-200 cursor-pointer"
              >
                <ClipboardCopy size={13} />
                {t('auth.copyCookies', 'Copy Cookies')}
              </button>
              <button
                type="button"
                onClick={() => void handleSaveCookies()}
                className="flex items-center gap-1.5 px-3.5 py-2 rounded-xl text-[12px] font-semibold bg-white/[0.05] text-white/80 hover:bg-white/[0.1] border border-white/[0.07] transition-all duration-200 cursor-pointer"
              >
                <Download size={13} />
                {t('auth.exportCookies', 'Export Cookies')}
              </button>
            </div>
          </>
        ) : (
          <div className="flex flex-wrap items-center gap-2.5">
            <button
              type="button"
              disabled={signingIn}
              onClick={() => void handleSignIn()}
              className="flex items-center gap-2 px-4 py-2.5 rounded-[14px] text-[13px] font-semibold bg-accent text-black hover:opacity-90 disabled:opacity-60 transition-all duration-300 cursor-pointer"
            >
              {signingIn ? <Loader2 size={14} className="animate-spin" /> : <User size={14} />}
              {t('auth.signInSoundCloud', 'Sign in with SoundCloud')}
            </button>
            <button
              type="button"
              onClick={() => void handleBrowserSignIn()}
              className="flex items-center gap-2 px-4 py-2.5 rounded-[14px] text-[13px] font-semibold bg-white/[0.06] text-white/85 hover:bg-white/[0.11] border border-white/[0.09] transition-all duration-300 cursor-pointer"
            >
              <KeyRound size={14} />
              {t('auth.signInBrowser', 'Passkey / Google (Browser)')}
            </button>
            <button
              type="button"
              onClick={() => setImportOpen((v) => !v)}
              className="flex items-center gap-2 px-4 py-2.5 rounded-[14px] text-[13px] font-semibold bg-white/[0.04] text-white/75 hover:bg-white/[0.08] border border-white/[0.06] transition-all duration-300 cursor-pointer"
            >
              {t('auth.importCookiesBtn', 'Import Cookies')}
            </button>
          </div>
        )}

        {importOpen && !hasSession && (
          <div className="flex flex-col gap-2.5 rounded-[14px] border border-white/[0.08] bg-white/[0.03] p-3.5 backdrop-blur-xl">
            {browserNonce && (
              <div className="flex flex-wrap items-center justify-between gap-2 rounded-[14px] border border-white/[0.08] bg-white/[0.04] px-3 py-2.5">
                <div className="flex items-center gap-2 text-[12px] text-white/75 min-w-0">
                  <Globe size={14} className="shrink-0 text-accent" />
                  <span className="truncate">
                    {t(
                      'auth.browserStepHint',
                      'After signing in on soundcloud.com, copy & run the quick link in the address bar or paste oauth_token below:',
                    )}
                  </span>
                </div>
                <button
                  type="button"
                  onClick={() => void handleCopyBookmarklet()}
                  className="shrink-0 flex items-center gap-1.5 px-3 py-1.5 rounded-[14px] text-[11px] font-semibold bg-accent text-black hover:opacity-90 transition-opacity cursor-pointer"
                >
                  <ClipboardCopy size={12} />
                  {t('auth.copyQuickLink', 'Copy quick link')}
                </button>
              </div>
            )}
            <textarea
              value={cookieInput}
              onChange={(e) => setCookieInput(e.target.value)}
              rows={3}
              placeholder={t(
                'auth.importCookiesPlaceholder',
                'Paste Cookie header (oauth_token=...), cookies.txt, JSON array, or oauth_token',
              )}
              className="w-full rounded-lg border border-white/[0.08] bg-black/30 px-3 py-2 text-[12px] text-white/85 placeholder:text-white/30 focus:outline-none focus:border-white/20 resize-none font-mono"
            />
            <input
              type="text"
              value={refreshTokenInput}
              onChange={(e) => setRefreshTokenInput(e.target.value)}
              placeholder="refresh_token (optional)"
              className="w-full rounded-lg border border-white/[0.08] bg-black/30 px-3 py-2 text-[12px] text-white/85 placeholder:text-white/30 focus:outline-none focus:border-white/20 font-mono"
            />
            <div className="flex justify-end gap-2">
              <button
                type="button"
                onClick={() => setImportOpen(false)}
                className="px-3 py-1.5 rounded-lg text-[12px] text-white/50 hover:text-white/80 cursor-pointer"
              >
                {t('common.cancel', 'Cancel')}
              </button>
              <button
                type="button"
                disabled={importing || (!cookieInput.trim() && !refreshTokenInput.trim())}
                onClick={() => void handleImport()}
                className="px-3.5 py-1.5 rounded-lg text-[12px] font-semibold bg-white/[0.12] text-white hover:bg-white/[0.18] disabled:opacity-50 cursor-pointer"
              >
                {importing ? t('common.loading', 'Loading...') : t('auth.applyCookies', 'Apply')}
              </button>
            </div>
          </div>
        )}
      </div>
    </Card>
  );
}
