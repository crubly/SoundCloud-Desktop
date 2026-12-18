import { getVersion } from '@tauri-apps/api/app';
import { Download, Loader2, RefreshCw } from 'lucide-react';
import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useUpdaterStore } from '../../../lib/updater';
import { Card } from '../primitives';

export function UpdatesCard() {
  const { t } = useTranslation();
  const { updateInfo, checking, updating, check, startUpdate } = useUpdaterStore();
  const [version, setVersion] = useState<string>(updateInfo?.currentVersion ?? '');

  useEffect(() => {
    void getVersion()
      .then((v) => setVersion(v))
      .catch(() => {});
  }, []);

  return (
    <Card
      title={t('settings.updates', 'Updates')}
      desc={
        version
          ? `${t('settings.currentVersion', 'Current version')}: v${version}`
          : undefined
      }
    >

      <div className="flex flex-wrap items-center gap-2.5">
        <button
          type="button"
          disabled={checking || updating}
          onClick={() => void check()}
          className="flex items-center gap-2 px-4 py-2.5 rounded-[14px] text-[13px] font-semibold bg-white/[0.06] text-white/85 hover:bg-white/[0.11] border border-white/[0.09] disabled:opacity-50 transition-all cursor-pointer"
        >
          {checking ? <Loader2 size={14} className="animate-spin" /> : <RefreshCw size={14} />}
          {t('settings.checkUpdates', 'Check for updates')}
        </button>

        {updateInfo?.available && (
          <button
            type="button"
            disabled={updating}
            onClick={() => void startUpdate()}
            className="flex items-center gap-2 px-4 py-2.5 rounded-[14px] text-[13px] font-semibold bg-blue-500/20 text-blue-200 hover:bg-blue-500/30 border border-blue-400/30 disabled:opacity-50 transition-all cursor-pointer"
          >
            <Download size={14} />
            {t('common.update', 'Update')} v{updateInfo.latestVersion}
          </button>
        )}
      </div>
    </Card>
  );
}
