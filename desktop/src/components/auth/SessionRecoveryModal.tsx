import { invoke } from '@tauri-apps/api/core';
import { ClipboardCopy, KeyRound, Loader2, RefreshCw, User, X } from 'lucide-react';
import { useState } from 'react';
import { toast } from 'sonner';
import { useAuthRecoveryStore } from '../../stores/auth-recovery';
import { useAuthStore } from '../../stores/auth';
import { Modal, ModalClose, ModalContent, ModalTitle } from '../ui/Modal';

export function SessionRecoveryModal() {
  const phase = useAuthRecoveryStore((s) => s.phase);
  const markRecovered = useAuthRecoveryStore((s) => s.markRecovered);
  const resetRecovery = useAuthRecoveryStore((s) => s.reset);

  const importCookies = useAuthStore((s) => s.importCookies);
  const signInWithSoundCloud = useAuthStore((s) => s.loginWithSoundCloud);
  const openBrowserLogin = useAuthStore((s) => s.openBrowserLogin);

  const [tokenInput, setTokenInput] = useState('');
  const [refreshTokenInput, setRefreshTokenInput] = useState('');
  const [busy, setBusy] = useState(false);

  const open = phase === 'modal';

  const handleApplyToken = async () => {
    const main = tokenInput.trim();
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
    setBusy(true);
    try {
      await importCookies(combined);
      setTokenInput('');
      setRefreshTokenInput('');
      markRecovered();
      toast.success('Токен обновлён');
    } catch (e) {
      toast.error(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  };

  const handleSignIn = async () => {
    setBusy(true);
    try {
      await signInWithSoundCloud();
      markRecovered();
      toast.success('Сессия обновлена');
    } catch (e) {
      toast.error(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  };

  const handleBrowserSignIn = async () => {
    setBusy(true);
    try {
      await openBrowserLogin();
      toast.info('Войдите в SoundCloud в браузере');
    } catch (e) {
      toast.error(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  };

  const handleExportCookies = async () => {
    try {
      const exported = await invoke<string>('sc_auth_export_cookies', { format: 'header' });
      await navigator.clipboard.writeText(exported);
      toast.success('Cookies скопированы в буфер');
    } catch (e) {
      toast.error(e instanceof Error ? e.message : String(e));
    }
  };

  return (
    <Modal open={open} onOpenChange={(o) => !o && resetRecovery()}>
      <ModalContent size="sm" zClass="z-[96]" showClose={false}>
        <div className="relative p-7" style={{ isolation: 'isolate' }}>
          <ModalClose className="absolute top-4 right-4 p-1.5 rounded-lg text-white/25 hover:text-white/65 hover:bg-white/[0.06] transition-colors cursor-pointer">
            <X size={14} />
          </ModalClose>

          <div className="flex flex-col items-center text-center mb-5">
            <div className="w-12 h-12 rounded-2xl bg-white/[0.06] border border-white/[0.08] flex items-center justify-center mb-3">
              <RefreshCw size={22} className="text-white/80" />
            </div>
            <ModalTitle className="text-lg font-bold text-white/90 tracking-tight">
              Сессия истекла
            </ModalTitle>
            <p className="text-[12.5px] text-white/45 mt-1.5 leading-relaxed max-w-[300px]">
              SoundCloud сбросил авторизацию. Обновите токен или войдите заново.
            </p>
          </div>

          <div className="space-y-2.5">
            <textarea
              value={tokenInput}
              onChange={(e) => setTokenInput(e.target.value)}
              rows={2}
              placeholder="Вставьте oauth_token, Cookie header или cookies.txt"
              className="w-full rounded-xl border border-white/[0.08] bg-black/30 px-3 py-2 text-[12px] text-white/85 placeholder:text-white/30 focus:outline-none focus:border-white/20 resize-none font-mono"
            />
            <input
              type="text"
              value={refreshTokenInput}
              onChange={(e) => setRefreshTokenInput(e.target.value)}
              placeholder="refresh_token (опционально)"
              className="w-full rounded-xl border border-white/[0.08] bg-black/30 px-3 py-2 text-[12px] text-white/85 placeholder:text-white/30 focus:outline-none focus:border-white/20 font-mono"
            />

            <button
              type="button"
              disabled={busy || (!tokenInput.trim() && !refreshTokenInput.trim())}
              onClick={() => void handleApplyToken()}
              className="w-full flex items-center justify-center gap-2 py-2.5 rounded-xl bg-accent text-black font-semibold text-[13px] hover:opacity-90 disabled:opacity-45 transition-all cursor-pointer"
            >
              {busy ? <Loader2 size={14} className="animate-spin" /> : <RefreshCw size={14} />}
              Обновить токен
            </button>

            <div className="grid grid-cols-2 gap-2 pt-1">
              <button
                type="button"
                disabled={busy}
                onClick={() => void handleSignIn()}
                className="flex items-center justify-center gap-1.5 py-2.5 rounded-xl bg-white/[0.06] hover:bg-white/[0.1] border border-white/[0.08] text-[12px] font-medium text-white/85 transition-all cursor-pointer"
              >
                <User size={13} />
                SoundCloud
              </button>
              <button
                type="button"
                disabled={busy}
                onClick={() => void handleBrowserSignIn()}
                className="flex items-center justify-center gap-1.5 py-2.5 rounded-xl bg-white/[0.06] hover:bg-white/[0.1] border border-white/[0.08] text-[12px] font-medium text-white/85 transition-all cursor-pointer"
              >
                <KeyRound size={13} />
                Браузер
              </button>
            </div>

            <button
              type="button"
              onClick={() => void handleExportCookies()}
              className="w-full flex items-center justify-center gap-1.5 py-2 rounded-xl bg-white/[0.03] hover:bg-white/[0.07] border border-white/[0.06] text-[11.5px] text-white/55 hover:text-white/80 transition-all cursor-pointer"
            >
              <ClipboardCopy size={12} />
              Экспортировать текущие cookies
            </button>
          </div>
        </div>
      </ModalContent>
    </Modal>
  );
}
