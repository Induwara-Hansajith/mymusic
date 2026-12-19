// End-to-end Electron CDP verification for ALL 7 My Music Redesign Checkpoints on Desktop.
import { spawn } from 'child_process';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const __dirname = path.dirname(fileURLToPath(import.meta.url));
const appRoot = path.resolve(__dirname, '..');
const PORT = 9247;

const uiViews = require('../src/renderer/ui-views.js');
const romanizer = require('../src/lib/romanizer.js');
const dynEngine = require('../src/renderer/dynamic-lyrics-engine.js');

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function wcagContrastHex(hexA, hexB) {
  const parse = (h) => {
    const m = /^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(h);
    return [parseInt(m[1], 16), parseInt(m[2], 16), parseInt(m[3], 16)];
  };
  const lum = ([r, g, b]) => uiViews.relativeLuminance(r, g, b);
  const l1 = lum(parse(hexA));
  const l2 = lum(parse(hexB));
  return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
}

// Pure unit checks for Checkpoints 3 & 4
{
  // Checkpoint 3: outline-free enforced + Sinhala/Tamil/Hindi clustering + Singlish/Tanglish/Hinglish
  const forcedCfg = dynEngine.normalizeConfig({ outline: true, layout: 'center' });
  assert.equal(forcedCfg.outline, false, 'normalizeConfig must force outline: false');
  assert.equal(dynEngine.getPresetByStyleId('stl-pvp-words').config.outline, false);
  assert.equal(dynEngine.segmentScriptClusters('ක්‍රමයෙන්', 'sinhala')[0], 'ක්‍ර');
  assert.equal(dynEngine.segmentScriptClusters('க்ஷணப்', 'tamil')[0], 'க்ஷ');
  assert.equal(dynEngine.segmentScriptClusters('क्षितिज', 'hindi')[0], 'क्षि');
  assert.equal(romanizer.romanizeText('ඔබ මගේ'), 'oba magee');
  assert.equal(romanizer.romanizeText('நான் உன்னை'), 'naan unnai');
  assert.equal(romanizer.romanizeText('तुम ही हो'), 'tum hii ho');

  // Checkpoint 4: Purple (Afterglow Drive), Amber-Gold (Moonlit Floor), Blue (Late Night Frequencies) contrast
  const purpleHex = uiViews.rgbToHex(...uiViews.hslToRgb(276, 78, 62));
  const amberHex = uiViews.rgbToHex(...uiViews.hslToRgb(40, 92, 56));
  const blueHex = uiViews.rgbToHex(...uiViews.hslToRgb(218, 82, 52));
  assert.ok(wcagContrastHex(purpleHex, uiViews.computeContrastInkFromHsl(276, 78, 62)) >= 4.2);
  assert.equal(uiViews.computeContrastInkFromHsl(40, 92, 56), '#0b0d14', 'Amber-gold button must pick deep dark ink');
  assert.ok(wcagContrastHex(amberHex, '#0b0d14') >= 7.0);
  assert.equal(uiViews.computeContrastInkFromHsl(218, 82, 52), '#ffffff', 'Deep blue button must pick crisp white');
  assert.ok(wcagContrastHex(blueHex, '#ffffff') >= 4.5);
  console.log('PASS [unit] Outline-free Indic lyrics, Romanizer & Purple/Amber/Blue contrast');
}

async function getWsUrl() {
  for (let i = 0; i < 45; i++) {
    try {
      const res = await fetch(`http://127.0.0.1:${PORT}/json`);
      const pages = await res.json();
      const page = pages.find((p) => p.url && p.url.includes('index.html')) || pages.find((p) => p.type === 'page');
      if (page && page.webSocketDebuggerUrl) return page.webSocketDebuggerUrl;
    } catch {}
    await sleep(400);
  }
  throw new Error('Could not connect to CDP port ' + PORT);
}

class CdpClient {
  constructor(wsUrl) {
    this.wsUrl = wsUrl;
    this.id = 1;
    this.callbacks = new Map();
  }
  connect() {
    return new Promise((resolve, reject) => {
      this.ws = new WebSocket(this.wsUrl);
      this.ws.onopen = resolve;
      this.ws.onerror = reject;
      this.ws.onmessage = (ev) => {
        const msg = JSON.parse(ev.data);
        if (msg.id && this.callbacks.has(msg.id)) {
          const cb = this.callbacks.get(msg.id);
          this.callbacks.delete(msg.id);
          if (msg.error) cb.reject(new Error(msg.error.message));
          else cb.resolve(msg.result);
        }
      };
    });
  }
  send(method, params = {}) {
    return new Promise((resolve, reject) => {
      const id = this.id++;
      this.callbacks.set(id, { resolve, reject });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }
  async eval(expression) {
    const res = await this.send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
    if (res.exceptionDetails) throw new Error('Eval failed: ' + JSON.stringify(res.exceptionDetails));
    return res.result?.value;
  }
  close() {
    if (this.ws) this.ws.close();
  }
}

async function run() {
  const tmpUserData = fs.mkdtempSync(path.join(os.tmpdir(), 'mymusic-ckpt-'));
  const electronBin = path.join(appRoot, 'node_modules', '.bin', process.platform === 'win32' ? 'electron.cmd' : 'electron');
  const proc = spawn(electronBin, ['.', `--user-data-dir=${tmpUserData}`, `--remote-debugging-port=${PORT}`], {
    cwd: appRoot,
    shell: process.platform === 'win32',
    stdio: 'pipe'
  });

  const cleanup = () => {
    try {
      if (proc && proc.pid && process.platform === 'win32') {
        spawn('taskkill', ['/pid', String(proc.pid), '/T', '/F'], { stdio: 'ignore' });
      } else if (proc) {
        proc.kill('SIGKILL');
      }
    } catch {}
    setTimeout(() => { try { fs.rmSync(tmpUserData, { recursive: true, force: true }); } catch {} }, 400);
  };
  process.on('exit', cleanup);
  process.on('SIGINT', cleanup);

  let client;
  try {
    const wsUrl = await getWsUrl();
    client = new CdpClient(wsUrl);
    await client.connect();
    await client.send('Runtime.enable');

    for (let i = 0; i < 45; i++) {
      const ready = await client.eval(`!!document.querySelector('#homeHeroBanner') && !!document.querySelector('#homeCarouselDots')`).catch(() => false);
      if (ready) break;
      await sleep(300);
    }

    // 1. Titlebar, 5 sidebar tabs, PieStream Hero (no scroll strip underneath, no Now Playing conflict), You May Also Like
    const shell = await client.eval(`(() => {
      const tb = document.getElementById('titlebar');
      const tabs = Array.from(document.querySelectorAll('#sidebar .sidebar-main-nav .navbtn')).map(b => b.dataset.nav);
      const hasLittleScrollStrip = !!document.getElementById('homePeekingCarousel');
      const heroTitleBefore = document.querySelector('.piestream-hero-title')?.textContent?.trim();
      const heroTagBefore = document.querySelector('.piestream-hero-tagline')?.textContent?.trim() || '';
      document.querySelector('[data-action="carousel-next"]')?.click();
      const heroTitleAfter = document.querySelector('.piestream-hero-title')?.textContent?.trim();
      // Simulate playing an unrelated track (and adding it to recent/stats) and verify Hero Banner does NOT switch to NOW PLAYING
      const unrelated = { id: 'unrelated_np_999', title: 'Unrelated Playing Song', artist: 'Other Artist', duration: 200 };
      S.queue = [unrelated];
      S.order = [0];
      S.oi = 0;
      S.store.recent = [unrelated, ...(S.store.recent || [])];
      setNowPlaying(unrelated, { restoreOnly: true });
      const heroTitleWhilePlaying = document.querySelector('.piestream-hero-title')?.textContent?.trim();
      const heroTagWhilePlaying = document.querySelector('.piestream-hero-tagline')?.textContent?.trim() || '';
      renderLiquidHome();
      const heroTitleAfterHomeRerender = document.querySelector('.piestream-hero-title')?.textContent?.trim();
      const heroTagAfterHomeRerender = document.querySelector('.piestream-hero-tagline')?.textContent?.trim() || '';
      const heroRect = document.getElementById('homeHeroBanner')?.getBoundingClientRect();
      return {
        hasTitlebar: !!tb && getComputedStyle(tb).display !== 'none',
        tabs,
        mstudioLabel: document.querySelector('[data-nav="automix"] .nav-label')?.textContent?.trim() || '',
        heroH: heroRect ? heroRect.height : 0,
        hasAutoLoadContainers: !!document.getElementById('homeQuickPicks') && !!document.getElementById('homeFeed'),
        hasLittleScrollStrip,
        dotsCount: document.querySelectorAll('#homeCarouselDots .peek-dot').length,
        hasYml: !!document.querySelector('.yml-section') && document.querySelector('.yml-lossless-tag')?.textContent?.trim() === 'LOSSLESS',
        heroTitleBefore,
        heroTitleAfter,
        heroTagBefore,
        heroTitleWhilePlaying,
        heroTagWhilePlaying,
        heroTitleAfterHomeRerender,
        heroTagAfterHomeRerender
      };
    })()`);
    assert.equal(shell.hasTitlebar, true, 'Frameless titlebar must be visible');
    assert.deepEqual(shell.tabs, ['home', 'new', 'lyrics', 'automix', 'library']);
    assert.equal(shell.mstudioLabel, 'Mstudio', 'AutoMix tab must be renamed to Mstudio');
    assert.ok(shell.heroH >= 330, 'Hero banner must be enlarged >= 330px so user sees it fully, got ' + shell.heroH);
    assert.equal(shell.hasAutoLoadContainers, true, 'Home must include Quick Picks & Feed auto-load sections');
    assert.equal(shell.hasLittleScrollStrip, false, 'Little peeking scroll strip below Hero banner must be removed');
    assert.ok(shell.dotsCount >= 2, 'Hero pagination dots must render inline');
    assert.equal(shell.hasYml, true, 'You may also like LOSSLESS header must render');
    assert.notEqual(shell.heroTitleBefore, shell.heroTitleAfter, 'Clicking hero next must switch active Hero pick');
    assert.equal(shell.heroTitleWhilePlaying, shell.heroTitleAfter, 'Playing an unrelated track must not hijack Hero banner title');
    assert.equal(shell.heroTagWhilePlaying.includes('NOW PLAYING'), false, 'Hero banner must never show NOW PLAYING');
    assert.notEqual(shell.heroTitleAfterHomeRerender, 'Unrelated Playing Song', 'Home re-render while playing must not inject Now Playing into Hero banner');
    assert.equal(shell.heroTagAfterHomeRerender.includes('NOW PLAYING'), false, 'Home re-render must never show NOW PLAYING in Hero banner');
    console.log('PASS [E2E 1] Desktop titlebar, 5 tabs (Mstudio), Hero (>=330px, no Now Playing conflict), no scroll strip & auto-load');

    // 2. Dark & Light Mode + Purple / Amber-Gold / Blue dynamic theming & contrast
    await client.eval(`setHue(276)`);
    await sleep(420);
    const darkPurpleInk = await client.eval(`getComputedStyle(document.documentElement).getPropertyValue('--accent-contrast').trim()`);
    await client.eval(`setHue(42)`);
    await sleep(420);
    const darkAmberInk = await client.eval(`getComputedStyle(document.documentElement).getPropertyValue('--accent-contrast').trim()`);
    await client.eval(`document.getElementById('btnThemeToggle')?.click(); setHue(220);`);
    await sleep(420);
    const lightCheck = await client.eval(`(() => {
      const isLight = document.body.classList.contains('theme-light');
      const lightBlueInk = getComputedStyle(document.documentElement).getPropertyValue('--accent-contrast').trim();
      document.getElementById('btnThemeToggle')?.click();
      return { isLight, lightBlueInk };
    })()`);
    assert.ok(['#ffffff', 'rgb(255, 255, 255)'].includes(darkPurpleInk), 'Orchid purple theme must keep crisp white button ink, got ' + darkPurpleInk);
    assert.ok(['#0b0d14', 'rgb(11, 13, 20)'].includes(darkAmberInk), 'Amber-gold theme must auto-switch button ink to dark, got ' + darkAmberInk);
    assert.equal(lightCheck.isLight, true, 'Light Mode toggle must add body.theme-light');
    assert.ok(['#ffffff', 'rgb(255, 255, 255)'].includes(lightCheck.lightBlueInk), 'Blue theme must keep crisp white button ink, got ' + lightCheck.lightBlueInk);
    console.log('PASS [E2E 2] Dark/Light toggle & Purple/Amber/Blue auto-contrast');

    // 3. Dedicated Lyrics Tab + Music Strip + Outline-Free Sinhala + Romanization + Theater Mode
    await client.eval(`document.querySelector('[data-nav="lyrics"]')?.click()`);
    await sleep(250);
    const lyricsCheck = await client.eval(`(() => {
      const hasMusicStrip = !!(document.getElementById('tabLyricsMusicStrip') && (document.querySelector('[data-action="lyrics-pick-play"]') || document.querySelector('[data-action="lyrics-tab-play"]')));
      S.lyrics = { synced: [{ t: 0, text: 'ඔබ මගේ හදවතේ' }, { t: 8, text: 'Starlight' }], plain: null };
      S.showRomanization = true;
      renderLyricsTabStage({ id: 'si_1', title: 'Oba Mage', artist: 'Test', duration: 180 });
      tabDynRenderer.update(1.0);
      const lineEl = document.querySelector('#tabDynStage .stl-line');
      const stroke = lineEl ? getComputedStyle(lineEl).webkitTextStrokeWidth : '';
      const roman = document.querySelector('#tabDynStage .stl-sub-roman')?.textContent?.trim() || '';
      document.getElementById('tabTheaterBtn')?.click();
      const theaterOn = document.body.classList.contains('theater-mode');
      document.getElementById('btnExitTheater')?.click();
      const theaterOff = !document.body.classList.contains('theater-mode');
      return { hasMusicStrip, stroke, roman, theaterOn, theaterOff };
    })()`);
    assert.equal(lyricsCheck.hasMusicStrip, true, 'Lyrics navbar tab must show music strip / playback picks');
    assert.ok(lyricsCheck.stroke === '0px' || lyricsCheck.stroke === '', 'Lyric text must have zero stroke outline, got ' + lyricsCheck.stroke);
    assert.equal(lyricsCheck.roman, 'oba magee hadawathee', 'Romanization sub-line must render');
    assert.equal(lyricsCheck.theaterOn, true, 'Theater Mode must hide shell chrome');
    assert.equal(lyricsCheck.theaterOff, true, 'Exit Theater button must restore shell');
    console.log('PASS [E2E 3] Lyrics music strip, outline-free Indic lyrics, Romanization & Theater Mode');

    // 4. Mstudio (8D + EQ + AutoMix Deck), New & Discover infinite sentinel, Stats, Auth Avatar & Mini Mode recovery
    await client.eval(`document.querySelector('[data-nav="automix"]')?.click()`);
    await sleep(250);
    const mstudioCheck = await client.eval(`(() => {
      const hasRadar = !!document.getElementById('djRadarCanvas');
      const hasEq = document.querySelectorAll('#mstudioConsoleRoot .eq-slider').length === 10;
      const hasAutoMix = !!document.getElementById('automixWaveformCanvas') && !!document.getElementById('btnAutomixTest');
      return { hasRadar, hasEq, hasAutoMix };
    })()`);
    assert.equal(mstudioCheck.hasRadar, true, 'Mstudio must render 8D Spatial Radar');
    assert.equal(mstudioCheck.hasEq, true, 'Mstudio must render 10-band EQ');
    assert.equal(mstudioCheck.hasAutoMix, true, 'Mstudio must render AutoMix waveform canvas and Test Transition button');

    await client.eval(`document.querySelector('[data-nav="new"]')?.click()`);
    await sleep(250);
    const hasNewInfinite = await client.eval(`!!document.getElementById('newFeed') && !!document.getElementById('newInfiniteSentinel')`);
    assert.equal(hasNewInfinite, true, 'New & Discover must render feed and infinite scroll sentinel');

    await client.eval(`document.querySelector('[data-nav="stats"]')?.click()`);
    await sleep(250);
    const statsOk = await client.eval(`!!(document.querySelector('.stats-view .vh-title')?.textContent?.includes('Listening Analytics') && document.querySelectorAll('.stats-view .stat-card').length === 4)`);
    assert.equal(statsOk, true, 'Listening Stats must render Listening Analytics and 4 stat cards cleanly');

    const npLightOk = await client.eval(`(() => {
      document.getElementById('btnThemeToggle')?.click();
      openNowPlayingOverlay();
      switchFsTab('lyrics');
      const lyricsActive = document.querySelector('.fs-tab-btn[data-tab="lyrics"]')?.classList.contains('active');
      switchFsTab('queue');
      const queueActive = document.querySelector('.fs-tab-btn[data-tab="queue"]')?.classList.contains('active');
      switchFsTab('stage');
      const stageActive = document.querySelector('.fs-tab-btn[data-tab="stage"]')?.classList.contains('active');
      const tabColor = getComputedStyle(document.querySelector('.fs-tab-btn.active')).color;
      closeNowPlayingOverlay();
      document.getElementById('btnThemeToggle')?.click();
      return { lyricsActive, queueActive, stageActive, tabColor };
    })()`);
    assert.equal(npLightOk.lyricsActive && npLightOk.queueActive && npLightOk.stageActive, true, 'Now Playing / Lyrics / Up Next tabs must switch cleanly');
    assert.ok(npLightOk.tabColor === 'rgb(255, 255, 255)', 'Overlay tab buttons must stay bright white even in Light Mode, got ' + npLightOk.tabColor);

    const authAvatarOk = await client.eval(`(() => {
      const prev = S.user;
      S.user = { id: 'u-test', email: 'indu@example.com', name: 'Indu', avatarUrl: 'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7' };
      updateAuthButtonUi();
      const imgOk = !!document.querySelector('#tbAuthAvatar img.auth-avatar-img');
      const txt = document.getElementById('tbAuthName')?.textContent?.trim();
      S.user = prev;
      updateAuthButtonUi();
      return imgOk && txt === 'Indu';
    })()`);
    assert.equal(authAvatarOk, true, 'Signed-in user must show profile picture and name instead of Sign In in titlebar');

    await client.eval(`toggleMiniMode(true)`);
    await sleep(300);
    const miniExitCheck = await client.eval(`(() => {
      const onMini = document.body.classList.contains('mini-mode');
      const r = document.getElementById('pb-mini')?.getBoundingClientRect();
      const visibleExit = !!r && r.width >= 60 && r.height >= 24;
      document.getElementById('pb-mini')?.click();
      return { onMini, visibleExit };
    })()`);
    await sleep(300);
    const miniRestored = await client.eval(`!document.body.classList.contains('mini-mode')`);
    assert.equal(miniExitCheck.onMini, true, 'Mini Mode must activate');
    assert.equal(miniExitCheck.visibleExit, true, 'Mini Mode exit/Full App button must remain visible');
    assert.equal(miniRestored, true, 'Clicking Mini/Full App button in Mini Mode must restore full window');

    await client.eval(`document.querySelector('[data-nav="library"]')?.click()`);
    await sleep(300);
    const libText = await client.eval(`document.querySelector('.lib-storage-bar')?.textContent || ''`);
    assert.ok(libText.includes('Music/My Music'), 'Library must show Music/My Music offline storage bar');

    await client.eval(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'k', ctrlKey: true }))`);
    await sleep(200);
    const qsOpen = await client.eval(`!document.getElementById('quickSearchModal')?.classList.contains('hidden') && !!document.getElementById('qsInput')`);
    assert.equal(qsOpen, true, 'Ctrl+K must open Quick Search Overlay');
    await client.eval(`closeQuickSearchModal()`);
    console.log('PASS [E2E 4] Mstudio (8D/EQ/AutoMix), New infinite scroll, Stats, Auth avatar, Mini Mode exit, Library & Ctrl+K');

    // 5. Offline filter toggle + Bottom scroll clearance + Secondary Floating Game HUD Overlay window
    await client.eval(`document.querySelector('[data-nav="home"]')?.click()`);
    await sleep(250);
    const offlineCheck = await client.eval(`(() => {
      S.offlineSummary = { items: [{ id: 'off_demo', title: 'Local Demo', artist: 'Disk', duration: 120, isOffline: true }], totalBytes: 4096 };
      S.contentFilter = 'offline';
      renderLiquidHome();
      const title = document.querySelector('.piestream-hero-title')?.textContent?.trim();
      const c = document.getElementById('content');
      c.scrollTop = c.scrollHeight;
      const lastRow = document.querySelector('.yml-row:last-child');
      const pb = document.getElementById('playerbar');
      const clearanceOk = !lastRow || !pb || lastRow.getBoundingClientRect().bottom <= pb.getBoundingClientRect().top + 8;
      S.contentFilter = 'music';
      renderLiquidHome();
      return { title, clearanceOk };
    })()`);
    assert.equal(offlineCheck.title, 'Local Demo', 'Offline toggle must filter Home Hero to Music/My Music tracks');
    assert.equal(offlineCheck.clearanceOk, true, 'Last song row must scroll clear of bottom transport capsule');

    const hudCheck = await client.eval(`(async () => {
      const opened = await window.api.invoke('hud:toggle', { enable: true });
      await new Promise(r => setTimeout(r, 350));
      const state = await window.api.invoke('hud:getState');
      await window.api.invoke('hud:toggle', { enable: false });
      return { opened, state };
    })()`);
    assert.equal(hudCheck.state.data.open, true, 'Game HUD secondary window must open');
    assert.equal(hudCheck.state.data.ignoreMouseEvents, true, 'Game HUD window must pass mouse clicks through');
    assert.equal(hudCheck.state.data.transparent, true, 'Game HUD window must be transparent');
    assert.equal(hudCheck.state.data.frameless, true, 'Game HUD window must be frameless');
    assert.equal(hudCheck.state.data.alwaysOnTop, true, 'Game HUD window must stay always on top');
    console.log('PASS [E2E 5] Offline filter, bottom clearance & click-through Game HUD window');

    // 6. Structured BitChord / YT Music Home card-and-list shelves & Offline shelf parity
    const homeShelvesCheck = await client.eval(`(async () => {
      S.homeBundle = {
        chips: [{ id: 'relax', label: 'Relax', endpoint: null }, { id: 'focus', label: 'Focus', endpoint: null }],
        shelves: [
          {
            id: 'shelf:qp',
            title: 'Quick picks',
            shelfKind: 'quick_picks',
            songs: Array.from({ length: 8 }, (_, i) => ({ id: 'qp_' + i, type: 'song', title: 'QP Track ' + i, artist: 'Artist ' + i, duration: 195 })),
            videos: [], albums: [], artists: [], playlists: []
          },
          {
            id: 'shelf:mv',
            title: 'New music videos',
            shelfKind: 'carousel',
            songs: [],
            videos: [{ id: 'vid_1', type: 'video', cardShape: 'wide', title: 'Live Video 16:9', artist: 'Performer', duration: 240 }],
            albums: [], artists: [], playlists: []
          },
          {
            id: 'shelf:artists',
            title: 'Top artists',
            shelfKind: 'carousel',
            songs: [], videos: [], albums: [], playlists: [],
            artists: [{ id: 'UC_test_1', type: 'artist', cardShape: 'round', name: 'Circular Artist', title: 'Circular Artist' }]
          },
          {
            id: 'shelf:albums',
            title: 'Recommended albums',
            shelfKind: 'carousel',
            songs: [], videos: [], artists: [], playlists: [],
            albums: [{ id: 'MPREb_test_1', type: 'album', cardShape: 'square', title: 'Square Album', artist: 'Album Artist' }]
          }
        ],
        moodTiles: [{ id: 'm1', title: 'Chill' }, { id: 'm2', title: 'Energize' }, { id: 'm3', title: 'Workout' }, { id: 'm4', title: 'Focus' }]
      };
      S.contentFilter = 'music';
      renderLiquidHome();
      const moodChips = document.querySelectorAll('.home-mood-bar .home-mood-chip').length;
      const customizeBtn = !!document.querySelector('[data-action="open-home-customize"]');
      const sdTiles = document.querySelectorAll('#homeSpeedDial .speed-dial-grid .sd-tile').length;
      const qpCols = document.querySelectorAll('#homeQuickPicks .qp-cols-scroller .qp-col').length;
      const qpFirstColRows = document.querySelectorAll('#homeQuickPicks .qp-cols-scroller .qp-col:first-child .qp-col-row').length;
      const qpPlayAll = !!document.querySelector('#homeQuickPicks [data-action="home-play-all"]');
      const qpStrapline = document.querySelector('#homeQuickPicks .sechead-strapline')?.textContent?.trim() || '';
      const wideCard = !!document.querySelector('#homeFeed .hc-card.is-wide');
      const roundCard = !!document.querySelector('#homeFeed .hc-card.is-round');
      const squareCard = !!document.querySelector('#homeFeed .hc-card.is-square');
      const cardQuickPlay = !!document.querySelector('#homeFeed .hc-card [data-action="card-play"]');
      const heroUsesYtmCollection = document.querySelector('#homeHeroBanner .piestream-hero-title')?.textContent?.trim() === 'Square Album' &&
        document.querySelector('#homeHeroBanner .hero-play-pill')?.textContent?.includes('PLAY ALBUM');
      const moodTiles = document.querySelectorAll('#homeMoodTiles .mood-tile').length;
      const sdRect = document.getElementById('homeSpeedDial')?.getBoundingClientRect().top || 0;
      const qpRect = document.getElementById('homeQuickPicks')?.getBoundingClientRect().top || 0;
      const feedRect = document.getElementById('homeFeed')?.getBoundingClientRect().top || 0;
      const mtRect = document.getElementById('homeMoodTiles')?.getBoundingClientRect().top || 0;
      const ymlRect = document.querySelector('.yml-section')?.getBoundingClientRect().top || 0;

      // Pin Speed Dial item via toggleSpeedDialPin & verify Offline albums/artists parity
      await toggleSpeedDialPin(S.speedDialItems[0]);
      const pinnedBadge = !!document.querySelector('#homeSpeedDial .sd-pin-badge');
      S.offlineSummary = {
        items: [
          { id: 'off_1', title: 'Local Song A', artist: 'Local Star', album: 'Disk Album', duration: 200, isOffline: true },
          { id: 'off_2', title: 'Local Song B', artist: 'Local Star', album: 'Disk Album', duration: 180, isOffline: true }
        ],
        totalBytes: 8192
      };
      S.contentFilter = 'offline';
      renderLiquidHome();
      const offQp = document.querySelectorAll('#homeQuickPicks .qp-col-row').length;
      const offAlb = !!document.querySelector('#homeFeed [data-action="offline-album"]');
      const offArt = !!document.querySelector('#homeFeed [data-action="offline-artist"]');
      S.contentFilter = 'music';
      renderLiquidHome();
      return {
        moodChips, customizeBtn, sdTiles, qpCols, qpFirstColRows, qpPlayAll, qpStrapline,
        wideCard, roundCard, squareCard, cardQuickPlay, heroUsesYtmCollection, moodTiles, pinnedBadge,
        orderOk: sdRect < qpRect && qpRect < feedRect && feedRect < mtRect && mtRect < ymlRect,
        offQp, offAlb, offArt
      };
    })()`);
    assert.ok(homeShelvesCheck.moodChips >= 6, 'Mood chips bar must render filter pills');
    assert.equal(homeShelvesCheck.customizeBtn, true, 'Home your way button must render');
    assert.ok(homeShelvesCheck.sdTiles >= 4, 'Speed dial grid must render guest/local tiles');
    assert.ok(homeShelvesCheck.qpCols >= 2 && homeShelvesCheck.qpFirstColRows === 4, 'Quick picks must render 4-row horizontal columns');
    assert.equal(homeShelvesCheck.qpPlayAll, true, 'Quick picks must expose Play all button');
    assert.equal(homeShelvesCheck.qpStrapline, 'START RADIO FROM A SONG', 'Quick picks must render YouTube Music strapline');
    assert.ok(homeShelvesCheck.wideCard && homeShelvesCheck.roundCard && homeShelvesCheck.squareCard, 'Discovery carousels must adapt shape to wide 16:9, circular artist, and square album cards');
    assert.equal(homeShelvesCheck.cardQuickPlay, true, 'Collection cards must expose quick-play badge like YouTube Music');
    assert.equal(homeShelvesCheck.heroUsesYtmCollection, true, 'Hero showcase must feature YouTube Music playlists/albums when available');
    assert.ok(homeShelvesCheck.moodTiles >= 4, 'Moods & genres tiles strip must render');
    assert.equal(homeShelvesCheck.orderOk, true, 'Home sections must render in order: Speed Dial -> Quick Picks -> Carousels -> Mood Tiles -> You may also like');
    assert.equal(homeShelvesCheck.pinnedBadge, true, 'Pinning a Speed Dial item must render pinned indicator');
    assert.ok(homeShelvesCheck.offQp >= 2 && homeShelvesCheck.offAlb && homeShelvesCheck.offArt, 'Offline mode must render Quick Picks columns, Albums, and Artists strictly from Music/My Music');
    console.log('PASS [E2E 6] Home Speed Dial, 4-row Quick Picks, Card Shapes, Mood Tiles & Offline Shelves');

    console.log('\n======================================================');
    console.log('ALL 7 DESKTOP REDESIGN CHECKPOINTS PASSED!');
    console.log('======================================================');
  } finally {
    if (client) client.close();
    cleanup();
  }
}

run().catch((err) => {
  console.error('TEST FAILED:', err);
  process.exit(1);
});
