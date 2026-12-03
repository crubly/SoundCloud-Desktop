import { ArrowLeft, Cloud, Compass, Sparkles } from 'lucide-react';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useDebouncedValue } from '../components/discover/useDebouncedValue';
import { Atmosphere } from '../components/search/Atmosphere';
import { BrowseCategories } from '../components/search/BrowseCategories';
import { EmptyState } from '../components/search/EmptyState';
import { EntityStrip } from '../components/search/EntityStrip';
import { ResolveCard } from '../components/search/ResolveCard';
import { type DiveSeed, useSearchWall } from '../components/search/useSearchWall';
import {
  GENRES,
  isSoundCloudUrl,
  isYouTubeUrl,
  WALL_KEYFRAMES,
} from '../components/search/utils';
import { useTabHidden, Wall } from '../components/search/Wall';
import { YouTubeWall } from '../components/search/YouTubeWall';
import { stopHoverPreview, wirePreviewGuards } from '../lib/audioPreview';
import type { Track } from '../stores/player';
import { useSearchHistoryStore } from '../stores/searchHistory';
import { useSearchPrefsStore } from '../stores/searchPrefs';
import { useSearchQueryStore } from '../stores/searchQuery';

export function Search() {
  const { t } = useTranslation();

  const q = useSearchQueryStore((s) => s.q);
  const setQ = useSearchQueryStore((s) => s.setQ);
  const debounced = useDebouncedValue(q, 350);
  const [dive, setDive] = useState<DiveSeed | null>(null);

  const source = useSearchPrefsStore((s) => s.source);
  const setSource = useSearchPrefsStore((s) => s.setSource);
  const addQuery = useSearchHistoryStore((s) => s.addQuery);

  const isUrl = isSoundCloudUrl(q) || isYouTubeUrl(q);
  const ytMode = source === 'yt';
  const query = ytMode ? debounced : isUrl ? '' : debounced;
  const hasQuery = query.trim().length >= 2;
  const hidden = useTabHidden();

  useEffect(() => {
    wirePreviewGuards();
    return () => stopHoverPreview();
  }, []);

  // biome-ignore lint/correctness/useExhaustiveDependencies: react only to q changes
  useEffect(() => {
    setDive(null);
  }, [q]);

  useEffect(() => {
    const trimmed = debounced.trim();
    if (trimmed.length >= 2 && !isSoundCloudUrl(trimmed) && !isYouTubeUrl(trimmed)) {
      addQuery(trimmed);
    }
  }, [debounced, addQuery]);

  const wall = useSearchWall(query, source, dive);

  const itemsRef = useRef(wall.items);
  itemsRef.current = wall.items;
  const getQueue = useCallback(() => itemsRef.current.map((i) => i.track), []);

  const seedGenre = (g: string) => {
    setSource('sc');
    setQ(g);
  };
  const onDive = (track: Track) => setDive({ urn: track.urn, title: track.title });

  const wallEmpty = !wall.isLoading && wall.items.length === 0;
  const empty = useMemo(() => {
    if (dive)
      return {
        icon: <Compass size={26} />,
        title: t('search.diveEmpty', { title: dive.title }),
        body: t('search.diveEmptyBody'),
        cta: t('search.back'),
        ctaIcon: <ArrowLeft size={15} />,
        onAction: () => setDive(null),
      };
    if (!hasQuery)
      return {
        icon: <Sparkles size={26} />,
        title: t('search.firstTimeTitle'),
        body: t('search.firstTimeBody'),
      };
    return {
      icon: <Cloud size={26} />,
      title: t('search.empty.scTitle'),
      body: t('search.empty.scBody', { query: query.trim() }),
    };
  }, [dive, hasQuery, query, t]);

  return (
    <div className="relative min-h-full w-full" data-tg-hidden={hidden ? '1' : '0'}>
      <style>{WALL_KEYFRAMES}</style>
      <Atmosphere tint={wall.atmosphere.tint} energy={wall.atmosphere.energy} />

      <div className="relative pt-5" style={{ isolation: 'isolate' }}>
        {isUrl ? (
          <ResolveCard url={q} onDone={() => setQ('')} />
        ) : ytMode ? (
          <YouTubeWall query={query} />
        ) : (
          <>
            {dive ? (
              <div className="mb-1 flex justify-center px-4">
                <button
                  type="button"
                  onClick={() => setDive(null)}
                  className="inline-flex items-center gap-2 h-8 pl-2.5 pr-4 rounded-full text-[12px] text-white/70 hover:text-white transition-colors cursor-pointer"
                  style={{
                    background: 'rgba(255,255,255,0.05)',
                    border: '0.5px solid rgba(255,255,255,0.1)',
                  }}
                >
                  <ArrowLeft size={14} />
                  {t('search.diveFrom', { title: dive.title })}
                </button>
              </div>
            ) : !hasQuery ? (
              <div className="mb-1">
                <BrowseCategories genres={GENRES} onSelect={seedGenre} />
              </div>
            ) : null}

            {wall.entities.length > 0 ? (
              <div className="mb-2 max-w-[1100px] mx-auto w-full">
                <EntityStrip items={wall.entities} />
              </div>
            ) : wall.entitiesLoading ? (
              <div className="mb-2 max-w-[1100px] mx-auto w-full px-4 flex gap-3">
                {[0, 1, 2, 3, 4].map((i) => (
                  <div
                    key={`ent-sk-${i}`}
                    className="h-11 w-32 shrink-0 rounded-full skeleton-shimmer"
                    style={{ background: 'rgba(255,255,255,0.04)' }}
                  />
                ))}
              </div>
            ) : null}

            {!hasQuery && !dive ? null : wallEmpty ? (
              <EmptyState
                icon={empty.icon}
                title={empty.title}
                body={empty.body}
                cta={empty.cta}
                ctaIcon={empty.ctaIcon}
                onAction={empty.onAction}
              />
            ) : (
              <Wall
                items={wall.items}
                getQueue={getQueue}
                isLoading={wall.isLoading}
                hasMore={wall.hasMore}
                isFetchingMore={wall.isFetchingMore}
                onLoadMore={wall.loadMore}
                onDive={onDive}
              />
            )}
          </>
        )}
      </div>
    </div>
  );
}
