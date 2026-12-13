// End-to-end Electron CDP verification for Liquid Glass UI, Legacy Mode toggle, and Lyrics Engine isolation.
import { spawn } from 'child_process';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const appRoot = path.resolve(__dirname, '..');
const PORT = 9241;

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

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
  const tmpUserData = fs.mkdtempSync(path.join(os.tmpdir(), 'mymusic-lg-'));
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
      const ready = await client.eval(`!!document.querySelector('#sidebar') && !!document.querySelector('#playerbar') && document.body.classList.contains('liquid-glass-ui')`).catch(() => false);
      if (ready) break;
      await sleep(300);
    }

    // 1. Default launch -> Liquid Glass UI
    const defaultUi = await client.eval(`(() => {
      const b = document.body.classList;
      const pb = getComputedStyle(document.getElementById('playerbar'));
      const sb = getComputedStyle(document.getElementById('sidebar'));
      const fsLyricsBefore = getComputedStyle(document.getElementById('fs-view-lyrics'), '::before').content;
      const heroTitle = document.getElementById('homeHeroGreeting')?.textContent?.trim() || '';
      const heroQuote = document.querySelector('.home-hero-quote-text')?.textContent?.trim() || '';
      const heroAuthor = document.querySelector('.home-hero-quote-author')?.textContent?.trim() || '';
      return {
        liquidGlass: b.contains('liquid-glass-ui'),
        legacyMode: b.contains('legacy-mode'),
        pbRadius: pb.borderRadius,
        sbRadius: sb.borderRadius,
        fsLyricsBefore,
        heroTitle,
        heroQuote,
        heroAuthor
      };
    })()`);
    assert.equal(defaultUi.liquidGlass, true, 'Default UI must enable body.liquid-glass-ui');
    assert.equal(defaultUi.legacyMode, false, 'Default UI must not enable body.legacy-mode');
    assert.notEqual(defaultUi.pbRadius, '0px', 'Floating Liquid Glass playerbar should be rounded');
    assert.notEqual(defaultUi.sbRadius, '0px', 'Floating Liquid Glass sidebar should be rounded');
    assert.equal(defaultUi.fsLyricsBefore, 'none', 'Fullscreen lyrics stage must keep dark outer bezel removed');
    assert.match(defaultUi.heroTitle, /^Good (morning|afternoon|evening)/, 'Welcome card must show time-based greeting');
    assert.ok(defaultUi.heroQuote.length > 10, 'Welcome card must include a quote under the greeting');
    assert.match(defaultUi.heroAuthor, /^—\s+\S+/, 'Welcome card quote must include author attribution');

    // 2. Settings view -> check UI Experience card & pick Studio v5 preset
    await client.eval(`document.querySelector('[data-nav="settings"]')?.click()`);
    await sleep(300);

    const settingsLiquid = await client.eval(`(() => {
      const card = document.getElementById('cardUiExperience');
      const btn = document.getElementById('legacyModeBtn');
      const tog = document.getElementById('legacyModeToggle');
      const sel = document.getElementById('settingLyricsStyle');
      const opts = sel ? Array.from(sel.options).map(o => o.value) : [];
      if (sel) {
        sel.value = 'stl-spatial-roulette';
        sel.dispatchEvent(new Event('change'));
      }
      return {
        hasCard: !!card,
        btnText: btn?.textContent?.trim(),
        checked: !!tog?.checked,
        hasDynOpt: opts.includes('dynamic-stage') && opts.includes('stl-spatial-roulette')
      };
    })()`);
    assert.equal(settingsLiquid.hasCard, true, 'Settings must render #cardUiExperience');
    assert.equal(settingsLiquid.btnText, 'Switch to Legacy Mode');
    assert.equal(settingsLiquid.checked, false);
    assert.equal(settingsLiquid.hasDynOpt, true, 'Liquid Glass UI must expose Dynamic Lyrics Studio v5 options');
    await sleep(250);

    // 3. Open Fullscreen Overlay -> Studio v5 active
    await client.eval(`(() => {
      document.querySelector('.pb-left')?.click();
      document.querySelector('.fs-tab-btn[data-tab="lyrics"]')?.click();
    })()`);
    await sleep(300);

    const fsLiquid = await client.eval(`(() => ({
      dynVisible: !document.getElementById('fs-dynamic-stage')?.classList.contains('hidden'),
      studioBtnVisible: !document.getElementById('fs-lyrics-studio-btn')?.classList.contains('hidden'),
      fsSelHasDyn: Array.from(document.getElementById('fs-lyrics-style-select')?.options || []).some(o => o.value === 'stl-spatial-roulette')
    }))()`);
    assert.equal(fsLiquid.dynVisible, true, 'Dynamic Lyrics Stage must be visible in Liquid Glass mode');
    assert.equal(fsLiquid.studioBtnVisible, true, 'Studio v5 button must be visible in Liquid Glass mode');
    assert.equal(fsLiquid.fsSelHasDyn, true, 'Fullscreen lyrics dropdown must contain Dynamic Studio v5 presets');

    // Close overlay and enable Legacy Mode in Settings
    await client.eval(`document.getElementById('fs-collapse')?.click()`);
    await sleep(250);
    await client.eval(`document.getElementById('legacyModeBtn')?.click()`);
    await sleep(400);

    // 4. Verify Legacy Mode UI + Settings + Store Persistence + Dynamic Lyrics Exclusion
    const legacyState = await client.eval(`(async () => {
      const lib = await window.api.invoke('library:get');
      const pb = getComputedStyle(document.getElementById('playerbar'));
      const sb = getComputedStyle(document.getElementById('sidebar'));
      const setOpts = Array.from(document.getElementById('settingLyricsStyle')?.options || []).map(o => o.value);
      return {
        liquidClass: document.body.classList.contains('liquid-glass-ui'),
        legacyClass: document.body.classList.contains('legacy-mode'),
        pbRadius: pb.borderRadius,
        sbRadius: sb.borderRadius,
        storedLegacy: lib?.data?.settings?.legacyMode,
        storedStyle: lib?.data?.settings?.lyricsStyle,
        btnText: document.getElementById('legacyModeBtn')?.textContent?.trim(),
        checked: !!document.getElementById('legacyModeToggle')?.checked,
        hasAnyStudioOpt: setOpts.some(v => v === 'dynamic-stage' || v.startsWith('stl-')),
        hasClassicOpt: setOpts.includes('cinematic') && setOpts.includes('karaoke')
      };
    })()`);
    assert.equal(legacyState.liquidClass, false);
    assert.equal(legacyState.legacyClass, true);
    assert.equal(legacyState.pbRadius, '0px', 'Legacy playerbar must restore square docked border radius');
    assert.equal(legacyState.sbRadius, '0px', 'Legacy sidebar must restore square classic border radius');
    assert.equal(legacyState.storedLegacy, true);
    assert.equal(legacyState.storedStyle, 'stl-spatial-roulette', 'Stored dynamic preset must be preserved across Legacy toggle');
    assert.equal(legacyState.btnText, 'Switch to Liquid Glass UI');
    assert.equal(legacyState.checked, true);
    assert.equal(legacyState.hasAnyStudioOpt, false, 'Legacy Mode must exclude all Dynamic Studio v5 options');
    assert.equal(legacyState.hasClassicOpt, true, 'Legacy Mode must keep classic lyrics modes');

    // 5. Open Fullscreen Overlay in Legacy Mode -> Dynamic Engine must be disabled/hidden
    await client.eval(`(() => {
      document.querySelector('.pb-left')?.click();
      document.querySelector('.fs-tab-btn[data-tab="lyrics"]')?.click();
    })()`);
    await sleep(300);

    const fsLegacy = await client.eval(`(() => {
      const fsOpts = Array.from(document.getElementById('fs-lyrics-style-select')?.options || []).map(o => o.value);
      return {
        dynHidden: document.getElementById('fs-dynamic-stage')?.classList.contains('hidden'),
        cineVisible: !document.getElementById('fs-cinematic-stage')?.classList.contains('hidden'),
        studioBtnHidden: document.getElementById('fs-lyrics-studio-btn')?.classList.contains('hidden'),
        fsHasStudioOpt: fsOpts.some(v => v === 'dynamic-stage' || v.startsWith('stl-')),
        hasQuickStudioChip: !!document.querySelector('.fs-ly-chip[data-ly-chip="dynamic-stage"]'),
        hasQuickClassicChip: !!document.querySelector('.fs-ly-chip[data-ly-chip="cinematic"]')
      };
    })()`);
    assert.equal(fsLegacy.dynHidden, true, 'Dynamic Lyrics Stage must stay hidden in Legacy Mode');
    assert.equal(fsLegacy.cineVisible, true, 'Classic Cinematic Story stage must run instead of Dynamic Engine');
    assert.equal(fsLegacy.studioBtnHidden, true, 'Studio v5 button must be hidden in Legacy Mode');
    assert.equal(fsLegacy.fsHasStudioOpt, false, 'Fullscreen dropdown must exclude Dynamic Studio v5 options in Legacy Mode');
    assert.equal(fsLegacy.hasQuickStudioChip, false, 'Quick chips must not include Studio v5 in Legacy Mode');
    assert.equal(fsLegacy.hasQuickClassicChip, true, 'Quick chips must show classic options in Legacy Mode');

    // 6. Toggle back to Liquid Glass -> saved Studio v5 preset returns
    await client.eval(`document.getElementById('fs-collapse')?.click()`);
    await sleep(200);
    await client.eval(`document.getElementById('legacyModeBtn')?.click()`);
    await sleep(400);
    await client.eval(`(() => {
      document.querySelector('.pb-left')?.click();
      document.querySelector('.fs-tab-btn[data-tab="lyrics"]')?.click();
    })()`);
    await sleep(300);

    const restored = await client.eval(`(() => ({
      liquidClass: document.body.classList.contains('liquid-glass-ui'),
      dynVisible: !document.getElementById('fs-dynamic-stage')?.classList.contains('hidden'),
      studioBtnVisible: !document.getElementById('fs-lyrics-studio-btn')?.classList.contains('hidden')
    }))()`);
    assert.equal(restored.liquidClass, true);
    assert.equal(restored.dynVisible, true, 'Returning to Liquid Glass UI must restore saved Dynamic Studio stage');
    assert.equal(restored.studioBtnVisible, true);

    // 7. Verify Settings scroll & active input survive sync status, devicechange, and setting clicks
    await client.eval(`document.getElementById('fs-collapse')?.click()`);
    await sleep(250);
    await client.eval(`(async () => {
      await window.api.invoke('auth:set-config', { demoMode: true });
      await window.api.invoke('auth:signup', { email: 'scrollcheck@example.com', password: 'password123', name: 'Scroll Tester' });
    })()`);
    await sleep(300);

    await client.eval(`(() => {
      const c = document.getElementById('content');
      c.scrollTop = 550;
      document.querySelector('.wallpaper-thumb-card[data-url*="unsplash"]')?.click();
      document.querySelector('.accent-chip[data-hue="190"]')?.click();
      document.getElementById('ambientColorsToggle')?.click();
      const appIdInput = document.getElementById('settingDiscordAppId');
      appIdInput.focus();
      appIdInput.value = '123456789012345678';
      navigator.mediaDevices?.dispatchEvent(new Event('devicechange'));
      mutate({ type: 'lastQueue.set', data: { tracks: [{ id: 's1', title: 'S1', artist: 'A1' }], index: 0, time: 42 } });
    })()`);
    await sleep(3200);

    const scrollStability = await client.eval(`(() => ({
      view: S.view,
      scrollTop: document.getElementById('content')?.scrollTop || 0,
      activeId: document.activeElement?.id || '',
      appIdVal: document.getElementById('settingDiscordAppId')?.value || '',
      syncBadge: document.getElementById('settingSyncStatusBadge')?.textContent?.trim() || ''
    }))()`);
    assert.equal(scrollStability.view, 'settings');
    assert.ok(scrollStability.scrollTop >= 450, 'Settings scrollTop must not snap back to top, got ' + scrollStability.scrollTop);
    assert.equal(scrollStability.activeId, 'settingDiscordAppId', 'Focused Settings input must not lose focus');
    assert.equal(scrollStability.appIdVal, '123456789012345678', 'Unsaved input value must not be wiped');
    assert.equal(scrollStability.syncBadge, 'Synchronized with cloud', 'Account sync badge must still update in-place');

    // 8. Navigate to Home after signing in -> Welcome card must show greeting + user name + quote
    await client.eval(`document.querySelector('[data-nav="home"]')?.click()`);
    await sleep(300);
    const signedHero = await client.eval(`(() => ({
      title: document.getElementById('homeHeroGreeting')?.textContent?.trim() || '',
      quote: document.querySelector('.home-hero-quote-text')?.textContent?.trim() || ''
    }))()`);
    assert.match(signedHero.title, /^Good (morning|afternoon|evening), Scroll Tester$/, 'Welcome card must greet signed-in user by name');
    assert.ok(signedHero.quote.length > 10, 'Welcome card must keep quote visible');

    console.log('ALL LIQUID GLASS & LEGACY MODE E2E CHECKS PASSED!');
  } finally {
    if (client) client.close();
    cleanup();
  }
}

run().catch((err) => {
  console.error('TEST FAILED:', err);
  process.exit(1);
});
