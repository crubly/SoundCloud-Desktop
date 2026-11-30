import React from 'react';
import { useTranslation } from 'react-i18next';
import { useNavigate } from 'react-router-dom';
import { art, fc } from '../../lib/formatters';
import { Loader2 } from '../../lib/icons';
import type { Track } from '../../stores/player';
import { RelatedRow } from './RelatedRow';

interface FavUser {
  urn: string;
  username: string;
  avatar_url: string;
}

/** The sleeve: who made it, who else was in the room, and where to go next. */
export const RoomSleeve = React.memo(function RoomSleeve({
  track,
  favoriters,
  related,
  relatedLoading,
}: {
  track: Track;
  favoriters: FavUser[];
  related: Track[];
  relatedLoading: boolean;
}) {
  const { t } = useTranslation();
  const navigate = useNavigate();
  const u = track.user;

  const shown = favoriters.slice(0, 8);
  const total = track.favoritings_count ?? track.likes_count ?? favoriters.length;
  const extra = Math.max(0, total - shown.length);

  return (
    <div className="space-y-5">
      <button
        type="button"
        onClick={() => navigate(`/user/${encodeURIComponent(u.urn)}`)}
        className="flex w-full items-center gap-3 rounded-xl border border-white/[0.07] bg-[#151517] p-4 text-left transition-colors hover:bg-[#1c1c1f] active:scale-[0.99] cursor-pointer"
      >
        <img
          src={art(u.avatar_url, 't200x200') ?? ''}
          alt=""
          className="size-11 shrink-0 rounded-full object-cover ring-1 ring-white/10"
        />
        <div>
          <p className="text-[15px] font-bold text-white/90 ">{u.username}</p>
          {(u.followers_count != null || u.track_count != null) && (
            <p className="text-[11px] text-white/35 tabular-nums mt-1">
              {u.followers_count != null && `${fc(u.followers_count)} ${t('user.followers')}`}
              {u.followers_count != null && u.track_count != null && ' · '}
              {u.track_count != null && `${fc(u.track_count)} ${t('user.tracks')}`}
            </p>
          )}
        </div>
      </button>

      {shown.length > 0 && (
        <div className="rounded-xl border border-white/[0.07] bg-[#151517] p-4">
          <h3 className="text-sm font-semibold text-white/85 mb-3.5">{t('track.whoVibes')}</h3>
          <div className="flex items-center">
            <div className="flex -space-x-3">
              {shown.map((fu) => (
                <button
                  type="button"
                  key={fu.urn}
                  title={fu.username}
                  onClick={() => navigate(`/user/${encodeURIComponent(fu.urn)}`)}
                  className="relative hover:z-10 cursor-pointer transition-transform duration-200 hover:scale-110"
                >
                  <img
                    src={art(fu.avatar_url, 'small') ?? ''}
                    alt={fu.username}
                    loading="lazy"
                    className="w-9 h-9 rounded-full object-cover ring-2 ring-black/40 hover:ring-white/30 transition-all duration-200"
                  />
                </button>
              ))}
            </div>
            {extra > 0 && (
              <span className="ml-3.5 text-xs font-semibold tabular-nums text-white/65">
                +{fc(extra)}
              </span>
            )}
          </div>
        </div>
      )}

      <div>
        <h3 className="text-sm font-semibold text-white/85 mb-3 px-1">{t('track.related')}</h3>
        {relatedLoading ? (
          <div className="flex justify-center py-6">
            <Loader2 size={16} className="text-white/15 animate-spin" />
          </div>
        ) : related.length === 0 ? (
          <p className="text-[12px] text-white/25 px-1">{t('track.relatedEmpty')}</p>
        ) : (
          <div className="space-y-1">
            {related.map((rt) => (
              <RelatedRow key={rt.urn} track={rt} queue={related} />
            ))}
          </div>
        )}
      </div>
    </div>
  );
});
