import React from 'react';
import { Trans, useTranslation } from 'react-i18next';
import { useNavigate } from 'react-router-dom';
import { art } from '../../lib/formatters';
import type { Comment } from '../../lib/hooks';
import {
  getArtistDisplay,
  getArtistLinkItems,
  getArtistTarget,
  getDisplayTitle,
  getParticipants,
} from '../../lib/track-display';
import type { Track } from '../../stores/player';
import { ArtistNameLinks } from '../music/ArtistNameLinks';
import { TrackStatusBadges } from '../music/TrackStatusBadges';
import { ArtistLinks } from './ArtistLinks';
import { RoomFloor } from './RoomFloor';
import { TrackActionRail } from './TrackActionRail';
import { TrackCover } from './TrackCover';

const KIND_TONE: Record<string, string> = {
  original: 'bg-emerald-500/15 text-emerald-300/90',
  demo: 'bg-sky-500/15 text-sky-300/90',
  alt: 'bg-violet-500/15 text-violet-300/90',
  reupload: 'bg-amber-500/12 text-amber-300/80',
  cover: 'bg-fuchsia-500/15 text-fuchsia-300/90',
};

export const RoomHero = React.memo(function RoomHero({
  track,
  isThis,
  isThisPlaying,
  isOwner,
  comments,
  onPlay,
  onSeek,
}: {
  track: Track;
  isThis: boolean;
  isThisPlaying: boolean;
  isOwner: boolean;
  comments: Comment[];
  onPlay: () => void;
  onSeek: (seconds: number) => void;
}) {
  const { t } = useTranslation();
  const navigate = useNavigate();

  const cover = art(track.artwork_url, 't500x500');
  const title = getDisplayTitle(track);
  const ad = getArtistDisplay(track);
  // Фиты показываются в feat-ряду (как и все кроме основного) — из
  // participants берём только remix/prod.
  const participants = getParticipants(track, ['remixer', 'producer']);
  const artistLinks = getArtistLinkItems(track);
  // Страница трека: в главной строке ТОЛЬКО основной, остальные — feat-ряд.
  const mainLink = artistLinks.slice(0, 1);
  const featLinks = artistLinks.slice(1);
  // Аватар и его клик — ОДИН человек: артист каталога, когда enrichment его
  // знает, иначе uploader. Раньше картинка была uploader'а, а клик вёл на
  // первого слинкованного из строки авторов.
  const primaryArtist = track.enrichment?.primary_artist;
  const heroAvatarSrc = primaryArtist?.avatar_url ?? track.user.avatar_url;
  const heroAvatarTarget = primaryArtist?.avatar_url
    ? `/artist/${encodeURIComponent(primaryArtist.id)}`
    : track.user.urn
      ? `/user/${encodeURIComponent(track.user.urn)}`
      : getArtistTarget(track);
  const year = track.release_year ?? track.enrichment?.album?.year;

  return (
    <section className="@container rounded-xl border border-white/[0.07] bg-[#151517]">
      <div className="p-5 sm:p-6 flex flex-col gap-5">
        <div className="flex flex-col items-center gap-5 @min-[450px]:flex-row @min-[450px]:items-start @min-[450px]:gap-6">
          <TrackCover coverUrl={cover ?? undefined} isPlaying={isThisPlaying} onToggle={onPlay} />

          <div className="flex-1 min-w-0 w-full text-center @min-[450px]:text-left">
            <div className="flex items-center gap-2 flex-wrap justify-center @min-[450px]:justify-start mb-2.5">
              <TrackStatusBadges meta={track._scd_meta} />
              {track.genre && (
                <span className="text-xs font-medium text-white/65">{track.genre}</span>
              )}
              {year && <span className="text-xs text-white/50 tabular-nums">{year}</span>}
            </div>

            <h1 className="text-[clamp(24px,4cqw,42px)] font-semibold leading-tight tracking-tight text-white/95 break-words">
              {title}
            </h1>

            <div className="mt-3">
              <div className="inline-flex items-center gap-2.5 group/artist">
                {heroAvatarSrc && (
                  <img
                    src={art(heroAvatarSrc, 'small') ?? ''}
                    alt=""
                    className={`w-7 h-7 rounded-full ring-1 ring-white/[0.1] transition-all duration-200 ${
                      heroAvatarTarget ? 'cursor-pointer hover:ring-white/[0.22]' : ''
                    }`}
                    onClick={heroAvatarTarget ? () => navigate(heroAvatarTarget) : undefined}
                  />
                )}
                <span className="text-[15px] font-medium text-white/75">
                  <ArtistNameLinks
                    items={mainLink}
                    linkClassName="cursor-pointer transition-colors hover:text-white"
                  />
                </span>
                {ad.isEnriched && ad.verified && (
                  <span
                    className="text-[11px] text-emerald-400/80"
                    title={t('track.verifiedArtist', {
                      confidence: (ad.confidence ?? 0).toFixed(2),
                    })}
                  >
                    ✓
                  </span>
                )}
                {ad.isEnriched && !ad.verified && (
                  <span
                    className="text-[11px] text-amber-400/70"
                    title={t('track.unverifiedArtist', {
                      confidence: (ad.confidence ?? 0).toFixed(2),
                    })}
                  >
                    ?
                  </span>
                )}
                {ad.uploadKind && (
                  <span
                    className={`px-1.5 py-0.5 rounded-md text-[9px] uppercase tracking-wider font-semibold ${
                      KIND_TONE[ad.uploadKind] ?? 'bg-white/[0.06] text-white/50'
                    }`}
                    title={t(`track.uploadKind.${ad.uploadKind}`)}
                  >
                    {t(`track.uploadKind.${ad.uploadKind}`)}
                  </span>
                )}
              </div>

              {(featLinks.length > 0 || participants || ad.uploader) && (
                <div className="mt-1.5 text-[12px] text-white/40 flex flex-wrap items-center gap-x-1.5 gap-y-0.5 justify-center @min-[450px]:justify-start">
                  {featLinks.length > 0 && (
                    <span>
                      {t('track.feat')}{' '}
                      <ArtistNameLinks
                        items={featLinks}
                        linkClassName="cursor-pointer text-white/55 hover:text-white/85 transition-colors"
                      />
                    </span>
                  )}
                  {participants?.remixers && participants.remixers.length > 0 && (
                    <span>
                      {featLinks.length > 0 && '· '}
                      <ArtistLinks artists={participants.remixers} /> {t('track.remix')}
                    </span>
                  )}
                  {participants?.producers && participants.producers.length > 0 && (
                    <span>
                      {(featLinks.length > 0 || participants.remixers.length > 0) && '· '}
                      {t('track.prod')} <ArtistLinks artists={participants.producers} />
                    </span>
                  )}
                  {(featLinks.length > 0 || participants) && ad.uploader && <span>·</span>}
                  {ad.uploader && (
                    <Trans
                      i18nKey="track.uploadedBy"
                      values={{ name: ad.uploader }}
                      components={[
                        <span
                          key="u"
                          className="text-white/55 hover:text-white/80 cursor-pointer transition-colors"
                          onClick={() => navigate(`/user/${encodeURIComponent(track.user.urn)}`)}
                        />,
                      ]}
                    />
                  )}
                </div>
              )}
            </div>

            <div className="mt-4 flex justify-center @min-[450px]:justify-start">
              <TrackActionRail
                track={track}
                isPlaying={isThisPlaying}
                isOwner={isOwner}
                onPlay={onPlay}
              />
            </div>
          </div>
        </div>

        <div className="pt-4 border-t border-white/[0.07]">
          <RoomFloor track={track} isCurrent={isThis} comments={comments} onSeek={onSeek} />
        </div>
      </div>
    </section>
  );
});
