import { BRIDGE } from './bridge';
export async function invoke<T>(cmd: string, args: Record<string, unknown> = {}): Promise<T> {
  const res = await fetch(`${BRIDGE}/invoke/${cmd}`, { method: 'POST', body: JSON.stringify(args ?? {}) });
  const data = await res.json().catch(() => null);
  if (!res.ok) throw data ?? `invoke ${cmd} failed`;
  return data as T;
}
export function transformCallback() { return 0; }
export function convertFileSrc(p: string) { return p; }
