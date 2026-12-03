import { useQuery, useQueryClient } from '@tanstack/react-query';
import { memo, type ReactNode, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { toast } from 'sonner';
import { api } from '../../lib/api';
import { Check, ListMusic, Plus } from '../../lib/icons';
import { useAuthStore } from '../../stores/auth';
import type { Track } from '../../stores/player';
import { editLocalPlaylistTracks, useLocalPlaylists } from '../../stores/playlists';
import { Modal, ModalContent, ModalTitle, ModalTrigger } from '../ui/Modal';
import { CreatePlaylistForm } from './CreatePlaylistDialog';

interface RemotePlaylist {
  urn: string;
  title: string;
  tracks?: Array<{ urn: string }>;
}

export const AddToPlaylistDialog = memo(function AddToPlaylistDialog({
  tracks,
  children,
}: {
  tracks: Track[];
  children: ReactNode;
}) {
  const { t } = useTranslation();
  const qc = useQueryClient();
  const [open, setOpen] = useState(false);
  const [creating, setCreating] = useState(false);
  const isAuthenticated = useAuthStore((s) => s.isAuthenticated);
  const localPlaylists = useLocalPlaylists((state) => state.playlists);

  const { data: remoteData } = useQuery({
    queryKey: ['me', 'playlists'],
    queryFn: () => api<{ collection: RemotePlaylist[] }>('/me/playlists?page=1&page_size=50'),
    enabled: open && isAuthenticated,
  });

  const localUrns = new Set(localPlaylists.map((p) => p.urn));
  const remotePlaylists = (remoteData?.collection ?? []).filter(
    (p) => p.urn && !localUrns.has(p.urn),
  );

  const close = () => {
    setOpen(false);
    setCreating(false);
  };

  return (
    <Modal
      open={open}
      onOpenChange={(value) => {
        if (value) setOpen(true);
        else close();
      }}
    >
      <ModalTrigger asChild>{children}</ModalTrigger>
      <ModalContent size="sm" className="space-y-4 p-5">
        <ModalTitle>{t('playlist.addToPlaylist')}</ModalTitle>
        <div className="max-h-[44vh] space-y-1 overflow-y-auto">
          {localPlaylists.map((playlist) => {
            const existing = new Set(playlist.tracks.map((track) => track.urn));
            const added = tracks.every((track) => existing.has(track.urn));
            return (
              <button
                key={playlist.urn}
                type="button"
                disabled={added}
                onClick={async () => {
                  await editLocalPlaylistTracks(playlist.urn, (current) => [...current, ...tracks]);
                  toast.success(t('playlist.addedToPlaylist'));
                  close();
                }}
                className="flex min-h-11 w-full items-center gap-3 rounded-lg px-3 text-left text-sm text-white/85 hover:bg-white/[0.07] disabled:opacity-55 cursor-pointer disabled:cursor-default"
              >
                <ListMusic size={17} className="shrink-0 text-white/55" />
                <span className="min-w-0 flex-1 truncate">{playlist.title}</span>
                {added && <Check size={16} aria-label={t('playlist.alreadyAdded')} />}
              </button>
            );
          })}
          {remotePlaylists.map((playlist) => {
            const existing = new Set((playlist.tracks ?? []).map((track) => track.urn));
            const added =
              (playlist.tracks?.length ?? 0) > 0 && tracks.every((track) => existing.has(track.urn));
            return (
              <button
                key={playlist.urn}
                type="button"
                disabled={added}
                onClick={async () => {
                  try {
                    await api(`/me/playlists/${encodeURIComponent(playlist.urn)}/tracks`, {
                      method: 'PUT',
                      body: JSON.stringify({ trackIds: tracks.map((track) => track.id) }),
                    });
                    void qc.invalidateQueries({ queryKey: ['me', 'playlists'] });
                    void qc.invalidateQueries({ queryKey: ['playlist', playlist.urn] });
                    toast.success(t('playlist.addedToPlaylist'));
                    close();
                  } catch (e) {
                    toast.error(String(e));
                  }
                }}
                className="flex min-h-11 w-full items-center gap-3 rounded-lg px-3 text-left text-sm text-white/85 hover:bg-white/[0.07] disabled:opacity-55 cursor-pointer disabled:cursor-default"
              >
                <ListMusic size={17} className="shrink-0 text-accent" />
                <span className="min-w-0 flex-1 truncate">{playlist.title}</span>
                {added && <Check size={16} aria-label={t('playlist.alreadyAdded')} />}
              </button>
            );
          })}
        </div>
        {creating ? (
          <CreatePlaylistForm
            tracks={tracks}
            onCreated={() => {
              toast.success(t('playlist.created'));
              close();
            }}
          />
        ) : (
          <button type="button" className="catalog-action" onClick={() => setCreating(true)}>
            <Plus size={16} />
            {t('playlist.newPlaylist')}
          </button>
        )}
      </ModalContent>
    </Modal>
  );
});
