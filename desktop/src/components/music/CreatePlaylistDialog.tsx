import { useState, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { createLocalPlaylist } from '../../stores/playlists';
import type { Track } from '../../stores/player';
import { Modal, ModalContent, ModalTitle, ModalTrigger } from '../ui/Modal';

export function CreatePlaylistForm({
  tracks,
  onCreated,
}: {
  tracks?: Track[];
  onCreated: (urn: string) => void;
}) {
  const { t } = useTranslation();
  const [title, setTitle] = useState('');
  const [pending, setPending] = useState(false);

  return (
    <form
      className="space-y-4"
      onSubmit={async (event) => {
        event.preventDefault();
        if (!title.trim() || pending) return;
        setPending(true);
        try {
          onCreated(await createLocalPlaylist(title, tracks));
        } finally {
          setPending(false);
        }
      }}
    >
      <label className="flex flex-col gap-1.5 text-xs font-medium text-white/65">
        {t('playlist.playlistName')}
        <input
          value={title}
          onChange={(event) => setTitle(event.target.value)}
          disabled={pending}
          maxLength={120}
          className="h-10 rounded-lg border border-white/10 bg-black/25 px-3 text-sm text-white/95"
        />
      </label>
      <div className="flex justify-end">
        <button type="submit" disabled={pending || !title.trim()} className="catalog-primary">
          {pending ? t('playlist.creating') : t('playlist.create')}
        </button>
      </div>
    </form>
  );
}

export function CreatePlaylistDialog({
  children,
  onCreated,
}: {
  children: ReactNode;
  onCreated: (urn: string) => void;
}) {
  const { t } = useTranslation();
  const [open, setOpen] = useState(false);

  return (
    <Modal open={open} onOpenChange={setOpen}>
      <ModalTrigger asChild>{children}</ModalTrigger>
      <ModalContent size="sm" className="space-y-4 p-5">
        <ModalTitle>{t('playlist.newPlaylist')}</ModalTitle>
        {open && (
          <CreatePlaylistForm
            onCreated={(urn) => {
              setOpen(false);
              onCreated(urn);
            }}
          />
        )}
      </ModalContent>
    </Modal>
  );
}
