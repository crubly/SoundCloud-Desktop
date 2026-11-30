import { Navigate, useSearchParams } from 'react-router-dom';

export function Library() {
  const [params] = useSearchParams();
  return (
    <Navigate
      to={params.get('tab') === 'playlists' ? '/library/playlists' : '/library/songs'}
      replace
    />
  );
}
