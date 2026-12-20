import { BRIDGE } from './bridge';
type Handler = (e: { event: string; payload: unknown; id: number }) => void;
const handlers = new Map<string, Set<Handler>>();
let es: EventSource | null = null;
function ensure() {
  if (es) return;
  es = new EventSource(`${BRIDGE}/events`);
  es.onmessage = (m) => {
    try {
      const { event, payload } = JSON.parse(m.data);
      handlers.get(event)?.forEach((h) => h({ event, payload, id: 0 }));
    } catch {}
  };
}
export async function listen(event: string, handler: Handler) {
  ensure();
  if (!handlers.has(event)) handlers.set(event, new Set());
  handlers.get(event)!.add(handler);
  return () => handlers.get(event)?.delete(handler);
}
export async function once(event: string, handler: Handler) {
  const un = await listen(event, (e) => { un(); handler(e); });
  return un;
}
export async function emit(event: string, payload?: unknown) {
  handlers.get(event)?.forEach((h) => h({ event, payload, id: 0 }));
}
export const TauriEvent = {};
