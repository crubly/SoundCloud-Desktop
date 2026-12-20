const w = {
  minimize: async () => {}, toggleMaximize: async () => {}, close: async () => {},
  isFullscreen: async () => false, setFullscreen: async () => {}, scaleFactor: async () => window.devicePixelRatio,
  show: async () => {}, hide: async () => {}, setFocus: async () => {}, onFocusChanged: async () => () => {},
  listen: async () => () => {}, label: 'main',
};
export function getCurrentWindow() { return w; }
export const Window = { getCurrent: () => w };
