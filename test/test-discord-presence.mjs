import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { EventEmitter } from 'node:events';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const {
  DiscordPresenceManager,
  sanitizeDiscordAppId,
  buildDiscordActivity,
  resolveArtworkUrl,
  DEFAULT_ICON_URL,
  RELEASES_URL
} = require('../src/lib/discord-presence.js');

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '..');

test('DiscordPresence: sanitizeDiscordAppId validates Discord snowflakes', () => {
  assert.equal(sanitizeDiscordAppId(' 123456789012345678 '), '123456789012345678');
  assert.equal(sanitizeDiscordAppId('1234567890123456789012'), '1234567890123456789012');
  assert.equal(sanitizeDiscordAppId('12345'), '');
  assert.equal(sanitizeDiscordAppId('abc123456789012345'), '');
  assert.equal(sanitizeDiscordAppId(null), '');
});

test('DiscordPresence: resolveArtworkUrl enforces HTTPS and Discord 256-char limit', () => {
  assert.equal(resolveArtworkUrl('https://lh3.googleusercontent.com/cover.jpg', 'dQw4w9WgXcQ'), 'https://lh3.googleusercontent.com/cover.jpg');
  const hugeUrl = 'https://example.com/' + 'a'.repeat(260);
  assert.equal(resolveArtworkUrl(hugeUrl, 'dQw4w9WgXcQ'), 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
  assert.equal(resolveArtworkUrl('http://insecure.example/x.jpg', ''), DEFAULT_ICON_URL);
});

test('DiscordPresence: buildDiscordActivity constructs Listening RPC payload with timestamps and buttons', () => {
  const act = buildDiscordActivity({
    id: 'dQw4w9WgXcQ',
    title: 'Midnight Echoes',
    artist: 'A',
    album: 'Night Drive',
    thumb: 'https://lh3.googleusercontent.com/art.jpg',
    duration: 210,
    progress: 45,
    playing: true
  }, {
    discordShowTimestamps: true,
    discordShowButtons: true,
    discordShowWhenPaused: false
  });

  assert.ok(act);
  assert.equal(act.type, 2);
  assert.equal(act.statusDisplayType, 2);
  assert.equal(act.details, 'Midnight Echoes');
  assert.equal(act.state, 'A '); // padded to >= 2 chars
  assert.equal(act.largeImageKey, 'https://lh3.googleusercontent.com/art.jpg');
  assert.equal(act.smallImageKey, DEFAULT_ICON_URL);
  assert.equal(act.detailsUrl, 'https://music.youtube.com/watch?v=dQw4w9WgXcQ');
  assert.ok(act.startTimestamp < act.endTimestamp);
  assert.equal(act.buttons.length, 2);
  assert.equal(act.buttons[0].label, 'Listen on YouTube Music');
  assert.equal(act.buttons[1].url, RELEASES_URL);

  // Paused track hidden unless discordShowWhenPaused is true
  assert.equal(buildDiscordActivity({ title: 'Song', playing: false }, { discordShowWhenPaused: false }), null);
  const pausedAct = buildDiscordActivity({ title: 'Song', playing: false, duration: 100, progress: 20 }, { discordShowWhenPaused: true });
  assert.ok(pausedAct);
  assert.equal(pausedAct.startTimestamp, undefined);
  assert.equal(pausedAct.smallImageText, 'Paused');
});

test('DiscordPresenceManager: lifecycle handles needs-id, connect, setActivity, pause clear, reject cleanup & destroy', async () => {
  const activities = [];
  let clearedCount = 0;
  let destroyedCount = 0;
  let shouldReject = null;

  class MockClient extends EventEmitter {
    constructor(opts) {
      super();
      this.clientId = opts.clientId;
      this.isConnected = false;
      this.user = null;
    }
    async login() {
      if (shouldReject) throw new Error(shouldReject);
      this.isConnected = true;
      this.user = {
        username: 'induw',
        setActivity: async (act) => { activities.push(act); },
        clearActivity: async () => { clearedCount++; }
      };
    }
    async destroy() {
      destroyedCount++;
      this.isConnected = false;
      this.user = null;
    }
  }

  let currentSettings = {
    discordPresence: true,
    discordAppId: '',
    discordShowTimestamps: true,
    discordShowWhenPaused: false,
    discordShowButtons: true
  };
  const statuses = [];

  const mgr = new DiscordPresenceManager({
    getSettings: () => currentSettings,
    ClientClass: MockClient,
    disableAutoRetry: true,
    retryIntervalMs: 10,
    onStatusChange: (s) => statuses.push(s)
  });

  // 1. Missing App ID -> needs-id
  let st = await mgr.update({ id: 'dQw4w9WgXcQ', title: 'Track 1', artist: 'Artist', playing: true, duration: 180, progress: 10 });
  assert.equal(st.state, 'needs-id');
  assert.equal(activities.length, 0);

  // 2. Discord not running -> no-discord + cleans up failed client
  currentSettings.discordAppId = '123456789012345678';
  shouldReject = 'Could not connect to Discord client';
  st = await mgr.refresh(true);
  assert.equal(st.state, 'no-discord');
  assert.equal(destroyedCount, 1);

  // 3. Connected -> sets activity once, deduplicates identical repeat, updates on new song
  shouldReject = null;
  st = await mgr.refresh(true);
  assert.equal(st.state, 'connected');
  assert.equal(st.user, 'induw');
  assert.equal(activities.length, 1);
  assert.equal(activities[0].details, 'Track 1');

  await mgr.update({ id: 'dQw4w9WgXcQ', title: 'Track 1', artist: 'Artist', playing: true, duration: 180, progress: 11 });
  assert.equal(activities.length, 1);

  await mgr.update({ id: 'aaaaaaaaaaa', title: 'Track 2', artist: 'Artist 2', playing: true, duration: 200, progress: 0 });
  assert.equal(activities.length, 2);

  // 4. Pause when discordShowWhenPaused is false -> clears activity
  await mgr.update({ id: 'aaaaaaaaaaa', title: 'Track 2', artist: 'Artist 2', playing: false, duration: 200, progress: 5 });
  assert.equal(clearedCount, 1);

  // 5. Destroy disconnects cleanly
  await mgr.destroy();
  assert.ok(destroyedCount >= 2);
});

test('App wiring: Discord Rich Presence IPC, preload, auth-sync & Settings UI are wired', () => {
  const mainJs = fs.readFileSync(path.join(rootDir, 'src', 'main.js'), 'utf8');
  const preloadJs = fs.readFileSync(path.join(rootDir, 'src', 'preload.js'), 'utf8');
  const authSyncJs = fs.readFileSync(path.join(rootDir, 'src', 'lib', 'auth-sync.js'), 'utf8');
  const appJs = fs.readFileSync(path.join(rootDir, 'src', 'renderer', 'app.js'), 'utf8');

  assert.ok(mainJs.includes("ipcMain.handle('presence:update'"));
  assert.ok(mainJs.includes("ipcMain.handle('presence:get-status'"));
  assert.ok(mainJs.includes("ipcMain.handle('presence:refresh'"));
  assert.ok(preloadJs.includes("'presence:get-status'"));
  assert.ok(preloadJs.includes("'presence:status-changed'"));
  assert.ok(authSyncJs.includes('discordPresence'));
  assert.ok(appJs.includes('id="cardDiscordPresence"'));
  assert.ok(appJs.includes('id="settingDiscordAppId"'));
  assert.ok(appJs.includes('id="settingDiscordPresence"'));
  assert.ok(appJs.includes("window.api.on('presence:status-changed'"));
});
