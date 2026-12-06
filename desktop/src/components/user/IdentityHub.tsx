import { useTranslation } from 'react-i18next';
import { art, fc } from '../../lib/formatters';
import { User } from '../../lib/icons';
import { likedTracksCount } from '../../lib/likes';
import { CopyLinkButton } from '../ui/CopyLinkButton';
import { FollowBtn } from './FollowBtn';
import { getWebIcon, VerifiedBadge } from './UserChips';
import type { Aura } from '../../lib/aura';

interface IdentityHubProps {
  user: {
    urn: string;
    username: string;
    full_name?: string | null;
    description?: string | null;
    avatar_url?: string | null;
    permalink_url?: string | null;
    verified?: boolean;
    city?: string | null;
    country_code?: string | null;
    followers_count?: number | null;
    followings_count?: number | null;
    track_count?: number | null;
    public_favorites_count?: number | null;
    likes_count?: number | null;
  };
  webProfiles:
    | Array<{ id: number | string; url: string; service: string; title: string }>
    | undefined;
  aura: Aura;
  isOwnProfile: boolean;
}

export function IdentityHub({ user, webProfiles, aura, isOwnProfile }: IdentityHubProps) {
  const { t } = useTranslation();
  const avatarUrl = art(user.avatar_url, 't500x500');
  const country = [user.city, user.country_code].filter(Boolean).join(', ');
  const likesCount = likedTracksCount(user);

  const metaParts: string[] = [];
  if (user.followers_count != null) {
    metaParts.push(`${fc(user.followers_count)} ${t('user.followers').toLowerCase()}`);
  }
  if (user.followings_count != null) {
    metaParts.push(`${fc(user.followings_count)} ${t('user.following').toLowerCase()}`);
  }
  if (user.track_count != null) {
    metaParts.push(`${fc(user.track_count)} ${t('user.tracks').toLowerCase()}`);
  }
  if (likesCount != null) {
    metaParts.push(`${fc(likesCount)} ${t('user.likes').toLowerCase()}`);
  }
  if (country) {
    metaParts.push(country);
  }

  return (
    <div className="flex flex-col sm:flex-row items-center sm:items-end gap-7 pb-2">
      <div className="w-[152px] h-[152px] sm:w-[168px] sm:h-[168px] shrink-0 rounded-full overflow-hidden bg-white/[0.06] ring-1 ring-white/[0.12] shadow-[0_20px_50px_rgba(0,0,0,0.65)] flex items-center justify-center">
        {avatarUrl ? (
          <img
            src={avatarUrl}
            alt={user.username}
            className="w-full h-full object-cover"
            decoding="async"
          />
        ) : (
          <User size={48} className="text-white/25" />
        )}
      </div>

      <div className="flex-1 min-w-0 flex flex-col gap-2 text-center sm:text-left">
        <div className="flex items-center justify-center sm:justify-start gap-2.5 min-w-0">
          <h1 className="text-[28px] sm:text-[34px] font-bold tracking-tight text-white leading-tight truncate">
            {user.username}
          </h1>
          {user.verified && <VerifiedBadge title={t('user.verifiedArtist')} />}
        </div>

        {metaParts.length > 0 && (
          <p className="flex flex-wrap items-center justify-center sm:justify-start gap-x-2 gap-y-1 text-[13px] font-medium text-white/55 tabular-nums">
            {metaParts.map((part, idx) => (
              <span key={part} className="inline-flex items-center gap-2">
                {idx > 0 && <span className="text-white/25">·</span>}
                <span>{part}</span>
              </span>
            ))}
          </p>
        )}

        {user.description && (
          <p className="selectable text-[13px] text-white/45 line-clamp-2 max-w-xl leading-relaxed mx-auto sm:mx-0">
            {user.description}
          </p>
        )}

        <div className="flex flex-wrap items-center justify-center sm:justify-start gap-2 pt-1.5">
          {!isOwnProfile && <FollowBtn userUrn={user.urn} aura={aura} />}
          {user.permalink_url && (
            <div className="inline-flex items-center rounded-[var(--radius-ui)] border border-white/[0.08] bg-white/[0.04]">
              <CopyLinkButton url={user.permalink_url} />
            </div>
          )}
          {webProfiles?.map((link) => (
            <a
              key={link.id}
              href={link.url}
              target="_blank"
              rel="noreferrer"
              className="inline-flex items-center gap-1.5 rounded-[var(--radius-ui)] border border-white/[0.07] bg-white/[0.03] px-2.5 py-1.5 text-[11.5px] font-medium text-white/60 transition-colors hover:text-white hover:bg-white/[0.07]"
            >
              <span className="text-white/45">{getWebIcon(link.service)}</span>
              <span className="truncate max-w-[140px]">{link.title}</span>
            </a>
          ))}
        </div>
      </div>
    </div>
  );
}
