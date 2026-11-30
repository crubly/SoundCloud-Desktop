import { memo, type ReactNode } from 'react';
import { LIBRARY_KEYFRAMES } from '../library/keyframes';
import { USER_PAGE_KEYFRAMES } from '../user/keyframes';

export const WaveFrame = memo(function WaveFrame({ children }: { children: ReactNode }) {
  return (
    <div className="relative min-h-full w-full">
      <style>{LIBRARY_KEYFRAMES + USER_PAGE_KEYFRAMES}</style>
      <div className="relative mx-auto min-h-full max-w-[1320px] space-y-8 px-4 pt-5 pb-6 md:px-8">
        {children}
      </div>
    </div>
  );
});
