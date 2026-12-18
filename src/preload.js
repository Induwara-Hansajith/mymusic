const { contextBridge, ipcRenderer } = require('electron');

const CHANNELS = new Set([
  'ytm:search', 'ytm:search-more', 'ytm:suggestions', 'ytm:home', 'ytm:home-more', 'ytm:home-rich', 'ytm:explore', 'ytm:browse-endpoint', 'ytm:home-suggestions', 'ytm:album', 'ytm:artist', 'ytm:artist-thumb',
  'ytm:playlist', 'ytm:stream', 'ytm:invalidate-stream', 'ytm:lyrics', 'ytm:translate', 'ytm:romanize', 'ytm:radio',
  'ytm:precache', 'ytm:precache-stats', 'ytm:precache-clear', 'ytm:network-stats',
  'library:get', 'library:mutate',
  'window:setMiniMode', 'window:setFullScreen', 'window:getFullScreen', 'window:setKeepAwake', 'window:minimize', 'window:maximize', 'window:close', 'window:getState', 'hud:toggle', 'hud:sync', 'hud:getState', 'hud:pull', 'presence:update', 'presence:get-status', 'presence:refresh', 'app:open-external',
  'download:start', 'download:list', 'download:summary', 'download:reveal',
  'import:url', 'import:csv', 'import:match',
  'player:status',
  'updates:check', 'updates:install', 'updates:defer', 'updates:get-status',
  'auth:get-user', 'auth:signup', 'auth:signin', 'auth:signin-google', 'auth:signout', 'auth:reset-password', 'auth:sync-now', 'auth:get-config', 'auth:set-config',
  'auth:update-profile', 'auth:update-password', 'auth:force-push', 'auth:force-pull', 'auth:delete-cloud-data', 'auth:delete-account'
]);

const EVENTS = new Set([
  'cmd:toggle', 'cmd:next', 'cmd:prev',
  'updates:available', 'updates:progress', 'updates:error', 'updates:not-available',
  'updates:downloaded', 'updates:deferred-for-playback',
  'auth:state-changed', 'auth:sync-status', 'library:updated', 'presence:status-changed', 'window:fullscreen-changed', 'window:maximized-changed', 'window:mini-changed', 'hud:state-changed', 'hud:update', 'power:resume'
]);

contextBridge.exposeInMainWorld('api', {
  invoke: (channel, payload) => {
    if (!CHANNELS.has(channel)) return Promise.resolve({ ok: false, error: 'unknown channel' });
    return ipcRenderer.invoke(channel, payload);
  },
  on: (event, listener) => {
    if (!EVENTS.has(event)) return () => {};
    const wrapped = (_e, payload) => listener(payload);
    ipcRenderer.on(event, wrapped);
    return () => ipcRenderer.removeListener(event, wrapped);
  }
});
