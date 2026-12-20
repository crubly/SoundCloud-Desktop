import { BRIDGE } from './bridge';
// Read-only view of the real app-data stores; writes stay in memory so the
// reference UI never touches the user's files.
export enum BaseDirectory { AppData = 14, AppCache = 13, AppConfig = 15, AppLocalData = 16 }
const mem = new Map<string, string>();
export async function exists(p: string) { if (mem.has(p)) return true; const r = await fetch(`${BRIDGE}/fs/${p}`); return r.ok; }
export async function readTextFile(p: string) { if (mem.has(p)) return mem.get(p)!; const r = await fetch(`${BRIDGE}/fs/${p}`); if (!r.ok) throw new Error('nf'); return r.text(); }
export async function writeTextFile(p: string, v: string) { mem.set(p, v); }
export async function writeFile() {}
export async function mkdir() {}
export async function remove(p: string) { mem.delete(p); }
export async function readDir() { return []; }
