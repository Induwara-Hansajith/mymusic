// Discord Rich Presence manager for My Music Desktop
// Uses @xhayper/discord-rpc over local Discord IPC pipe with live status tracking,
// URL length guards (Discord rejects >256-char image URLs), Listening activity type,
// pause handling, settings reactivity, and automatic reconnect.

const { Client } = require('@xhayper/discord-rpc');

const RETRY_INTERVAL_MS = 15000;
const MAX_IMAGE_URL_LEN = 256;
const DEFAULT_ICON_URL = 'https://raw.githubusercontent.com/Induwara-Hansajith/mymusic/main/build/icon.png';
const RELEASES_URL = 'https://github.com/Induwara-Hansajith/mymusic/releases';

function sanitizeDiscordAppId(raw) {
  const cleaned = String(raw == null ? '' : raw).replace(/\s+/g, '');
  return /^\d{17,22}$/.test(cleaned) ? cleaned : '';
}

function padMin2(text, fallback) {
  const clean = String(text || '').trim() || fallback;
  return clean.length < 2 ? (clean + ' ') : clean;
}

function resolveArtworkUrl(thumb, trackId) {
  if (typeof thumb === 'string' && thumb.startsWith('https://') && thumb.length <= MAX_IMAGE_URL_LEN) {
    return thumb;
  }
  if (/^[A-Za-z0-9_-]{11}$/.test(String(trackId || ''))) {
    return `https://i.ytimg.com/vi/${trackId}/hqdefault.jpg`;
  }
  return DEFAULT_ICON_URL;
}

function buildDiscordActivity(payload, settings = {}) {
  if (!payload || !payload.title) return null;
  const playing = !!payload.playing;
  const showWhenPaused = !!settings.discordShowWhenPaused;
  if (!playing && !showWhenPaused) return null;

  const trackId = String(payload.id || '').trim();
  const isYt = /^[A-Za-z0-9_-]{11}$/.test(trackId);
  const ytUrl = isYt ? `https://music.youtube.com/watch?v=${trackId}` : undefined;
  const coverUrl = resolveArtworkUrl(payload.thumb, trackId);

  const details = padMin2(payload.title, 'My Music').slice(0, 128);
  const state = padMin2(payload.artist, 'Unknown Artist').slice(0, 128);
  const albumText = padMin2(payload.album || payload.title, 'My Music').slice(0, 128);

  const activity = {
    type: 2, // ActivityType.Listening
    statusDisplayType: 2, // StatusDisplayType.DETAILS
    details,
    state,
    largeImageKey: coverUrl,
    largeImageText: albumText,
    instance: false
  };

  if (ytUrl) {
    activity.detailsUrl = ytUrl;
    activity.largeImageUrl = ytUrl;
  }

  if (coverUrl !== DEFAULT_ICON_URL) {
    activity.smallImageKey = DEFAULT_ICON_URL;
    activity.smallImageText = playing ? 'My Music' : 'Paused';
  } else if (!playing) {
    activity.smallImageText = 'Paused';
  }

  const showTimestamps = settings.discordShowTimestamps !== false;
  const durationSec = Number(payload.duration) || 0;
  const progressSec = Math.max(0, Number(payload.progress) || 0);
  if (playing && showTimestamps && durationSec > 0) {
    const now = Date.now();
    const clampedProgress = Math.min(durationSec, progressSec);
    activity.startTimestamp = Math.floor(now - clampedProgress * 1000);
    activity.endTimestamp = Math.floor(now + Math.max(0, durationSec - clampedProgress) * 1000);
  }

  if (settings.discordShowButtons !== false) {
    const buttons = [];
    if (ytUrl) {
      buttons.push({ label: 'Listen on YouTube Music', url: ytUrl });
    }
    buttons.push({ label: 'Get My Music', url: RELEASES_URL });
    activity.buttons = buttons.slice(0, 2);
  }

  return activity;
}

class DiscordPresenceManager {
  constructor(opts = {}) {
    this.getSettings = typeof opts.getSettings === 'function' ? opts.getSettings : () => ({});
    this.ClientClass = opts.ClientClass || Client;
    this.log = typeof opts.log === 'function' ? opts.log : () => {};
    this.onStatusChange = typeof opts.onStatusChange === 'function' ? opts.onStatusChange : () => {};
    this.retryIntervalMs = opts.retryIntervalMs || RETRY_INTERVAL_MS;

    this.client = null;
    this.appId = '';
    this.connectPromise = null;
    this.lastAttemptAt = 0;
    this.lastActivityKey = '';
    this.lastStartTs = 0;
    this.lastPayload = null;
    this.lastUpdatedAt = 0;
    this.destroyed = false;

    this.status = {
      state: 'off',
      user: null,
      appId: '',
      message: null
    };

    if (!opts.disableAutoRetry) {
      this._retryTimer = setInterval(() => {
        if (this.destroyed) return;
        const s = this._readSettings();
        const appId = sanitizeDiscordAppId(s.discordAppId || process.env.MYMUSIC_DISCORD_APP_ID);
        if (s.discordPresence !== false && appId && !this.client?.isConnected) {
          this.refresh().catch(() => {});
        }
      }, this.retryIntervalMs);
      if (this._retryTimer.unref) this._retryTimer.unref();
    } else {
      this._retryTimer = null;
    }
  }

  _readSettings() {
    try {
      return this.getSettings() || {};
    } catch {
      return {};
    }
  }

  _setStatus(next) {
    const changed =
      this.status.state !== next.state ||
      this.status.user !== next.user ||
      this.status.appId !== next.appId ||
      this.status.message !== next.message;
    this.status = { ...next };
    if (changed) {
      try { this.onStatusChange(this.getStatus()); } catch {}
    }
  }

  getStatus() {
    return { ...this.status };
  }

  async update(payload) {
    this.lastPayload = payload ? { ...payload } : null;
    this.lastUpdatedAt = Date.now();
    return this.sync(this.lastPayload);
  }

  async refresh(forceReconnect = false) {
    if (forceReconnect) {
      this.lastAttemptAt = 0;
      this.lastActivityKey = '';
      this.lastStartTs = 0;
    }
    const base = this.lastPayload;
    if (!base) {
      return this.sync(null);
    }
    const elapsedSec = base.playing && this.lastUpdatedAt
      ? Math.max(0, (Date.now() - this.lastUpdatedAt) / 1000)
      : 0;
    return this.sync({
      ...base,
      progress: (Number(base.progress) || 0) + elapsedSec
    });
  }

  async sync(payload) {
    if (this.destroyed) return this.getStatus();

    const s = this._readSettings();
    const enabled = s.discordPresence !== false;
    const appId = sanitizeDiscordAppId(s.discordAppId || process.env.MYMUSIC_DISCORD_APP_ID);

    if (!enabled) {
      await this.disconnect();
      this._setStatus({ state: 'off', user: null, appId, message: 'Disabled in settings' });
      return this.getStatus();
    }

    if (!appId) {
      await this.disconnect();
      this._setStatus({
        state: 'needs-id',
        user: null,
        appId: '',
        message: 'Paste your Discord Application ID in Settings to activate Rich Presence'
      });
      return this.getStatus();
    }

    if (this.appId && this.appId !== appId) {
      await this.disconnect();
      this.lastAttemptAt = 0;
    }
    this.appId = appId;

    const connected = await this.connect(appId);
    if (!connected || !this.client || !this.client.user) {
      return this.getStatus();
    }

    const userName = this.client.user.username || this.client.user.global_name || 'Discord User';
    this._setStatus({ state: 'connected', user: userName, appId, message: null });

    const activity = buildDiscordActivity(payload, s);
    if (!activity) {
      if (this.lastActivityKey !== '') {
        await this.client.user.clearActivity().catch(() => {});
        this.lastActivityKey = '';
        this.lastStartTs = 0;
      }
      return this.getStatus();
    }

    const nextKey = [
      payload.id || '',
      payload.title || '',
      payload.artist || '',
      payload.album || '',
      activity.largeImageKey || '',
      payload.playing ? '1' : '0',
      s.discordShowTimestamps !== false ? '1' : '0',
      s.discordShowButtons !== false ? '1' : '0',
      s.discordShowWhenPaused ? '1' : '0',
      appId
    ].join('|');
    const nextStartTs = activity.startTimestamp || 0;
    const tsChanged =
      (!!nextStartTs !== !!this.lastStartTs) ||
      (nextStartTs > 0 && Math.abs(nextStartTs - this.lastStartTs) > 2500);

    if (nextKey === this.lastActivityKey && !tsChanged) {
      return this.getStatus();
    }

    try {
      await this.client.user.setActivity(activity);
      this.lastActivityKey = nextKey;
      this.lastStartTs = nextStartTs;
      this._setStatus({ state: 'connected', user: userName, appId, message: null });
    } catch (err) {
      const msg = (err && err.message) || String(err || 'Activity rejected');
      this.log('Discord presence update failed:', msg);
      this._setStatus({
        state: 'connected',
        user: userName,
        appId,
        message: `Discord rejected activity update: ${msg}`
      });
    }
    return this.getStatus();
  }

  async connect(appId) {
    if (this.client && this.client.isConnected && this.client.user) return true;
    if (this.connectPromise) {
      await this.connectPromise;
      return !!(this.client && this.client.isConnected && this.client.user);
    }
    if (Date.now() - this.lastAttemptAt < this.retryIntervalMs) {
      return false;
    }
    this.lastAttemptAt = Date.now();
    this._setStatus({ state: 'connecting', user: null, appId, message: null });

    let client;
    try {
      client = new this.ClientClass({
        clientId: appId,
        transport: { type: 'ipc' }
      });
    } catch (err) {
      const msg = (err && err.message) || String(err || '');
      this._setStatus({ state: 'rejected', user: null, appId, message: `Discord RPC client init failed: ${msg}` });
      return false;
    }

    client.on('disconnected', () => {
      if (this.client !== client) return;
      this.client = null;
      this.lastActivityKey = '';
      this.lastStartTs = 0;
      this._setStatus({
        state: 'no-discord',
        user: null,
        appId,
        message: 'Discord disconnected'
      });
    });

    client.on('error', (err) => {
      this.log('Discord RPC error:', (err && err.message) || err);
    });

    this.connectPromise = Promise.resolve()
      .then(() => client.login())
      .then(() => {
        if (this.destroyed) {
          client.destroy().catch(() => {});
          return;
        }
        this.client = client;
        this.lastActivityKey = '';
        this.lastStartTs = 0;
        const userName = client.user ? (client.user.username || client.user.global_name || 'Discord User') : null;
        this.log('Discord RPC connected' + (userName ? ' as ' + userName : ''));
        this._setStatus({ state: 'connected', user: userName, appId, message: null });
      })
      .catch((err) => {
        this.client = null;
        this.lastActivityKey = '';
        this.lastStartTs = 0;
        try { Promise.resolve(client.destroy()).catch(() => {}); } catch {}
        const msg = (err && err.message) || String(err || '');
        const isNoDiscord = /could not connect|unable to find any discord|enoent|econnrefused|pipe/i.test(msg);
        this.log('Discord RPC login skipped:', msg);
        this._setStatus({
          state: isNoDiscord ? 'no-discord' : 'rejected',
          user: null,
          appId,
          message: isNoDiscord
            ? 'Open the Discord desktop app to connect Rich Presence'
            : 'Discord rejected this Application ID (check Developer Portal)'
        });
      })
      .finally(() => {
        this.connectPromise = null;
      });

    await this.connectPromise;
    return !!(this.client && this.client.isConnected && this.client.user);
  }

  async disconnect() {
    const client = this.client;
    this.client = null;
    this.lastActivityKey = '';
    this.lastStartTs = 0;
    if (client) {
      try { await client.user?.clearActivity(); } catch {}
      try { await client.destroy(); } catch {}
    }
  }

  async destroy() {
    this.destroyed = true;
    if (this._retryTimer) {
      clearInterval(this._retryTimer);
      this._retryTimer = null;
    }
    await this.disconnect();
  }
}

module.exports = {
  DiscordPresenceManager,
  sanitizeDiscordAppId,
  buildDiscordActivity,
  resolveArtworkUrl,
  DEFAULT_ICON_URL,
  RELEASES_URL
};
