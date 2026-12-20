// Dev-only design reference: runs the ORIGINAL React UI in a browser against
// the native core's debug RPC. Start the native app with SC_DEBUG_RPC_PORT=47123,
// then: npx vite --config native-shell/reference/vite.config.ts (from desktop/).
import { readFileSync } from 'node:fs';
import path from 'node:path';
import tailwindcss from '@tailwindcss/vite';
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';

const desktop = path.resolve(__dirname, '../..');
const shim = (f: string) => path.resolve(__dirname, 'shims', f);
const pkg = JSON.parse(readFileSync(path.join(desktop, 'package.json'), 'utf-8'));

export default defineConfig({
  root: desktop,
  define: { __APP_VERSION__: JSON.stringify(pkg.version) },
  resolve: {
    alias: [
      { find: '@tauri-apps/api/core', replacement: shim('core.ts') },
      { find: '@tauri-apps/api/event', replacement: shim('event.ts') },
      { find: '@tauri-apps/api/window', replacement: shim('window.ts') },
      { find: '@tauri-apps/api/app', replacement: shim('app.ts') },
      { find: '@tauri-apps/api/path', replacement: shim('path.ts') },
      { find: '@tauri-apps/plugin-fs', replacement: shim('fs.ts') },
      { find: '@tauri-apps/plugin-http', replacement: shim('http.ts') },
      { find: '@tauri-apps/plugin-opener', replacement: shim('opener.ts') },
    ],
  },
  plugins: [
    react(),
    tailwindcss(),
    {
      name: 'sc-reference',
      // macOS builds load images via the custom `scproxy://` scheme, which a
      // browser can't — use the http proxy path the other platforms use.
      transform(code, id) {
        if (id.endsWith('/src/lib/asset-url.ts')) return code.replaceAll('!isMac()', 'true');
        // No react-scan dev overlay in the reference.
        if (id.endsWith('/src/main.tsx')) return code.replace('https://unpkg.com/react-scan/dist/auto.global.js', 'data:text/javascript,');
        return undefined;
      },
      transformIndexHtml(html) {
        return html.replace('</head>', '<style>html,body{background:#000}</style></head>');
      },
    },
  ],
  server: { port: 1420, strictPort: true },
});
