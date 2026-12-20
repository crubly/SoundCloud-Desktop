export async function appCacheDir() { return '/cache'; }
export async function appDataDir() { return '/data'; }
export async function join(...p: string[]) { return p.join('/'); }
