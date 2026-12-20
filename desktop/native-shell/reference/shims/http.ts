import { BRIDGE } from './bridge';
// Local API calls go straight from the page (CORS allows :1420); external
// GETs (waveforms etc.) go through the core to dodge CORS.
export async function fetch(input: string | URL | Request, init?: RequestInit) {
  const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
  const local = /^https?:\/\/(127\.0\.0\.1|localhost)[:/]/.test(url);
  if (local || (init?.method && init.method !== 'GET')) return window.fetch(input, init);
  return window.fetch(`${BRIDGE}/fetch?url=${encodeURIComponent(url)}`, { signal: init?.signal });
}
