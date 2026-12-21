const { app, BrowserWindow, ipcMain, Menu, Tray, nativeImage, session, Notification, shell, screen, powerSaveBlocker, powerMonitor } = require('electron');
const path = require('path');
const fs = require('fs');
const http = require('http');
const https = require('https');
const crypto = require('crypto');
const { pathToFileURL } = require('url');
const { autoUpdater } = require('electron-updater');

const store = require('./lib/store');
const ytm = require('./lib/ytm');
const precache = require('./lib/precache');
const downloader = require('./lib/downloader');
const importer = require('./lib/importer');
const authSync = require('./lib/auth-sync');
const { splitSemverParts, isNewerVersion, pickLinuxReleaseFromList } = require('./lib/semver');
const { DiscordPresenceManager } = require('./lib/discord-presence');
const preCacheStore = new precache.PreCacheStore();

app.setAppUserModelId('com.induw.mymusic');

function log(...args) {
  const line = args.map(a => (typeof a === 'string' ? a : JSON.stringify(a))).join(' ');
  console.log('[main]', line);
}

process.on('uncaughtException', (e) => console.error('[crash]', e));

// Single instance lock: prevent orphaned background copies and focus existing window
let mainWindow = null;
let hudWindow = null;
let lastHudPayload = null;
let tray = null;
let appIsQuitting = false;
let currentPlaybackStatus = { playing: false, title: '', artist: '' };
let updateInterval = null;
let pendingUpdateInfo = null;
let updateDownloadedInfo = null;
let updateCheckIsManual = false;
let updateCheckInProgress = false;
let installAfterDownload = false;
let updateDownloadStarted = false;

const gotTheLock = app.requestSingleInstanceLock();
if (!gotTheLock) {
  log('Another instance is already running; focusing existing instance and quitting');
  app.quit();
} else {
  app.on('second-instance', () => {
    if (mainWindow) {
      if (mainWindow.isMinimized()) mainWindow.restore();
      mainWindow.show();
      mainWindow.focus();
    }
  });
}

// Windows thumbar buttons
let icons = null;
function loadThumbarIcons() {
  if (icons) return icons;
  try {
    const dir = path.join(__dirname, '..', 'build', 'thumbar');
    const playImg = nativeImage.createFromPath(path.join(dir, 'play.png'));
    const pauseImg = nativeImage.createFromPath(path.join(dir, 'pause.png'));
    const prevImg = nativeImage.createFromPath(path.join(dir, 'prev.png'));
    const nextImg = nativeImage.createFromPath(path.join(dir, 'next.png'));
    if (!playImg.isEmpty() && !pauseImg.isEmpty() && !prevImg.isEmpty() && !nextImg.isEmpty()) {
      icons = { play: playImg, pause: pauseImg, prev: prevImg, next: nextImg };
    }
  } catch (e) {
    log('Failed to load thumbar icons:', e.message);
  }
  return icons;
}

function updateThumbar(playing) {
  if (!mainWindow || mainWindow.isDestroyed() || process.platform !== 'win32') return;
  const ic = loadThumbarIcons();
  if (!ic) return;
  try {
    mainWindow.setThumbarButtons([
      {
        tooltip: 'Previous',
        icon: ic.prev,
        click: () => { if (mainWindow && !mainWindow.isDestroyed()) mainWindow.webContents.send('cmd:prev'); }
      },
      {
        tooltip: playing ? 'Pause' : 'Play',
        icon: playing ? ic.pause : ic.play,
        click: () => { if (mainWindow && !mainWindow.isDestroyed()) mainWindow.webContents.send('cmd:toggle'); }
      },
      {
        tooltip: 'Next',
        icon: ic.next,
        click: () => { if (mainWindow && !mainWindow.isDestroyed()) mainWindow.webContents.send('cmd:next'); }
      }
    ]);
  } catch {
    // Ignore thumbar updates before window is ready or if not supported
  }
}

function createTray() {
  if (tray) return;
  try {
    const iconPath = path.join(__dirname, '..', 'build', 'icon.ico');
    const pngPath = path.join(__dirname, '..', 'build', 'icon.png');
    let trayIcon = null;
    if (fs.existsSync(iconPath)) {
      trayIcon = nativeImage.createFromPath(iconPath);
    } else if (fs.existsSync(pngPath)) {
      trayIcon = nativeImage.createFromPath(pngPath);
    }
    if (!trayIcon || trayIcon.isEmpty()) {
      log('Tray icon file missing or empty, skipping tray creation');
      return;
    }
    tray = new Tray(trayIcon);
    tray.setToolTip('My Music');
    updateTrayMenu();

    tray.on('click', () => {
      if (!mainWindow || mainWindow.isDestroyed()) return;
      if (mainWindow.isVisible()) {
        if (mainWindow.isFocused()) mainWindow.hide();
        else mainWindow.focus();
      } else {
        mainWindow.show();
        mainWindow.focus();
      }
    });
  } catch (e) {
    log('Tray creation skipped/failed:', (e && e.message) || e);
  }
}

function updateTrayMenu() {
  if (!tray) return;
  const trackInfo = currentPlaybackStatus.title
    ? `${currentPlaybackStatus.title} — ${currentPlaybackStatus.artist || 'Unknown'}`
    : 'No track playing';

  const contextMenu = Menu.buildFromTemplate([
    { label: trackInfo.length > 42 ? trackInfo.slice(0, 42) + '…' : trackInfo, enabled: false },
    { type: 'separator' },
    {
      label: currentPlaybackStatus.playing ? 'Pause' : 'Play',
      click: () => { if (mainWindow && !mainWindow.isDestroyed()) mainWindow.webContents.send('cmd:toggle'); }
    },
    {
      label: 'Next Track',
      click: () => { if (mainWindow && !mainWindow.isDestroyed()) mainWindow.webContents.send('cmd:next'); }
    },
    {
      label: 'Previous Track',
      click: () => { if (mainWindow && !mainWindow.isDestroyed()) mainWindow.webContents.send('cmd:prev'); }
    },
    { type: 'separator' },
    {
      label: (mainWindow && mainWindow.isVisible()) ? 'Hide Window' : 'Show Window',
      click: () => {
        if (!mainWindow || mainWindow.isDestroyed()) return;
        if (mainWindow.isVisible()) mainWindow.hide();
        else { mainWindow.show(); mainWindow.focus(); }
      }
    },
    {
      label: 'Quit My Music',
      click: () => {
        appIsQuitting = true;
        app.quit();
      }
    }
  ]);
  tray.setContextMenu(contextMenu);
  if (currentPlaybackStatus.title) {
    tray.setToolTip(`My Music: ${trackInfo}`.slice(0, 127));
  } else {
    tray.setToolTip('My Music');
  }
}

function updatePlayerStatus(p) {
  currentPlaybackStatus = {
    playing: !!p.playing,
    title: p.title || '',
    artist: p.artist || ''
  };
  setPlaybackAppSuspension(currentPlaybackStatus.playing);
  updateThumbar(currentPlaybackStatus.playing);
  updateTrayMenu();
  return true;
}

function createWindow() {
  const win = new BrowserWindow({
    width: 1360,
    height: 860,
    minWidth: 1080,
    minHeight: 680,
    frame: false,
    backgroundColor: '#07090e',
    title: 'My Music',
    icon: fs.existsSync(path.join(__dirname, '..', 'build', 'icon.png'))
      ? path.join(__dirname, '..', 'build', 'icon.png')
      : undefined,
    show: true,
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      spellcheck: false,
      backgroundThrottling: false
    }
  });

  mainWindow = win;

  win.on('close', (e) => {
    if (appIsQuitting) return;
    try {
      const s = store.all();
      const closeToTray = s && s.settings && s.settings.closeToTray;
      if (closeToTray) {
        e.preventDefault();
        win.hide();
        updateTrayMenu();
      }
    } catch { /* proceed with normal close */ }
  });

  win.once('ready-to-show', () => {
    win.show();
    win.focus();
    updateThumbar(false);
    log('window visible');
  });

  setTimeout(() => {
    if (!win.isDestroyed() && !win.isVisible()) {
      win.show();
      win.focus();
      log('fallback window show triggered');
    }
  }, 400);

  win.webContents.on('did-fail-load', (e, code, desc) => {
    console.error('[main] load failed:', code, desc);
  });

  win.webContents.on('render-process-gone', (e, details) => {
    console.error('[main] render process gone:', details);
  });

  // Navigation hardening: no popups, no off-app navigation.
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  const appUrl = pathToFileURL(path.join(__dirname, 'renderer', 'index.html')).href;
  win.webContents.on('will-navigate', (e, url) => {
    // Single-page app: only the packaged page may ever be navigated to.
    if (url !== appUrl) e.preventDefault();
  });
  const notifyMaxState = () => {
    if (!win.isDestroyed()) {
      win.webContents.send('window:maximized-changed', { maximized: win.isMaximized() });
    }
  };
  win.on('maximize', notifyMaxState);
  win.on('unmaximize', notifyMaxState);

  win.webContents.on('console-message', (...args) => {
    try {
      const p = args[1];
      let msg = null;
      if (typeof args[2] === 'string') msg = args[2];
      else if (p && typeof p === 'object') msg = p.message || JSON.stringify(p).slice(0, 300);
      if (msg) log('[renderer]', msg.slice(0, 300));
    } catch { /* ignore logging failures */ }
  });

  win.webContents.on('before-input-event', (event, input) => {
    if (input.type === 'keyDown' && input.key === 'F11' && !input.alt && !input.control && !input.meta && !input.shift) {
      event.preventDefault();
      setWindowFullScreen(!win.isFullScreen());
    }
  });

  const notifyFullscreenState = () => {
    if (!win.isDestroyed()) {
      win.webContents.send('window:fullscreen-changed', { fullscreen: win.isFullScreen() });
    }
  };
  win.on('enter-full-screen', notifyFullscreenState);
  win.on('leave-full-screen', notifyFullscreenState);
  win.on('enter-html-full-screen', notifyFullscreenState);
  win.on('leave-html-full-screen', notifyFullscreenState);

  win.webContents.once('did-finish-load', () => {
    presenceManager.refresh(false).then((status) => {
      if (!win.isDestroyed()) {
        win.webContents.send('presence:status-changed', status);
      }
    }).catch(() => {});
  });

  win.loadFile(path.join(__dirname, 'renderer', 'index.html'));
}

const ok = (data) => ({ ok: true, data });
const fail = (e) => ({ ok: false, error: (e && e.message) || String(e) });

const wrap = (fn) => async (_ev, payload) => {
  try { return ok(await fn(payload || {})); }
  catch (e) { console.error('[ipc] failed:', (e && e.message) || e); return fail(e); }
};

function updaterSupported() {
  if (!app.isPackaged || process.env.PORTABLE_EXECUTABLE_DIR) return false;
  const updateConfig = path.join(process.resourcesPath, 'app-update.yml');
  if (!fs.existsSync(updateConfig)) return false;
  if (process.platform === 'win32') {
    // The NSIS installer creates an uninstaller beside the app executable. ZIP and
    // portable builds do not have this marker and must be updated manually.
    try {
      return fs.readdirSync(path.dirname(process.execPath)).some(name => /^uninstall.*\.exe$/i.test(name));
    } catch {
      return false;
    }
  }
  if (process.platform === 'linux') {
    // Linux supports both AppImage and standalone/script installations
    return true;
  }
  return false;
}

async function checkLinuxGitHubRelease() {
  const res = await fetch('https://api.github.com/repos/Induwara-Hansajith/mymusic/releases', {
    headers: { 'User-Agent': 'MyMusic-Updater' }
  });
  if (!res.ok) throw new Error(`GitHub releases API returned HTTP ${res.status}`);
  const releases = await res.json();
  return pickLinuxReleaseFromList(releases, app.getVersion());
}

async function downloadLinuxUpdate(pendingInfo) {
  const tmpTarPath = path.join(app.getPath('temp'), `My.Music.${pendingInfo.version}.tar.gz`);
  log(`Starting Linux update download: ${pendingInfo.downloadUrl} -> ${tmpTarPath}`);
  const res = await fetch(pendingInfo.downloadUrl, { headers: { 'User-Agent': 'MyMusic-Updater' } });
  if (!res.ok) throw new Error(`Download failed: HTTP ${res.status}`);
  const total = Number(res.headers.get('content-length')) || 0;
  let transferred = 0;
  const fileStream = fs.createWriteStream(tmpTarPath);

  const reader = res.body.getReader();
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    fileStream.write(Buffer.from(value));
    transferred += value.length;
    const percent = total > 0 ? (transferred / total) * 100 : 0;
    sendUpdateEvent('updates:progress', {
      percent: Math.max(0, Math.min(100, percent)),
      bytesPerSecond: 0,
      transferred,
      total
    });
  }

  await new Promise((resolve, reject) => {
    fileStream.on('finish', resolve);
    fileStream.on('error', reject);
    fileStream.end();
  });

  updateDownloadStarted = false;
  updateDownloadedInfo = {
    version: pendingInfo.version,
    tarPath: tmpTarPath,
    isLinux: true
  };
  log('Linux update downloaded to:', tmpTarPath);
  sendUpdateEvent('updates:downloaded', {
    version: updateDownloadedInfo.version,
    playing: currentPlaybackStatus.playing
  });
}

function applyLinuxDownloadedUpdate(downloadedInfo) {
  const { spawn } = require('child_process');
  const appDir = path.dirname(process.execPath);
  const updateScript = path.join(appDir, 'update.sh');
  let cmd, args;

  if (fs.existsSync(updateScript)) {
    cmd = 'bash';
    args = [updateScript, downloadedInfo.tarPath];
  } else {
    cmd = 'bash';
    args = ['-c', `curl -fsSL https://raw.githubusercontent.com/Induwara-Hansajith/mymusic/main/scripts/install.sh | bash -s -- "${downloadedInfo.tarPath}"`];
  }

  log(`Executing Linux update command: ${cmd} ${args.join(' ')}`);
  const child = spawn(cmd, args, {
    detached: true,
    stdio: 'ignore'
  });
  child.unref();

  setTimeout(() => {
    appIsQuitting = true;
    app.quit();
  }, 1000);
}

function sendUpdateEvent(channel, payload) {
  if (!mainWindow || mainWindow.isDestroyed()) return;
  mainWindow.webContents.send(channel, payload);
}

function focusMainWindow() {
  if (!mainWindow || mainWindow.isDestroyed()) return;
  if (mainWindow.isMinimized()) mainWindow.restore();
  mainWindow.show();
  mainWindow.focus();
}

function showUpdateNotification(info) {
  if (!Notification.isSupported()) return;
  try {
    const options = {
      title: 'My Music update available',
      body: `Version ${info.version} is ready. Open My Music to choose Update now or Later.`
    };
    const iconPath = path.join(__dirname, '..', 'build', 'icon.png');
    if (fs.existsSync(iconPath)) options.icon = iconPath;
    const notification = new Notification(options);
    notification.on('click', focusMainWindow);
    notification.show();
  } catch (e) {
    log('Update notification could not be shown:', e.message);
  }
}

async function checkForUpdate(manual = true) {
  if (!updaterSupported()) throw new Error('Automatic updates are available only in installed versions.');
  const currentSettings = store.all().settings || {};
  if (!manual && currentSettings.autoUpdate === false) return { skipped: true };
  if (updateCheckInProgress) return { checking: true };
  if (manual && currentSettings.updateDeferredVersion) {
    store.mutate({ type: 'settings.set', patch: { updateDeferredVersion: '' } });
  }
  updateCheckIsManual = !!manual;
  updateCheckInProgress = true;

  if (process.platform === 'linux' && !process.env.APPIMAGE) {
    try {
      const release = await checkLinuxGitHubRelease();
      updateCheckInProgress = false;
      if (release && isNewerVersion(release.version, app.getVersion())) {
        pendingUpdateInfo = {
          version: release.version,
          downloadUrl: release.downloadUrl,
          isLinux: true
        };
        const deferred = (store.all().settings || {}).updateDeferredVersion;
        if (deferred && deferred === pendingUpdateInfo.version) {
          log('Update remains deferred:', pendingUpdateInfo.version);
          updateCheckIsManual = false;
          return { deferred: true };
        }
        const isManual = updateCheckIsManual;
        sendUpdateEvent('updates:available', {
          version: pendingUpdateInfo.version,
          manual: isManual,
          autoDownloading: false,
          isLinux: true
        });
        if (isManual && (!mainWindow || mainWindow.isDestroyed() || !mainWindow.isVisible())) {
          showUpdateNotification(pendingUpdateInfo);
        }
      } else {
        if (updateCheckIsManual) sendUpdateEvent('updates:not-available', { version: app.getVersion() });
      }
      updateCheckIsManual = false;
      return { checking: true };
    } catch (error) {
      updateCheckInProgress = false;
      const isManual = updateCheckIsManual;
      updateCheckIsManual = false;
      if (isManual) sendUpdateEvent('updates:error', { manual: true, message: error.message });
      throw error;
    }
  }

  try {
    await autoUpdater.checkForUpdates();
  } catch (error) {
    updateCheckInProgress = false;
    updateCheckIsManual = false;
    throw error;
  }
  return { checking: true };
}

function startUpdateChecker() {
  if (!updaterSupported()) {
    log('Auto-updater disabled for development, portable, and ZIP builds');
    return;
  }
  if (process.platform === 'linux' && !process.env.APPIMAGE) {
    setTimeout(() => checkForUpdate(false).catch((e) => log('Initial Linux update check failed:', e.message)), 12000);
    updateInterval = setInterval(() => {
      checkForUpdate(false).catch((e) => log('Scheduled Linux update check failed:', e.message));
    }, 6 * 60 * 60 * 1000);
    return;
  }
  const currentSettings = store.all().settings || {};
  autoUpdater.autoDownload = currentSettings.autoUpdate !== false;
  autoUpdater.autoInstallOnAppQuit = false;
  autoUpdater.allowDowngrade = false;
  autoUpdater.on('update-available', (info) => {
    updateCheckInProgress = false;
    pendingUpdateInfo = { version: String(info.version || '') };
    const deferred = (store.all().settings || {}).updateDeferredVersion;
    if (deferred && deferred === pendingUpdateInfo.version) {
      log('Update remains deferred:', pendingUpdateInfo.version);
      updateCheckIsManual = false;
      return;
    }
    const isManual = updateCheckIsManual;
    sendUpdateEvent('updates:available', {
      version: pendingUpdateInfo.version,
      manual: isManual,
      autoDownloading: autoUpdater.autoDownload
    });
    if (isManual && (!mainWindow || mainWindow.isDestroyed() || !mainWindow.isVisible())) {
      showUpdateNotification(pendingUpdateInfo);
    }
    updateCheckIsManual = false;
  });
  autoUpdater.on('update-not-available', (info) => {
    updateCheckInProgress = false;
    if (updateCheckIsManual) sendUpdateEvent('updates:not-available', { version: info && info.version });
    updateCheckIsManual = false;
  });
  autoUpdater.on('download-progress', (progress) => {
    updateDownloadStarted = true;
    sendUpdateEvent('updates:progress', {
      percent: Math.max(0, Math.min(100, Number(progress.percent) || 0)),
      bytesPerSecond: Number(progress.bytesPerSecond) || 0,
      transferred: Number(progress.transferred) || 0,
      total: Number(progress.total) || 0
    });
  });
  autoUpdater.on('update-downloaded', (info) => {
    updateDownloadStarted = false;
    updateDownloadedInfo = { version: String((info && info.version) || (pendingUpdateInfo && pendingUpdateInfo.version) || '') };
    log('Update downloaded in background:', updateDownloadedInfo.version);
    // Silent installation on exit is enabled once downloaded
    autoUpdater.autoInstallOnAppQuit = true;
    sendUpdateEvent('updates:downloaded', {
      version: updateDownloadedInfo.version,
      playing: currentPlaybackStatus.playing
    });
    if (installAfterDownload) {
      if (currentPlaybackStatus.playing) {
        log('Update downloaded; playback is active, deferring restart to prevent interrupting music.');
        installAfterDownload = false;
        sendUpdateEvent('updates:deferred-for-playback', { version: updateDownloadedInfo.version });
      } else {
        installAfterDownload = false;
        log('Playback idle; restarting to install update', updateDownloadedInfo.version);
        appIsQuitting = true;
        autoUpdater.quitAndInstall(false, true);
      }
    }
  });
  autoUpdater.on('error', (error) => {
    updateCheckInProgress = false;
    let message = String((error && error.message) || 'Update check failed');
    if (message.includes('Cannot find latest.yml') || message.includes('latest.yml') || message.includes('HttpError: 404')) {
      message = 'Update error: release manifest (latest.yml) is missing from the GitHub release.';
    } else if (message.includes('net::ERR_') || message.includes('ENOTFOUND') || message.includes('ETIMEDOUT')) {
      message = 'Unable to reach update server. Check your connection.';
    } else {
      message = message.split('\n')[0].slice(0, 140);
    }
    log('Auto-updater error:', message);
    sendUpdateEvent('updates:error', { message, manual: updateCheckIsManual || updateDownloadStarted });
    updateCheckIsManual = false;
    updateDownloadStarted = false;
    installAfterDownload = false;
  });

  setTimeout(() => checkForUpdate(false).catch((e) => log('Initial update check failed:', e.message)), 12000);
  updateInterval = setInterval(() => {
    checkForUpdate(false).catch((e) => log('Scheduled update check failed:', e.message));
  }, 6 * 60 * 60 * 1000);
}

ipcMain.handle('updates:get-status', wrap(() => ({
  supported: updaterSupported(),
  enabled: (store.all().settings || {}).autoUpdate !== false,
  downloaded: !!updateDownloadedInfo,
  downloading: updateDownloadStarted,
  version: updateDownloadedInfo ? updateDownloadedInfo.version : (pendingUpdateInfo ? pendingUpdateInfo.version : null),
  playing: currentPlaybackStatus.playing
})));
ipcMain.handle('updates:check', wrap((p) => {
  const currentSettings = store.all().settings || {};
  autoUpdater.autoDownload = currentSettings.autoUpdate !== false;
  return checkForUpdate(p.manual !== false);
}));
ipcMain.handle('updates:defer', wrap((p) => {
  const version = String(p.version || '').slice(0, 32);
  if (!version) throw new Error('Update version is missing.');
  store.mutate({ type: 'settings.set', patch: { updateDeferredVersion: version } });
  return true;
}));
ipcMain.handle('updates:install', wrap(async (p) => {
  if (!updaterSupported() || (!updateDownloadedInfo && !pendingUpdateInfo)) {
    throw new Error('There is no update ready to download.');
  }

  if (process.platform === 'linux' && !process.env.APPIMAGE && ((pendingUpdateInfo && pendingUpdateInfo.isLinux) || (updateDownloadedInfo && updateDownloadedInfo.isLinux))) {
    if (updateDownloadedInfo) {
      const force = !!(p && p.force);
      if (currentPlaybackStatus.playing && !force) {
        return { ready: true, playing: true, promptConfirm: true, version: updateDownloadedInfo.version };
      }
      log('Restarting application to apply Linux update now...');
      applyLinuxDownloadedUpdate(updateDownloadedInfo);
      return { installing: true };
    }

    if (updateDownloadStarted) return { downloading: true };
    updateDownloadStarted = true;
    installAfterDownload = !(p && p.background);
    downloadLinuxUpdate(pendingUpdateInfo).catch(err => {
      log('Linux update download failed:', err.message);
      updateDownloadStarted = false;
      sendUpdateEvent('updates:error', { manual: false, message: 'Update download failed: ' + err.message });
    });
    return { downloading: true };
  }

  if (updateDownloadedInfo) {
    const force = !!(p && p.force);
    if (currentPlaybackStatus.playing && !force) {
      return { ready: true, playing: true, promptConfirm: true, version: updateDownloadedInfo.version };
    }
    log('Restarting application to apply update now...');
    appIsQuitting = true;
    autoUpdater.quitAndInstall(false, true);
    return { installing: true };
  }
  if (updateDownloadStarted) return { downloading: true };
  updateDownloadStarted = true;
  installAfterDownload = !(p && p.background);
  try {
    await autoUpdater.downloadUpdate();
    return { downloading: true };
  } catch (error) {
    updateDownloadStarted = false;
    installAfterDownload = false;
    throw error;
  }
}));

ipcMain.handle('ytm:search', wrap((p) => ytm.search(p.query, p.filter)));
ipcMain.handle('ytm:search-more', wrap((p) => ytm.searchMore(p.query, p.filter)));
ipcMain.handle('ytm:suggestions', wrap((p) => ytm.suggestions(p.query)));
ipcMain.handle('ytm:home', wrap(() => ytm.home()));
ipcMain.handle('ytm:home-more', wrap(() => ytm.homeMore()));
ipcMain.handle('ytm:home-rich', wrap((p) => ytm.homeRich(p || {})));
ipcMain.handle('ytm:explore', wrap(() => ytm.exploreFeed()));
ipcMain.handle('ytm:browse-endpoint', wrap((p) => ytm.browseEndpoint(p || {})));
ipcMain.handle('ytm:home-suggestions', wrap((p) => ytm.homeSuggestions(p || {})));
ipcMain.handle('ytm:album', wrap((p) => ytm.album(p.id)));
ipcMain.handle('ytm:artist', wrap((p) => ytm.artist(p.id)));
ipcMain.handle('ytm:artist-thumb', wrap((p) => ytm.artistThumb(p && p.name, p && p.artistId)));
ipcMain.handle('ytm:playlist', wrap((p) => ytm.playlist(p.id)));
// Localhost IPv4-pinned audio proxy for Chromium <audio> elements.
// Ensures googlevideo URLs bound to IPv4 are fetched over IPv4 (no IPv6 403/302),
// attaches matching User-Agent, preserves Range seeking, and guarantees CORS headers.
const ANDROID_YT_UA = 'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip';
const proxyEntries = new Map();
let audioProxyServer = null;
let audioProxyPort = 0;
let proxyThroughputKbps = null;
let proxySampleAt = 0;

function recordTransferSample(bytes, elapsedMs) {
  if (!bytes || bytes < 32768 || !elapsedMs || elapsedMs < 80) return;
  const kbps = (bytes * 8) / elapsedMs;
  if (!Number.isFinite(kbps) || kbps <= 0) return;
  if (proxyThroughputKbps == null) proxyThroughputKbps = kbps;
  else {
    const alpha = kbps < proxyThroughputKbps ? 0.55 : 0.30;
    proxyThroughputKbps = proxyThroughputKbps * (1 - alpha) + kbps * alpha;
  }
  proxySampleAt = Date.now();
}

function registerProxyEntry(entry) {
  if (!audioProxyPort || !entry) return null;
  const token = crypto.randomBytes(12).toString('hex');
  proxyEntries.set(token, entry);
  while (proxyEntries.size > 240) {
    const oldest = proxyEntries.keys().next().value;
    proxyEntries.delete(oldest);
  }
  return `http://127.0.0.1:${audioProxyPort}/stream/${token}`;
}

function registerProxyUrls(urls) {
  if (!audioProxyPort || !Array.isArray(urls)) return urls;
  return urls.map((targetUrl) => registerProxyEntry(targetUrl)).filter(Boolean);
}

function serveLocalCacheFile(req, res, entry) {
  const filePath = entry && entry.filePath;
  if (!filePath || !fs.existsSync(filePath)) {
    res.writeHead(404);
    res.end();
    return;
  }
  let stat;
  try {
    stat = fs.statSync(filePath);
  } catch {
    res.writeHead(404);
    res.end();
    return;
  }
  const total = stat.size;
  const contentType = entry.contentType || 'audio/mp4';
  const baseHeaders = {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': '*',
    'Access-Control-Expose-Headers': '*',
    'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
    'Accept-Ranges': 'bytes',
    'Content-Type': contentType,
    'Cache-Control': 'no-store',
  };

  let start = 0;
  let end = total - 1;
  let hasRange = false;
  const rawRange = String(req.headers.range || '');
  const m = rawRange.match(/bytes=(\d+)-(\d*)/i);
  if (m && total > 0) {
    start = Math.min(total - 1, Math.max(0, parseInt(m[1], 10) || 0));
    if (m[2]) {
      end = Math.min(total - 1, Math.max(start, parseInt(m[2], 10) || (total - 1)));
    }
    hasRange = true;
  }

  const chunkLength = total > 0 ? (end - start + 1) : 0;
  if (hasRange) {
    baseHeaders['Content-Range'] = `bytes ${start}-${end}/${total}`;
  }
  baseHeaders['Content-Length'] = String(chunkLength);
  res.writeHead(hasRange ? 206 : 200, baseHeaders);
  if (req.method === 'HEAD' || chunkLength <= 0) {
    res.end();
    return;
  }
  const rs = fs.createReadStream(filePath, { start, end });
  rs.on('error', () => {
    try { if (!res.writableEnded) res.end(); } catch {}
  });
  res.on('close', () => {
    try { rs.destroy(); } catch {}
  });
  rs.pipe(res);
}

function forwardProxyRequest(req, res, targetUrl, redirectsLeft = 4, boundedAttempted = false, overrideRange = null, resumedCount = 0) {
  let parsed;
  try {
    parsed = new URL(targetUrl);
  } catch {
    res.writeHead(400);
    res.end();
    return;
  }
  const mod = parsed.protocol === 'https:' ? https : http;
  const isYt = parsed.hostname.includes('googlevideo.com');
  const isIpv4Bound = /[?&]ip=\d+\.\d+\.\d+\.\d+/i.test(targetUrl);
  const headers = {};
  const activeRange = overrideRange || req.headers.range;
  if (activeRange) headers['Range'] = activeRange;
  const useSafariUa = /([?&]c=(?:VISIONOS|WEB|IOS|TVHTML5))/i.test(targetUrl);
  headers['User-Agent'] = isYt
    ? (useSafariUa
        ? 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15'
        : ANDROID_YT_UA)
    : 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';

  let responseEnded = false;
  let chunkIdleTimer = null;
  const clearChunkIdle = () => {
    if (chunkIdleTimer) {
      clearTimeout(chunkIdleTimer);
      chunkIdleTimer = null;
    }
  };
  let upstreamReq = null;
  const onResClose = () => {
    clearChunkIdle();
    if (!responseEnded && !res.writableEnded && upstreamReq) {
      try { upstreamReq.destroy(); } catch {}
    }
  };
  const onResError = () => {
    clearChunkIdle();
    if (upstreamReq) {
      try { upstreamReq.destroy(); } catch {}
    }
  };
  const cleanupResListeners = () => {
    clearChunkIdle();
    res.removeListener('close', onResClose);
    res.removeListener('error', onResError);
  };

  upstreamReq = mod.request({
    hostname: parsed.hostname,
    port: parsed.port || (parsed.protocol === 'https:' ? 443 : 80),
    path: parsed.pathname + parsed.search,
    method: req.method === 'HEAD' ? 'HEAD' : 'GET',
    family: isIpv4Bound ? 4 : 0,
    headers,
    timeout: 25000,
  }, (upRes) => {
    const code = upRes.statusCode || 502;
    if ([301, 302, 303, 307, 308].includes(code) && upRes.headers.location && redirectsLeft > 0) {
      responseEnded = true;
      cleanupResListeners();
      upRes.resume();
      const nextUrl = new URL(upRes.headers.location, targetUrl).toString();
      forwardProxyRequest(req, res, nextUrl, redirectsLeft - 1, boundedAttempted, overrideRange, resumedCount);
      return;
    }
    // If YouTube returns 403 on an open/unbounded GET for adaptive audio, retry with a bounded range header
    if (isYt && code === 403 && !boundedAttempted && (!activeRange || /^bytes=\d+-$/.test(activeRange))) {
      responseEnded = true;
      cleanupResListeners();
      upRes.resume();
      const m = String(activeRange || '').match(/^bytes=(\d+)-$/);
      const start = m ? parseInt(m[1], 10) : 0;
      forwardProxyRequest(req, res, targetUrl, redirectsLeft, true, `bytes=${start}-${start + 1048575}`, resumedCount);
      return;
    }

    let rangeStart = 0;
    const reqRangeMatch = String(activeRange || '').match(/^bytes=(\d+)-/i);
    if (reqRangeMatch) rangeStart = parseInt(reqRangeMatch[1], 10) || 0;
    let expectedResponseBytes = parseInt(String(upRes.headers['content-length'] || '0'), 10) || 0;
    const crHeader = String(upRes.headers['content-range'] || '');
    const crMatch = crHeader.match(/bytes\s+(\d+)-(\d+)\/(\d+)/i);
    if (crMatch) {
      rangeStart = parseInt(crMatch[1], 10) || rangeStart;
      if (!expectedResponseBytes) {
        expectedResponseBytes = (parseInt(crMatch[2], 10) - rangeStart + 1) || 0;
      }
    }

    // Never splice an error body (403/416/5xx) or a restarted 200 / mismatched Range offset
    // into an already-started audio response; abort the socket cleanly so recovery fires.
    if (res.headersSent) {
      const validResumeStatus = code === 206 || (code === 200 && rangeStart === 0 && (!reqRangeMatch || parseInt(reqRangeMatch[1], 10) === 0));
      const offsetMismatch = code === 206 && crMatch && reqRangeMatch && (parseInt(crMatch[1], 10) !== parseInt(reqRangeMatch[1], 10));
      if (!validResumeStatus || offsetMismatch) {
        responseEnded = true;
        cleanupResListeners();
        upRes.resume();
        try { if (!res.destroyed) res.destroy(); } catch {}
        return;
      }
    }

    if (!res.headersSent) {
      const outHeaders = {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Headers': '*',
        'Access-Control-Expose-Headers': '*',
        'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
        'Accept-Ranges': upRes.headers['accept-ranges'] || 'bytes',
        'Content-Type': upRes.headers['content-type'] || 'audio/mp4',
        'Cache-Control': 'no-store',
      };
      if (upRes.headers['content-length']) outHeaders['Content-Length'] = upRes.headers['content-length'];
      if (upRes.headers['content-range']) outHeaders['Content-Range'] = upRes.headers['content-range'];
      res.writeHead(code, outHeaders);
    }

    if (req.method === 'HEAD') {
      responseEnded = true;
      cleanupResListeners();
      upRes.resume();
      res.end();
      return;
    }

    const streamStartedAt = Date.now();
    let streamedBytes = 0;
    let finishedCleanly = false;
    const armChunkIdle = () => {
      if (chunkIdleTimer) clearTimeout(chunkIdleTimer);
      chunkIdleTimer = setTimeout(() => {
        try { upRes.destroy(new Error('Upstream audio stream stalled')); } catch {}
      }, 15000);
    };
    armChunkIdle();

    upRes.on('data', (chunk) => {
      armChunkIdle();
      streamedBytes += chunk.length;
      if (!res.writableEnded && !res.destroyed) {
        res.write(chunk);
      }
    });

    const handleStreamStop = (cleanEnd) => {
      if (finishedCleanly) return;
      finishedCleanly = true;
      cleanupResListeners();
      recordTransferSample(streamedBytes, Date.now() - streamStartedAt);

      const needMoreBytes = expectedResponseBytes > 0 && streamedBytes < expectedResponseBytes;
      const truncated = !cleanEnd || upRes.complete === false || needMoreBytes;
      if (
        truncated &&
        streamedBytes > 0 &&
        resumedCount < 8 &&
        !res.writableEnded &&
        !res.destroyed &&
        code >= 200 &&
        code < 300
      ) {
        const nextOffset = rangeStart + streamedBytes;
        const maxEnd = expectedResponseBytes > 0 ? (rangeStart + expectedResponseBytes - 1) : (nextOffset + 1048575);
        const sliceEnd = boundedAttempted ? Math.min(maxEnd, nextOffset + 1048575) : maxEnd;
        const nextRange = expectedResponseBytes > 0 || boundedAttempted
          ? `bytes=${nextOffset}-${sliceEnd}`
          : `bytes=${nextOffset}-`;
        forwardProxyRequest(req, res, targetUrl, redirectsLeft, boundedAttempted, nextRange, resumedCount + 1);
        return;
      }

      responseEnded = true;
      if (truncated && streamedBytes > 0 && expectedResponseBytes > 0 && !res.destroyed) {
        try { res.destroy(); } catch {}
        return;
      }
      try { if (!res.writableEnded) res.end(); } catch {}
    };

    upRes.on('end', () => handleStreamStop(true));
    upRes.on('aborted', () => handleStreamStop(false));
    upRes.on('error', () => handleStreamStop(false));
  });

  res.on('close', onResClose);
  res.on('error', onResError);
  upstreamReq.on('timeout', () => {
    responseEnded = true;
    cleanupResListeners();
    try { upstreamReq.destroy(); } catch {}
    if (!res.headersSent) {
      res.writeHead(504);
      res.end();
    } else if (!res.destroyed) {
      try { res.destroy(); } catch {}
    }
  });
  upstreamReq.on('error', () => {
    responseEnded = true;
    cleanupResListeners();
    if (!res.headersSent) {
      res.writeHead(502);
      res.end();
    } else if (!res.destroyed) {
      try { res.destroy(); } catch {}
    }
  });
  upstreamReq.end();
}

function ensureAudioProxy() {
  if (audioProxyServer && audioProxyPort > 0) return Promise.resolve(audioProxyPort);
  return new Promise((resolve) => {
    const server = http.createServer((req, res) => {
      if (req.method === 'OPTIONS') {
        res.writeHead(204, {
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Headers': '*',
          'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
        });
        res.end();
        return;
      }
      const match = String(req.url || '').match(/^\/stream\/([a-f0-9]+)$/i);
      const entry = match ? proxyEntries.get(match[1]) : null;
      if (!entry) {
        res.writeHead(404);
        res.end();
        return;
      }
      if (typeof entry === 'object' && entry.type === 'file') {
        serveLocalCacheFile(req, res, entry);
        return;
      }
      forwardProxyRequest(req, res, entry);
    });
    server.listen(0, '127.0.0.1', () => {
      const addr = server.address();
      audioProxyServer = server;
      audioProxyPort = (addr && typeof addr === 'object') ? addr.port : 0;
      log('Audio stream proxy listening on 127.0.0.1:' + audioProxyPort);
      resolve(audioProxyPort);
    });
    server.on('error', () => resolve(0));
  });
}

ipcMain.handle('ytm:stream', wrap(async (p) => {
  const s = (store.getSettings && store.getSettings()) || {};
  const pref = precache.normalizeQualityPreference(s.audioQuality);
  const quality = precache.normalizeTier((p && p.quality) || (pref === 'auto' ? 'high' : pref));
  const forceRefresh = !!(p && p.forceRefresh);
  if (forceRefresh && p && p.id && typeof preCacheStore.evictTrack === 'function') {
    try { preCacheStore.evictTrack(p.id); } catch {}
  }
  const cached = (!forceRefresh && p && p.id)
    ? preCacheStore.getCachedEntry(p.id, quality, { allowAny: pref === 'auto' })
    : null;
  if (cached) {
    await ensureAudioProxy();
    const localUrl = registerProxyEntry({
      type: 'file',
      filePath: cached.filePath,
      contentType: cached.contentType,
    });
    if (localUrl) {
      return { urls: [localUrl], cached: true, quality: cached.quality };
    }
  }
  const res = await ytm.stream(p && p.id, { ...(p || {}), quality, forceRefresh });
  if (!res || !Array.isArray(res.urls)) return res;
  await ensureAudioProxy();
  return { urls: registerProxyUrls(res.urls), cached: false, quality };
}));
ipcMain.handle('ytm:invalidate-stream', wrap((p) => {
  if (p && p.id) ytm.invalidateStream(p.id);
  return true;
}));
ipcMain.handle('ytm:precache', wrap(async (p) => {
  if (!p || !p.id) return { ok: false };
  const s = (store.getSettings && store.getSettings()) || {};
  const pref = precache.normalizeQualityPreference(s.audioQuality);
  const tier = precache.normalizeTier((p && p.quality) || (pref === 'auto' ? 'medium' : pref));
  const existing = preCacheStore.getCachedEntry(p.id, tier, { allowAny: pref === 'auto' });
  if (existing) {
    return { ok: true, cached: true, already: true, bytes: existing.bytes, quality: existing.quality };
  }
  const res = await ytm.stream(p.id, { ...p, quality: tier });
  if (!res || !Array.isArray(res.urls) || !res.urls.length) return { ok: false };
  for (const targetUrl of res.urls.slice(0, 3)) {
    const saved = await preCacheStore.downloadUrl(p.id, tier, targetUrl, {
      headers: ytm.getStreamHeaders(targetUrl),
      onTransferSample: recordTransferSample,
    });
    if (saved) {
      return { ok: true, cached: true, bytes: saved.bytes, quality: tier };
    }
  }
  return { ok: false };
}));
ipcMain.handle('ytm:precache-stats', wrap((p) => {
  const tier = p && p.quality ? precache.normalizeTier(p.quality) : 'auto';
  return preCacheStore.getStats(tier);
}));
ipcMain.handle('ytm:precache-clear', wrap(() => {
  preCacheStore.clear();
  return preCacheStore.getStats();
}));
ipcMain.handle('ytm:network-stats', wrap(() => ({
  throughputKbps: proxyThroughputKbps,
  sampleAt: proxySampleAt,
})));
ipcMain.handle('ytm:lyrics', wrap((p) => ytm.lyrics(p.track)));
ipcMain.handle('ytm:translate', wrap((p) => ytm.translate(p.text, p.targetLang)));
ipcMain.handle('ytm:romanize', wrap((p) => ytm.romanize(p.text)));
ipcMain.handle('ytm:radio', wrap((p) => ytm.radio(p && p.id, {
  title: p && p.title,
  artist: p && p.artist,
  excludeIds: p && p.excludeIds,
  excludeTitleKeys: p && p.excludeTitleKeys,
  recentArtists: p && p.recentArtists,
  seedIds: p && p.seedIds,
  limit: p && p.limit,
})));
ipcMain.handle('library:get', wrap(() => store.all()));
ipcMain.handle('library:mutate', wrap((p) => store.mutate(p)));
ipcMain.handle('window:setMiniMode', wrap((p) => setMiniMode(p && p.enable)));
ipcMain.handle('window:setFullScreen', wrap((p) => setWindowFullScreen(p && typeof p.enable === 'boolean' ? p.enable : undefined)));
ipcMain.handle('window:getFullScreen', wrap(() => {
  const win = mainWindow && !mainWindow.isDestroyed() ? mainWindow : BrowserWindow.getAllWindows()[0];
  return !!(win && win.isFullScreen());
}));
ipcMain.handle('window:setKeepAwake', wrap((p) => setKeepAwake(p && p.enable)));
ipcMain.handle('window:minimize', wrap(() => {
  const win = mainWindow && !mainWindow.isDestroyed() ? mainWindow : BrowserWindow.getAllWindows()[0];
  if (win && !win.isDestroyed()) win.minimize();
  return true;
}));
ipcMain.handle('window:maximize', wrap(() => {
  const win = mainWindow && !mainWindow.isDestroyed() ? mainWindow : BrowserWindow.getAllWindows()[0];
  if (!win || win.isDestroyed()) return { maximized: false };
  if (win.isMaximized()) win.unmaximize();
  else win.maximize();
  return { maximized: win.isMaximized() };
}));
ipcMain.handle('window:close', wrap(() => {
  const win = mainWindow && !mainWindow.isDestroyed() ? mainWindow : BrowserWindow.getAllWindows()[0];
  if (win && !win.isDestroyed()) win.close();
  return true;
}));
ipcMain.handle('window:getState', wrap(() => {
  const win = mainWindow && !mainWindow.isDestroyed() ? mainWindow : BrowserWindow.getAllWindows()[0];
  return {
    maximized: !!(win && !win.isDestroyed() && win.isMaximized()),
    fullscreen: !!(win && !win.isDestroyed() && win.isFullScreen()),
    hudOpen: !!(hudWindow && !hudWindow.isDestroyed())
  };
}));
ipcMain.handle('hud:toggle', wrap((p) => setHudOverlayEnabled(p && typeof p.enable === 'boolean' ? p.enable : undefined)));
ipcMain.handle('hud:sync', wrap((p) => {
  lastHudPayload = p || null;
  if (hudWindow && !hudWindow.isDestroyed() && lastHudPayload) {
    hudWindow.webContents.send('hud:update', lastHudPayload);
  }
  return true;
}));
ipcMain.handle('hud:pull', wrap(() => lastHudPayload));
ipcMain.handle('hud:getState', wrap(() => ({
  open: !!(hudWindow && !hudWindow.isDestroyed()),
  visible: !!(hudWindow && !hudWindow.isDestroyed() && hudWindow.isVisible()),
  ignoreMouseEvents: !!(hudWindow && !hudWindow.isDestroyed() && hudWindow._ignoreMouseEvents),
  alwaysOnTop: !!(hudWindow && !hudWindow.isDestroyed() && hudWindow.isAlwaysOnTop()),
  transparent: true,
  frameless: true,
  bounds: (hudWindow && !hudWindow.isDestroyed()) ? hudWindow.getBounds() : null
})));
ipcMain.handle('presence:update', wrap((p) => presenceManager.update(p)));
ipcMain.handle('presence:get-status', wrap(() => presenceManager.getStatus()));
ipcMain.handle('presence:refresh', wrap(() => presenceManager.refresh(true)));
ipcMain.handle('app:open-external', wrap(async (p) => {
  const url = typeof p === 'string' ? p : (p && p.url);
  const parsed = new URL(String(url || ''));
  if (parsed.protocol !== 'https:' && parsed.protocol !== 'http:') {
    throw new Error('Blocked unsupported URL scheme');
  }
  await shell.openExternal(parsed.toString());
  return true;
}));

// New features: Downloader, Importer, Player Status
ipcMain.handle('download:start', wrap(async (p) => {
  const res = await downloader.downloadTrack(p.track);
  if (p && p.track && p.track.id) {
    try {
      store.mutate({ type: 'saved.add', track: p.track });
      if (mainWindow && !mainWindow.isDestroyed()) {
        mainWindow.webContents.send('library:updated', store.all());
      }
    } catch {}
  }
  return res;
}));
ipcMain.handle('download:list', wrap(() => downloader.list()));
ipcMain.handle('download:summary', wrap(() => downloader.summary()));
ipcMain.handle('download:reveal', wrap((p) => downloader.reveal(p.path)));
ipcMain.handle('import:url', wrap((p) => importer.resolveUrl(p.url)));
ipcMain.handle('import:csv', wrap((p) => importer.parseCsv(p.text)));
ipcMain.handle('import:match', wrap((p) => importer.matchTracks(p.rows)));
ipcMain.handle('player:status', wrap((p) => updatePlayerStatus(p)));

// User Accounts & Cloud Sync
ipcMain.handle('auth:get-user', wrap(() => authSync.getUser()));
ipcMain.handle('auth:signup', wrap((p) => authSync.signUp(p)));
ipcMain.handle('auth:signin', wrap((p) => authSync.signIn(p)));
ipcMain.handle('auth:signin-google', wrap(() => authSync.signInWithGoogle({ shell, mainWindow })));
ipcMain.handle('auth:signout', wrap(() => authSync.signOut()));
ipcMain.handle('auth:reset-password', wrap((p) => authSync.resetPassword(p)));
ipcMain.handle('auth:sync-now', wrap(() => authSync.syncNow()));
ipcMain.handle('auth:get-config', wrap(() => authSync.getConfig()));
ipcMain.handle('auth:set-config', wrap((p) => authSync.setConfig(p)));
ipcMain.handle('auth:update-profile', wrap((p) => authSync.updateProfile(p)));
ipcMain.handle('auth:update-password', wrap((p) => authSync.updatePassword(p)));
ipcMain.handle('auth:force-push', wrap(() => authSync.forcePush()));
ipcMain.handle('auth:force-pull', wrap(() => authSync.forcePull()));
ipcMain.handle('auth:delete-cloud-data', wrap(() => authSync.deleteCloudData()));
ipcMain.handle('auth:delete-account', wrap(() => authSync.deleteAccount()));

authSync.on('sync-status', (status) => {
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('auth:sync-status', status);
  }
});
authSync.on('state-changed', (user) => {
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('auth:state-changed', user);
  }
});
authSync.on('library-merged', (lib) => {
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('library:updated', lib);
  }
});

function createHudWindow() {
  if (hudWindow && !hudWindow.isDestroyed()) return hudWindow;
  let display = screen.getPrimaryDisplay();
  if (mainWindow && !mainWindow.isDestroyed()) {
    try { display = screen.getDisplayMatching(mainWindow.getBounds()); } catch {}
  }
  const bounds = (display && display.workArea) ? display.workArea : { x: 0, y: 0, width: 1280, height: 720 };

  const hud = new BrowserWindow({
    x: bounds.x,
    y: bounds.y,
    width: bounds.width,
    height: bounds.height,
    transparent: true,
    frame: false,
    alwaysOnTop: true,
    skipTaskbar: true,
    focusable: false,
    resizable: false,
    hasShadow: false,
    show: false,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      spellcheck: false,
      backgroundThrottling: false
    }
  });

  hud._ignoreMouseEvents = true;
  hud.setIgnoreMouseEvents(true, { forward: true });
  try { hud.setAlwaysOnTop(true, 'screen-saver'); } catch {}
  try { hud.setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: true }); } catch {}

  const hudUrl = pathToFileURL(path.join(__dirname, 'renderer', 'hud.html')).href;
  hud.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  hud.webContents.on('will-navigate', (e, url) => {
    if (url !== hudUrl) e.preventDefault();
  });

  const revealHud = () => {
    if (hud.isDestroyed()) return;
    hud.setIgnoreMouseEvents(true, { forward: true });
    try { hud.setAlwaysOnTop(true, 'screen-saver'); } catch {}
    hud.showInactive();
    try { hud.moveTop(); } catch {}
    if (lastHudPayload) hud.webContents.send('hud:update', lastHudPayload);
  };
  hud.once('ready-to-show', revealHud);
  hud.webContents.once('did-finish-load', revealHud);

  hud.on('closed', () => {
    if (hudWindow === hud) hudWindow = null;
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send('hud:state-changed', { open: false });
    }
  });

  hud.loadFile(path.join(__dirname, 'renderer', 'hud.html'));
  hudWindow = hud;
  return hud;
}

function setHudOverlayEnabled(enable) {
  const currentlyOpen = !!(hudWindow && !hudWindow.isDestroyed());
  const target = typeof enable === 'boolean' ? enable : !currentlyOpen;
  if (target) {
    const hud = createHudWindow();
    if (hud && !hud.isDestroyed()) {
      hud.setIgnoreMouseEvents(true, { forward: true });
      try { hud.setAlwaysOnTop(true, 'screen-saver'); } catch {}
      if (!hud.isVisible()) hud.showInactive();
      try { hud.moveTop(); } catch {}
    }
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send('hud:state-changed', { open: true });
    }
    try { store.mutate({ type: 'settings.set', patch: { hudOverlayEnabled: true } }); } catch {}
    return { open: true, ignoreMouseEvents: true };
  }
  if (hudWindow && !hudWindow.isDestroyed()) {
    hudWindow.close();
    hudWindow = null;
  }
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('hud:state-changed', { open: false });
  }
  try { store.mutate({ type: 'settings.set', patch: { hudOverlayEnabled: false } }); } catch {}
  return { open: false, ignoreMouseEvents: true };
}

let isMiniMode = false;
let normalBounds = null;
let lyricsWakeLockId = null;
let playbackWakeLockId = null;

function setPlaybackAppSuspension(enable) {
  const on = !!enable;
  try {
    if (on) {
      if (playbackWakeLockId === null || !powerSaveBlocker.isStarted(playbackWakeLockId)) {
        playbackWakeLockId = powerSaveBlocker.start('prevent-app-suspension');
      }
      return true;
    }
    if (playbackWakeLockId !== null && powerSaveBlocker.isStarted(playbackWakeLockId)) {
      powerSaveBlocker.stop(playbackWakeLockId);
    }
    playbackWakeLockId = null;
    return false;
  } catch (e) {
    log('Playback suspension lock update failed:', (e && e.message) || e);
    return false;
  }
}

function setKeepAwake(enable) {
  const on = !!enable;
  try {
    if (on) {
      if (lyricsWakeLockId === null || !powerSaveBlocker.isStarted(lyricsWakeLockId)) {
        lyricsWakeLockId = powerSaveBlocker.start('prevent-display-sleep');
      }
      return true;
    }
    if (lyricsWakeLockId !== null && powerSaveBlocker.isStarted(lyricsWakeLockId)) {
      powerSaveBlocker.stop(lyricsWakeLockId);
    }
    lyricsWakeLockId = null;
    return false;
  } catch (e) {
    log('Keep-awake update failed:', (e && e.message) || e);
    return false;
  }
}

function setWindowFullScreen(enable) {
  const win = mainWindow && !mainWindow.isDestroyed() ? mainWindow : BrowserWindow.getAllWindows()[0];
  if (!win || win.isDestroyed()) return false;
  const target = typeof enable === 'boolean' ? enable : !win.isFullScreen();
  if (target && isMiniMode) {
    setMiniMode(false);
  }
  if (win.isFullScreen() !== target) {
    win.setFullScreen(target);
  }
  return win.isFullScreen();
}

function setMiniMode(enable) {
  const win = (mainWindow && !mainWindow.isDestroyed())
    ? mainWindow
    : (BrowserWindow.getAllWindows().find(w => w !== hudWindow) || BrowserWindow.getAllWindows()[0]);
  if (!win || win.isDestroyed()) return false;
  const target = typeof enable === 'boolean' ? enable : !isMiniMode;
  if (target === isMiniMode) return isMiniMode;
  if (target && win.isFullScreen()) {
    win.setFullScreen(false);
  }
  isMiniMode = target;

  if (isMiniMode) {
    if (win.isMaximized()) win.unmaximize();
    normalBounds = win.getBounds();
    win.setMinimumSize(380, 92);
    win.setSize(440, 108);
    win.setResizable(false);
    win.setAlwaysOnTop(true, 'floating');
  } else {
    win.setAlwaysOnTop(false);
    win.setResizable(true);
    win.setMinimumSize(1080, 680);
    if (normalBounds) {
      win.setBounds(normalBounds);
    } else {
      win.setSize(1360, 860);
    }
  }
  if (!win.isDestroyed()) {
    win.webContents.send('window:mini-changed', { mini: isMiniMode });
  }
  return isMiniMode;
}

const presenceManager = new DiscordPresenceManager({
  getSettings: () => (store.all().settings || {}),
  log,
  onStatusChange: (status) => {
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send('presence:status-changed', status);
    }
  }
});

store.onMutation((mutation) => {
  if (!mutation || mutation.type !== 'settings.set' || !mutation.patch) return;
  const keys = ['discordPresence', 'discordAppId', 'discordShowTimestamps', 'discordShowWhenPaused', 'discordShowButtons'];
  if (keys.some((k) => k in mutation.patch)) {
    presenceManager.refresh(true).catch(() => {});
  }
});

app.whenReady().then(() => {
  // Audio output device, media & fullscreen permissions for Web Audio, setSinkId & HTML5 fullscreen
  try {
    session.defaultSession.setPermissionCheckHandler((webContents, permission) => {
      if (permission === 'speaker-selection' || permission === 'media' || permission === 'audio-capture' || permission === 'fullscreen') {
        return true;
      }
      return false;
    });
    session.defaultSession.setPermissionRequestHandler((webContents, permission, callback) => {
      if (permission === 'speaker-selection' || permission === 'media' || permission === 'audio-capture' || permission === 'fullscreen') {
        return callback(true);
      }
      return callback(false);
    });
  } catch (e) {
    log('Failed to configure audio permission handlers:', e.message);
  }

  // CORS bypass on audio streams for Web Audio BiquadFilterNodes (EQ)
  try {
    session.defaultSession.webRequest.onHeadersReceived({ urls: ['*://*.googlevideo.com/*', '*://*.youtube.com/*'] }, (details, callback) => {
      try {
        if (!details) {
          callback({});
          return;
        }
        const responseHeaders = Object.assign({}, details.responseHeaders);
        const url = details.url || '';
        if (typeof url === 'string' && (url.includes('googlevideo.com') || url.includes('youtube.com'))) {
          responseHeaders['access-control-allow-origin'] = ['*'];
          responseHeaders['access-control-allow-headers'] = ['*'];
          responseHeaders['access-control-allow-methods'] = ['GET, HEAD, OPTIONS'];
        }
        callback({ responseHeaders });
      } catch (err) {
        callback({ responseHeaders: (details && details.responseHeaders) || {} });
      }
    });
  } catch (e) {
    log('Failed to configure CORS interceptor:', e.message);
  }

  ensureAudioProxy().catch(() => {});
  createWindow();
  createTray();
  authSync.init(store);
  startUpdateChecker();

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });

  try {
    powerMonitor.on('resume', () => {
      if (mainWindow && !mainWindow.isDestroyed()) {
        mainWindow.webContents.send('power:resume');
      }
    });
  } catch (e) {
    log('powerMonitor listener skipped:', (e && e.message) || e);
  }
});

app.on('before-quit', () => {
  if (hudWindow && !hudWindow.isDestroyed()) {
    try { hudWindow.destroy(); } catch {}
    hudWindow = null;
  }
  appIsQuitting = true;
  authSync.flushPendingPush().catch(() => {});
  setKeepAwake(false);
  setPlaybackAppSuspension(false);
  presenceManager.destroy().catch(() => {});
  if (updateInterval) clearInterval(updateInterval);
  if (audioProxyServer) {
    try { audioProxyServer.close(); } catch {}
    audioProxyServer = null;
  }
});

app.on('window-all-closed', () => {
  const s = store.all();
  const closeToTray = s && s.settings && s.settings.closeToTray;
  if (!closeToTray || appIsQuitting) {
    app.quit();
  }
});
