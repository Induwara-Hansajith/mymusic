'use strict';

// ---------- helpers ----------
const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const fmtDur = (s) => { s = Math.max(0, Math.round(s || 0)); return Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0'); };
const debounce = (fn, ms) => { let t; return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); }; };

const call = (ch, payload = {}) => {
  if (!window.api || typeof window.api.invoke !== 'function') {
    return Promise.reject(new Error('IPC unavailable'));
  }
  return window.api.invoke(ch, payload).then(r => {
    if (!r || !r.ok) throw new Error((r && r.error) || 'call failed');
    return r.data;
  });
};

// ---------- icons ----------
const I = {
  eq: '<path d="M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6"/>',
  download: '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4M7 10l5 5 5-5M12 15V3"/>',
  import: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><path d="M14 2v6h6M12 18v-6M9 15l3-3 3 3"/>',
  stats: '<path d="M18 20V10M12 20V4M6 20v-6"/>',
  settings: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-2 2 2 2 0 0 1-2-2v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83 0 2 2 0 0 1 0-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1-2-2 2 2 0 0 1 2-2h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 0-2.83 2 2 0 0 1 2.83 0l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 2-2 2 2 0 0 1 2 2v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 0 2 2 0 0 1 0 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 2 2 2 2 0 0 1-2 2h-.09a1.65 1.65 0 0 0-1.51 1z"/>',
  folder: '<path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/>',
  palette: '<path d="M12 2C6.5 2 2 6.5 2 12s4.5 10 10 10c.9 0 1.7-.8 1.7-1.7 0-.4-.2-.8-.4-1.1-.3-.3-.4-.7-.4-1.1 0-.9.8-1.7 1.7-1.7H17c3.3 0 6-2.7 6-6 0-5.5-4.5-10-10-10z"/><circle cx="7.5" cy="11.5" r="1.5"/><circle cx="10.5" cy="7.5" r="1.5"/><circle cx="14.5" cy="7.5" r="1.5"/><circle cx="17.5" cy="11.5" r="1.5"/>',
  home: '<path d="M3 11l9-8 9 8v9a1 1 0 0 1-1 1h-5v-6h-6v6H4a1 1 0 0 1-1-1z"/>',
  search: '<circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/>',
  heart: '<path d="M12 21s-7-4.6-9.3-8.6C.6 8.9 2.6 5 6.2 5c2 0 3.6 1 4.6 2.6L12 9l1.2-1.4C14.2 6 15.8 5 17.8 5c3.6 0 5.6 3.9 3.5 7.4C19 16.4 12 21 12 21z"/>',
  play: '<path d="M8 5v14l11-7z"/>',
  pause: '<path d="M7 5h4v14H7zM13 5h4v14h-4z"/>',
  next: '<path d="M6 5v14l8.5-7zM16 5h3v14h-3z"/>',
  prev: '<path d="M18 5v14l-8.5-7zM5 5h3v14H5z"/>',
  shuffle: '<path d="M16 3h5v5M4 20L21 3M21 16v5h-5M15 15l6 6M4 4l5 5"/>',
  repeat: '<path d="M17 2l4 4-4 4M3 11V9a4 4 0 0 1 4-4h14M7 22l-4-4 4-4M21 13v2a4 4 0 0 1-4 4H3"/>',
  vol: '<path d="M11 5L6 9H2v6h4l5 4zM15.5 8.5a5 5 0 0 1 0 7M18.5 5.5a9 9 0 0 1 0 13"/>',
  volmute: '<path d="M11 5L6 9H2v6h4l5 4zM22 9l-6 6M16 9l6 6"/>',
  queue: '<path d="M3 6h13M3 12h13M3 18h9M18 10v8M15 18a3 3 0 1 0 6 0 3 3 0 0 0-6 0"/>',
  lyrics: '<path d="M4 5h16M4 10h16M4 15h10M4 20h7"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  dots: '<circle cx="12" cy="5" r="1.7"/><circle cx="12" cy="12" r="1.7"/><circle cx="12" cy="19" r="1.7"/>',
  back: '<path d="M15 18l-6-6 6-6"/>',
  fwd: '<path d="M9 6l6 6-6 6"/>',
  trash: '<path d="M3 6h18M8 6V4h8v2M6 6l1 14h10l1-14"/>',
  close: '<path d="M6 6l12 12M18 6L6 18"/>',
  music: '<path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 3"/>',
  pencil: '<path d="M17 3l4 4L8 20l-5 1 1-5z"/>',
  check: '<path d="M20 6L9 17l-5-5"/>',
  viz: '<path d="M3 12h3l2-7 3 14 3-9 2 5h5"/>',
  mini: '<rect x="3" y="3" width="18" height="18" rx="3"/><rect x="11" y="11" width="8" height="8" rx="1.5"/>',
  translate: '<path d="M5 8h6M8 5v6M4 14c2.5 0 5-1.5 6-4M13 19l4-9 4 9M15 16h4"/>',
  radio: '<circle cx="12" cy="12" r="2"/><path d="M16.2 7.8c2.3 2.3 2.3 6.1 0 8.5m-8.4 0c-2.3-2.3-2.3-6.1 0-8.5m11.3-2.8c4 4 4 10.3 0 14.2m-14.2 0c-4-4-4-10.3 0-14.2"/>',
  automix: '<path d="M3 17h4l4-10h6M17 4l4 3-4 3M3 7h4l1.5 3.5M14.5 13.5L16 17h5M17 14l4 3-4 3"/>',
  chevronDown: '<path d="M6 9l6 6 6-6"/>',
  expand: '<path d="M15 3h6v6M9 21H3v-6M21 3l-7 7M3 21l7-7"/>',
  contract: '<path d="M4 14h6v6M20 10h-6V4M14 10l7-7M10 14l-7 7"/>',
  headphones: '<path d="M3 18v-6a9 9 0 0 1 18 0v6"/><path d="M21 19a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3zM3 19a2 2 0 0 0 2 2h1a2 2 0 0 0 2-2v-3a2 2 0 0 0-2-2H3z"/>',
  speaker: '<rect x="4" y="2" width="16" height="20" rx="2"/><circle cx="12" cy="14" r="4"/><line x1="12" y1="6" x2="12.01" y2="6"/>',
  dj: '<circle cx="6" cy="12" r="3"/><circle cx="18" cy="12" r="3"/><path d="M6 9a6 6 0 0 1 12 0v6a6 6 0 0 1-12 0z"/><path d="M2 12h1M21 12h1M9 12h6"/>',
  user: '<path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/>',
  cloud: '<path d="M18 10h-1.26A8 8 0 1 0 9 20h9a5 5 0 0 0 0-10z"/>',
  cloudCheck: '<path d="M18 10h-1.26A8 8 0 1 0 9 20h9a5 5 0 0 0 0-10z"/><path d="m9 15 2 2 4-4"/>',
  sync: '<path d="M21.5 2v6h-6M21.34 15.57a10 10 0 1 1-.57-8.38l5.67-5.67"/>',
  logIn: '<path d="M15 3h4a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-4M10 17l5-5-5-5M15 12H3"/>',
  logOut: '<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4M16 17l5-5-5-5M21 12H9"/>',
  shield: '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/>',
  lock: '<rect x="3" y="11" width="18" height="11" rx="2" ry="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/>',
  panelLeft: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M9 3v18"/>',
  sparkles: '<path d="M12 3l1.8 4.2L18 9l-4.2 1.8L12 15l-1.8-4.2L6 9l4.2-1.8zM19 15l.9 2.1L22 18l-2.1.9L19 21l-.9-2.1L16 18l2.1-.9z"/>',
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/>',
  moon: '<path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/>',
  hud: '<rect x="2" y="4" width="20" height="16" rx="3"/><path d="M6 8h5M6 12h3M14 16h4"/>',
  chevronLeft: '<path d="M15 18l-6-6 6-6"/>',
  chevronRight: '<path d="M9 18l6-6-6-6"/>',
  grid: '<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><rect x="14" y="14" width="7" height="7" rx="1"/>',
  list: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
  theater: '<rect x="2" y="4" width="20" height="16" rx="2"/><path d="M7 15h10"/>',
  library: '<path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/>'
};
const FILLED = new Set(['play', 'pause', 'next', 'prev']);
const icon = (n, cls = '') =>
  `<svg class="ic ${cls}" viewBox="0 0 24 24" fill="${FILLED.has(n) ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${I[n] || ''}</svg>`;

// ---------- dual-deck audio state ----------
const deckA = $('#audio');
const deckB = $('#audioB');
if (deckA) deckA.removeAttribute('crossorigin');
if (deckB) deckB.removeAttribute('crossorigin');
let curAudio = deckA;
let standbyAudio = deckB;
let audio = curAudio;

// ---------- audio output device selection ----------
let audioOutputDevices = [];
let _audioOutputDevicesPromise = null;
let _audioLabelProbed = false;

function syncAudioOutputSelect(devs = audioOutputDevices) {
  const sel = $('#settingAudioOutput');
  if (!sel) return;
  const list = (devs && devs.length) ? devs : [{ deviceId: 'default', label: 'Default System Output' }];
  const curDevId = settings().outputDeviceId || 'default';
  sel.innerHTML = list.map(d => `
    <option value="${esc(d.deviceId)}" ${curDevId === d.deviceId ? 'selected' : ''}>
      ${esc(d.label || (d.deviceId === 'default' ? 'Default System Output' : d.deviceId))}
    </option>
  `).join('');
  sel.value = curDevId;
}

async function getAudioOutputDevices() {
  if (typeof navigator === 'undefined' || !navigator.mediaDevices || !navigator.mediaDevices.enumerateDevices) return [];
  if (_audioOutputDevicesPromise) return _audioOutputDevicesPromise;
  _audioOutputDevicesPromise = (async () => {
    try {
      let devs = await navigator.mediaDevices.enumerateDevices();
      let outputs = devs.filter(d => d.kind === 'audiooutput');

      // Probe media permission at most once per session so Chromium reveals hardware device names without firing repeated devicechange storms.
      if (!_audioLabelProbed && outputs.length > 0 && outputs.every(d => !d.label)) {
        _audioLabelProbed = true;
        try {
          const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
          stream.getTracks().forEach(t => t.stop());
          devs = await navigator.mediaDevices.enumerateDevices();
          outputs = devs.filter(d => d.kind === 'audiooutput');
        } catch (_) {}
      }

      audioOutputDevices = outputs;
      return audioOutputDevices;
    } catch (err) {
      console.warn('[AudioOutput] Error enumerating devices:', err);
      return [];
    } finally {
      _audioOutputDevicesPromise = null;
    }
  })();
  return _audioOutputDevicesPromise;
}

async function setAudioOutputDevice(deviceId, save = true) {
  if (!deviceId) deviceId = 'default';
  let applied = false;

  // 1. Dual-deck HTMLMediaElements
  try {
    if (deckA && typeof deckA.setSinkId === 'function') {
      await deckA.setSinkId(deviceId);
      applied = true;
    }
  } catch (err) {
    console.warn('[AudioOutput] deckA.setSinkId error:', err);
  }

  try {
    if (deckB && typeof deckB.setSinkId === 'function') {
      await deckB.setSinkId(deviceId);
      applied = true;
    }
  } catch (err) {
    console.warn('[AudioOutput] deckB.setSinkId error:', err);
  }

  // 2. AutoMixEngine & Web Audio Graph
  try {
    if (autoMixEngine) {
      if (typeof autoMixEngine.setSinkId === 'function') {
        await autoMixEngine.setSinkId(deviceId);
        applied = true;
      } else if (autoMixEngine.audioCtx && typeof autoMixEngine.audioCtx.setSinkId === 'function') {
        await autoMixEngine.audioCtx.setSinkId(deviceId);
        applied = true;
      }
    }
  } catch (err) {
    console.warn('[AudioOutput] autoMixEngine.setSinkId error:', err);
  }

  // 3. DSP Equalizer Context
  try {
    if (dspCtx && typeof dspCtx.setSinkId === 'function') {
      await dspCtx.setSinkId(deviceId);
      applied = true;
    }
  } catch (err) {
    console.warn('[AudioOutput] dspCtx.setSinkId error:', err);
  }

  // 4. Visualizer Context
  try {
    if (vizS && vizS.actx && typeof vizS.actx.setSinkId === 'function') {
      await vizS.actx.setSinkId(deviceId).catch(() => {});
    }
  } catch (_) {}

  if (save) {
    settings().outputDeviceId = deviceId;
    await mutate({ type: 'settings.set', patch: { outputDeviceId: deviceId } });
  }
  return applied;
}

function playTestChime() {
  try {
    const AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return;
    const ctx = new AC();
    if (settings().outputDeviceId && typeof ctx.setSinkId === 'function') {
      ctx.setSinkId(settings().outputDeviceId).catch(() => {});
    }
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(587.33, ctx.currentTime); // D5
    osc.frequency.exponentialRampToValueAtTime(880, ctx.currentTime + 0.15); // A5
    gain.gain.setValueAtTime(0.2, ctx.currentTime);
    gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.4);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start();
    osc.stop(ctx.currentTime + 0.4);
    setTimeout(() => ctx.close().catch(() => {}), 500);
  } catch (_) {}
}

async function openDeviceModal() {
  const modalEl = $('#deviceModal');
  if (!modalEl) return;
  await getAudioOutputDevices();
  renderDeviceModal();
  modalEl.classList.remove('hidden');
}

function renderDeviceModal() {
  const modalEl = $('#deviceModal');
  if (!modalEl) return;
  const curId = settings().outputDeviceId || 'default';
  let devices = audioOutputDevices;
  if (!devices || devices.length === 0) {
    devices = [{ deviceId: 'default', label: 'Default System Audio' }];
  }
  const listHtml = devices.map((d, i) => {
    const isAct = (d.deviceId === curId) || (curId === 'default' && (d.deviceId === 'default' || d.deviceId === ''));
    const label = d.label || (d.deviceId === 'default' ? 'Default System Audio' : `Audio Output ${i + 1}`);
    const isHeadphones = /headphone|headset|earphone|airpods|buds|wh-|wf-/i.test(label);
    const isBluetooth = /bluetooth|bt|wireless/i.test(label);
    const iconName = isHeadphones ? 'headphones' : 'vol';
    return `
      <div class="device-item ${isAct ? 'active' : ''}" data-device-id="${esc(d.deviceId)}">
        <div class="device-info">
          <div class="device-icon">${icon(iconName)}</div>
          <div>
            <div class="device-name">${esc(label)}</div>
            <div class="device-desc">${isHeadphones ? 'Headphones / Headset' : isBluetooth ? 'Bluetooth Audio' : 'Speaker / Output Device'}</div>
          </div>
        </div>
        ${isAct ? `<div class="device-check">${icon('check')}</div>` : ''}
      </div>
    `;
  }).join('');

  modalEl.innerHTML = `
    <div class="device-box">
      <div class="eq-header">
        <h3 style="margin:0;font-size:18px;font-weight:700;display:flex;align-items:center;gap:10px">
          ${icon('headphones')} Audio Output Device
        </h3>
        <button class="iconbtn" data-action="device-close" title="Close">${icon('close')}</button>
      </div>
      <p style="margin:0;font-size:13px;color:var(--muted)">Select where you want your music to play. Output switches immediately without pausing.</p>
      <div class="device-list">
        ${listHtml}
      </div>
      <div style="display:flex;justify-content:space-between;align-items:center;padding-top:8px;border-top:1px solid var(--line)">
        <span style="font-size:12px;color:var(--muted)">${devices.length} output device${devices.length === 1 ? '' : 's'} detected</span>
        <button class="ghostbtn" id="refreshDevicesBtn" style="padding:6px 12px;font-size:12px;display:flex;align-items:center;gap:6px">
          ${icon('sync')} Refresh Devices
        </button>
      </div>
    </div>
  `;

  modalEl.querySelectorAll('.device-item').forEach(item => {
    item.addEventListener('click', async () => {
      const devId = item.dataset.deviceId;
      await setAudioOutputDevice(devId, true);
      renderDeviceModal();
      if (S.view === 'settings') syncAudioOutputSelect();
      toast('Output device switched');
    });
  });

  const refreshBtn = $('#refreshDevicesBtn', modalEl);
  if (refreshBtn) {
    refreshBtn.addEventListener('click', async () => {
      refreshBtn.textContent = 'Scanning…';
      await getAudioOutputDevices();
      renderDeviceModal();
    });
  }

  modalEl.onclick = (e) => {
    if (e.target === modalEl || e.target.closest('[data-action="device-close"]')) {
      modalEl.classList.add('hidden');
    }
  };
}

const automixS = {
  starting: false,
  mixing: false,
  token: 0,
  targetPos: -1,
  preloadedPos: -1,
  preloadedId: null,
  preloadedUrls: null,
  preloading: false,
  failedForId: null,
  raf: 0,
  timer: 0,
  startTime: 0,
  duration: 6,
  progress: 0,
  swappedMeta: false,
  quick: false,
  curMeta: null,
  preloadedMeta: null,
  preloadedLyrics: null
};

let autoMixEngine = null;
let autoMixAnalyzer = null;

function initAutoMixEngine() {
  if (typeof AutoMix === 'undefined') return;
  if (!autoMixEngine) {
    autoMixAnalyzer = new AutoMix.AutoMixAnalyzer();
    autoMixEngine = new AutoMix.AutoMixEngine(deckA, deckB, {
      enabled: settings().automix !== false,
      defaultDurationSec: settings().crossfadeDuration || 6,
      bassCutFrequencyHz: 200,
      bassCutMaxDb: -24,
      preferWebAudio: true
    });
    const analyserNode = autoMixEngine.getAnalyser();
    if (analyserNode && typeof CosmicEngine !== 'undefined') {
      CosmicEngine.setAudioSource(analyserNode);
    }
    const savedDevId = settings().outputDeviceId || 'default';
    if (savedDevId && typeof autoMixEngine.setSinkId === 'function') {
      autoMixEngine.setSinkId(savedDevId);
    }
  }
}

let lastQueueSave = 0, lastPresenceSave = 0;

const S = {
  store: null,
  view: 'home', params: {},
  back: [], fwd: [],
  queue: [], order: [], oi: -1,
  curUrls: null, curUrlIdx: 0, curTrack: null, playToken: 0,
  recorded: new Set(),
  lyrics: null, lyricsId: null,
  lyricsOpen: false,
  translatedLyrics: new Map(), showTranslated: false,
  showRomanization: false,
  contentFilter: 'music',
  themeMode: 'dark',
  hudOpen: false,
  theaterMode: false,
  offlineSummary: { items: [], totalBytes: 0, dir: '' },
  homeCarouselIdx: 0,
  homeCarouselList: [],
  homeOnlinePool: [],
  homeCarouselTimer: null,
  homeCarouselPausedUntil: 0,
  homeDailyDateKey: '',
  newInfinite: null,
  mstudioTab: 'dj',
  mstudioVuRaf: 0,
  libraryTab: 'offline',
  libraryLayout: 'list',
  quickSearchOpen: false,
  quickSearchQuery: '',
  quickSearchRemote: [],
  search: { q: '', filter: 'songs', results: {}, loadingMore: false, observer: null, tok: 0 },
  errStreak: 0,
  homeTok: 0,
  homePersonalTok: 0,
  viewTok: 0,
  seeking: false,
  lists: {},           // listKey -> track array (for row buttons)
  renderCtx: null,     // { listKey } of the main list in current view
  menuTrack: null, menuExtra: null,
  lastVol: null,
  fsOpen: false,
  fsTab: 'stage',
  fsSeeking: false,
  isWindowFullscreen: false,
  homeQuoteOffset: 0,
  homeBundle: null,
  homeActiveMoodEndpoint: null,
  homeActiveMoodLabel: 'All',
  homeSpeedDialPage: 0,
  speedDialItems: [],
  shuffledMoodTiles: [],
  homeShelfRegistry: [],
  homeMoreMap: {},
  _lastFsLy: -1,
  dynamicStudioOpen: false,
  dynamicLrcDrawerOpen: false,
  user: null,
  _userPaused: false,
  syncStatus: { status: 'idle', lastSyncedAt: null, error: null },
  presenceStatus: { state: 'off', user: null, appId: '', message: null }
};

const curTrack = () => (S.order[S.oi] != null ? S.queue[S.order[S.oi]] : null);
const isFav = (t) => S.store.favorites.some(f => f.id === t.id);
const settings = () => S.store.settings;

// ---------- boot ----------
let _bootSplashDismissed = false;
function dismissBootSplash(onDone) {
  if (_bootSplashDismissed) return;
  _bootSplashDismissed = true;
  const splash = typeof document !== 'undefined' ? document.getElementById('splash') : null;
  if (!splash) {
    if (typeof onDone === 'function') onDone();
    return;
  }
  const minElapsed = typeof performance !== 'undefined' ? performance.now() : 1250;
  const waitMs = Math.max(0, 1250 - minElapsed);
  setTimeout(() => {
    splash.classList.add('done');
    setTimeout(() => {
      splash.remove();
      if (typeof onDone === 'function') onDone();
    }, 420);
  }, waitMs);
}

boot();

async function boot() {
  const splashSafetyTimer = setTimeout(() => dismissBootSplash(), 3200);
  try {
    S.store = await call('library:get');
  } catch (err) {
    console.error('Failed to load store, using defaults:', err);
    S.store = {
      favorites: [],
      playlists: [],
      recent: [],
      settings: {
        volume: 0.8, repeat: 'off', shuffle: false, viz: 'bars', radio: true,
        speed: 1.0, pitchLock: true, eq: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0], eqPreset: 'flat',
        wallpaper: '', wallpaperDim: 60, accentHue: 'auto', closeToTray: false, ambientColors: true,
        lyricsStyle: 'random', lowResourceMode: false, legacyMode: false, audioQuality: 'auto', preCacheCount: 5
      },
      lyricsOffsets: {},
      lastQueue: null,
      playStats: { totalPlays: 0, totalSeconds: 0, tracks: {}, artists: {} }
    };
  }

  try {
    audio.volume = Math.min(1, Math.max(0, settings().volume ?? 0.8));
    buildShell();
    bindShellEvents();
    vizInit();
    applyWallpaper();
    applySpeedAndPitch();
    updateEqBadge();
    getAudioOutputDevices().then(() => {
      const savedDevId = settings().outputDeviceId || 'default';
      if (savedDevId) setAudioOutputDevice(savedDevId, false);
    }).catch(() => {});
    if (typeof navigator !== 'undefined' && navigator.mediaDevices && navigator.mediaDevices.addEventListener) {
      navigator.mediaDevices.addEventListener('devicechange', async () => {
        await getAudioOutputDevices();
        const savedDevId = settings().outputDeviceId || 'default';
        setAudioOutputDevice(savedDevId, false).catch(() => {});
        resumeAllAudioContexts();
        if (S.playing && !S._userPaused && curAudio && curAudio.src && curAudio.paused && !curAudio.ended) {
          curAudio.play().catch(() => {});
        }
        if ($('#deviceModal') && !$('#deviceModal').classList.contains('hidden')) {
          renderDeviceModal();
        }
        if (S.view === 'settings') syncAudioOutputSelect();
      });
    }
    if (settings().lowResourceMode === undefined) {
      const isLowEnd = (typeof navigator !== 'undefined') && (
        (navigator.hardwareConcurrency && navigator.hardwareConcurrency <= 4) ||
        (navigator.deviceMemory && navigator.deviceMemory <= 4) ||
        /Android.*(Go|Lite)/i.test(navigator.userAgent)
      );
      settings().lowResourceMode = !!isLowEnd;
    }
    applyLowResourceMode(settings().lowResourceMode);
    S.themeMode = settings().themeMode === 'light' ? 'light' : 'dark';
    S.contentFilter = settings().contentFilter === 'offline' ? 'offline' : 'music';
    S.showRomanization = !!settings().lyricsRomanization;
    S.showTranslated = !!settings().lyricsTranslation;
    applyUiThemeMode(settings().legacyMode);
    applyThemeMode(S.themeMode, { save: false });
    refreshOfflineSummary().then(() => {
      if (S.view === 'home' || S.view === 'library') render();
    }).catch(() => {});
    if (settings().ambientColors !== false && (settings().accentHue == null || settings().accentHue === 0)) {
      settings().accentHue = 'auto';
    }
    const initHue = settings().accentHue !== 'auto' && settings().accentHue != null
      ? settings().accentHue : ACC_DEFAULT_HUE;
    setHue(initHue === 'auto' ? ACC_DEFAULT_HUE : initHue);

    if (window.api && window.api.on) {
      window.api.on('cmd:toggle', () => togglePlay());
      window.api.on('cmd:next', () => next());
      window.api.on('cmd:prev', () => prev());
      window.api.on('window:maximized-changed', (p) => {
        const b = $('#winMaxBtn');
        if (b) b.textContent = (p && p.maximized) ? '❐' : '□';
      });
      window.api.on('hud:state-changed', (p) => {
        S.hudOpen = !!(p && p.open);
        $('#btnHudToggle')?.classList.toggle('active', S.hudOpen);
        if (S.hudOpen) { syncHudOverlay(true); setTimeout(() => syncHudOverlay(true), 260); }
      });
      window.api.on('updates:available', (info) => {
        if (info && info.manual) {
          showUpdatePrompt(info);
        } else {
          console.log('[updater] update available in background:', info && info.version);
          updateSettingsUpdateCard();
        }
      });
      window.api.on('updates:progress', (info) => updateProgress(info));
      window.api.on('updates:downloaded', (info) => handleUpdateDownloaded(info));
      window.api.on('updates:deferred-for-playback', () => {
        toast('Update ready — restart deferred while music is playing');
      });
      window.api.on('updates:error', (info) => showUpdateError(info));
      window.api.on('updates:not-available', () => toast('You’re up to date'));
      window.api.on('auth:state-changed', (userPayload) => {
        if (userPayload) {
          S.user = userPayload.user;
          if (userPayload.sync) S.syncStatus = userPayload.sync;
          updateAuthButtonUi();
    if (settings().hudOverlayEnabled && window.api) {
      call('hud:toggle', { enable: true }).then(() => {
        S.hudOpen = true;
        $('#btnHudToggle')?.classList.toggle('active', true);
        setTimeout(() => syncHudOverlay(true), 250);
      }).catch(() => {});
    }
          if (S.view === 'settings') updateSettingsAccountUi();
        }
      });
      window.api.on('auth:sync-status', (syncPayload) => {
        if (syncPayload) {
          S.syncStatus = syncPayload;
          updateAuthButtonUi();
          if (S.view === 'settings') updateSettingsAccountUi();
        }
      });
      window.api.on('library:updated', (lib) => {
        if (lib) {
          S.store = lib;
          applyUiThemeMode(settings().legacyMode);
          if (S.view === 'settings') {
            syncSettingsFromStore();
          } else if (['liked', 'recent', 'localpl', 'stats'].includes(S.view)) {
            rerenderKeepScroll();
          }
          scheduleQueuePreCache();
          renderSidebarPlaylists();
          toast('Library synchronized with cloud');
        }
      });
      window.api.on('presence:status-changed', (status) => {
        if (status) {
          S.presenceStatus = status;
          if (S.view === 'settings' && typeof updateDiscordSettingsStatusUi === 'function') {
            updateDiscordSettingsStatusUi(status);
          }
        }
      });
      window.api.on('window:fullscreen-changed', (payload) => {
        syncFullscreenButtonUi(payload && payload.fullscreen);
      });
      window.api.on('window:mini-changed', (payload) => {
        const isMini = !!(payload && payload.mini);
        document.body.classList.toggle('mini-mode', isMini);
        $('#pb-mini')?.classList.toggle('on', isMini);
      });
      window.api.on('power:resume', () => {
        resumeAllAudioContexts();
        const t = curTrack();
        if (t && t.id) {
          call('ytm:invalidate-stream', { id: t.id }).catch(() => {});
        }
        if (S.playing && !S._userPaused && curAudio && curAudio.src && !curAudio.ended) {
          if (curAudio.error || curAudio.readyState < 2 || curAudio.paused) {
            if (typeof curAudio._recoverPlayback === 'function') {
              curAudio._recoverPlayback('System wake recovery');
            } else {
              curAudio.play().catch(() => {});
            }
          }
        }
      });
      call('window:getFullScreen').then(syncFullscreenButtonUi).catch(() => {});
    }
    if (typeof navigator !== 'undefined' && navigator.connection && typeof navigator.connection.addEventListener === 'function') {
      navigator.connection.addEventListener('change', () => {
        refreshNetworkQuality();
        updateNetworkUiStatus();
      });
    }
    window.addEventListener('online', () => {
      refreshNetworkQuality();
      updateNetworkUiStatus();
      scheduleQueuePreCache();
      const t = curTrack();
      if (t && t.id) {
        call('ytm:invalidate-stream', { id: t.id }).catch(() => {});
      }
      if (S.playing && !S._userPaused && curAudio && curAudio.src && !curAudio.ended) {
        if ((curAudio.error || curAudio.networkState === 3 || curAudio.readyState < 2) &&
            typeof curAudio._recoverPlayback === 'function') {
          curAudio._recoverPlayback('Network reconnect recovery');
        }
      }
    });
    window.addEventListener('offline', () => {
      refreshNetworkQuality();
      updateNetworkUiStatus();
    });

    try {
      const u = await call('auth:get-user');
      if (u) {
        S.user = u.user;
        S.syncStatus = u.sync || S.syncStatus;
      }
    } catch (e) {
      console.warn('[auth] user init error:', e);
    }
    call('presence:get-status').then((st) => {
      if (st) S.presenceStatus = st;
    }).catch(() => {});
    updateAuthButtonUi();

    const lq = S.store.lastQueue;
    if (lq && Array.isArray(lq.tracks) && lq.tracks.length) {
      S.queue = lq.tracks;
      S.order = S.queue.map((_, i) => i);
      S.oi = Math.max(0, Math.min(lq.index | 0, S.queue.length - 1));
      const t = S.queue[S.oi];
      if (t) {
        setNowPlaying(t, true);
        // Restore audio position without auto-playing (crash recovery)
        (async () => {
          try {
            if (t.localPath) {
              curAudio.src = 'file:///' + t.localPath.replace(/\\/g, '/');
            } else {
              const r = await call('ytm:stream', { id: t.id, title: t.title, artist: t.artist, duration: t.duration || 0, quality: getEffectiveQuality() });
              if (!r || !r.urls || !r.urls.length) return;
              curAudio.src = r.urls[0];
            }
            curAudio.addEventListener('loadedmetadata', function onMeta() {
              curAudio.removeEventListener('loadedmetadata', onMeta);
              try { curAudio.currentTime = Math.max(0, Number(lq.time) || 0); } catch {}
            }, { once: true });
          } catch { /* non-fatal */ }
        })();
      }
    }
    go('home', {}, { push: false });
    console.log('renderer:ready');
    clearTimeout(splashSafetyTimer);
    dismissBootSplash(() => {
      if (typeof window.checkV117Intro === 'function') {
        window.checkV117Intro();
      }
    });
  } catch (err) {
    console.error('Renderer boot error:', err);
    clearTimeout(splashSafetyTimer);
    dismissBootSplash();
  }
}

function applySidebarCollapsed(collapsed) {
  const sb = $('#sidebar');
  if (sb) sb.classList.toggle('collapsed', !!collapsed);
}

function toggleMobileMenu(force) {
  const sb = $('#sidebar');
  const bd = $('#sidebarBackdrop');
  if (!sb) return;
  const next = typeof force === 'boolean' ? force : !sb.classList.contains('mobile-open');
  sb.classList.toggle('mobile-open', next);
  if (bd) bd.classList.toggle('mobile-open', next);
}

function buildLyricsStyleOptionsHtml(selectedVal) {
  const legacy = typeof isLegacyMode === 'function' && isLegacyMode();
  const sel = (typeof getDisplayLyricsStyleValue === 'function')
    ? getDisplayLyricsStyleValue(selectedVal || 'random')
    : (selectedVal || 'random');
  const opt = (val, label) => `<option value="${val}"${sel === val ? ' selected' : ''}>${label}</option>`;
  const classicGroup = [
    '<optgroup label="Classic & Cosmic Styles">',
    opt('cinematic', '✨ Cinematic Story (My Music Cosmic Engine)'),
    opt('apple-music', '🎵 Apple Music Kinetic Blur'),
    opt('verci-visual', '✨ Verci Visual (Animated Emojis)'),
    opt('verci-chat', '💬 Verci iMessage Chat'),
    opt('verci-notifications', '📱 Verci iOS Notifications'),
    opt('verci-fisheye', '👁️ Verci 3D Fisheye Lens'),
    opt('verci-code', '💻 Verci Code Terminal'),
    opt('verci-constellation', '🌌 Verci Constellation Nodes'),
    opt('neon-pulse', '⚡ Neon Synthwave Pulse'),
    opt('vinyl-sleeve', '💿 Editorial Vinyl Liner'),
    opt('waveform-beat', '📊 Rhythmic Beat Bars'),
    opt('glass-focus', '🫧 Liquid Glass Spotlight'),
    opt('karaoke', '🎤 Classic Karaoke'),
    opt('minimal', '📄 Minimalist Clean'),
    '</optgroup>'
  ];
  if (legacy) {
    return [
      opt('random', '🔀 Auto-Randomize per Song'),
      ...classicGroup
    ].join('');
  }
  return [
    opt('random', '🔀 Auto-Randomize per Song'),
    '<optgroup label="Dynamic Lyrics Studio v5 — Multilingual">',
    opt('dynamic-stage', '🎬 Dynamic Stage v5 (Custom Studio)'),
    opt('stl-spatial-roulette', '🎲 Spatial Roulette (Studio v5)'),
    opt('stl-silk-vinyl', '🪡 Silk Thread & Vinyl (Studio v5)'),
    opt('stl-rainbow-party', '🌈 Rainbow Flow Party (Studio v5)'),
    opt('stl-sky-ring', '🛸 3D Sky Ring (Studio v5)'),
    opt('stl-apple-glass', '🫧 Apple Glass Karaoke (Studio v5)'),
    opt('stl-tiktok-stack', '🔥 TikTok Kinetic Stack (Studio v5)'),
    opt('stl-rainbow-per-line', '✨ Rainbow Per-Line (Studio v5)'),
    opt('stl-word-constellation', '🌌 Word Constellation (Studio v5)'),
    opt('stl-tokyo-neon', '🏮 Tokyo Neon Bloom (Studio v5)'),
    opt('stl-ghost-whisper', '👻 Ghost Whisper (Studio v5)'),
    opt('stl-bass-shake', '🔊 Bass Shake Hype (Studio v5)'),
    opt('stl-minimal-studio', '⬛ Minimalist Studio (Studio v5)'),
    '</optgroup>',
    '<optgroup label="Classic Studio Presets">',
    opt('stl-minecraft-hud', '🟩 Minecraft HUD'),
    opt('stl-kinetic-video', '🌊 Kinetic Lyric Video'),
    opt('stl-alternate-sides', '↔️ Alternate Sides'),
    opt('stl-typewriter-minimal', '⌨️ Typewriter Minimal'),
    opt('stl-pvp-words', '⚔️ PvP Words'),
    opt('stl-scatter-ring', '🌀 3D Scatter Ring'),
    opt('stl-kangetsu-beat', '⚡ Kangetsu Beat Edit'),
    opt('stl-cyber-terminal', '💻 Cyber Terminal'),
    '</optgroup>',
    ...classicGroup
  ].join('');
}

function buildShell() {
  const collapsed = !!settings().sidebarCollapsed;
  applySidebarCollapsed(collapsed);
  const titlebarEl = $('#titlebar');
  if (titlebarEl) {
    titlebarEl.innerHTML = `
      <div class="titlebar-left">
        <button id="tbBack" class="win-ctrl-btn nav-arrow-btn" data-action="history-back" title="Back">${icon('back')}</button>
        <button id="tbFwd" class="win-ctrl-btn nav-arrow-btn" data-action="history-fwd" title="Forward">${icon('fwd')}</button>
        <div class="titlebar-brand">
          <span class="titlebar-brand-dot"></span>
          <span>My Music</span>
        </div>
        <span id="titlebarCrumb" class="titlebar-crumb">Home</span>
      </div>
      <div class="titlebar-right">
        <button id="btnQuickSearch" class="titlebar-pill-btn" data-action="open-quick-search" title="Quick Search (Ctrl+K)">
          ${icon('search')}<span>Search</span><span class="titlebar-kbd">Ctrl+K</span>
        </button>
        <button id="btnHudToggle" class="titlebar-pill-btn ${S.hudOpen ? 'active' : ''}" data-action="toggle-hud" title="Toggle Floating Game HUD Overlay">
          ${icon('hud')}<span>Game HUD</span>
        </button>
        <button id="btnThemeToggle" class="titlebar-pill-btn" data-action="toggle-theme-mode" title="Switch Dark / Light Mode">
          ${S.themeMode === 'light' ? icon('moon') : icon('sun')}<span>${S.themeMode === 'light' ? 'Light' : 'Dark'}</span>
        </button>
        <button id="tbAuthBtn" class="topbar-auth-btn" data-action="open-auth-modal" title="Account &amp; Cloud Sync">
          <div id="tbAuthAvatar" class="topbar-auth-avatar">${icon('user')}</div>
          <span id="tbAuthName" class="topbar-auth-name">${esc((S.user && (S.user.name || S.user.email)) || 'Sign In')}</span>
          <span id="tbSyncDot" class="topbar-sync-dot idle" title="Cloud Sync Status"></span>
        </button>
        <div class="win-ctrl-group">
          <button id="winMinBtn" class="win-ctrl-btn" data-action="win-minimize" title="Minimize">─</button>
          <button id="winMaxBtn" class="win-ctrl-btn" data-action="win-maximize" title="Maximize">□</button>
          <button id="winCloseBtn" class="win-ctrl-btn close" data-action="win-close" title="Close">✕</button>
        </div>
      </div>`;
  }

  $('#sidebar').innerHTML = `
    <div class="brand">
      <div class="brand-left">
        <span class="logo">${icon('music')}</span>
        <span class="brand-name">My Music</span>
      </div>
      <button id="btnSidebarToggle" class="iconbtn sidebar-collapse-btn" data-action="toggle-sidebar" title="Collapse / Expand Sidebar">${icon('panelLeft')}</button>
    </div>
    <div id="contentFilterToggle" class="sidebar-filter-toggle" role="tablist" aria-label="Content Filter">
      <button type="button" class="sf-seg-btn ${S.contentFilter !== 'offline' ? 'active' : ''}" data-action="set-content-filter" data-filter="music">Music</button>
      <button type="button" class="sf-seg-btn ${S.contentFilter === 'offline' ? 'active' : ''}" data-action="set-content-filter" data-filter="offline">Offline</button>
    </div>
    <nav class="sidebar-main-nav">
      <button class="navbtn" data-nav="home" title="Home">${icon('home')}<span class="nav-label">Home</span></button>
      <button class="navbtn" data-nav="new" title="New &amp; Discovery">${icon('sparkles')}<span class="nav-label">New</span></button>
      <button class="navbtn" data-nav="lyrics" title="Lyrics Stage">${icon('lyrics')}<span class="nav-label">Lyrics</span></button>
      <button class="navbtn" data-nav="automix" title="Mstudio (8D Spatial, EQ &amp; AutoMix)">${icon('dj')}<span class="nav-label">Mstudio</span><span id="navDjBadge" class="nav-dj-badge hidden"></span></button>
      <button class="navbtn" data-nav="library" title="Library &amp; Offline">${icon('library')}<span class="nav-label">Library</span></button>
    </nav>
    <div class="pl-head">
      <span class="pl-head-label">Playlists</span>
      <div class="pl-head-actions" style="display:flex;align-items:center;gap:4px;">
        <button data-action="pl-import" title="Import playlist (Spotify, YouTube, CSV)">${icon('import')}</button>
        <button data-action="pl-create" title="New playlist">${icon('plus')}</button>
      </div>
    </div>
    <div id="plList"></div>
    <div class="sidebar-footer-utils">
      <button class="navbtn" data-nav="stats" title="Listening Stats">${icon('stats')}<span class="nav-label">Stats</span></button>
      <button class="navbtn" data-nav="settings" title="Settings">${icon('settings')}<span class="nav-label">Settings</span></button>
    </div>`;

  $('#btnBack').innerHTML = icon('back');
  $('#btnFwd').innerHTML = icon('fwd');

  $('#playerbar').innerHTML = `
    <canvas id="pb-liquid-canvas" class="pb-liquid-canvas"></canvas>
    <div class="pb-left">
      <div class="np-thumb-wrap">
        <div class="np-thumb-placeholder">${icon('music')}</div>
        <img id="np-thumb" alt="" decoding="async">
        <div id="np-mixing-badge" class="np-mixing-badge hidden" title="AutoMix: Blending into next track">
          <span class="mixing-dot"></span> MIXING
        </div>
      </div>
      <div class="np-meta">
        <div id="np-title" class="np-title">My Music</div>
        <div id="np-artist" class="np-artist">Search YouTube Music to start playing</div>
      </div>
      <button id="pb-fav" class="iconbtn" data-action="pb-fav" title="Like">${icon('heart')}</button>
    </div>
    <div class="pb-center">
      <div class="pb-ctrls">
        <button id="pb-shuffle" class="iconbtn" data-action="pb-shuffle" title="Shuffle">${icon('shuffle')}</button>
        <button id="pb-prev" class="iconbtn" data-action="pb-prev" title="Previous">${icon('prev')}</button>
        <button id="pb-play" data-action="pb-play" title="Play / Pause">${icon('play')}</button>
        <button id="pb-next" class="iconbtn" data-action="pb-next" title="Next">${icon('next')}</button>
        <button id="pb-repeat" class="iconbtn" data-action="pb-repeat" title="Repeat">${icon('repeat')}</button>
        <button id="pb-automix" class="iconbtn ${settings().automix ? 'on' : ''}" data-action="pb-automix" title="AutoMix (Apple Music Transitions)">${icon('automix')}</button>
        <button id="pb-radio" class="iconbtn" data-action="pb-radio" title="Autoplay / Radio">${icon('radio')}</button>
      </div>
      <div class="pb-seek">
        <span id="t-cur">0:00</span>
        <input id="seek" type="range" min="0" max="100" step="0.1" value="0">
        <span id="t-total">0:00</span>
      </div>
    </div>
    <div class="pb-right">
      <button id="pb-device" class="iconbtn" data-action="pb-device" title="Audio Output Device">${icon('headphones')}</button>
      <button id="pb-eq" class="iconbtn" data-action="pb-eq" title="Equalizer & DSP">${icon('eq')}</button>
      <button id="pb-viz" class="iconbtn" data-action="pb-viz" title="Visualizer">${icon('viz')}</button>
      <button id="pb-mini" class="iconbtn" data-action="pb-mini" title="Mini Mode (Floating Player)">${icon('mini')}</button>
      <button id="pb-queue" class="iconbtn" data-action="pb-queue" title="Queue">${icon('queue')}</button>
      <button id="pb-lyrics" class="iconbtn" data-action="pb-lyrics" title="Lyrics">${icon('lyrics')}</button>
      <button id="pb-vol" class="iconbtn" data-action="pb-mute" title="Mute">${icon('vol')}</button>
      <input id="vol" type="range" min="0" max="1" step="0.01" value="${audio.volume}">
    </div>`;

  $('#queuePanel').innerHTML = `
    <div class="panel-head">
      <span>Queue</span>
      <div style="display:flex;align-items:center;gap:6px;">
        <button id="q-automix-toggle" class="ghostbtn ${settings().automix ? 'on' : ''}" data-action="toggle-automix" title="Apple Music-style AutoMix transitions" style="padding:4px 10px;font-size:12px;display:flex;align-items:center;gap:5px;">
          ${icon('automix')} AutoMix
        </button>
        <button id="q-radio-toggle" class="ghostbtn ${settings().radio ? 'on' : ''}" data-action="toggle-radio" title="Autoplay similar songs when queue ends" style="padding:4px 10px;font-size:12px;display:flex;align-items:center;gap:5px;">
          ${icon('radio')} Autoplay
        </button>
        <button class="iconbtn" data-action="panel-close" data-panel="queuePanel">${icon('close')}</button>
      </div>
    </div>
    <div id="queueBody" class="panel-body"></div>`;
  $('#lyricsPanel').innerHTML = `
    <div class="panel-head">Lyrics<button class="iconbtn" data-action="panel-close" data-panel="lyricsPanel">${icon('close')}</button></div>
    <div id="lyricsBody" class="panel-body"></div>`;

  const npOverlay = $('#nowPlayingOverlay');
  if (npOverlay) {
    npOverlay.innerHTML = `
      <div class="fs-backdrop-gradient"></div>
      <canvas id="fsCanvas"></canvas>
      <div class="fs-container">
        <header class="fs-header">
          <div class="fs-header-left">
            <button id="fs-collapse" class="fs-circle-btn" title="Collapse (Esc)">
              ${icon('chevronDown')}
            </button>
            <div class="fs-context-info">
              <span class="fs-context-eyebrow">PLAYING FROM</span>
              <span id="fs-context-title" class="fs-context-title">Queue</span>
            </div>
          </div>
          
          <div class="fs-view-tabs">
            <button class="fs-tab-btn active" data-tab="stage">Now Playing</button>
            <button class="fs-tab-btn" data-tab="lyrics">Lyrics</button>
            <button class="fs-tab-btn" data-tab="queue">Up Next</button>
          </div>

          <div class="fs-header-right">
            <div class="fs-viz-picker">
              <span class="fs-viz-label">${icon('viz')}</span>
              <select id="fs-viz-select" class="fs-select" title="Background Visualizer">
                <option value="bokeh" ${settings().fsViz === 'bokeh' ? 'selected' : ''}>Petals &amp; Bokeh</option>
                <option value="stardust" ${settings().fsViz === 'stardust' ? 'selected' : ''}>Stardust &amp; Aurora</option>
                <option value="bubbles" ${settings().fsViz === 'bubbles' ? 'selected' : ''}>Floating Bubbles</option>
                <option value="waves" ${settings().fsViz === 'waves' ? 'selected' : ''}>Ambient Waves</option>
                <option value="off" ${settings().fsViz === 'off' ? 'selected' : ''}>Visualizer Off</option>
              </select>
            </div>
            <button id="fs-fullscreen-btn" class="fs-circle-btn" title="Toggle Fullscreen">
              ${icon('expand')}
            </button>
          </div>
        </header>

        <main class="fs-center-stage">
          <section id="fs-view-stage" class="fs-tab-view active">
            <div class="fs-stage-card">
              <div class="fs-artwork-wrap">
                <div class="fs-thumb-placeholder">${icon('music')}</div>
                <img id="fs-thumb" alt="Artwork" class="fs-artwork" decoding="async">
                <div id="fs-mixing-badge" class="np-mixing-badge hidden" title="AutoMix: Blending into next track">
                  <span class="mixing-dot"></span> MIXING
                </div>
              </div>
              <div class="fs-stage-meta">
                <div id="fs-title" class="fs-track-title">My Music</div>
                <div id="fs-artist" class="fs-track-artist">Select a song to start playing</div>
              </div>
              <div id="fs-lyrics-card" class="fs-lyrics-preview-card" title="Click to view full lyrics">
                <div class="fs-ly-preview-tag">${icon('lyrics')} LYRICS PREVIEW</div>
                <div id="fs-ly-preview-text" class="fs-ly-preview-text">No lyrics for this one yet</div>
              </div>
            </div>
          </section>

          <section id="fs-view-lyrics" class="fs-tab-view">
            <div class="fs-lyrics-container">
              <div class="fs-lyrics-actions">
                <div class="fs-lyrics-left-actions">
                  <div class="fs-lyrics-style-picker" title="Select lyrics presentation style">
                    <span class="fs-lyrics-style-label">${icon('lyrics')}</span>
                    <select id="fs-lyrics-style-select" class="fs-select" title="Lyrics Style">
                      ${buildLyricsStyleOptionsHtml(settings().lyricsStyle || 'random')}
                    </select>
                  </div>
                  <div id="fs-lyrics-quick-pills" class="fs-lyrics-quick-pills"></div>
                  <div id="fs-cinematic-mood-badge" class="fs-mood-badge hidden" title="Detected Emotional Tone">
                    <span class="mood-dot"></span> <span id="fs-mood-text">Dreaming</span>
                  </div>
                </div>

                <div class="fs-lyrics-right-actions">
                  <div id="fs-lyrics-offset-bar" class="ly-offset-bar fs-ly-offset">
                    <span class="ly-off-label">Offset:</span>
                    <button class="ly-off-btn fs-off-btn" data-dir="-1" title="-500ms">-0.5s</button>
                    <span id="fs-ly-off-val" class="ly-off-val">0ms</span>
                    <button class="ly-off-btn fs-off-btn" data-dir="1" title="+500ms">+0.5s</button>
                    <button id="fs-ly-off-reset" class="ly-off-reset" title="Reset offset">Reset</button>
                  </div>
                  <button id="fs-lyrics-trans-btn" class="ghostbtn ly-trans-btn" title="Translate lyrics to English">
                    ${icon('translate')} <span>Translate</span>
                  </button>
                  <button id="fs-lyrics-studio-btn" class="ghostbtn fs-studio-toggle-btn ${isLegacyMode() ? 'hidden' : ''}" title="Customize Dynamic Lyrics Studio v5 (Multilingual)">
                    ${icon('sparkles')} <span>Studio v5</span>
                  </button>
                </div>
              </div>

              <div class="fs-lyrics-workspace">
                <!-- My Music Cosmic Engine Cinematic Lyric Animation Canvas Stage -->
                <div id="fs-cinematic-stage" class="fs-cinematic-stage">
                  <canvas id="fs-cinematic-canvas"></canvas>
                  <div id="fs-cinematic-subtitles" class="fs-cinematic-subtitles">
                    <div id="fs-cine-prev" class="cine-sub-line cine-prev" title="Previous line"></div>
                    <div id="fs-cine-cur" class="cine-sub-line cine-cur" title="Current line">Listening to music…</div>
                    <div id="fs-cine-next" class="cine-sub-line cine-next" title="Next line"></div>
                  </div>
                </div>

                <!-- Scrollable Lyrics Container for Apple Music, Verci, Karaoke, and Minimal -->
                <div id="fs-lyrics-body" class="fs-lyrics-scroll-body hidden">
                  <div class="fs-lyrics-empty">No lyrics loaded</div>
                </div>

                <!-- Dynamic Lyrics Studio v5 Multilingual Stage -->
                <div id="fs-dynamic-stage" class="fs-dynamic-stage hidden" data-view="app" data-env="ambient">
                  <div id="fs-stl-ambient-orbs" class="stl-ambient-layer" aria-hidden="true">
                    <div class="stl-ambient-orb stl-orb-1"></div>
                    <div class="stl-ambient-orb stl-orb-2"></div>
                  </div>
                  <div class="stl-hud-horizon" aria-hidden="true">
                    <div class="stl-hud-stars"></div>
                    <svg class="stl-hud-hills" viewBox="0 0 1200 160" preserveAspectRatio="none">
                      <path fill="#15241d" d="M0,150 L0,82 L90,82 L90,62 L210,62 L210,95 L340,95 L340,50 L470,50 L470,80 L620,80 L620,104 L760,104 L760,60 L900,60 L900,88 L1040,88 L1040,55 L1140,55 L1140,82 L1200,82 L1200,150 Z"/>
                      <path fill="#0c1511" d="M0,150 L0,108 L140,108 L140,88 L290,88 L290,118 L470,118 L470,84 L640,84 L640,114 L820,114 L820,94 L980,94 L980,122 L1130,122 L1130,98 L1200,98 L1200,150 Z"/>
                    </svg>
                    <div class="stl-hud-crosshair"></div>
                    <div class="stl-hud-hotbar"><i></i><i></i><i></i><i></i><i></i><i></i><i></i></div>
                  </div>
                  <canvas id="fs-dynamic-fx-canvas"></canvas>

                  <div class="stl-stage-topbar">
                    <div class="stl-telemetry-group">
                      <div class="stl-telemetry-pill stl-script-pill" title="Live Detected Script &amp; Ligature-Safe Cluster Tokenizer">
                        <span id="fs-stl-script-badge">Latin (English)</span>
                      </div>
                      <div class="stl-telemetry-pill">
                        <span class="stl-telemetry-dot"></span>
                        <span id="fs-stl-telemetry-preset">Spatial Roulette</span>
                        <span class="stl-telemetry-sep">•</span>
                        <span id="fs-stl-telemetry-zone">Center</span>
                        <span class="stl-telemetry-sep">|</span>
                        <span id="fs-stl-telemetry-progress">0%</span>
                      </div>
                    </div>
                    <div class="stl-stage-quick-actions">
                      <button id="fs-stl-reroll-btn" type="button" class="stl-pill-btn" title="Reroll Spatial Zone &amp; Animation">🎲 Reroll</button>
                      <button id="fs-stl-timeline-btn" type="button" class="stl-pill-btn" title="Synced .LRC Timestamp Seeker">Timeline</button>
                      <button id="fs-stl-copy-quick-btn" type="button" class="stl-pill-btn" title="Copy STL5 Look Code">Copy STL5</button>
                    </div>
                  </div>

                  <div id="fs-stl-stage" class="stl-stage"
                       data-layout="random-spawn"
                       data-backdrop="none"
                       data-glow="soft"
                       data-outline="false"
                       data-font="sans"
                       data-colormode="accent">
                    <div id="fs-stl-prev-ghost" class="stl-prev-ghost" title="Click to jump to previous line"></div>
                    <div id="fs-stl-countdown" class="stl-countdown hidden">
                      <div class="stl-countdown-dots">
                        <span class="stl-countdown-dot"></span>
                        <span class="stl-countdown-dot"></span>
                        <span class="stl-countdown-dot"></span>
                      </div>
                      <span id="fs-stl-countdown-label" class="stl-countdown-label">Instrumental · 3.0s</span>
                    </div>
                    <div id="fs-stl-empty" class="stl-empty hidden">Loading lyrics…</div>
                    <div id="fs-stl-plain" class="stl-plain-scroll hidden"></div>
                  </div>

                  <div id="fs-stl-next-preview" class="stl-next-preview" title="Click to jump to next line"></div>

                  <div id="fs-stl-lrc-drawer" class="stl-lrc-drawer hidden">
                    <div class="stl-lrc-drawer-head">
                      <span>Synced Timestamp Timeline (Click any line to seek)</span>
                      <div class="stl-lrc-drawer-btns">
                        <button id="fs-stl-copy-lrc-btn" type="button" class="stl-mini-btn">Copy .LRC</button>
                        <button id="fs-stl-close-lrc-btn" type="button" class="stl-mini-btn">Close</button>
                      </div>
                    </div>
                    <div id="fs-stl-lrc-list" class="stl-lrc-list"></div>
                  </div>
                </div>

                <!-- Dynamic Lyrics Studio v5 4-Tab Customizer Drawer -->
                <aside id="fs-studio-drawer" class="fs-studio-drawer hidden" aria-label="Dynamic Lyrics Studio v5 Customizer">
                  <div class="stl-drawer-header">
                    <div class="stl-drawer-title">
                      <span class="stl-drawer-badge">v5 Multilingual</span>
                      <span>Dynamic Lyrics Studio</span>
                    </div>
                    <button id="fs-studio-close-btn" type="button" class="iconbtn" title="Close Studio">${icon('close')}</button>
                  </div>

                  <div class="stl-tabs-bar">
                    <button type="button" class="stl-tab-btn active" data-stl-tab="presets">Community</button>
                    <button type="button" class="stl-tab-btn" data-stl-tab="layout">Spatial</button>
                    <button type="button" class="stl-tab-btn" data-stl-tab="animation">Animation</button>
                    <button type="button" class="stl-tab-btn" data-stl-tab="style">Style &amp; FX</button>
                  </div>

                  <div class="stl-drawer-body">
                    <!-- TAB 1: COMMUNITY & PRESETS -->
                    <div id="stl-panel-presets" class="stl-tab-panel">
                      <div class="stl-card">
                        <div class="stl-card-head">
                          <span class="stl-label-caps">Shareable Look Code</span>
                          <span class="stl-mono-tag">STL5 / STL2</span>
                        </div>
                        <div class="stl-code-row">
                          <input id="stl-look-code-input" type="text" readonly class="stl-code-input" />
                          <button id="stl-btn-copy-code" type="button" class="stl-mini-btn">Copy</button>
                          <button id="stl-btn-toggle-import" type="button" class="stl-mini-btn">Import</button>
                        </div>
                        <div id="stl-import-box" class="stl-import-box hidden">
                          <textarea id="stl-import-textarea" rows="3" placeholder="Paste STL5:... or STL2:... code here"></textarea>
                          <div class="stl-import-actions">
                            <button id="stl-btn-cancel-import" type="button" class="stl-mini-btn">Cancel</button>
                            <button id="stl-btn-apply-import" type="button" class="stl-mini-btn stl-accent-btn">Apply Look</button>
                          </div>
                        </div>
                        <div class="stl-export-row">
                          <button id="stl-btn-export-ts" type="button" class="stl-mini-btn">Export TS + Indic</button>
                          <button id="stl-btn-reset-default" type="button" class="stl-mini-btn">Reset Default</button>
                        </div>
                      </div>

                      <div class="stl-section-block">
                        <div class="stl-card-head">
                          <span class="stl-label-caps">Featured v5 Presets</span>
                          <span class="stl-pill-tag">Indic-Safe</span>
                        </div>
                        <div id="stl-official-presets-grid" class="stl-preset-grid"></div>
                      </div>

                      <div class="stl-section-block">
                        <div class="stl-card-head">
                          <span class="stl-label-caps">Community Looks</span>
                          <span class="stl-pill-tag">8 Curated</span>
                        </div>
                        <div id="stl-community-presets-list" class="stl-community-list"></div>
                      </div>

                      <div class="stl-section-block">
                        <div class="stl-card-head">
                          <span class="stl-label-caps">Classic Studio Looks</span>
                          <span class="stl-pill-tag">v2 Legacy</span>
                        </div>
                        <div id="stl-legacy-presets-list" class="stl-preset-grid"></div>
                      </div>
                    </div>

                    <!-- TAB 2: SPATIAL ROULETTE & LAYOUT -->
                    <div id="stl-panel-layout" class="stl-tab-panel hidden">
                      <div class="stl-card">
                        <div class="stl-card-head">
                          <span class="stl-label-caps">Spatial Roulette &amp; Clusters</span>
                          <button id="stl-btn-reroll-now" type="button" class="stl-mini-btn stl-accent-btn" style="padding:3px 8px;font-size:10.5px;">🎲 Reroll</button>
                        </div>
                        <div class="stl-slider-wrap">
                          <div class="stl-slider-head"><span>Spawn Spread</span><span id="stl-val-spawn-spread" class="stl-mono-tag">62%</span></div>
                          <input id="stl-slider-spawn-spread" type="range" min="25" max="82" step="5" value="62" />
                        </div>
                        <div class="stl-section-block" style="gap:5px;">
                          <span class="stl-label-caps">Spawn Cluster Mode</span>
                          <div class="stl-seg-switch">
                            <button id="stl-btn-cluster-line" type="button" class="active">Whole Line</button>
                            <button id="stl-btn-cluster-word" type="button">Word Constellation</button>
                          </div>
                        </div>
                        <div class="stl-section-block" style="gap:5px;">
                          <span class="stl-label-caps">Entrance Roulette Pool (Ligature-Safe)</span>
                          <div id="stl-pool-entrances" class="stl-chip-pool"></div>
                        </div>
                        <div class="stl-section-block" style="gap:5px;">
                          <span class="stl-label-caps">Motion Roulette Pool</span>
                          <div id="stl-pool-motions" class="stl-chip-pool"></div>
                        </div>
                      </div>

                      <div class="stl-section-block">
                        <div class="stl-label-caps">Stage Layout (9 Modes)</div>
                        <div id="stl-layout-grid" class="stl-preset-grid"></div>
                      </div>

                      <div class="stl-section-block">
                        <div class="stl-label-caps">Stage View</div>
                        <div class="stl-backdrop-pills">
                          <button type="button" class="stl-backdrop-btn" data-stl-backdrop="app">App Glow</button>
                          <button type="button" class="stl-backdrop-btn" data-stl-backdrop="hud">Game HUD</button>
                          <button type="button" class="stl-backdrop-btn" data-stl-backdrop="clean">Clean</button>
                        </div>
                      </div>

                      <div class="stl-select-grid-2">
                        <label class="stl-field">
                          <span>Lighting Studio</span>
                          <select id="stl-ctrl-env">
                            <option value="ambient">Album Ambient</option>
                            <option value="aurora">Aurora Borealis</option>
                            <option value="sunset">Sunset Haze</option>
                            <option value="cyber">Midnight Cyber</option>
                            <option value="vinyl">Vinyl Lounge</option>
                            <option value="oled">Pure OLED Dark</option>
                          </select>
                        </label>
                        <label class="stl-field">
                          <span>Lyric Backdrop Pill</span>
                          <select id="stl-ctrl-lyric-backdrop">
                            <option value="none">None (Clean)</option>
                            <option value="glass">Frosted Glass</option>
                            <option value="dark-pill">Dark Pill</option>
                            <option value="neon-frame">Neon Frame</option>
                          </select>
                        </label>
                      </div>

                      <div class="stl-section-block">
                        <div class="stl-label-caps">Line Context &amp; Timing</div>
                        <button id="stl-toggle-prev-ghost" type="button" class="stl-toggle-row">
                          <span>Previous Line Ghost</span>
                          <span class="stl-status-pill">ON</span>
                        </button>
                        <button id="stl-toggle-next-preview" type="button" class="stl-toggle-row">
                          <span>Next Line Preview</span>
                          <span class="stl-status-pill">ON</span>
                        </button>
                        <button id="stl-toggle-countdown" type="button" class="stl-toggle-row">
                          <span>Countdown Dots (&gt;2.3s)</span>
                          <span class="stl-status-pill">ON</span>
                        </button>
                        <button id="stl-toggle-karaoke" type="button" class="stl-toggle-row">
                          <span>60fps Karaoke Fill</span>
                          <span class="stl-status-pill">ON</span>
                        </button>
                      </div>

                      <div class="stl-section-block">
                        <div class="stl-slider-wrap">
                          <div class="stl-slider-head"><span>Font Scale</span><span id="stl-val-font-scale" class="stl-mono-tag">1.00x</span></div>
                          <input id="stl-slider-font-scale" type="range" min="0.7" max="1.4" step="0.05" value="1" />
                        </div>
                        <div class="stl-slider-wrap">
                          <div class="stl-slider-head"><span>Fine Sync Trim</span><span id="stl-val-sync-offset" class="stl-mono-tag">0 ms</span></div>
                          <input id="stl-slider-sync-offset" type="range" min="-500" max="500" step="25" value="0" />
                        </div>
                      </div>
                    </div>

                    <!-- TAB 3: ANIMATION & CUBIC BEZIER -->
                    <div id="stl-panel-animation" class="stl-tab-panel hidden">
                      <div class="stl-select-grid-3">
                        <label class="stl-field">
                          <span>Entrance</span>
                          <select id="stl-ctrl-entrance">
                            <option value="roulette">Roulette (Random)</option>
                            <option value="pop">Pop</option>
                            <option value="rise">Rise</option>
                            <option value="wave">Wave (Cluster)</option>
                            <option value="typewriter">Typewriter</option>
                            <option value="zoom-blur">Zoom Blur</option>
                            <option value="silk-glide">Silk Glide</option>
                            <option value="wave-down">Wave Down</option>
                            <option value="drop">Drop</option>
                            <option value="zoom-flash">Zoom Flash</option>
                            <option value="fade">Fade</option>
                          </select>
                        </label>
                        <label class="stl-field">
                          <span>Motion</span>
                          <select id="stl-ctrl-motion">
                            <option value="roulette">Roulette (Random)</option>
                            <option value="none">None</option>
                            <option value="float">Float</option>
                            <option value="sway">Sway</option>
                            <option value="pulse">Pulse</option>
                            <option value="orbit">Orbit</option>
                            <option value="bass-shake">Bass Shake</option>
                            <option value="chromatic">Chromatic Split</option>
                          </select>
                        </label>
                        <label class="stl-field">
                          <span>Exit</span>
                          <select id="stl-ctrl-exit">
                            <option value="drift-up">Drift Up</option>
                            <option value="dissolve">Dissolve</option>
                            <option value="drop-out">Drop Out</option>
                            <option value="shrink">Shrink</option>
                          </select>
                        </label>
                      </div>

                      <div class="stl-card">
                        <div class="stl-card-head">
                          <span class="stl-field-label">Entrance Timing Curve</span>
                          <span id="stl-bezier-readout" class="stl-mono-tag">cubic-bezier(0.34, 1.56, 0.64, 1.00)</span>
                        </div>
                        <div class="stl-curve-presets">
                          <button type="button" data-curve="0,0,1,1" class="stl-curve-btn">Linear</button>
                          <button type="button" data-curve="0.22,1,0.36,1" class="stl-curve-btn">Smooth</button>
                          <button type="button" data-curve="0.55,0,1,0.45" class="stl-curve-btn">Speed Up</button>
                          <button type="button" data-curve="0.65,0,0.35,1" class="stl-curve-btn">Smooth Both</button>
                          <button type="button" data-curve="0.34,1.56,0.64,1" class="stl-curve-btn">Bounce</button>
                        </div>
                        <div class="stl-bezier-wrap">
                          <svg id="stl-bezier-svg" viewBox="-20 -55 240 280" class="stl-bezier-svg">
                            <g stroke="rgba(255,255,255,0.07)" stroke-width="1">
                              <line x1="0" y1="0" x2="200" y2="0" />
                              <line x1="0" y1="50" x2="200" y2="50" />
                              <line x1="0" y1="100" x2="200" y2="100" />
                              <line x1="0" y1="150" x2="200" y2="150" />
                              <line x1="0" y1="200" x2="200" y2="200" />
                              <line x1="0" y1="0" x2="0" y2="200" />
                              <line x1="50" y1="0" x2="50" y2="200" />
                              <line x1="100" y1="0" x2="100" y2="200" />
                              <line x1="150" y1="0" x2="150" y2="200" />
                              <line x1="200" y1="0" x2="200" y2="200" />
                            </g>
                            <rect x="0" y="0" width="200" height="200" fill="none" stroke="rgba(255,255,255,0.2)" stroke-dasharray="4 4" />
                            <line x1="0" y1="200" x2="200" y2="0" stroke="rgba(255,255,255,0.12)" stroke-width="1.5" />
                            <line id="stl-bezier-line-p1" x1="0" y1="200" x2="68" y2="-112" stroke="#38bdf8" stroke-width="1.75" />
                            <line id="stl-bezier-line-p2" x1="200" y1="0" x2="128" y2="0" stroke="#f472b6" stroke-width="1.75" />
                            <path id="stl-bezier-path" d="M 0 200 C 68 -112, 128 0, 200 0" fill="none" stroke="var(--stl-accent, #38bdf8)" stroke-width="3.5" stroke-linecap="round" />
                            <circle cx="0" cy="200" r="4.5" fill="#94a3b8" />
                            <circle cx="200" cy="0" r="4.5" fill="#94a3b8" />
                            <circle id="stl-bezier-handle-p1" cx="68" cy="-112" r="8.5" fill="#38bdf8" stroke="#0f172a" stroke-width="2.5" class="stl-bezier-handle" />
                            <circle id="stl-bezier-handle-p2" cx="128" cy="0" r="8.5" fill="#f472b6" stroke="#0f172a" stroke-width="2.5" class="stl-bezier-handle" />
                          </svg>
                        </div>
                        <div class="stl-slider-wrap">
                          <div class="stl-slider-head"><span>Entrance Duration</span><span id="stl-val-entrance-dur" class="stl-mono-tag">400 ms</span></div>
                          <input id="stl-slider-entrance-dur" type="range" min="150" max="800" step="10" value="400" />
                        </div>
                      </div>
                    </div>

                    <!-- TAB 4: STYLE & FX -->
                    <div id="stl-panel-style" class="stl-tab-panel hidden">
                      <div class="stl-select-grid-2">
                        <label class="stl-field">
                          <span>Colour Mode</span>
                          <select id="stl-ctrl-color-mode">
                            <option value="accent">Album Accent</option>
                            <option value="rainbow-flow">Rainbow Flow</option>
                            <option value="rainbow-line">Rainbow Per-Line</option>
                            <option value="two-tone">Two-Tone Gradient</option>
                            <option value="rgb-cycle">Dynamic RGB Cycle</option>
                          </select>
                        </label>
                        <label class="stl-field">
                          <span>Font Family</span>
                          <select id="stl-ctrl-font-family">
                            <option value="sans">Modern Sans (Indic-Safe)</option>
                            <option value="pixel">Retro Pixel</option>
                            <option value="serif">Editorial Serif</option>
                            <option value="mono">Monospace Code</option>
                            <option value="script">Handwritten Script</option>
                          </select>
                        </label>
                      </div>

                      <div class="stl-card">
                        <div class="stl-card-head">
                          <span class="stl-field-label">Accent Color</span>
                          <span id="stl-accent-hex-label" class="stl-mono-tag">AUTO</span>
                        </div>
                        <div class="stl-swatch-row">
                          <button type="button" data-stl-color="auto" class="stl-swatch-btn stl-swatch-auto" title="Match Album Art">Auto</button>
                          <button type="button" data-stl-color="#38bdf8" class="stl-swatch-btn" style="background:#38bdf8;" title="#38BDF8"></button>
                          <button type="button" data-stl-color="#c084fc" class="stl-swatch-btn" style="background:#c084fc;" title="#C084FC"></button>
                          <button type="button" data-stl-color="#fb7185" class="stl-swatch-btn" style="background:#fb7185;" title="#FB7185"></button>
                          <button type="button" data-stl-color="#34d399" class="stl-swatch-btn" style="background:#34d399;" title="#34D399"></button>
                          <button type="button" data-stl-color="#fbbf24" class="stl-swatch-btn" style="background:#fbbf24;" title="#FBBF24"></button>
                          <button type="button" data-stl-color="#ffffff" class="stl-swatch-btn" style="background:#ffffff;" title="#FFFFFF"></button>
                          <label class="stl-custom-picker">
                            <span>Custom</span>
                            <input id="stl-custom-color-picker" type="color" value="#38bdf8" />
                          </label>
                        </div>
                      </div>

                      <div class="stl-select-grid-2">
                        <div class="stl-toggle-row" style="opacity:0.78;cursor:default;">
                          <span>Outline-Free Glow</span>
                          <span class="stl-status-pill">ON</span>
                        </div>
                        <label class="stl-field stl-inline-select">
                          <span>Glow</span>
                          <select id="stl-ctrl-glow">
                            <option value="none">None</option>
                            <option value="soft" selected>Soft</option>
                            <option value="strong">Strong</option>
                          </select>
                        </label>
                      </div>

                      <div class="stl-section-block">
                        <div class="stl-label-caps">Reactive Canvas FX</div>
                        <button id="stl-toggle-notes-sparkles" type="button" class="stl-toggle-row">
                          <span>Notes &amp; Sparkles</span>
                          <span class="stl-status-pill">ON</span>
                        </button>
                        <button id="stl-toggle-beat-shockwave" type="button" class="stl-toggle-row">
                          <span>Beat Shockwave Rings</span>
                          <span class="stl-status-pill">ON</span>
                        </button>
                        <button id="stl-toggle-spectrum-bars" type="button" class="stl-toggle-row">
                          <span>Bottom Spectrum Bars</span>
                          <span class="stl-status-pill">ON</span>
                        </button>
                        <button id="stl-toggle-party-mode" type="button" class="stl-toggle-row">
                          <span>Party Mode (Dense Notes ♪ ♫)</span>
                          <span class="stl-status-pill">OFF</span>
                        </button>
                        <div class="stl-slider-wrap">
                          <div class="stl-slider-head"><span>Sparkle Density</span><span id="stl-val-sparkle-amount" class="stl-mono-tag">35%</span></div>
                          <input id="stl-slider-sparkle-amount" type="range" min="0" max="100" step="5" value="35" />
                        </div>
                      </div>
                    </div>
                  </div>
                </aside>
              </div>
            </div>
          </section>

          <section id="fs-view-queue" class="fs-tab-view">
            <div class="fs-queue-container">
              <div class="fs-queue-header">
                <h3>Upcoming Tracks</h3>
                <div class="fs-queue-actions">
                  <button id="fs-q-shuffle" class="ghostbtn" title="Shuffle remaining queue">${icon('shuffle')} Shuffle</button>
                </div>
              </div>
              <div id="fs-queue-body" class="fs-queue-scroll-body"></div>
            </div>
          </section>
        </main>

        <footer class="fs-transport">
          <div class="fs-seek-container">
            <span id="fs-t-cur" class="fs-time-cur">0:00</span>
            <input id="fs-seek" class="fs-seek-slider" type="range" min="0" max="100" step="0.1" value="0">
            <span id="fs-t-total" class="fs-time-total">0:00</span>
          </div>

          <div class="fs-controls-container">
            <div class="fs-ctrls-left">
              <button id="fs-fav" class="fs-icon-btn" title="Favorite">${icon('heart')}</button>
            </div>

            <div class="fs-ctrls-center">
              <button id="fs-shuffle" class="fs-icon-btn" title="Shuffle">${icon('shuffle')}</button>
              <button id="fs-prev" class="fs-icon-btn fs-skip-btn" title="Previous">${icon('prev')}</button>
              <button id="fs-play" class="fs-hero-play-btn" title="Play / Pause">${icon('play')}</button>
              <button id="fs-next" class="fs-icon-btn fs-skip-btn" title="Next">${icon('next')}</button>
              <button id="fs-repeat" class="fs-icon-btn" title="Repeat">${icon('repeat')}</button>
            </div>

            <div class="fs-ctrls-right">
              <button id="fs-automix" class="fs-icon-btn ${settings().automix ? 'on' : ''}" title="AutoMix (Apple Music Transitions)">
                ${icon('automix')}
              </button>
              <div class="fs-vol-group">
                <button id="fs-vol-btn" class="fs-icon-btn" title="Mute">${icon('vol')}</button>
                <input id="fs-vol" class="fs-vol-slider" type="range" min="0" max="1" step="0.01" value="${audio.volume}">
              </div>
            </div>
          </div>
        </footer>
      </div>
    `;
    fsVizInit();
    bindNowPlayingOverlayEvents();
  }

  updateVolFill();
  renderSidebarPlaylists();
  updatePlayBtn();
  updateShuffleRepeatBtns();
  updateFavBtn();
}

function renderSidebarPlaylists() {
  $('#plList').innerHTML = S.store.playlists.map(pl =>
    `<button class="plbtn ${S.view === 'localpl' && S.params.id === pl.id ? 'on' : ''}" data-action="local-pl" data-id="${esc(pl.id)}" title="${esc(pl.name)}">${icon('music')}<span class="pl-label">${esc(pl.name)}</span></button>`
  ).join('') || '<div class="q-empty" style="padding:4px 12px">No playlists yet</div>';
}

// ---------- persistence ----------
const mutate = async (payload) => { S.store = await call('library:mutate', payload); return S.store; };
const saveSettings = debounce(() => { mutate({ type: 'settings.set', patch: { volume: audio.volume, repeat: settings().repeat, shuffle: settings().shuffle, viz: settings().viz, radio: settings().radio } }); }, 400);
const saveLastQueue = debounce(() => {
  if (!audio.src) return;
  mutate({ type: 'lastQueue.set', data: { tracks: S.queue, index: S.order[S.oi] ?? 0, time: audio.currentTime || 0 } });
}, 800);

// ---------- router ----------
const VIEWS = {
  home: () => renderHome(),
  browse: () => renderBrowseView(),
  new: (tok) => renderNewView(tok),
  lyrics: () => renderLyricsTabView(),
  automix: () => renderAutoMixTabView(),
  library: (tok) => renderLibraryTabView(tok),
  search: () => renderSearch(),
  album: () => renderAlbum(),
  artist: () => renderArtist(),
  ytplaylist: () => renderYtPlaylist(),
  localpl: () => renderLocalPl(),
  liked: () => renderLiked(),
  recent: () => renderRecent(),
  downloads: (tok) => renderDownloads(tok),
  stats: (tok) => renderStats(tok),
  settings: (tok) => renderSettings(tok)
};

function go(view, params = {}, opts = {}) {
  if (opts.push !== false && S.view) {
    S.back.push({ view: S.view, params: S.params });
    if (S.back.length > 50) S.back.shift();
    S.fwd = [];
  }
  S.view = view;
  S.params = params;
  render();
  updateNavActive();
  $('#btnBack').disabled = !S.back.length;
  $('#btnFwd').disabled = !S.fwd.length;
}

function navBack() {
  const h = S.back.pop();
  if (!h) return;
  S.fwd.push({ view: S.view, params: S.params });
  S.view = h.view; S.params = h.params;
  if (S.view === 'search' && S.params.q != null) {
    S.search.q = S.params.q;
    const input = $('#searchInput');
    if (input && document.activeElement !== input) input.value = S.params.q;
  }
  render(); updateNavActive();
}
function navFwd() {
  const h = S.fwd.pop();
  if (!h) return;
  S.back.push({ view: S.view, params: S.params });
  S.view = h.view; S.params = h.params;
  if (S.view === 'search' && S.params.q != null) {
    S.search.q = S.params.q;
    const input = $('#searchInput');
    if (input && document.activeElement !== input) input.value = S.params.q;
  }
  render(); updateNavActive();
}

const VIEW_LABELS = {
  home: 'Home',
  browse: 'Discover',
  new: 'New',
  lyrics: 'Lyrics',
  automix: 'Mstudio',
  library: 'Library',
  search: 'Search',
  album: 'Album',
  artist: 'Artist',
  ytplaylist: 'Playlist',
  localpl: 'My Playlist',
  liked: 'Liked Songs',
  recent: 'Recently Played',
  downloads: 'Downloads',
  stats: 'Listening Stats',
  settings: 'Settings'
};

function updateNavActive() {
  $$('#sidebar .navbtn').forEach(b => b.classList.toggle('on', !!b.dataset.nav && (b.dataset.nav === S.view || (S.view === 'localpl' && b.dataset.nav === 'search'))));
  renderSidebarPlaylists();
  const bc = $('#topbarBreadcrumb');
  const label = (S.view === 'search' && S.params && S.params.q) ? `Search • ${S.params.q}` : (VIEW_LABELS[S.view] || 'Home');
  if (bc) bc.textContent = label;
  const tbCrumb = $('#titlebarCrumb');
  if (tbCrumb) tbCrumb.textContent = label;
  if (S.view !== 'lyrics' && S.theaterMode) toggleTheaterMode(false);
  if (S.view !== 'home' && S.homeCarouselTimer) {
    clearInterval(S.homeCarouselTimer);
    S.homeCarouselTimer = null;
  }
  if (S.view !== 'automix') {
    const dj = window.liveDjStudioInstance || liveDjStudioInstance;
    if (dj && (!$('#eqModal') || $('#eqModal').classList.contains('hidden'))) dj.detachRadarCanvas();
    if (S.mstudioVuRaf) {
      cancelAnimationFrame(S.mstudioVuRaf);
      S.mstudioVuRaf = 0;
    }
  }
  toggleMobileMenu(false);
}

function render() {
  closeMenu();
  $('#sugg').classList.remove('open');
  S.lists = {};
  const tok = ++S.viewTok;
  (VIEWS[S.view] || VIEWS.home)(tok);
}

const content = $('#content');
function set(html, opts = {}) {
  content.innerHTML = html;
  if (!opts || opts.keepScroll !== true) content.scrollTop = 0;
  content.classList.remove('view-enter');
  if (!opts || opts.animate !== false) {
    requestAnimationFrame(() => {
      if (content) content.classList.add('view-enter');
    });
  }
}

function rerenderKeepScroll() {
  const st = content.scrollTop;
  const tok = ++S.viewTok;
  if (S.view === 'settings') {
    renderSettings(tok, { keepScroll: true, animate: false });
  } else {
    (VIEWS[S.view] || VIEWS.home)(tok);
  }
  content.scrollTop = st;
}

function updateNavActiveGuard() { /* nav highlight refresh is cheap; done in updateNavActive */ }

// ---------- shared render pieces ----------
function trackCard(t, listKey, i, opts = {}) {
  const liked = isFav(t);
  const cur = curTrack();
  const playing = cur && cur.id === t.id && (audio.src || S.playing);
  const imgUrl = upgradeThumbUrl(t.thumb || (t.id && /^[A-Za-z0-9_-]{11}$/.test(t.id) ? `https://i.ytimg.com/vi/${t.id}/maxresdefault.jpg` : ''), true);
  const subParts = [];
  if (t.artist) {
    subParts.push(t.artistId ? `<a data-action="artist" data-id="${esc(t.artistId)}">${esc(t.artist)}</a>` : esc(t.artist));
  }
  if (t.album) {
    subParts.push(t.albumId ? `<a data-action="album" data-id="${esc(t.albumId)}">${esc(t.album)}</a>` : esc(t.album));
  }
  const badge = opts.badge != null ? opts.badge : `${i + 1}`;
  const offlinePill = opts.isDownloads ? `<span class="dl-tag">Offline</span>` : '';
  const extraRightBtn = opts.isDownloads
    ? `<button class="iconbtn" data-action="dl-reveal" data-idx="${i}" title="Show in File Explorer">${icon('folder')}</button>`
    : `<button class="rheart ${liked ? 'liked' : ''}" data-action="row-fav" title="Like">${icon('heart', liked ? 'filled' : '')}</button>`;
  return `<div class="tcard ${playing ? 'playing' : ''}" data-list="${esc(listKey)}" data-idx="${i}" data-tid="${esc(t.id)}">
    <div class="tcard-thumb">
      <img class="rthumb" src="${esc(imgUrl)}" alt="" loading="lazy" decoding="async">
      <div class="tcard-badge">${esc(badge)}</div>
      <div class="tcard-actions-top ${liked ? 'has-liked' : ''}">
        ${extraRightBtn}
        <button class="rmenu" data-action="row-menu" title="More">${icon('dots')}</button>
      </div>
      ${t.duration ? `<div class="tcard-dur">${fmtDur(t.duration)}</div>` : ''}
      <button class="tcard-play" data-action="row-play" title="Play">${icon('play')}</button>
    </div>
    <div class="tcard-body">
      <div class="rtitle">${esc(t.title)}${offlinePill}</div>
      <div class="rartist">${subParts.join(' · ') || 'Unknown Artist'}</div>
      ${opts.metaLine ? `<div class="tcard-sub">${esc(opts.metaLine)}</div>` : ''}
    </div>
  </div>`;
}

const rowsBlock = (tracks, listKey, opts = {}) => `<div class="track-grid">${tracks.map((t, i) => trackCard(t, listKey, i, opts)).join('')}</div>`;

function card(item, action, round = false) {
  const label = item.title || item.name || '';
  const sub = item.artist || item.owner || item.subscribers || '';
  const imgUrl = upgradeThumbUrl(item.thumb || '', true);
  return `<button class="card ${round ? 'round' : ''}" data-action="${action}" data-id="${esc(item.id)}">
    <div class="card-thumb"><img src="${esc(imgUrl)}" alt="" loading="lazy" decoding="async"></div>
    <div class="card-title">${esc(label)}</div>
    <div class="card-sub">${esc(sub)}</div>
  </button>`;
}

const cardsBlock = (items, action, round = false) => `<div class="grid">${items.map(it => card(it, action, round)).join('')}</div>`;

function ctxHeader({ type, title, meta, thumb, round = false, listKey, extraActions = '' }) {
  const hdThumb = thumb ? upgradeThumbUrl(thumb, true) : '';
  return `<div class="ctx-head">
    ${hdThumb ? `<img class="ctximg ${round ? 'round' : ''}" src="${esc(hdThumb)}" alt="" loading="lazy" decoding="async">` : ''}
    <div class="ctx-info">
      <div class="ctx-type">${esc(type)}</div>
      <div class="ctx-title">${esc(title)}</div>
      <div class="ctx-meta">${meta}</div>
      <div class="ctx-actions">
        ${listKey ? `<button class="playbig" data-action="ctx-play" data-list="${esc(listKey)}" title="Play all">${icon('play')}</button>` : ''}
        ${extraActions}
      </div>
    </div>
  </div>`;
}

// ---------- views ----------
const HOME_MOODS = [
  { id: 'all', label: 'All' },
  { id: 'relax', label: 'Relax' },
  { id: 'energize', label: 'Energize' },
  { id: 'feelgood', label: 'Feel Good' },
  { id: 'focus', label: 'Focus' },
  { id: 'workout', label: 'Workout' },
  { id: 'party', label: 'Party' },
  { id: 'commute', label: 'Commute' },
  { id: 'sad', label: 'Sad' },
  { id: 'romance', label: 'Romance' },
  { id: 'sleep', label: 'Sleep' }
];

const FALLBACK_MOOD_TILES = [
  'Chill', 'Energize', 'Focus', 'Workout', 'Party', 'Feel good',
  'Pop', 'Hip-Hop', 'Indie', 'Rock', 'R&B & Soul', 'Electronic',
  'Acoustic', 'Late Night', 'Sleep', 'Throwbacks'
].map(title => ({ id: 'mood:' + title.toLowerCase().replace(/[^a-z0-9]+/g, '-'), title, endpoint: null }));

const MOOD_TILE_COLORS = [
  '#a855f7', '#38bdf8', '#10b981', '#f59e0b', '#ec4899',
  '#6366f1', '#14b8a6', '#f97316', '#ef4444', '#8b5cf6'
];

const HOME_CACHE_KEY = 'mymusic_home_cache_v2';

function readHomeCache() {
  try {
    const raw = localStorage.getItem(HOME_CACHE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (parsed && typeof parsed === 'object' && Array.isArray(parsed.shelves)) {
      return parsed;
    }
  } catch {}
  return null;
}

function writeHomeCache(bundle) {
  try {
    if (!bundle || !Array.isArray(bundle.shelves) || !bundle.shelves.length) return;
    localStorage.setItem(HOME_CACHE_KEY, JSON.stringify({
      chips: bundle.chips || [],
      shelves: bundle.shelves.slice(0, 14),
      moodTiles: (bundle.moodTiles || []).slice(0, 48),
      savedAt: Date.now()
    }));
  } catch {}
}

function shuffleArrayCopy(arr) {
  const copy = Array.isArray(arr) ? arr.slice() : [];
  for (let i = copy.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  return copy;
}

function moodTileColor(title) {
  const s = String(title || 'mood');
  let hash = 0;
  for (let i = 0; i < s.length; i++) hash = ((hash * 31) + s.charCodeAt(i)) >>> 0;
  return MOOD_TILE_COLORS[hash % MOOD_TILE_COLORS.length];
}

function resetHomeInfiniteState(mood) {
  if (S.homeInfinite && S.homeInfinite.observer) {
    try { S.homeInfinite.observer.disconnect(); } catch {}
  }
  S.homeInfinite = {
    mood: mood || (S.homeInfinite && S.homeInfinite.mood) || 'all',
    page: 0,
    loadingMore: false,
    ytmExhausted: false,
    shelfIdx: 0,
    seenIds: new Set(),
    seenTitles: new Set(),
    observer: null
  };
}

function getTasteSeeds() {
  const stats = (S.store && S.store.playStats) || {};
  const topTracks = Object.entries(stats.tracks || {})
    .sort((a, b) => (b[1].plays || 0) - (a[1].plays || 0))
    .slice(0, 6)
    .map(([id, t]) => ({ id, title: t.title, artist: t.artist }));
  const topArtists = Object.entries(stats.artists || {})
    .sort((a, b) => (b[1].plays || 0) - (a[1].plays || 0))
    .slice(0, 8)
    .map(([name]) => name);
  const favSeeds = (S.store.favorites || []).slice(0, 6).map(t => ({ id: t.id, title: t.title, artist: t.artist }));
  const recSeeds = (S.store.recent || []).slice(0, 6).map(t => ({ id: t.id, title: t.title, artist: t.artist }));
  const seen = new Set();
  const seeds = [];
  for (const t of [...topTracks, ...favSeeds, ...recSeeds]) {
    if (t && t.id && !seen.has(t.id)) {
      seen.add(t.id);
      seeds.push(t);
    }
  }
  return { seeds, artists: topArtists };
}

function renderHomeSkeletonBlock(kind) {
  if (kind === 'speed_dial') {
    return `<div class="home-skel-sd">${Array.from({ length: 10 }, () => '<div class="skel-sd-tile"></div>').join('')}</div>`;
  }
  if (kind === 'quick_picks') {
    return `<div class="home-skel-qp">${[0, 1, 2].map(() => `<div class="home-skel-qp-col">${[0, 1, 2, 3].map(() => '<div class="skel-qp-row"></div>').join('')}</div>`).join('')}</div>`;
  }
  if (kind === 'carousel') {
    return `<div class="home-skel-carousel">${[0, 1, 2, 3, 4].map(() => '<div class="skel-card"></div>').join('')}</div>`;
  }
  return `<div class="home-skeleton">${[0, 1, 2].map(() => '<div class="skel-row"></div>').join('')}</div>`;
}

function renderQuickPicksBlock(songs, listKey, title = 'Quick picks', strapline = '') {
  if (!songs || !songs.length) return '';
  const capped = songs.slice(0, 24);
  S.lists[listKey] = capped;
  const cols = [];
  for (let i = 0; i < capped.length; i += 4) {
    cols.push({ start: i, items: capped.slice(i, i + 4) });
  }
  const activeId = curTrack()?.id || '';
  const subTag = strapline || (S.contentFilter === 'offline' ? 'MUSIC/MY MUSIC' : 'START RADIO FROM A SONG');
  return `
    <section class="home-shelf-section" data-shelf-id="quick_picks">
      <div class="sechead">
        <div>
          ${subTag ? `<div class="sechead-strapline">${esc(subTag)}</div>` : ''}
          <h2>${esc(title)}</h2>
        </div>
        <div class="sechead-actions">
          <button type="button" class="seeall" data-action="home-play-all" data-list="${esc(listKey)}">Play all</button>
        </div>
      </div>
      <div class="qp-cols-scroller">
        ${cols.map(col => `
          <div class="qp-col">
            ${col.items.map((t, offset) => {
              const i = col.start + offset;
              const liked = isFav(t);
              const offline = isTrackOffline(t);
              const playing = activeId && activeId === t.id;
              const imgUrl = upgradeThumbUrl(t.thumb || (t.id && /^[A-Za-z0-9_-]{11}$/.test(t.id) ? `https://i.ytimg.com/vi/${t.id}/maxresdefault.jpg` : ''), false);
              return `
                <div class="qp-col-row tcard ${playing ? 'playing' : ''}" data-list="${esc(listKey)}" data-idx="${i}" data-tid="${esc(t.id)}">
                  <div class="qp-thumb-wrap" data-action="row-play">
                    ${imgUrl ? `<img src="${esc(imgUrl)}" alt="" loading="lazy" decoding="async">` : `<div class="qp-thumb-fallback">${icon('music')}</div>`}
                    <div class="qp-play-overlay">${icon(playing ? 'pause' : 'play')}</div>
                  </div>
                  <div class="qp-meta" data-action="row-play">
                    <div class="qp-title">${esc(t.title)}</div>
                    <div class="qp-sub">${esc(t.artist || 'Unknown')}${t.duration ? ' · ' + fmtDur(t.duration) : ''}</div>
                  </div>
                  ${offline ? '<span class="qp-offline-pill" title="Available offline in Music/My Music">OFFLINE</span>' : ''}
                  <button type="button" class="iconbtn rheart ${liked ? 'liked' : ''}" data-action="row-fav" title="Like">${icon('heart', liked ? 'filled' : '')}</button>
                  <button type="button" class="iconbtn qp-menu" data-action="row-menu" title="More">${icon('dots')}</button>
                </div>`;
            }).join('')}
          </div>`).join('')}
      </div>
    </section>`;
}

function renderDiscoveryCardHtml(item, listKey, trackIdx = 0) {
  if (!item || !item.id) return '';
  const shape = item.cardShape || (item.type === 'artist' ? 'round' : (item.type === 'video' ? 'wide' : 'square'));
  const imgUrl = upgradeThumbUrl(item.thumb || '', shape === 'wide');
  const title = item.title || item.name || 'Untitled';
  const sub = item.subtitle || item.artist || item.owner || item.subscribers || (item.type === 'artist' ? 'Artist' : '');
  const offline = (item.type === 'song' || item.type === 'video') && isTrackOffline(item);
  const playing = !!(curTrack()?.id && curTrack().id === item.id);

  if (item.type === 'song' || item.type === 'video') {
    return `
      <div class="hc-card tcard is-${shape} ${playing ? 'playing' : ''}" data-action="row-play" data-list="${esc(listKey)}" data-idx="${trackIdx}" data-tid="${esc(item.id)}" role="button" tabindex="0">
        <div class="hc-thumb-wrap">
          ${imgUrl ? `<img src="${esc(imgUrl)}" alt="" loading="lazy" decoding="async">` : `<div class="hc-thumb-empty">${icon('music')}</div>`}
          <span class="hc-play-badge">${icon(playing ? 'pause' : 'play')}</span>
          ${offline ? '<span class="hc-offline-badge">OFFLINE</span>' : ''}
          ${item.duration ? `<span class="hc-dur-badge">${fmtDur(item.duration)}</span>` : ''}
        </div>
        <div class="hc-title">${esc(title)}</div>
        <div class="hc-sub">${esc(sub || (item.type === 'video' ? 'Music video' : 'Song'))}</div>
      </div>`;
  }

  const action = item.offlineGroup
    ? (item.type === 'artist' ? 'offline-artist' : 'offline-album')
    : (item.type === 'artist' ? 'artist' : (item.type === 'playlist' ? 'ytplaylist' : 'album'));
  const canQuickPlay = item.type === 'album' || item.type === 'playlist';
  return `
    <button type="button" class="hc-card is-${shape}" data-action="${action}" data-id="${esc(item.id)}" data-label="${esc(title)}">
      <div class="hc-thumb-wrap">
        ${imgUrl
          ? `<img src="${esc(imgUrl)}" alt="" loading="lazy" decoding="async">`
          : `<div class="hc-thumb-empty">${item.type === 'artist' ? esc(title.slice(0, 1).toUpperCase()) : icon('music')}</div>`}
        ${canQuickPlay ? `<span class="hc-play-badge" role="button" tabindex="0" data-action="card-play" data-kind="${esc(item.type)}" data-id="${esc(item.id)}" data-label="${esc(title)}" title="Play ${esc(title)}">${icon('play')}</span>` : ''}
      </div>
      <div class="hc-title">${esc(title)}</div>
      <div class="hc-sub">${esc(sub)}</div>
    </button>`;
}

function renderShelfHtml(sh, shelfIdx, seenIds, seenTitles) {
  if (!sh) return '';
  const rawTitle = (sh.title || 'For you').trim();
  const titleKey = rawTitle.toLowerCase();
  const hiddenSet = new Set(S.store?.settings?.homeHiddenIds || []);

  const rawTracks = [...(sh.songs || []), ...(sh.videos || [])].filter(t => t && t.id && !hiddenSet.has(t.id) && (!seenIds || !seenIds.has(t.id)));
  const cards = [
    ...(sh.videos || []),
    ...(sh.albums || []),
    ...(sh.playlists || []),
    ...(sh.artists || [])
  ].filter(c => c && c.id && !hiddenSet.has(c.id));

  if (!rawTracks.length && !cards.length) return '';
  if (seenTitles && seenTitles.has(titleKey) && !cards.length && rawTracks.length < 3) return '';
  if (seenTitles) seenTitles.add(titleKey);

  const key = 'home-feed-' + shelfIdx;
  const playableTracks = rawTracks.length ? rawTracks : [];
  if (playableTracks.length) {
    S.lists[key] = playableTracks.slice(0, 24);
  }
  if (seenIds && !cards.length) {
    playableTracks.forEach(t => seenIds.add(t.id));
  }

  const shelfId = sh.id || ('shelf:' + titleKey.replace(/[^a-z0-9]+/g, '-'));
  const moreKey = 'more-' + shelfIdx;
  S.homeMoreMap[moreKey] = {
    title: rawTitle,
    endpoint: sh.moreEndpoint || null,
    shelf: sh
  };
  const showMoreChevron = !!(sh.moreEndpoint || cards.length > 5 || playableTracks.length > 6);

  // If shelf is predominantly non-video songs with no collection cards, render horizontal cards or Quick Picks
  let bodyHtml = '';
  if (cards.length) {
    const dedupCards = [];
    const seenCardIds = new Set();
    for (const c of cards) {
      if (!seenCardIds.has(c.id)) {
        seenCardIds.add(c.id);
        dedupCards.push(c);
      }
    }
    // Map video/track cards to their index in S.lists[key]
    bodyHtml = `<div class="hc-scroller">${dedupCards.slice(0, 18).map(c => {
      const tIdx = playableTracks.findIndex(x => x.id === c.id);
      return renderDiscoveryCardHtml(c, key, tIdx >= 0 ? tIdx : 0);
    }).join('')}</div>`;
  } else if (playableTracks.length) {
    bodyHtml = `<div class="hc-scroller">${playableTracks.slice(0, 16).map((t, i) => renderDiscoveryCardHtml({ ...t, cardShape: t.type === 'video' ? 'wide' : 'square' }, key, i)).join('')}</div>`;
  }

  return `
    <section class="home-shelf-section" data-shelf-id="${esc(shelfId)}">
      <div class="sechead">
        <div>
          ${sh.strapline ? `<div class="sechead-strapline">${esc(sh.strapline)}</div>` : ''}
          <h2>${esc(rawTitle)}</h2>
        </div>
        <div class="sechead-actions">
          ${playableTracks.length ? `<button type="button" class="seeall" data-action="home-play-all" data-list="${esc(key)}">Play all</button>` : ''}
          ${showMoreChevron ? `<button type="button" class="shelf-more-btn" data-action="home-shelf-more" data-more-key="${esc(moreKey)}" title="More from ${esc(rawTitle)}" aria-label="More">${icon('chevronRight')}</button>` : ''}
        </div>
      </div>
      ${bodyHtml}
    </section>`;
}

const HOME_QUOTES = [
  { text: 'Where words fail, music speaks.', author: 'Hans Christian Andersen' },
  { text: 'Without music, life would be a mistake.', author: 'Friedrich Nietzsche' },
  { text: 'Music is the shorthand of emotion.', author: 'Leo Tolstoy' },
  { text: 'After silence, that which comes nearest to expressing the inexpressible is music.', author: 'Aldous Huxley' },
  { text: 'One good thing about music, when it hits you, you feel no pain.', author: 'Bob Marley' },
  { text: 'Music expresses that which cannot be said and on which it is impossible to be silent.', author: 'Victor Hugo' },
  { text: 'Music is the universal language of mankind.', author: 'Henry Wadsworth Longfellow' },
  { text: 'Music washes away from the soul the dust of everyday life.', author: 'Berthold Auerbach' },
  { text: 'Music can change the world because it can change people.', author: 'Bono' },
  { text: 'If music be the food of love, play on.', author: 'William Shakespeare' }
];

function getGreetingText(hour = new Date().getHours()) {
  return hour < 12 ? 'Good morning' : (hour < 18 ? 'Good afternoon' : 'Good evening');
}

function getGreetingUserName() {
  if (!S.user) return '';
  const raw = String(S.user.name || '').trim();
  if (raw) return raw;
  const email = String(S.user.email || '').trim();
  if (email && email.includes('@')) return email.split('@')[0];
  return '';
}

function getDailyHomeQuote(offset = S.homeQuoteOffset || 0) {
  const dayIndex = Math.floor(Date.now() / 86400000);
  const idx = Math.abs(dayIndex + (offset | 0)) % HOME_QUOTES.length;
  return HOME_QUOTES[idx];
}

function buildHomeHeroTitleHtml() {
  const greeting = getGreetingText();
  const userName = getGreetingUserName();
  return userName
    ? `${greeting}, <span class="home-hero-name">${esc(userName)}</span>`
    : greeting;
}

function updateHomeHeroGreeting() {
  const titleEl = $('#homeHeroGreeting');
  if (titleEl) titleEl.innerHTML = buildHomeHeroTitleHtml();
}

function renderHome() {
  if (!isLegacyMode()) {
    renderLiquidHome();
    return;
  }
  renderLegacyHome();
}

function getHomeShelfPrefs() {
  const raw = settings()?.homeShelfPrefs;
  return {
    order: Array.isArray(raw?.order) ? raw.order : [],
    hidden: Array.isArray(raw?.hidden) ? raw.hidden : []
  };
}

function getOrderedHomeSectionsList(dynamicShelves = []) {
  const baseOrder = ['speed_dial', 'quick_picks', ...dynamicShelves.map(s => s.shelfId), 'mood_tiles', 'yml'];
  const prefs = getHomeShelfPrefs();
  const hiddenSet = new Set(prefs.hidden);
  const rankMap = new Map();
  prefs.order.forEach((id, i) => rankMap.set(id, i));
  const sorted = baseOrder.filter((id, idx) => baseOrder.indexOf(id) === idx).sort((a, b) => {
    const ra = rankMap.has(a) ? rankMap.get(a) : 1000 + baseOrder.indexOf(a);
    const rb = rankMap.has(b) ? rankMap.get(b) : 1000 + baseOrder.indexOf(b);
    return ra - rb;
  });
  return { order: sorted, hiddenSet };
}

function getMoodChipRegistry() {
  const bundleChips = Array.isArray(S.homeBundle?.chips) ? S.homeBundle.chips : [];
  const merged = [{ id: 'all', label: 'All', endpoint: null }];
  const seenLabels = new Set(['all']);
  for (const c of bundleChips) {
    const label = String(c?.label || '').trim();
    if (!label) continue;
    const key = label.toLowerCase();
    if (seenLabels.has(key)) continue;
    seenLabels.add(key);
    merged.push({ id: key.replace(/[^a-z0-9]+/g, ''), label, endpoint: c.endpoint || null });
  }
  for (const m of HOME_MOODS) {
    if (!seenLabels.has(m.label.toLowerCase())) {
      seenLabels.add(m.label.toLowerCase());
      merged.push({ id: m.id, label: m.label, endpoint: null });
    }
  }
  return merged;
}

function buildHomeMoodChipsHtml() {
  const curLabel = String(S.homeActiveMoodLabel || 'All').toLowerCase();
  const chips = getMoodChipRegistry();
  return `
    <div class="home-mood-bar-wrap">
      <div class="home-mood-bar" role="tablist" aria-label="Mood &amp; category filters">
        ${chips.map(m => {
          const isActive = curLabel === m.label.toLowerCase() || (S.homeInfinite?.mood || 'all') === m.id;
          return `<button type="button" class="home-mood-chip ${isActive ? 'active' : ''}" data-action="home-mood" data-mood="${esc(m.id)}" data-mood-label="${esc(m.label)}">${esc(m.label)}</button>`;
        }).join('')}
      </div>
      <button type="button" class="ghostbtn home-customize-btn" data-action="open-home-customize" title="Reorder or hide Home shelves">${icon('grid')}<span>Home your way</span></button>
    </div>`;
}

function buildOfflineHomeData() {
  const hiddenSet = new Set(settings()?.homeHiddenIds || []);
  const offlineItems = (S.offlineSummary?.items || []).filter(t => t && t.id && !hiddenSet.has(t.id));
  const statsMap = (S.store?.playStats?.tracks) || {};

  // Offline Quick Picks: prioritize recently added/played offline items
  const qpSorted = offlineItems.slice().sort((a, b) => {
    const pb = statsMap[b.id]?.plays || 0;
    const pa = statsMap[a.id]?.plays || 0;
    if (pb !== pa) return pb - pa;
    return String(a.title || '').localeCompare(String(b.title || ''));
  });

  // Albums & Artists grouped cleanly from Music/My Music metadata
  const albumMap = new Map();
  const artistMap = new Map();
  for (const t of offlineItems) {
    const albName = String(t.album || 'Music/My Music').trim();
    const albKey = albName.toLowerCase();
    if (!albumMap.has(albKey)) {
      albumMap.set(albKey, {
        id: 'offalb:' + encodeURIComponent(albName),
        type: 'album',
        cardShape: 'square',
        offlineGroup: true,
        title: albName,
        subtitle: t.artist || 'Offline Album',
        thumb: t.thumb || '',
        tracks: []
      });
    }
    const albEntry = albumMap.get(albKey);
    albEntry.tracks.push(t);
    if (!albEntry.thumb && t.thumb) albEntry.thumb = t.thumb;

    const artName = String(t.artist || 'Local File').trim();
    const artKey = artName.toLowerCase();
    if (!artistMap.has(artKey)) {
      artistMap.set(artKey, {
        id: 'offart:' + encodeURIComponent(artName),
        type: 'artist',
        cardShape: 'round',
        offlineGroup: true,
        title: artName,
        name: artName,
        subtitle: 'Offline Artist',
        thumb: t.thumb || '',
        tracks: []
      });
    }
    const artEntry = artistMap.get(artKey);
    artEntry.tracks.push(t);
    if (!artEntry.thumb && t.thumb) artEntry.thumb = t.thumb;
  }

  for (const a of albumMap.values()) {
    a.subtitle = `${a.tracks.length} ${a.tracks.length === 1 ? 'track' : 'tracks'} · Offline`;
  }
  for (const a of artistMap.values()) {
    a.subtitle = `${a.tracks.length} ${a.tracks.length === 1 ? 'track' : 'tracks'} · Music/My Music`;
  }

  const shelves = [];
  if (albumMap.size) {
    shelves.push({
      id: 'offline-albums',
      title: 'Offline Albums & Folders',
      strapline: 'Music/My Music',
      shelfKind: 'carousel',
      albums: [...albumMap.values()],
      songs: offlineItems.slice(0, 12),
      playlists: [],
      artists: [],
      videos: []
    });
  }
  if (artistMap.size) {
    shelves.push({
      id: 'offline-artists',
      title: 'Offline Artists',
      strapline: 'Local collection',
      shelfKind: 'carousel',
      artists: [...artistMap.values()],
      albums: [],
      playlists: [],
      songs: [],
      videos: []
    });
  }
  return {
    quickPicks: qpSorted.slice(0, 24),
    shelves,
    allTracks: offlineItems
  };
}

function buildSpeedDialItems(bundle = S.homeBundle) {
  const hiddenSet = new Set(settings()?.homeHiddenIds || []);
  const offlineMode = S.contentFilter === 'offline';
  const offlineSet = new Set((S.offlineSummary?.items || []).map(x => x.id));
  const out = [];
  const seen = new Set();

  const pushItem = (raw, extraKind) => {
    if (!raw || !raw.id || hiddenSet.has(raw.id) || seen.has(raw.id)) return;
    if (offlineMode && !offlineSet.has(raw.id)) return;
    seen.add(raw.id);
    out.push({
      id: raw.id,
      kind: extraKind || raw.kind || raw.type || 'song',
      type: extraKind || raw.type || raw.kind || 'song',
      title: raw.title || raw.name || 'Untitled',
      subtitle: raw.subtitle || raw.artist || raw.owner || '',
      artist: raw.artist || '',
      artistId: raw.artistId || null,
      album: raw.album || '',
      albumId: raw.albumId || null,
      duration: raw.duration || 0,
      thumb: raw.thumb || '',
      cardShape: 'square',
      isPinned: isSpeedDialPinned(raw.id),
      isOffline: offlineSet.has(raw.id) || !!raw.isOffline
    });
  };

  // 1. User pins always appear first
  for (const p of (settings()?.speedDialPins || [])) pushItem(p);

  // 2. Most-played tracks from playStats
  const statsTracks = Object.entries((S.store?.playStats?.tracks) || {})
    .sort((a, b) => (b[1].plays || 0) - (a[1].plays || 0))
    .map(([id, t]) => ({ id, ...t, type: 'song' }));
  for (const t of statsTracks) pushItem(t, 'song');

  // 3. Favorites & Recent
  for (const t of (S.store?.favorites || [])) pushItem(t, 'song');
  for (const t of (S.store?.recent || [])) pushItem(t, 'song');

  if (offlineMode) {
    for (const t of (S.offlineSummary?.items || [])) pushItem(t, 'song');
  } else {
    // 4. Online shelves & curated guest fallback so guest mode is never empty
    for (const sh of (bundle?.shelves || [])) {
      for (const it of [...(sh.songs || []), ...(sh.albums || []), ...(sh.playlists || [])]) {
        pushItem(it, it.type || 'song');
        if (out.length >= 20) break;
      }
      if (out.length >= 20) break;
    }
    if (out.length < 10) {
      for (const t of [...(S.homeOnlinePool || []), ...(typeof CURATED_STARTER_TRACKS !== 'undefined' ? CURATED_STARTER_TRACKS : [])]) {
        pushItem(t, 'song');
        if (out.length >= 20) break;
      }
    }
  }

  S.speedDialItems = out.slice(0, 24);
  return S.speedDialItems;
}

function renderSpeedDialSection() {
  const items = S.speedDialItems || [];
  if (!items.length) return '';
  const perPage = (typeof window !== 'undefined' && window.innerWidth <= 1180) ? 8 : 10;
  const totalPages = Math.max(1, Math.ceil(items.length / perPage));
  if (S.homeSpeedDialPage >= totalPages) S.homeSpeedDialPage = totalPages - 1;
  if (S.homeSpeedDialPage < 0) S.homeSpeedDialPage = 0;
  const start = S.homeSpeedDialPage * perPage;
  const slice = items.slice(start, start + perPage);
  const activeId = curTrack()?.id || '';
  const subtitle = (S.user && S.user.email) ? 'Your pins, plays & listen again' : 'Quick picks from your local listens';

  return `
    <section class="home-shelf-section" data-shelf-id="speed_dial">
      <div class="sechead">
        <div>
          <h2>Speed dial</h2>
          <div class="sechead-sub">${esc(subtitle)}</div>
        </div>
        <div class="sechead-actions">
          ${totalPages > 1 ? `
            <span class="sd-page-ind">${S.homeSpeedDialPage + 1} / ${totalPages}</span>
            <button type="button" class="shelf-more-btn" data-action="sd-page-prev" ${S.homeSpeedDialPage === 0 ? 'disabled' : ''} title="Previous page">${icon('chevronLeft')}</button>
            <button type="button" class="shelf-more-btn" data-action="sd-page-next" ${S.homeSpeedDialPage >= totalPages - 1 ? 'disabled' : ''} title="Next page">${icon('chevronRight')}</button>
          ` : ''}
        </div>
      </div>
      <div class="speed-dial-grid">
        ${slice.map((item, offset) => {
          const idx = start + offset;
          const imgUrl = upgradeThumbUrl(item.thumb || '', false);
          const playing = activeId && activeId === item.id;
          return `
            <div class="sd-tile ${playing ? 'playing' : ''}" data-action="sd-play" data-sd-idx="${idx}" data-tid="${esc(item.id)}" tabindex="0" role="button" title="${esc(item.title)}">
              <div class="sd-art-wrap">
                ${imgUrl ? `<img src="${esc(imgUrl)}" alt="" loading="lazy" decoding="async">` : `<div class="sd-art-empty">${icon('music')}</div>`}
                <div class="sd-art-scrim"></div>
                <span class="sd-play-badge">${icon(playing ? 'pause' : 'play')}</span>
                ${item.isPinned ? `<span class="sd-pin-badge" title="Pinned">${icon('sparkles')}</span>` : ''}
                ${item.isOffline ? '<span class="sd-offline-badge">OFFLINE</span>' : ''}
                <button type="button" class="sd-dots-btn" data-action="sd-menu" data-sd-idx="${idx}" title="Options" aria-label="Options">${icon('dots')}</button>
              </div>
              <div class="sd-title">${esc(item.title)}</div>
              ${item.subtitle ? `<div class="sd-sub">${esc(item.subtitle)}</div>` : ''}
            </div>`;
        }).join('')}
      </div>
    </section>`;
}

function ensureShuffledMoodTiles(forceReshuffle = false) {
  const source = (Array.isArray(S.homeBundle?.moodTiles) && S.homeBundle.moodTiles.length)
    ? S.homeBundle.moodTiles
    : FALLBACK_MOOD_TILES;
  if (!Array.isArray(S.shuffledMoodTiles) || !S.shuffledMoodTiles.length || forceReshuffle) {
    S.shuffledMoodTiles = shuffleArrayCopy(source).slice(0, 20);
  }
  return S.shuffledMoodTiles;
}

function renderMoodTilesSection() {
  if (S.contentFilter === 'offline') return '';
  const tiles = ensureShuffledMoodTiles(false);
  if (!tiles.length) return '';
  const curLabel = String(S.homeActiveMoodLabel || 'All').toLowerCase();
  return `
    <section class="home-shelf-section" data-shelf-id="mood_tiles">
      <div class="sechead">
        <div>
          <h2>Moods &amp; genres</h2>
          <div class="sechead-sub">Shuffled picks — tap to filter Home or queue a mix</div>
        </div>
      </div>
      <div class="mood-tiles-row">
        ${tiles.map((tile, i) => {
          const clr = moodTileColor(tile.title);
          const isActive = curLabel === String(tile.title || '').toLowerCase();
          return `
            <div class="mood-tile ${isActive ? 'active' : ''}" style="--mood-clr:${clr}">
              <button type="button" class="mood-tile-main" data-action="mood-tile-select" data-tile-idx="${i}">
                <span class="mood-tile-bar"></span>
                <span class="mood-tile-name">${esc(tile.title)}</span>
              </button>
              <button type="button" class="mood-tile-play" data-action="mood-tile-play" data-tile-idx="${i}" title="Play ${esc(tile.title)} mix">${icon('play')}</button>
            </div>`;
        }).join('')}
      </div>
    </section>`;
}

function renderHomeShelvesSkeleton() {
  const sdEl = $('#homeSpeedDial');
  const qpEl = $('#homeQuickPicks');
  const feedEl = $('#homeFeed');
  const mtEl = $('#homeMoodTiles');
  if (sdEl) sdEl.innerHTML = `<div class="sechead"><h2>Speed dial</h2></div>${renderHomeSkeletonBlock('speed_dial')}`;
  if (qpEl) qpEl.innerHTML = `<div class="sechead"><h2>Quick picks</h2></div>${renderHomeSkeletonBlock('quick_picks')}`;
  if (feedEl) feedEl.innerHTML = `<div class="sechead"><h2>Trending &amp; recommendations</h2></div>${renderHomeSkeletonBlock('carousel')}`;
  if (mtEl) mtEl.innerHTML = '';
}

function renderHomeShelvesIntoDom() {
  const container = $('#homeShelvesContainer');
  if (!container || S.view !== 'home') return;

  const isOffline = S.contentFilter === 'offline';
  const hiddenIds = new Set(settings()?.homeHiddenIds || []);
  const offlineData = isOffline ? buildOfflineHomeData() : null;
  const bundle = isOffline ? { shelves: offlineData.shelves, moodTiles: [] } : (S.homeBundle || { shelves: [], moodTiles: [] });

  buildSpeedDialItems(bundle);
  const allShelves = Array.isArray(bundle.shelves) ? bundle.shelves : [];

  // Identify primary Quick Picks shelf + discovery carousels
  let quickPicksSongs = [];
  let quickPicksTitle = 'Quick picks';
  let quickPicksStrapline = isOffline ? 'MUSIC/MY MUSIC' : 'START RADIO FROM A SONG';
  const carousels = [];

  if (isOffline) {
    quickPicksSongs = offlineData.quickPicks;
    quickPicksTitle = 'Offline Quick picks';
    for (const sh of allShelves) carousels.push(sh);
  } else {
    const qpShelf = allShelves.find(sh => sh.shelfKind === 'quick_picks' && (sh.songs?.length || 0) >= 4);
    if (qpShelf) {
      quickPicksSongs = qpShelf.songs.filter(t => t && t.id && !hiddenIds.has(t.id));
      quickPicksTitle = qpShelf.title || 'Quick picks';
      quickPicksStrapline = qpShelf.strapline || 'START RADIO FROM A SONG';
    } else if (Array.isArray(S.homeOnlinePool) && S.homeOnlinePool.length) {
      quickPicksSongs = S.homeOnlinePool.filter(t => t && t.id && !hiddenIds.has(t.id));
    } else {
      quickPicksSongs = getFilteredHomeTracks().filter(t => t && t.id && !hiddenIds.has(t.id));
    }
    for (const sh of allShelves) {
      if (sh === qpShelf) continue;
      carousels.push(sh);
    }
  }

  const normalizedCarousels = carousels.map((sh, i) => ({
    ...sh,
    shelfId: sh.id || ('shelf:' + String(sh.title || ('feed_' + i)).toLowerCase().replace(/[^a-z0-9]+/g, '-'))
  }));

  // Track registry for Home your way customization modal
  const registry = [
    { id: 'speed_dial', label: 'Speed dial & Listen again' },
    { id: 'quick_picks', label: quickPicksTitle },
    ...normalizedCarousels.map(sh => ({ id: sh.shelfId, label: sh.title || 'Discovery carousel' })),
    ...(!isOffline ? [{ id: 'mood_tiles', label: 'Moods & genres' }] : []),
    { id: 'yml', label: 'You may also like (vertical list)' }
  ];
  S.homeShelfRegistry = registry;

  const { order, hiddenSet } = getOrderedHomeSectionsList(normalizedCarousels);

  // Build bottom vertical discovery list tracks (filtered against hiddenIds)
  let ymlTracks = isOffline ? offlineData.allTracks : getFilteredHomeTracks().filter(t => t && t.id && !hiddenIds.has(t.id));
  if (!isOffline && S.homeActiveMoodLabel && S.homeActiveMoodLabel.toLowerCase() !== 'all') {
    const moodSongs = [];
    const seenM = new Set();
    for (const sh of allShelves) {
      for (const s of [...(sh.songs || []), ...(sh.videos || [])]) {
        if (s && s.id && !hiddenIds.has(s.id) && !seenM.has(s.id)) {
          seenM.add(s.id);
          moodSongs.push(s);
        }
      }
    }
    if (moodSongs.length) ymlTracks = moodSongs;
  }
  const renderedYml = ymlTracks.slice(0, isOffline ? 80 : 12);
  S.lists['home-yml'] = renderedYml;
  if (S.homeInfinite) S.homeInfinite.bufferedYml = isOffline ? [] : ymlTracks.slice(12);

  const seenIds = S.homeInfinite?.seenIds || new Set();
  const seenTitles = S.homeInfinite?.seenTitles || new Set();

  let sdEl = $('#homeSpeedDial');
  let qpEl = $('#homeQuickPicks');
  let feedEl = $('#homeFeed');
  let mtEl = $('#homeMoodTiles');
  let ymlEl = container.querySelector('.yml-section');

  const sdHtml = hiddenSet.has('speed_dial') ? '' : renderSpeedDialSection();
  const qpHtml = (hiddenSet.has('quick_picks') || !quickPicksSongs.length) ? '' : renderQuickPicksBlock(quickPicksSongs, 'home-quick-picks', quickPicksTitle, quickPicksStrapline);
  const mtHtml = (hiddenSet.has('mood_tiles') || isOffline) ? '' : renderMoodTilesSection();

  let feedHtml = '';
  let shelfCounter = S.homeInfinite ? S.homeInfinite.shelfIdx : 0;
  for (const sh of normalizedCarousels) {
    if (hiddenSet.has(sh.shelfId)) continue;
    feedHtml += renderShelfHtml(sh, shelfCounter++, seenIds, seenTitles);
  }
  if (S.homeInfinite) S.homeInfinite.shelfIdx = shelfCounter;

  const ymlTitle = isOffline ? 'All offline tracks' : 'You may also like';
  const ymlHtml = hiddenSet.has('yml') ? '' : `
    <div class="yml-header">
      <div class="yml-title-wrap">
        <h2 class="yml-title">${esc(ymlTitle)}</h2>
        ${isOffline ? '<span class="yml-offline-tag">MUSIC/MY MUSIC</span>' : ''}
      </div>
      <span class="yml-lossless-tag">LOSSLESS</span>
    </div>
    <div class="yml-list">
      ${renderedYml.map((t, i) => renderYouMayAlsoLikeRow(t, 'home-yml', i)).join('')}
    </div>`;

  // Reorder container children cleanly matching prefs without recreating DOM unnecessarily
  if (!sdEl) { sdEl = document.createElement('div'); sdEl.id = 'homeSpeedDial'; container.appendChild(sdEl); }
  if (!qpEl) { qpEl = document.createElement('div'); qpEl.id = 'homeQuickPicks'; container.appendChild(qpEl); }
  if (!feedEl) { feedEl = document.createElement('div'); feedEl.id = 'homeFeed'; container.appendChild(feedEl); }
  if (!mtEl) { mtEl = document.createElement('div'); mtEl.id = 'homeMoodTiles'; container.appendChild(mtEl); }
  if (!ymlEl) { ymlEl = document.createElement('section'); ymlEl.className = 'yml-section'; container.appendChild(ymlEl); }

  sdEl.innerHTML = sdHtml;
  qpEl.innerHTML = qpHtml;
  feedEl.innerHTML = feedHtml;
  mtEl.innerHTML = mtHtml;
  ymlEl.innerHTML = ymlHtml;

  // Apply flex ordering on slots so user customization is preserved across renders
  const slotMap = {
    speed_dial: sdEl,
    quick_picks: qpEl,
    discovery: feedEl,
    mood_tiles: mtEl,
    yml: ymlEl
  };
  const discRank = order.findIndex(id => normalizedCarousels.some(c => c.shelfId === id));
  const ranks = {
    speed_dial: order.indexOf('speed_dial'),
    quick_picks: order.indexOf('quick_picks'),
    discovery: discRank >= 0 ? discRank : 2,
    mood_tiles: order.indexOf('mood_tiles'),
    yml: order.indexOf('yml')
  };
  Object.entries(slotMap).forEach(([k, node]) => {
    if (node) node.style.order = String(ranks[k] >= 0 ? ranks[k] : 99);
  });
}

async function openHomeCustomizeModal() {
  const registry = S.homeShelfRegistry && S.homeShelfRegistry.length ? S.homeShelfRegistry : [
    { id: 'speed_dial', label: 'Speed dial & Listen again' },
    { id: 'quick_picks', label: 'Quick picks' },
    { id: 'mood_tiles', label: 'Moods & genres' },
    { id: 'yml', label: 'You may also like (vertical list)' }
  ];
  const { order, hiddenSet } = getOrderedHomeSectionsList(registry.map(r => ({ shelfId: r.id })));
  const itemMap = new Map(registry.map(r => [r.id, r]));
  let workingOrder = order.filter(id => itemMap.has(id));
  for (const r of registry) {
    if (!workingOrder.includes(r.id)) workingOrder.push(r.id);
  }
  const workingHidden = new Set(hiddenSet);

  const renderRows = () => workingOrder.map((id, idx) => {
    const info = itemMap.get(id) || { id, label: id };
    const isHidden = workingHidden.has(id);
    return `
      <div class="home-custom-row ${isHidden ? 'is-hidden' : ''}" data-shelf-id="${esc(id)}">
        <span class="home-custom-label">${esc(info.label)}</span>
        <div class="home-custom-ctrls">
          <button type="button" class="iconbtn" data-hc-move="-1" data-hc-idx="${idx}" ${idx === 0 ? 'disabled' : ''} title="Move up">${icon('chevronLeft')}</button>
          <button type="button" class="iconbtn" data-hc-move="1" data-hc-idx="${idx}" ${idx === workingOrder.length - 1 ? 'disabled' : ''} title="Move down">${icon('chevronRight')}</button>
          <button type="button" class="ghostbtn home-custom-vis" data-hc-toggle="${esc(id)}">${isHidden ? 'Show' : 'Hide'}</button>
        </div>
      </div>`;
  }).join('');

  const mBox = $('#modalBox');
  const modalPromise = modal({
    title: 'Home your way',
    message: 'Reorder or hide Home music shelves. Changes save locally across restarts.',
    confirmText: 'Save Layout'
  });

  if (mBox) {
    const host = document.createElement('div');
    host.className = 'home-customize-list';
    host.innerHTML = renderRows();
    const actionsRow = mBox.querySelector('.m-actions');
    if (actionsRow) mBox.insertBefore(host, actionsRow);
    const resetBtn = document.createElement('button');
    resetBtn.type = 'button';
    resetBtn.className = 'ghostbtn';
    resetBtn.textContent = 'Reset';
    if (actionsRow) actionsRow.insertBefore(resetBtn, actionsRow.firstChild);

    const bindHost = () => {
      host.querySelectorAll('[data-hc-move]').forEach(btn => {
        btn.addEventListener('click', () => {
          const i = parseInt(btn.dataset.hcIdx, 10);
          const dir = parseInt(btn.dataset.hcMove, 10);
          const j = i + dir;
          if (j >= 0 && j < workingOrder.length) {
            [workingOrder[i], workingOrder[j]] = [workingOrder[j], workingOrder[i]];
            host.innerHTML = renderRows();
            bindHost();
          }
        });
      });
      host.querySelectorAll('[data-hc-toggle]').forEach(btn => {
        btn.addEventListener('click', () => {
          const id = btn.dataset.hcToggle;
          if (workingHidden.has(id)) workingHidden.delete(id);
          else workingHidden.add(id);
          host.innerHTML = renderRows();
          bindHost();
        });
      });
    };
    resetBtn.addEventListener('click', () => {
      workingOrder = registry.map(r => r.id);
      workingHidden.clear();
      host.innerHTML = renderRows();
      bindHost();
    });
    bindHost();
  }

  const confirmed = await modalPromise;
  if (confirmed == null) return;
  const patch = {
    homeShelfPrefs: {
      order: workingOrder,
      hidden: [...workingHidden]
    }
  };
  settings().homeShelfPrefs = patch.homeShelfPrefs;
  await mutate({ type: 'settings.set', patch });
  toast('Home layout saved');
  if (S.view === 'home') renderHomeShelvesIntoDom();
}

async function playSpeedDialItem(idx) {
  const item = (S.speedDialItems || [])[idx];
  if (!item) return;
  const tracks = await resolveTracksForCollectionItem(item);
  if (!tracks.length) {
    toast('Searching for playable audio…');
    doSearch(item.title || item.name);
    return;
  }
  const kind = item.kind || item.type || 'song';
  if (kind === 'song' || kind === 'video') {
    const queueSeed = [tracks[0], ...((S.speedDialItems || []).filter(x => (x.kind || x.type || 'song') === 'song' && x.id !== item.id))];
    await playContext(queueSeed, 0);
  } else {
    await playContext(tracks, 0);
  }
}

async function renderBrowseView() {
  const p = S.params || {};
  if (p.kind === 'offline-album' || p.kind === 'offline-artist') {
    const items = S.offlineSummary?.items || [];
    const target = String(p.title || '').toLowerCase();
    const list = items.filter(t => p.kind === 'offline-album'
      ? (t.album || 'Music/My Music').toLowerCase() === target
      : (t.artist || 'Local File').toLowerCase() === target);
    const key = 'browse-offline';
    S.lists[key] = list;
    const html = `
      ${contextHead({
        type: p.kind === 'offline-album' ? 'OFFLINE ALBUM' : 'OFFLINE ARTIST',
        title: p.title || 'Offline Collection',
        meta: `${list.length} tracks · Music/My Music`,
        thumb: list[0]?.thumb || '',
        listKey: key,
        round: p.kind === 'offline-artist'
      })}
      ${rowsBlock(list, key)}`;
    set(html);
    return;
  }

  const info = p.moreKey ? S.homeMoreMap[p.moreKey] : null;
  const title = p.title || info?.title || 'Discover';
  const cachedSongs = info?.shelf?.songs || [];
  const cachedCards = [
    ...(info?.shelf?.videos || []),
    ...(info?.shelf?.albums || []),
    ...(info?.shelf?.playlists || []),
    ...(info?.shelf?.artists || [])
  ];
  const key = 'browse-list';
  S.lists[key] = cachedSongs;

  set(`
    <div class="sechead"><div><h1 class="page-title">${esc(title)}</h1></div><div class="sechead-actions">${cachedSongs.length ? `<button type="button" class="primarybtn" data-action="home-play-all" data-list="${key}">${icon('play')} Play all</button>` : ''}</div></div>
    <div id="browseBody">
      ${cachedCards.length ? `<div class="grid">${cachedCards.map(c => renderDiscoveryCardHtml(c, key, 0)).join('')}</div>` : ''}
      ${cachedSongs.length ? rowsBlock(cachedSongs, key) : renderHomeSkeletonBlock('carousel')}
    </div>`);

  if (info?.endpoint) {
    try {
      const sh = await call('ytm:browse-endpoint', { endpoint: info.endpoint, title });
      const body = $('#browseBody');
      if (!body || S.view !== 'browse') return;
      const songs = sh?.songs || [];
      const cards = [...(sh?.videos || []), ...(sh?.albums || []), ...(sh?.playlists || []), ...(sh?.artists || [])];
      if (songs.length) S.lists[key] = songs;
      let nextHtml = '';
      if (cards.length) nextHtml += `<div class="grid">${cards.map((c, idx) => renderDiscoveryCardHtml(c, key, idx)).join('')}</div>`;
      if (songs.length) nextHtml += rowsBlock(songs, key);
      if (nextHtml) body.innerHTML = nextHtml;
    } catch {}
  }
}

function renderLegacyHome() {
  resetHomeInfiniteState();
  const rec = S.store.recent.slice(0, 8);
  const fav = S.store.favorites.slice(0, 8);
  S.lists['home-recent'] = rec;
  S.lists['home-liked'] = fav;

  const stats = (S.store && S.store.playStats) || {};
  const topArtists = Object.entries(stats.artists || {})
    .sort((a, b) => (b[1].plays || 0) - (a[1].plays || 0))
    .slice(0, 6);

  const quote = getDailyHomeQuote();
  const eyebrowText = topArtists.length ? 'Made for you' : 'Welcome to My Music';
  const subHtml = topArtists.length
    ? `Inspired by <b>${esc(topArtists[0][0])}</b> &amp; your listening history — endless mixes and curated suggestions below.`
    : `Explore endless music suggestions below, or search any song, album, artist, or playlist above.`;

  let html = `<div class="home-top-head"><h1 class="page-title">Home</h1><button class="ghostbtn home-refresh-btn" data-action="home-refresh" title="Refresh song suggestions">${icon('sync')} Refresh Picks</button></div>`;
  html += `<div class="home-hero">
    <div class="home-hero-eyebrow">${eyebrowText}</div>
    <div id="homeHeroGreeting" class="home-hero-title">${buildHomeHeroTitleHtml()}</div>
    <blockquote class="home-hero-quote">
      <span class="home-hero-quote-text">“${esc(quote.text)}”</span>
      <span class="home-hero-quote-author">— ${esc(quote.author)}</span>
    </blockquote>
    <div class="home-hero-sub">${subHtml}</div>
  </div>`;

  html += buildHomeMoodChipsHtml();
  html += `
    <div id="homeShelvesContainer" class="home-shelves-stack">
      <div id="homeSpeedDial"></div>
      <div id="homeQuickPicks"></div>
      <div id="homeFeed"></div>
      <div id="homeMoodTiles"></div>
      <section class="yml-section"></section>
    </div>
    <div id="homeInfiniteSentinel" class="home-infinite-sentinel">
      <div id="homeInfiniteLoader" class="home-infinite-loader hidden">
        <div class="home-spinner"></div><span>Loading more songs &amp; mixes…</span>
      </div>
    </div>`;

  set(html);
  loadTopArtistThumbs(topArtists);
  loadRichHomeFeed({ showSkeleton: !S.homeBundle && S.contentFilter !== 'offline' });
  setupHomeInfiniteScroll();
}

function findArtistId(name) {
  if (!name || !S.store) return null;
  const match = (t) => t && t.artist === name && t.artistId;
  const fromRec = (S.store.recent || []).find(match);
  if (fromRec) return fromRec.artistId;
  const fromFav = (S.store.favorites || []).find(match);
  if (fromFav) return fromFav.artistId;
  const tracks = Object.values((S.store.playStats && S.store.playStats.tracks) || {});
  const fromTracks = tracks.find(match);
  if (fromTracks) return fromTracks.artistId;
  return null;
}

if (!S.artistThumbs) S.artistThumbs = {};

function updateArtistThumbInDom(name, thumb, id) {
  document.querySelectorAll('[data-artist-thumb-home]').forEach(el => {
    if (el.dataset.artistThumbHome === name) {
      el.innerHTML = `<img class="artist-img" src="${esc(thumb)}" alt="${esc(name)}">`;
      const btn = el.closest('button.artist-chip');
      if (btn && id) {
        btn.dataset.action = 'artist';
        btn.dataset.id = id;
      }
    }
  });
  document.querySelectorAll('[data-artist-thumb-stat]').forEach(el => {
    if (el.dataset.artistThumbStat === name) {
      el.innerHTML = `<img class="artist-img" src="${esc(upgradeThumbUrl(thumb, true))}" alt="${esc(name)}">`;
      const item = el.closest('.card, .artist-chip');
      if (item && id) {
        item.dataset.action = 'artist';
        item.dataset.id = id;
      }
    }
  });
}

async function loadTopArtistThumbs(artistsList) {
  if (!artistsList || !artistsList.length) return;
  for (const [name, a] of artistsList) {
    if (a.thumb) {
      S.artistThumbs[name] = a.thumb;
      continue;
    }
    if (S.artistThumbs[name]) {
      a.thumb = S.artistThumbs[name];
      updateArtistThumbInDom(name, S.artistThumbs[name], a.id);
      continue;
    }
    const knownId = a.id || findArtistId(name);
    call('ytm:artist-thumb', { name, artistId: knownId }).then((res) => {
      if (!res || !res.thumb) return;
      const thumb = res.thumb;
      const id = res.id || knownId;
      S.artistThumbs[name] = thumb;
      a.thumb = thumb;
      if (id && !a.id) a.id = id;
      mutate({ type: 'stats.artistUpdate', artist: name, thumb, id: a.id }).catch(() => {});
      updateArtistThumbInDom(name, thumb, a.id);
    }).catch(() => {});
  }
}

async function loadRichHomeFeed(opts = {}) {
  const tok = ++S.homeTok;
  if (S.contentFilter === 'offline') {
    renderHomeShelvesIntoDom();
    return;
  }

  const moodLabel = S.homeActiveMoodLabel || 'All';
  const moodEndpoint = S.homeActiveMoodEndpoint || null;
  const cached = (!opts.force && moodLabel.toLowerCase() === 'all') ? (S.homeBundle || readHomeCache()) : null;
  if (cached && cached.shelves?.length) {
    S.homeBundle = cached;
    renderHomeShelvesIntoDom();
  } else if (opts.showSkeleton !== false) {
    renderHomeShelvesSkeleton();
  }

  try {
    const { seeds, artists } = getTasteSeeds();
    const res = await call('ytm:home-rich', {
      mood: moodLabel,
      moodEndpoint,
      seeds,
      artists
    });
    if (tok !== S.homeTok || S.view !== 'home' || S.contentFilter === 'offline') return;
    if (res && Array.isArray(res.shelves)) {
      S.homeBundle = res;
      if (moodLabel.toLowerCase() === 'all') {
        writeHomeCache(res);
        // Update chips bar if live YT Music returned extra mood pills
        const barWrap = $('.home-mood-bar-wrap');
        if (barWrap) barWrap.outerHTML = buildHomeMoodChipsHtml();
      }
      if (opts.reshuffleMoods) ensureShuffledMoodTiles(true);
      const pool = [];
      for (const sh of res.shelves) {
        for (const s of (sh.songs || [])) pool.push(s);
      }
      if (pool.length) S.homeOnlinePool = pool;
      renderHomeShelvesIntoDom();
      if (!S._manualCarouselPicked && !isLegacyMode()) {
        S.homeCarouselList = buildHeroShowcaseItems({ forceRefresh: true });
        if (S.homeCarouselIdx >= S.homeCarouselList.length) S.homeCarouselIdx = 0;
        updateHomeHeroAndCarouselDom();
      }
    }
  } catch (err) {
    if (tok !== S.homeTok || S.view !== 'home' || S.contentFilter === 'offline') return;
    if (!cached) {
      const feedEl = $('#homeFeed');
      if (feedEl) {
        feedEl.innerHTML = `<div class="home-fallback-card" style="padding:18px;border:1px solid rgba(255,255,255,0.08);border-radius:14px;background:rgba(255,255,255,0.03);display:flex;align-items:center;justify-content:space-between;gap:14px;flex-wrap:wrap">
          <div>
            <div style="font-weight:700;font-size:15px;margin-bottom:4px">Discovery feed unavailable right now</div>
            <div style="opacity:0.72;font-size:13px">${esc(err?.message || 'Check your connection or search for songs above.')}</div>
          </div>
          <div style="display:flex;gap:8px">
            <button class="secbtn" data-action="retry-home-feed">Retry Feed</button>
            <button class="primarybtn" data-nav="search">Search Music</button>
          </div>
        </div>`;
      }
    }
  }
}

async function loadPersonalizedFeed() {
  return loadRichHomeFeed({ showSkeleton: false });
}

async function loadHomeFeed() {
  return loadRichHomeFeed({ showSkeleton: !S.homeBundle });
}

async function loadMoreHomeFeed() {
  if (S.view !== 'home' || !S.homeInfinite || S.homeInfinite.loadingMore || S.contentFilter === 'offline') return;
  const state = S.homeInfinite;
  const tok = S.homeTok;
  state.loadingMore = true;
  const loader = $('#homeInfiniteLoader');
  if (loader) loader.classList.remove('hidden');

  try {
    const newTracks = [];
    const mood = state.mood || 'all';
    const existingList = Array.isArray(S.lists['home-yml']) ? S.lists['home-yml'] : [];
    const seenIds = new Set(existingList.map(t => t && t.id).filter(Boolean));
    const hiddenSet = new Set(settings()?.homeHiddenIds || []);

    if (Array.isArray(state.bufferedYml) && state.bufferedYml.length) {
      const drained = state.bufferedYml.splice(0, 12);
      for (const t of drained) {
        if (t && t.id && !seenIds.has(t.id) && !hiddenSet.has(t.id)) {
          seenIds.add(t.id);
          newTracks.push(t);
        }
      }
    }

    const useYtmCont = mood === 'all' && !state.ytmExhausted && (state.page % 2 === 0);
    if (useYtmCont) {
      const more = await call('ytm:home-more').catch(() => ({ shelves: [], hasMore: false }));
      if (tok !== S.homeTok || S.view !== 'home') return;
      if (!more || !more.hasMore) state.ytmExhausted = true;
      for (const sh of (more?.shelves || [])) {
        for (const t of [...(sh.songs || []), ...(sh.videos || [])]) {
          if (t && t.id && !seenIds.has(t.id) && !hiddenSet.has(t.id)) {
            seenIds.add(t.id);
            newTracks.push(t);
          }
        }
      }
    }

    if (newTracks.length < 6) {
      const { seeds, artists } = getTasteSeeds();
      const suggShelves = await call('ytm:home-suggestions', {
        seeds,
        artists,
        mood: ['all', 'upbeat', 'chill', 'focus', 'latenight', 'throwbacks'].includes(mood) ? mood : 'all',
        rawMoodLabel: mood === 'all' ? '' : (S.homeActiveMoodLabel || mood),
        page: state.page + 1
      }).catch(() => []);
      if (tok !== S.homeTok || S.view !== 'home') return;
      for (const sh of (suggShelves || [])) {
        for (const t of [...(sh.songs || []), ...(sh.videos || [])]) {
          if (t && t.id && !seenIds.has(t.id) && !hiddenSet.has(t.id)) {
            seenIds.add(t.id);
            newTracks.push(t);
          }
        }
      }
    }

    state.page++;
    const ymlEl = $('.yml-list');
    if (ymlEl && newTracks.length) {
      const startIdx = existingList.length;
      S.lists['home-yml'] = [...existingList, ...newTracks];
      ymlEl.insertAdjacentHTML('beforeend', newTracks.map((t, offset) => renderYouMayAlsoLikeRow(t, 'home-yml', startIdx + offset)).join(''));
    }
  } finally {
    state.loadingMore = false;
    if (loader) loader.classList.add('hidden');
  }
}

function setupHomeInfiniteScroll() {
  const sentinel = $('#homeInfiniteSentinel');
  if (!sentinel || !S.homeInfinite) return;
  if ('IntersectionObserver' in window) {
    const obs = new IntersectionObserver((entries) => {
      if (entries.some(e => e.isIntersecting) && S.view === 'home') {
        loadMoreHomeFeed();
      }
    }, { root: content, rootMargin: '420px 0px' });
    obs.observe(sentinel);
    S.homeInfinite.observer = obs;
  }
  if (!content._homeScrollBound) {
    content._homeScrollBound = true;
    content.addEventListener('scroll', () => {
      if (S.view !== 'home' || !S.homeInfinite || S.homeInfinite.loadingMore) return;
      if (content.scrollTop + content.clientHeight >= content.scrollHeight - 480) {
        loadMoreHomeFeed();
      }
    }, { passive: true });
  }
}

function searchMoreFooterHtml(r, count) {
  if (!r) return '';
  const loading = !!S.search.loadingMore;
  if (loading) {
    return `<div class="home-infinite-loader"><span class="home-spinner"></span><span>Loading more results…</span></div>`;
  }
  if (r.hasMore) {
    return `<button type="button" class="secbtn search-load-more-btn" data-action="search-load-more">Load More Results (${count} loaded)</button>`;
  }
  if (count > 0) {
    return `<div class="search-end-note">Showing all ${count} results</div>`;
  }
  return '';
}

function updateSearchMoreFooter() {
  const r = S.search.results[S.search.filter];
  const bucket = S.search.filter === 'playlists' ? 'playlists' : S.search.filter;
  const count = (r && Array.isArray(r[bucket])) ? r[bucket].length : 0;
  const footer = $('#searchMoreFooter');
  if (footer) footer.innerHTML = searchMoreFooterHtml(r, count);
  const countEl = $('#searchCountTag');
  if (countEl) {
    countEl.textContent = count ? `${count}${r && r.hasMore ? '+' : ''} results` : '';
  }
}

function setupSearchInfiniteScroll() {
  if (S.search.observer) {
    try { S.search.observer.disconnect(); } catch {}
    S.search.observer = null;
  }
  const sentinel = $('#searchMoreSentinel');
  if (!sentinel) return;
  if ('IntersectionObserver' in window) {
    const obs = new IntersectionObserver((entries) => {
      if (entries.some(e => e.isIntersecting) && S.view === 'search') {
        loadMoreSearch();
      }
    }, { root: content, rootMargin: '480px 0px' });
    obs.observe(sentinel);
    S.search.observer = obs;
  }
  if (!content._searchScrollBound) {
    content._searchScrollBound = true;
    content.addEventListener('scroll', () => {
      if (S.view !== 'search' || S.search.loadingMore) return;
      if (content.scrollTop + content.clientHeight >= content.scrollHeight - 520) {
        loadMoreSearch();
      }
    }, { passive: true });
  }
}

async function loadMoreSearch() {
  if (S.view !== 'search' || S.search.loadingMore) return;
  const q = S.search.q;
  const filter = S.search.filter || 'songs';
  const r = S.search.results[filter];
  if (!q || !r || !r.hasMore) return;

  const tok = S.search.tok;
  S.search.loadingMore = true;
  updateSearchMoreFooter();

  try {
    let addedAny = false;
    for (let attempt = 0; attempt < 2; attempt++) {
      const more = await call('ytm:search-more', { query: q, filter });
      if (tok !== S.search.tok || S.search.q !== q || S.search.filter !== filter || S.view !== 'search') return;

      const bucket = filter === 'playlists' ? 'playlists' : filter;
      const existing = r[bucket] || [];
      const seen = new Set(existing.map(x => x && x.id).filter(Boolean));
      const newItems = ((more && more[bucket]) || []).filter(x => x && x.id && !seen.has(x.id));
      r.hasMore = !!(more && more.hasMore);

      if (newItems.length) {
        const startIdx = existing.length;
        r[bucket] = [...existing, ...newItems];
        const key = 'search-' + filter;
        if (filter === 'songs' || filter === 'videos') {
          S.lists[key] = r[bucket];
        }
        const grid = $('#searchGrid');
        if (grid) {
          if (filter === 'songs' || filter === 'videos') {
            grid.insertAdjacentHTML('beforeend', newItems.map((t, i) => trackCard(t, key, startIdx + i)).join(''));
          } else {
            const action = filter === 'albums' ? 'album' : (filter === 'artists' ? 'artist' : 'ytplaylist');
            const round = filter === 'artists';
            grid.insertAdjacentHTML('beforeend', newItems.map(it => card(it, action, round)).join(''));
          }
        }
        addedAny = true;
        break;
      }
      if (!r.hasMore || addedAny) break;
    }
  } catch (err) {
    console.warn('loadMoreSearch failed:', (err && err.message) || err);
  } finally {
    if (tok === S.search.tok) {
      S.search.loadingMore = false;
      updateSearchMoreFooter();
    }
  }
}

function renderSearch() {
  const q = S.params.q != null ? S.params.q : S.search.q;
  S.search.q = q;
  const input = $('#searchInput');
  if (input && q && input.value !== q && document.activeElement !== input) input.value = q;
  const tabs = [['songs', 'Songs'], ['videos', 'Videos'], ['albums', 'Albums'], ['artists', 'Artists'], ['playlists', 'Playlists']];
  set(`<div class="search-head-row"><h1 class="page-title">${q ? `Results for “${esc(q)}”` : 'Search'}</h1><span id="searchCountTag" class="search-count-tag"></span></div>
    <div class="tabs">${tabs.map(([k, l]) => `<button class="tab ${k === S.search.filter ? 'on' : ''}" data-action="tab" data-tab="${k}">${l}</button>`).join('')}</div>
    <div id="searchBody"><div class="loading">${q ? 'Searching…' : 'Type in the search bar above.'}</div></div>`);
  if (q) {
    if (S.search.results[S.search.filter]) renderSearchBody();
    else loadSearch(S.search.filter || 'songs');
  }
}

function setTabActive(filter) {
  $$('#content .tab').forEach(b => b.classList.toggle('on', b.dataset.tab === filter));
}

async function loadSearch(filter) {
  S.search.filter = filter;
  S.search.loadingMore = false;
  setTabActive(filter);
  const q = S.search.q;
  if (!q) return;
  if (S.search.results[filter]) { renderSearchBody(); return; }
  const tok = ++S.search.tok;
  const body = $('#searchBody');
  if (body) body.innerHTML = '<div class="loading">Searching…</div>';
  let r;
  try {
    r = await call('ytm:search', { query: q, filter });
  } catch (e) {
    if (tok === S.search.tok && body) body.innerHTML = `<div class="loading">Search failed: ${esc(e.message)}</div>`;
    return;
  }
  if (S.search.q === q) {
    S.search.results[filter] = r;
  }
  if (tok !== S.search.tok || S.search.q !== q) return;
  try {
    renderSearchBody();
  } catch (err) {
    console.error('Error rendering search results:', err);
    if (body) body.innerHTML = `<div class="loading">Render failed: ${esc(err.message)}</div>`;
  }
}

function renderSearchBody() {
  const body = $('#searchBody');
  if (!body) return;
  const filter = S.search.filter;
  const r = S.search.results[filter];
  if (!r) { body.innerHTML = '<div class="loading">Searching…</div>'; return; }
  const key = 'search-' + filter;

  let gridHtml = '';
  let count = 0;

  if (filter === 'songs' || filter === 'videos') {
    const list = r[filter] || [];
    count = list.length;
    S.lists[key] = list;
    gridHtml = count
      ? `<div id="searchGrid" class="track-grid">${list.map((t, i) => trackCard(t, key, i)).join('')}</div>`
      : '<div class="empty-note">Nothing found.</div>';
  } else if (filter === 'albums') {
    S.lists[key] = [];
    const list = r.albums || [];
    count = list.length;
    gridHtml = count
      ? `<div id="searchGrid" class="grid">${list.map(it => card(it, 'album', false)).join('')}</div>`
      : '<div class="empty-note">No albums found.</div>';
  } else if (filter === 'artists') {
    const list = r.artists || [];
    count = list.length;
    gridHtml = count
      ? `<div id="searchGrid" class="grid">${list.map(it => card(it, 'artist', true)).join('')}</div>`
      : '<div class="empty-note">No artists found.</div>';
  } else {
    const list = r.playlists || [];
    count = list.length;
    gridHtml = count
      ? `<div id="searchGrid" class="grid">${list.map(it => card(it, 'ytplaylist', false)).join('')}</div>`
      : '<div class="empty-note">No playlists found.</div>';
  }

  const countEl = $('#searchCountTag');
  if (countEl) countEl.textContent = count ? `${count}${r.hasMore ? '+' : ''} results` : '';

  body.innerHTML = gridHtml + (count
    ? `<div id="searchMoreSentinel" class="home-infinite-sentinel"><div id="searchMoreFooter">${searchMoreFooterHtml(r, count)}</div></div>`
    : '');
  if (count) setupSearchInfiniteScroll();
}

async function renderAlbum() {
  set('<div class="loading">Loading album…</div>');
  const tok = S.viewTok;
  try {
    const a = await call('ytm:album', { id: S.params.id });
    if (tok !== S.viewTok || S.view !== 'album') return;
    S.lists['album'] = a.tracks;
    S.renderCtx = 'album';
    const n = a.tracks.length;
    set(ctxHeader({
      type: 'Album', title: a.title,
      meta: `<b>${esc(a.artist)}</b>${a.year ? ' • ' + esc(a.year) : ''} • ${n} song${n === 1 ? '' : 's'}`,
      thumb: a.thumb, listKey: 'album'
    }) + rowsBlock(a.tracks, 'album'));
  } catch (e) {
    if (tok === S.viewTok) set(`<div class="loading">Could not load album: ${esc(e.message)}</div>`);
  }
}

async function renderArtist() {
  set('<div class="loading">Loading artist…</div>');
  const tok = S.viewTok;
  try {
    const a = await call('ytm:artist', { id: S.params.id });
    if (tok !== S.viewTok || S.view !== 'artist') return;
    let html = ctxHeader({
      type: 'Artist', title: a.name, meta: '', thumb: a.thumb, round: true,
      listKey: 'artist-songs', extraActions: ''
    });
    S.lists['artist-songs'] = a.songs;
    if (a.songs.length) html += `<div class="sechead"><h2>Songs</h2></div>` + rowsBlock(a.songs, 'artist-songs');
    if (a.albums.length) html += `<div class="sechead"><h2>Albums</h2></div>` + cardsBlock(a.albums, 'album');
    if (a.singles.length) html += `<div class="sechead"><h2>Singles</h2></div>` + cardsBlock(a.singles, 'album');
    if (a.videos.length) {
      S.lists['artist-videos'] = a.videos;
      html += `<div class="sechead"><h2>Videos</h2></div>` + rowsBlock(a.videos, 'artist-videos');
    }
    set(html);
  } catch (e) {
    if (tok === S.viewTok) set(`<div class="loading">Could not load artist: ${esc(e.message)}</div>`);
  }
}

async function renderYtPlaylist() {
  set('<div class="loading">Loading playlist…</div>');
  const tok = S.viewTok;
  try {
    const p = await call('ytm:playlist', { id: S.params.id });
    if (tok !== S.viewTok || S.view !== 'ytplaylist') return;
    S.lists['ytpl'] = p.tracks;
    const n = p.tracks.length;
    set(ctxHeader({
      type: 'Playlist', title: p.title,
      meta: `<b>${esc(p.owner)}</b> • ${n} song${n === 1 ? '' : 's'}`,
      thumb: p.thumb, listKey: 'ytpl'
    }) + rowsBlock(p.tracks, 'ytpl'));
  } catch (e) {
    if (tok === S.viewTok) set(`<div class="loading">Could not load playlist: ${esc(e.message)}</div>`);
  }
}

function renderLiked() {
  const list = S.store.favorites;
  S.lists['liked'] = list;
  const n = list.length;
  set(ctxHeader({ type: 'Playlist', title: 'Liked Songs', meta: `${n} song${n === 1 ? '' : 's'} you liked`, thumb: list[0] && list[0].thumb, listKey: n ? 'liked' : null }) +
    (n ? rowsBlock(list, 'liked') : '<div class="empty-note">Tap the heart on any song to like it.</div>'));
}

function renderRecent() {
  const list = S.store.recent;
  S.lists['recent'] = list;
  set(ctxHeader({ type: 'History', title: 'Recently Played', meta: `${list.length} track${list.length === 1 ? '' : 's'}`, thumb: list[0] && list[0].thumb, listKey: list.length ? 'recent' : null }) +
    (list.length ? rowsBlock(list, 'recent') : '<div class="empty-note">Songs you play will show up here.</div>'));
}

function renderLocalPl() {
  const pl = S.store.playlists.find(p => p.id === S.params.id);
  if (!pl) { set('<div class="empty-note">Playlist not found.</div>'); return; }
  S.lists['localpl'] = pl.tracks;
  const n = pl.tracks.length;
  const actions = `
    <button class="ghostbtn" data-action="pl-rename" title="Rename">${icon('pencil')} Rename</button>
    <button class="ghostbtn danger" data-action="pl-delete" title="Delete playlist">${icon('trash')} Delete</button>`;
  set(ctxHeader({ type: 'Playlist', title: pl.name, meta: `${n} song${n === 1 ? '' : 's'} • your playlist`, thumb: pl.tracks[0] && pl.tracks[0].thumb, listKey: n ? 'localpl' : null, extraActions: actions }) +
    (n ? rowsBlock(pl.tracks, 'localpl') : '<div class="empty-note">Use the ⋯ menu on any song to add it here.</div>'));
}

// ---------- playback engine ----------
function getAutoplayApi() {
  if (typeof window !== 'undefined' && window.AutoplayHelper) return window.AutoplayHelper;
  return null;
}

function diversifyOrderIndices(indices, queue, prevTrack = null) {
  const api = getAutoplayApi();
  if (!api) {
    const rest = indices.slice();
    for (let i = rest.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [rest[i], rest[j]] = [rest[j], rest[i]];
    }
    return rest;
  }
  const wrapped = indices.map(idx => ({ idx, track: queue[idx] }));
  return api.diversifyItems(wrapped, {
    prevTrack,
    getTrack: (w) => w.track
  }).map(w => w.idx);
}

async function playContext(tracks, start = 0) {
  if (!tracks || !tracks.length) return;
  S.errStreak = 0;
  radioFailStreak = 0;
  radioFailCooldownUntil = 0;
  radioLastSeedKey = '';
  S.searchPool = null;
  S.queue = tracks.map(t => {
    const copy = { ...t };
    delete copy._playNext;
    return copy;
  });
  const safeStart = Math.max(0, Math.min(start | 0, S.queue.length - 1));
  if (settings().shuffle) {
    const rest = [...Array(S.queue.length).keys()].filter(i => i !== safeStart);
    S.order = [safeStart, ...diversifyOrderIndices(rest, S.queue, S.queue[safeStart])];
    S.oi = 0;
  } else {
    S.order = S.queue.map((_, i) => i);
    S.oi = safeStart;
  }
  await playIndex(S.oi);
}

async function playFromSearch(track, searchPool = []) {
  if (!track) return;
  S.errStreak = 0;
  radioFailStreak = 0;
  radioFailCooldownUntil = 0;
  radioLastSeedKey = '';
  S.searchPool = Array.isArray(searchPool) ? searchPool.map(t => ({ ...t })) : [];
  const copy = { ...track };
  delete copy._playNext;
  S.queue = [copy];
  S.order = [0];
  S.oi = 0;
  await playIndex(0);
}

function rebuildOrder() {
  const n = S.queue.length;
  if (!n) { S.order = []; return; }
  const curIdx = (S.oi >= 0 && S.order[S.oi] != null) ? S.order[S.oi] : 0;
  const api = getAutoplayApi();
  if (settings().shuffle) {
    const safeOrder = S.order.length ? S.order : S.queue.map((_, i) => i);
    const safeOi = S.oi >= 0 ? S.oi : 0;
    if (api) {
      S.order = api.buildUpcomingOrder({
        queue: S.queue,
        order: safeOrder,
        oi: safeOi,
        shuffle: true,
        isPinnedFn: (t) => !!(t && t._playNext)
      });
    } else {
      const head = safeOrder.slice(0, safeOi + 1);
      const tail = safeOrder.slice(safeOi + 1);
      const pinned = tail.filter(i => S.queue[i] && S.queue[i]._playNext);
      const unpinned = tail.filter(i => !S.queue[i] || !S.queue[i]._playNext);
      S.order = head.concat(pinned, diversifyOrderIndices(unpinned, S.queue, S.queue[curIdx]));
    }
  } else {
    const upcomingPinned = S.oi >= 0
      ? S.order.slice(S.oi + 1).filter(i => S.queue[i] && S.queue[i]._playNext)
      : [];
    const pinnedSet = new Set(upcomingPinned);
    const base = S.queue.map((_, i) => i).filter(i => !pinnedSet.has(i));
    if (upcomingPinned.length) {
      const curPos = base.indexOf(curIdx);
      const insertAt = curPos >= 0 ? curPos + 1 : 0;
      base.splice(insertAt, 0, ...upcomingPinned);
    }
    S.order = base;
  }
}

// ---------- Adaptive Bandwidth & Next-N Pre-Cache ----------

const netState = {
  effectiveTier: 'high',
  measuredKbps: null,
  lastStatsPollAt: 0,
  recentStalls: [],
  waitingStartedAt: 0,
  preCacheGen: 0,
  preCacheTimer: null,
  preCacheBusy: false,
};

function getNormalizedPreCacheCount() {
  const raw = settings().preCacheCount;
  const n = (raw === undefined || raw === null) ? 5 : Number(raw);
  if (!Number.isFinite(n) || n <= 0) return 0;
  return n >= 8 ? 10 : 5;
}

function getAudioQualityPreference() {
  const raw = String(settings().audioQuality || 'auto').trim().toLowerCase();
  return ['auto', 'low', 'medium', 'high'].includes(raw) ? raw : 'auto';
}

function pruneNetStalls() {
  const cutoff = Date.now() - 120000;
  netState.recentStalls = netState.recentStalls.filter((ts) => ts >= cutoff);
}

function refreshNetworkQuality() {
  const pref = getAudioQualityPreference();
  if (pref !== 'auto') {
    netState.effectiveTier = pref;
    return netState.effectiveTier;
  }
  pruneNetStalls();
  if (typeof navigator !== 'undefined' && navigator.onLine === false) {
    return netState.effectiveTier;
  }
  const conn = (typeof navigator !== 'undefined' && navigator.connection) ? navigator.connection : null;
  if ((conn && conn.saveData) || netState.recentStalls.length >= 2) {
    netState.effectiveTier = 'low';
    return netState.effectiveTier;
  }
  const netType = String((conn && conn.effectiveType) || '').toLowerCase();
  const browserKbps = (conn && typeof conn.downlink === 'number' && conn.downlink > 0) ? conn.downlink * 1000 : null;
  let effectiveKbps = null;
  if (typeof netState.measuredKbps === 'number' && netState.measuredKbps > 0) {
    effectiveKbps = (browserKbps != null && browserKbps < netState.measuredKbps)
      ? (browserKbps * 0.35 + netState.measuredKbps * 0.65)
      : netState.measuredKbps;
  } else if (browserKbps != null) {
    effectiveKbps = browserKbps;
  }

  let nextTier = 'high';
  if (netType === 'slow-2g' || netType === '2g') {
    nextTier = 'low';
  } else if (effectiveKbps != null) {
    const lowDrop = netState.effectiveTier === 'low' ? 500 : 380;
    const highDrop = netState.effectiveTier === 'high' ? 1200 : 1550;
    if (effectiveKbps < lowDrop) nextTier = 'low';
    else if (effectiveKbps < highDrop) nextTier = 'medium';
    else nextTier = 'high';
  } else if (netType === '3g') {
    nextTier = 'medium';
  }

  if (netState.recentStalls.length === 1) {
    if (nextTier === 'high') nextTier = 'medium';
    else if (nextTier === 'medium' && netState.effectiveTier !== 'high') nextTier = 'low';
  }
  netState.effectiveTier = nextTier;
  return nextTier;
}

function getEffectiveQuality() {
  const now = Date.now();
  if (now - netState.lastStatsPollAt > 12000) {
    netState.lastStatsPollAt = now;
    syncProxyNetworkStats().catch(() => {});
  }
  return refreshNetworkQuality();
}

async function syncProxyNetworkStats() {
  try {
    const res = await call('ytm:network-stats');
    if (res && typeof res.throughputKbps === 'number' && res.throughputKbps > 0) {
      netState.measuredKbps = res.throughputKbps;
      refreshNetworkQuality();
      updateNetworkUiStatus();
    }
  } catch {}
}

function recordPlaybackStall() {
  pruneNetStalls();
  netState.recentStalls.push(Date.now());
  refreshNetworkQuality();
  updateNetworkUiStatus();
}

function formatBytesShort(bytes) {
  const b = Number(bytes) || 0;
  if (b < 1024) return `${b} B`;
  if (b < 1024 * 1024) return `${(b / 1024).toFixed(0)} KB`;
  return `${(b / (1024 * 1024)).toFixed(1)} MB`;
}

function formatQualityTierLabel(tier) {
  if (tier === 'low') return 'Low (Data Saver · ≤96 kbps)';
  if (tier === 'medium') return 'Medium (Balanced · 128–160 kbps)';
  return 'High (Best · up to 320 kbps)';
}

function updateNetworkUiStatus() {
  const qEl = $('#networkQualityStatus');
  if (qEl) {
    const online = typeof navigator === 'undefined' || navigator.onLine !== false;
    const speedPart = netState.measuredKbps ? ` · ~${Math.round(netState.measuredKbps)} kbps` : '';
    const pref = getAudioQualityPreference();
    const modeLabel = pref === 'auto' ? 'Auto' : 'Manual';
    qEl.textContent = `${online ? 'Online' : 'Offline'}${speedPart} · ${modeLabel} -> ${formatQualityTierLabel(netState.effectiveTier)}`;
  }
  const pcEl = $('#preCacheStatusText');
  if (pcEl && window.api) {
    call('ytm:precache-stats', { quality: netState.effectiveTier }).then((st) => {
      const targetEl = $('#preCacheStatusText');
      if (!targetEl || !st) return;
      const limit = getNormalizedPreCacheCount();
      if (limit <= 0) {
        targetEl.textContent = `Pre-cache off (${st.count || 0} cached · ${formatBytesShort(st.bytes)})`;
      } else {
        targetEl.textContent = `${st.count || 0} track${(st.count || 0) === 1 ? '' : 's'} ready (${formatBytesShort(st.bytes)})${netState.preCacheBusy ? ' · caching…' : ''}`;
      }
    }).catch(() => {});
  }
}

function cancelQueuePreCache() {
  netState.preCacheGen++;
  if (netState.preCacheTimer) {
    clearTimeout(netState.preCacheTimer);
    netState.preCacheTimer = null;
  }
  netState.preCacheBusy = false;
}

function scheduleQueuePreCache() {
  cancelQueuePreCache();
  const limit = getNormalizedPreCacheCount();
  if (limit <= 0 || !Array.isArray(S.order) || S.oi < 0 || !curAudio || (!curAudio.src && curAudio.paused)) {
    updateNetworkUiStatus();
    return;
  }
  const gen = netState.preCacheGen;
  netState.preCacheTimer = setTimeout(async () => {
    if (gen !== netState.preCacheGen) return;
    const picked = [];
    const seen = new Set();
    const curIdx = S.order[S.oi];
    if (curIdx != null && S.queue[curIdx] && S.queue[curIdx].id) seen.add(S.queue[curIdx].id);
    for (let p = S.oi + 1; p < S.order.length && picked.length < limit; p++) {
      const tr = S.queue[S.order[p]];
      if (!tr || !tr.id || tr.localPath || seen.has(tr.id)) continue;
      seen.add(tr.id);
      picked.push(tr);
    }
    if (!picked.length) return;
    netState.preCacheBusy = true;
    updateNetworkUiStatus();
    try {
      for (const tr of picked) {
        if (gen !== netState.preCacheGen || getNormalizedPreCacheCount() <= 0) break;
        const tier = getEffectiveQuality();
        await call('ytm:precache', {
          id: tr.id,
          title: tr.title,
          artist: tr.artist,
          duration: tr.duration || 0,
          quality: tier,
        }).catch(() => null);
        if (gen !== netState.preCacheGen) break;
        await syncProxyNetworkStats();
        updateNetworkUiStatus();
      }
    } finally {
      if (gen === netState.preCacheGen) {
        netState.preCacheBusy = false;
        updateNetworkUiStatus();
      }
    }
  }, 1400);
}

let radioLoading = false;
let radioInFlight = null;
let radioFailStreak = 0;
let radioFailCooldownUntil = 0;
let radioLastSeedKey = '';
let radioLastAttemptAt = 0;

function collectSeedIdsForRadio(seedTrack) {
  const api = getAutoplayApi();
  const seedIds = [];
  const seenArtists = new Set();
  const seenIds = new Set();
  const addCandidate = (t) => {
    if (!t || !t.id || seenIds.has(t.id) || !/^[A-Za-z0-9_-]{11}$/.test(t.id)) return;
    const aKey = api ? api.primaryArtistKey(t.artist) : String(t.artist || '').trim().toLowerCase();
    if (aKey && seenArtists.has(aKey) && seedIds.length >= 2) return;
    seenIds.add(t.id);
    if (aKey) seenArtists.add(aKey);
    seedIds.push(t.id);
  };
  if (seedTrack) addCandidate(seedTrack);
  for (let i = S.order.length - 1; i >= 0 && seedIds.length < 6; i--) {
    addCandidate(S.queue[S.order[i]]);
  }
  const recent = (S.store && Array.isArray(S.store.recent)) ? S.store.recent : [];
  for (let i = 0; i < recent.length && seedIds.length < 8; i++) {
    addCandidate(recent[i]);
  }
  return seedIds;
}

async function fetchRadioTracks(seedTrack, opts = {}) {
  const force = !!(opts && opts.force);
  if (!settings().radio) return 0;
  if (radioInFlight) return await radioInFlight;

  const fallbackSeed = seedTrack || curTrack() || (S.order.length ? S.queue[S.order[S.order.length - 1]] : null);
  if (!fallbackSeed) return 0;

  const seedKey = `${fallbackSeed.id || fallbackSeed.title || ''}:${S.oi}:${S.order.length}`;
  const now = Date.now();
  if (!force) {
    if (seedKey === radioLastSeedKey && (now - radioLastAttemptAt) < 7000) return 0;
    if (now < radioFailCooldownUntil) return 0;
  }

  radioLoading = true;
  radioLastSeedKey = seedKey;
  radioLastAttemptAt = now;

  radioInFlight = (async () => {
    try {
      const api = getAutoplayApi();
      const tailIdx = S.order.length ? S.order[S.order.length - 1] : -1;
      const tailTrack = (tailIdx >= 0 ? S.queue[tailIdx] : null) || fallbackSeed;
      const existingIds = S.queue.map(t => t && t.id).filter(Boolean);
      const recentOrderTracks = S.order.slice(Math.max(0, S.order.length - 6)).map(i => S.queue[i]).filter(Boolean);
      const recentArtists = recentOrderTracks.map(t => t.artist).filter(Boolean);
      const existingTitleKeys = [];
      if (api) {
        for (const t of S.queue.slice(-30)) {
          if (t && t.title) {
            const k = api.normalizeTitleKey(t.title);
            if (k) existingTitleKeys.push(k);
          }
        }
      }
      const seedIds = collectSeedIdsForRadio(fallbackSeed);

      let res = await call('ytm:radio', {
        id: fallbackSeed.id || '',
        title: fallbackSeed.title || '',
        artist: fallbackSeed.artist || '',
        excludeIds: existingIds,
        excludeTitleKeys: existingTitleKeys,
        recentArtists,
        seedIds,
        limit: 25
      });

      let candidates = Array.isArray(res) ? res : [];
      if (!candidates.length && Array.isArray(S.searchPool) && S.searchPool.length > 1) {
        candidates = S.searchPool;
      }

      const pickDiverse = (pool, idsToExclude, titlesToExclude) => {
        if (api) {
          return api.filterAndDiversify(pool, {
            seedTrack: fallbackSeed,
            existingIds: idsToExclude,
            existingTitleKeys: titlesToExclude,
            prevTrack: tailTrack,
            recentArtists,
            limit: 15
          });
        }
        const ex = new Set(idsToExclude);
        return pool.filter(t => t && t.id && !ex.has(t.id)).slice(0, 15);
      };

      let toAdd = pickDiverse(candidates, existingIds, existingTitleKeys);

      // Marathon session safety net: relax strict full-queue exclusion to last 15 tracks
      if (!toAdd.length && candidates.length) {
        const recentIds = S.order.slice(Math.max(0, S.order.length - 15))
          .map(i => S.queue[i] && S.queue[i].id)
          .filter(Boolean);
        if (tailTrack && tailTrack.id) recentIds.push(tailTrack.id);
        const seedTitleKey = api && fallbackSeed.title ? [api.normalizeTitleKey(fallbackSeed.title)].filter(Boolean) : [];
        toAdd = pickDiverse(candidates, recentIds, seedTitleKey);
      }

      if (!toAdd.length) {
        radioFailStreak++;
        if (radioFailStreak >= 3) {
          radioFailCooldownUntil = Date.now() + 15000;
        }
        return 0;
      }

      radioFailStreak = 0;
      radioFailCooldownUntil = 0;
      const startIdx = S.queue.length;
      const cleanAdded = toAdd.map(t => {
        const copy = { ...t };
        delete copy._playNext;
        return copy;
      });
      S.queue.push(...cleanAdded);
      for (let i = 0; i < cleanAdded.length; i++) {
        S.order.push(startIdx + i);
      }
      renderQueuePanel();
      if (S.fsOpen && S.fsTab === 'queue') renderFsQueue();
      saveLastQueue();
      scheduleQueuePreCache();
      return cleanAdded.length;
    } catch (e) {
      console.error('[radio] fetch error:', e);
      radioFailStreak++;
      if (radioFailStreak >= 3) {
        radioFailCooldownUntil = Date.now() + 15000;
      }
      return 0;
    } finally {
      radioLoading = false;
      radioInFlight = null;
    }
  })();

  return await radioInFlight;
}

// ---------- AutoMix & Song Transitions Engine (Apple Music Style) ----------

function getAutomixDuration(trackDuration) {
  const durSetting = settings().automixDuration;
  // User custom duration selection (1s - 15s)
  if (durSetting && durSetting !== 'auto' && !isNaN(Number(durSetting))) {
    const customSecs = Math.max(1, Math.min(15, Number(durSetting)));
    if (trackDuration && trackDuration > 10) {
      return Math.min(customSecs, Math.max(2, Math.floor(trackDuration * 0.28)));
    }
    return customSecs;
  }

  // Fallback to manual crossfade duration if specifically configured
  if (settings().automixMode === 'crossfade') {
    return Math.max(1, Math.min(15, Number(settings().crossfadeDuration) || 6));
  }

  // Default Best Mix (Apple Music Smart Dynamic Adaptation):
  // Intelligently analyzes track length and tempo dynamics for the optimal blend
  if (!trackDuration || trackDuration < 90) return 5.0;  // Energetic blend for short tracks (<1.5m)
  if (trackDuration < 240) return 7.5;                   // Canonical 7.5s Apple Music sweet spot
  return 9.5;                                           // Deep extended blend for 4+ min tracks
}

function cancelAutoMix() {
  automixS.token++;
  if (automixS.raf) cancelAnimationFrame(automixS.raf);
  automixS.raf = 0;
  if (automixS.timer) clearInterval(automixS.timer);
  automixS.timer = 0;
  if (!automixS.mixing && !automixS.starting) return;
  automixS.starting = false;
  automixS.mixing = false;
  automixS.targetPos = -1;
  try {
    standbyAudio.pause();
    standbyAudio.src = '';
    standbyAudio.volume = 0;
  } catch {}
  if (autoMixEngine) autoMixEngine.resetDeckDsp();
  automixS.preloadedMeta = null;
  automixS.preloadedLyrics = null;
  automixS.preloadedUrls = null;

  const mVol = Math.min(1, Math.max(0, settings().volume ?? 0.8));
  curAudio.volume = mVol;
  const badge = $('#np-mixing-badge');
  if (badge) badge.classList.add('hidden');
  const fsBadge = $('#fs-mixing-badge');
  if (fsBadge) fsBadge.classList.add('hidden');
  const mixBtn = $('#pb-automix');
  if (mixBtn) mixBtn.classList.remove('mixing-glow');
  const fsMixBtn = $('#fs-automix');
  if (fsMixBtn) fsMixBtn.classList.remove('mixing-glow');
}

async function preloadNextTrack(nextPos) {
  if (automixS.preloading || automixS.mixing || automixS.starting) return;
  const nextIdx = S.order[nextPos];
  if (nextIdx == null || !S.queue[nextIdx]) return;
  const t = S.queue[nextIdx];
  if (automixS.preloadedPos === nextPos && automixS.preloadedId === t.id && standbyAudio.src && !standbyAudio.error) return;

  automixS.preloading = true;
  try {
    let urls = [];
    if (t.localPath) {
      urls = ['file:///' + t.localPath.replace(/\\/g, '/')];
    } else {
      const r = await call('ytm:stream', { id: t.id, title: t.title, artist: t.artist, duration: t.duration || 0, quality: getEffectiveQuality() });
      if (r && r.urls && r.urls.length) urls = r.urls;
    }
    if (urls.length && !automixS.mixing && !automixS.starting) {
      standbyAudio.src = urls[0];
      standbyAudio.preload = 'auto';
      standbyAudio.volume = 0;
      standbyAudio.load();
      automixS.preloadedPos = nextPos;
      automixS.preloadedId = t.id;
      automixS.preloadedUrls = urls;
      console.log('[automix] pre-buffered next track on standby deck:', t.title);

      // Pre-analyze DSP & pre-fetch lyrics in memory
      if (settings().automix && typeof AutoMix !== 'undefined') {
        initAutoMixEngine();
        autoMixAnalyzer.analyze({ id: t.id, title: t.title, artist: t.artist, localPath: t.localPath, durationSec: t.duration || 180 })
          .then(meta => { automixS.preloadedMeta = meta; })
          .catch(() => {});
        call('ytm:lyrics', { track: t })
          .then(res => {
            if (res && (res.synced || res.plain)) {
              automixS.preloadedLyrics = res;
            }
          })
          .catch(() => {});
      }
    }
  } catch (err) {
    console.log('[automix] preload error:', (err && err.message) || err);
  } finally {
    automixS.preloading = false;
  }
}

async function startAutoMix(nextPos, isQuick = false) {
  if (automixS.mixing || automixS.starting) return;
  const nextIdx = S.order[nextPos];
  if (nextIdx == null || !S.queue[nextIdx]) return;
  const nextTrack = S.queue[nextIdx];
  const curT = curTrack();

  const mixToken = ++automixS.token;
  automixS.starting = true;
  automixS.targetPos = nextPos;

  initAutoMixEngine();

  // If standbyAudio doesn't have the next track preloaded, load it now
  let candidateUrls = (automixS.preloadedPos === nextPos && automixS.preloadedId === nextTrack.id && Array.isArray(automixS.preloadedUrls))
    ? [...automixS.preloadedUrls]
    : [];
  if (automixS.preloadedPos !== nextPos || automixS.preloadedId !== nextTrack.id || !standbyAudio.src || standbyAudio.error) {
    try {
      if (nextTrack.localPath) {
        candidateUrls = ['file:///' + nextTrack.localPath.replace(/\\/g, '/')];
      } else {
        const r = await call('ytm:stream', { id: nextTrack.id, title: nextTrack.title, artist: nextTrack.artist, duration: nextTrack.duration || 0, quality: getEffectiveQuality() });
        if (automixS.token !== mixToken) return;
        if (r && r.urls && r.urls.length) candidateUrls = r.urls;
      }
      if (!candidateUrls.length) {
        automixS.starting = false;
        automixS.targetPos = -1;
        automixS.failedForId = (curT && curT.id) ? curT.id : null;
        if (curAudio.ended || (curAudio.duration && curAudio.duration - curAudio.currentTime <= 0.8)) {
          if (S.curTrack && curT && S.curTrack.id === curT.id) playIndex(nextPos);
        }
        return;
      }
      standbyAudio.src = candidateUrls[0];
      standbyAudio.preload = 'auto';
      standbyAudio.load();
      automixS.preloadedPos = nextPos;
      automixS.preloadedId = nextTrack.id;
      automixS.preloadedUrls = candidateUrls;
    } catch {
      if (automixS.token !== mixToken) return;
      automixS.starting = false;
      automixS.targetPos = -1;
      automixS.failedForId = (curT && curT.id) ? curT.id : null;
      if (curAudio.ended || (curAudio.duration && curAudio.duration - curAudio.currentTime <= 0.8)) {
        playIndex(nextPos);
      }
      return;
    }
  }

  if (automixS.token !== mixToken) return;

  // Determine mix decision: sequential album vs beat-match vs equal-power crossfade
  const isSequential = !!(curT && nextTrack && curT.album && nextTrack.album &&
    curT.album.toLowerCase() === nextTrack.album.toLowerCase() &&
    curT.albumIndex != null && nextTrack.albumIndex != null &&
    nextTrack.albumIndex === curT.albumIndex + 1);

  let decision = null;
  if (autoMixEngine && !isQuick) {
    decision = autoMixEngine.makeMixDecision(
      curT ? { id: curT.id, title: curT.title, artist: curT.artist, album: curT.album, durationSec: curAudio.duration || 180 } : null,
      { id: nextTrack.id, title: nextTrack.title, artist: nextTrack.artist, album: nextTrack.album, durationSec: nextTrack.duration || 180 },
      automixS.curMeta || null,
      automixS.preloadedMeta || null,
      isSequential,
      {
        mode: settings().automixMode || 'smart',
        style: settings().automixStyle || 'smart',
        durationSetting: settings().automixDuration || 'auto',
        crossfadeDuration: settings().crossfadeDuration || 6
      }
    );
  }

  const duration = isQuick ? 1.5 : (decision ? decision.durationSec : getAutomixDuration(curAudio.duration));

  // Apply speed, pitch lock and cue in (only seek cueIn once metadata is ready so streams start immediately)
  const targetRate = (decision && decision.tempoRatio) ? decision.tempoRatio : (curAudio.playbackRate || 1.0);
  standbyAudio.playbackRate = targetRate;
  standbyAudio.preservesPitch = true;
  standbyAudio.volume = 0;
  const desiredCueIn = (decision && decision.cueInSec) ? Math.min(2.4, decision.cueInSec) : 0;
  if (desiredCueIn > 0 && standbyAudio.readyState >= 1) {
    try { standbyAudio.currentTime = desiredCueIn; } catch {}
  }

  let playedOk = false;
  for (let uIdx = 0; uIdx < Math.max(1, candidateUrls.length); uIdx++) {
    if (uIdx > 0) {
      standbyAudio.src = candidateUrls[uIdx];
      standbyAudio.load();
    }
    try {
      await standbyAudio.play();
      playedOk = true;
      break;
    } catch (err) {
      console.log(`[automix] standby play attempt ${uIdx + 1} failed:`, (err && err.message) || err);
      if (automixS.token !== mixToken) return;
    }
  }

  if (automixS.token !== mixToken) {
    try { standbyAudio.pause(); standbyAudio.src = ''; } catch {}
    return;
  }

  const mVol = Math.min(1, Math.max(0, settings().volume ?? 0.8));

  if (!playedOk) {
    automixS.starting = false;
    automixS.mixing = false;
    automixS.targetPos = -1;
    automixS.failedForId = (curT && curT.id) ? curT.id : null;
    curAudio.volume = mVol;
    if (curAudio.ended || (curAudio.duration && curAudio.duration - curAudio.currentTime <= 0.8)) {
      playIndex(nextPos);
    }
    return;
  }

  automixS.starting = false;
  automixS.mixing = true;
  automixS.startTime = performance.now();
  automixS.duration = duration;
  automixS.progress = 0;
  automixS.swappedMeta = false;
  automixS.quick = isQuick;

  // Visual cues: "MIXING" badge on playerbar thumbnail + pulsing glow on automix button
  const badge = $('#np-mixing-badge');
  if (badge) badge.classList.remove('hidden');
  const fsBadge = $('#fs-mixing-badge');
  if (fsBadge) fsBadge.classList.remove('hidden');
  const mixBtn = $('#pb-automix');
  if (mixBtn) mixBtn.classList.add('mixing-glow');
  const fsMixBtn = $('#fs-automix');
  if (fsMixBtn) fsMixBtn.classList.add('mixing-glow');

  if (automixS.raf) cancelAnimationFrame(automixS.raf);
  if (automixS.timer) clearInterval(automixS.timer);

  let lastMixStepAt = 0;
  let mixStepRunning = false;
  function mixStep(now) {
    if (mixStepRunning || !automixS.mixing || automixS.token !== mixToken) return;
    mixStepRunning = true;
    lastMixStepAt = now;
    try {
      const elapsed = (now - automixS.startTime) / 1000;
      const p = Math.min(1, Math.max(0, elapsed / automixS.duration));
      automixS.progress = p;

      // Apply DSP transition step (bass swap, equal-power curve, tempo normalization)
      const curDeckId = (curAudio === deckA) ? 'deckA' : 'deckB';
      const standbyDeckId = (standbyAudio === deckA) ? 'deckA' : 'deckB';

      if (autoMixEngine && decision) {
        autoMixEngine.applyTransitionStep(curDeckId, standbyDeckId, p, decision, mVol);
      } else {
        const outCurve = Math.pow(Math.cos(p * (Math.PI * 0.5)), 0.95);
        const inCurve = Math.pow(Math.sin(p * (Math.PI * 0.5)), 0.85);
        const energyBoost = 1.0 + 0.08 * Math.sin(p * Math.PI);
        curAudio.volume = curAudio.ended ? 0 : Math.max(0, Math.min(1, mVol * outCurve * energyBoost));
        standbyAudio.volume = Math.max(0, Math.min(1, mVol * inCurve * energyBoost));
      }

      // Single-fire AutoMix midpoint handoff at t = 0.5 (never flickers twice)
      if (p >= 0.5 && !automixS.swappedMeta) {
        automixS.swappedMeta = true;
        window.__mymusicMidpointSwaps = (window.__mymusicMidpointSwaps || 0) + 1;
        if (typeof dynLyricsRenderer !== 'undefined' && dynLyricsRenderer) {
          dynLyricsRenderer.triggerExitOnCurrent();
        }
        if (typeof tabDynRenderer !== 'undefined' && tabDynRenderer) {
          tabDynRenderer.triggerExitOnCurrent();
        }
        S.oi = nextPos;
        S.curTrack = nextTrack;
        setNowPlaying(nextTrack, {
          preloadedLyrics: automixS.preloadedLyrics || undefined,
          fromMidpointHandoff: true
        });
        renderQueuePanel();

        const npThumb = $('#np-thumb');
        if (npThumb) {
          npThumb.classList.add('mixing-dissolve');
          setTimeout(() => npThumb.classList.remove('mixing-dissolve'), 550);
        }
        const fsThumb = $('#fs-thumb');
        if (fsThumb) {
          fsThumb.classList.add('mixing-dissolve');
          setTimeout(() => fsThumb.classList.remove('mixing-dissolve'), 550);
        }
      }

      // If standby errors or stops before midpoint while current deck is healthy,
      // abort the mix cleanly so the current song finishes without skipping.
      if (!automixS.swappedMeta && (standbyAudio.error || standbyAudio.paused) && !curAudio.paused && !curAudio.ended) {
        automixS.failedForId = (curT && curT.id) ? curT.id : null;
        cancelAutoMix();
        return;
      }

      if (p < 1 && S.playing && (!curAudio.paused || !standbyAudio.paused)) {
        if (!document.hidden) {
          automixS.raf = requestAnimationFrame(mixStep);
        } else {
          automixS.raf = 0;
        }
      } else if (p >= 1 || (S.playing && !standbyAudio.paused && !standbyAudio.error)) {
        finishAutoMix(nextPos, nextTrack);
      } else {
        if (!automixS.swappedMeta && curT && curT.id) {
          automixS.failedForId = curT.id;
        }
        cancelAutoMix();
      }
    } finally {
      mixStepRunning = false;
    }
  }

  // Keep AutoMix advancing smoothly even when window is minimized or hidden (rAF paused).
  automixS.timer = setInterval(() => {
    if (!automixS.mixing || automixS.token !== mixToken) {
      clearInterval(automixS.timer);
      automixS.timer = 0;
      return;
    }
    const now = performance.now();
    if (document.hidden || (now - lastMixStepAt) >= 45) {
      mixStep(now);
    }
  }, 40);

  if (!document.hidden) {
    automixS.raf = requestAnimationFrame(mixStep);
  }
}

function finishAutoMix(nextPos, nextTrack) {
  if (automixS.raf) cancelAnimationFrame(automixS.raf);
  automixS.raf = 0;
  if (automixS.timer) clearInterval(automixS.timer);
  automixS.timer = 0;
  automixS.starting = false;
  automixS.mixing = false;
  automixS.targetPos = -1;

  const mVol = Math.min(1, Math.max(0, settings().volume ?? 0.8));

  // Stop and clean the outgoing deck
  try {
    curAudio.pause();
    curAudio.src = '';
    curAudio.volume = 0;
  } catch {}

  // Swap decks: standbyAudio becomes curAudio
  const oldActive = curAudio;
  curAudio = standbyAudio;
  standbyAudio = oldActive;
  audio = curAudio;

  // Ensure incoming deck is at full master volume and neutral DSP
  curAudio.volume = mVol;
  curAudio.playbackRate = 1.0;
  if (autoMixEngine) {
    autoMixEngine.resetDeckDsp();
  }
  if (curAudio.paused && S.playing) {
    curAudio.play().catch(() => {});
  }

  // Update playback state cleanly (exact position for nextTrack without double-skipping)
  let resolvedPos = nextPos;
  if (S.order[resolvedPos] == null || S.queue[S.order[resolvedPos]]?.id !== nextTrack.id) {
    const foundPos = S.order.findIndex(idx => S.queue[idx]?.id === nextTrack.id);
    if (foundPos >= 0) resolvedPos = foundPos;
  }
  S.oi = resolvedPos;
  if (nextTrack && nextTrack._playNext) delete nextTrack._playNext;
  S.curTrack = nextTrack;
  S.playToken++;
  saveLastQueue();
  recordListening(nextTrack, curAudio.duration || 0);

  // Midpoint handoff already committed metadata, theme, carousel & lyrics once; only fallback if skipped
  if (!automixS.swappedMeta) {
    setNowPlaying(nextTrack, { preloadedLyrics: automixS.preloadedLyrics || undefined });
  }
  renderQueuePanel();

  // Hide mixing UI indicators
  const badge = $('#np-mixing-badge');
  if (badge) badge.classList.add('hidden');
  const fsBadge = $('#fs-mixing-badge');
  if (fsBadge) fsBadge.classList.add('hidden');
  const mixBtn = $('#pb-automix');
  if (mixBtn) mixBtn.classList.remove('mixing-glow');
  const fsMixBtn = $('#fs-automix');
  if (fsMixBtn) fsMixBtn.classList.remove('mixing-glow');

  // Re-tap spectrum tap for visualizers on the new active deck
  ensureTap();

  // Reset preload state for the next track
  automixS.failedForId = null;
  automixS.curMeta = automixS.preloadedMeta;
  automixS.preloadedPos = -1;
  automixS.preloadedId = null;
  automixS.preloadedUrls = null;
  automixS.preloadedMeta = null;
  automixS.preloadedLyrics = null;

  // If nearing the end of the queue, prefetch radio
  if (settings().repeat === 'off' && settings().radio && S.oi >= S.order.length - 1) {
    fetchRadioTracks(nextTrack).catch(() => {});
  }
}

function handleAutomixTimeupdate(ct, d) {
  if (!settings().automix || S.seeking || automixS.mixing || automixS.starting) return;

  const t = curTrack();
  if (t && t.id && automixS.failedForId === t.id) return;
  const metaDur = (t && t.duration && t.duration > 10) ? t.duration : 0;
  // Prefer actual HTMLAudioElement stream duration so metadata overestimates never make AutoMix miss EOF
  const effectiveDuration = (Number.isFinite(d) && d > 15) ? d : metaDur;
  if (!Number.isFinite(effectiveDuration) || effectiveDuration <= 15) return;

  // Crucial guard: Never trigger AutoMix in the first 72% of a track
  if (ct < effectiveDuration * 0.72) return;

  const remain = effectiveDuration - ct;
  if (remain <= 0) return;

  let nextPos = S.oi + 1;
  if (nextPos >= S.order.length) {
    if (settings().repeat === 'all') {
      nextPos = 0;
    } else if (settings().radio) {
      if (remain <= 35 && t) {
        fetchRadioTracks(t).catch(() => {});
      }
      return;
    } else {
      return;
    }
  }

  // 1. Lookahead pre-buffering (26s before track end so stream is ready on slow networks)
  if (remain <= 26 && !automixS.preloading && (automixS.preloadedPos !== nextPos || standbyAudio.error)) {
    preloadNextTrack(nextPos);
  }

  // 2. Trigger AutoMix transition (duration + early quiet-outro energy sensing)
  if (remain > 0.35) {
    const targetPos = settings().repeat === 'one' ? S.oi : nextPos;
    const mixDur = getAutomixDuration(effectiveDuration);
    const triggerLead = (effectiveDuration > 120) ? 1.5 : 0.9;
    let quietOutroTrigger = false;
    if (remain <= Math.min(18, mixDur + 6.5) && remain > mixDur + triggerLead && autoMixEngine && autoMixEngine.analyser) {
      try {
        if (!automixS._rmsBuf) automixS._rmsBuf = new Uint8Array(autoMixEngine.analyser.fftSize || 2048);
        autoMixEngine.analyser.getByteTimeDomainData(automixS._rmsBuf);
        let sumSq = 0;
        const buf = automixS._rmsBuf;
        for (let i = 0; i < buf.length; i += 4) {
          const v = (buf[i] - 128) / 128;
          sumSq += v * v;
        }
        const rms = Math.sqrt(sumSq / (buf.length / 4));
        automixS._quietCount = (rms < 0.032) ? ((automixS._quietCount || 0) + 1) : 0;
        if (automixS._quietCount >= 4) quietOutroTrigger = true;
      } catch {}
    } else {
      automixS._quietCount = 0;
    }
    if (remain <= (mixDur + triggerLead) || quietOutroTrigger) {
      automixS._quietCount = 0;
      console.log(`[automix] starting ${mixDur}s DJ AutoMix (${remain.toFixed(1)}s remain${quietOutroTrigger ? ', quiet-outro' : ''})`);
      startAutoMix(targetPos, false);
    }
  }
}

function setAutomix(on) {
  settings().automix = !!on;
  automixS.failedForId = null;
  updateShuffleRepeatBtns();
  saveSettings();
  mutate({ type: 'settings.set', patch: { automix: !!on } });
  const durLabel = (!settings().automixDuration || settings().automixDuration === 'auto') ? 'Auto (Best Mix)' : `${settings().automixDuration}s`;
  toast('AutoMix ' + (settings().automix ? `enabled (Apple Music ${durLabel})` : 'disabled'));
}

async function playIndex(pos) {
  cancelAutoMix();
  automixS.failedForId = null;
  S._userPaused = false;
  S._prewarmedId = null;
  const idx = S.order[pos];
  if (idx == null || !S.queue[idx]) return;
  S.oi = pos;
  const t = S.queue[idx];
  if (t._playNext) delete t._playNext;
  const token = ++S.playToken;
  S.curUrls = null; S.curUrlIdx = 0; S.curTrack = t;
  if (typeof curAudio._pendingSeekCleanup === 'function') {
    curAudio._pendingSeekCleanup();
    curAudio._pendingSeekCleanup = null;
  }
  curAudio._loadToken = (curAudio._loadToken || 0) + 1;
  curAudio._lastGoodTime = 0;
  curAudio._lastGoodTrackId = t.id;
  curAudio._requestedResumeSec = 0;
  curAudio._recoverAnchorSec = null;
  curAudio._resetRetriedForToken = 0;
  curAudio._errRetry = 0;

  setNowPlaying(t);
  renderQueuePanel();
  saveLastQueue();

  if (settings().automix && typeof AutoMix !== 'undefined') {
    initAutoMixEngine();
    autoMixAnalyzer.analyze({ id: t.id, title: t.title, artist: t.artist, localPath: t.localPath, durationSec: t.duration || 180 })
      .then(meta => { automixS.curMeta = meta; })
      .catch(() => {});
  }

  // Prefetch radio tracks in the background if nearing the queue end
  if (settings().repeat === 'off' && settings().radio && pos >= S.order.length - 1) {
    fetchRadioTracks(t).catch(() => {});
  }

  if (t.localPath) {
    S.curUrls = ['file:///' + t.localPath.replace(/\\/g, '/')];
    startUrl(0);
    return;
  }

  try {
    cancelQueuePreCache();
    const r = await call('ytm:stream', { id: t.id, title: t.title, artist: t.artist, duration: t.duration || 0, quality: getEffectiveQuality() });
    if (token !== S.playToken) return;
    S.curUrls = r.urls;
    startUrl(0);
    scheduleQueuePreCache();

    if (settings().automix && typeof AutoMix !== 'undefined') {
      initAutoMixEngine();
      autoMixAnalyzer.analyze({ id: t.id, title: t.title, artist: t.artist, localPath: t.localPath, durationSec: t.duration || 180 })
        .then(meta => { automixS.curMeta = meta; })
        .catch(() => {});
    }
  } catch (e) {
    if (token !== S.playToken) return;
    S.playing = false;
    updatePlayBtn();
    if (S.order.length > 1 && ++S.errStreak <= 3) {
      toast('Could not play "' + t.title + '" — skipping');
      setTimeout(() => { if (token === S.playToken) next(true); }, 400);
    } else {
      toast('Could not play "' + t.title + '" — check network and tap play to retry');
    }
  }
}

function clearRecoverySeekState(el) {
  if (!el) return;
  el._requestedResumeSec = 0;
  el._recoverAnchorSec = null;
  el._resetRetriedForToken = 0;
}

function getResumeTimeSec(audioEl, track) {
  const cur = (audioEl && Number.isFinite(audioEl.currentTime)) ? audioEl.currentTime : 0;
  if (cur > 1.5) return cur;
  if (audioEl && track && audioEl._lastGoodTrackId === track.id && audioEl._lastGoodTime > 1.5) {
    return audioEl._lastGoodTime;
  }
  if (audioEl && audioEl._recoverAnchorSec > 1.5) {
    return audioEl._recoverAnchorSec;
  }
  if (audioEl && audioEl._requestedResumeSec > 1.5) {
    return audioEl._requestedResumeSec;
  }
  return cur > 0 ? cur : 0;
}

function startUrl(i, resumeSec = 0) {
  if (!S.curUrls || i >= S.curUrls.length) {
    S.playing = false;
    updatePlayBtn();
    toast('Playback failed — try another track');
    return;
  }
  const el = curAudio;
  if (typeof el._pendingSeekCleanup === 'function') {
    el._pendingSeekCleanup();
    el._pendingSeekCleanup = null;
  }
  const loadToken = (el._loadToken = (el._loadToken || 0) + 1);
  const targetSec = Math.max(0, Number(resumeSec) || 0);
  el._requestedResumeSec = targetSec;
  S.curUrlIdx = i;
  el.volume = Math.min(1, Math.max(0, settings().volume ?? 0.8));

  const applyResumeSeek = () => {
    if (el._loadToken !== loadToken || targetSec <= 1) return;
    try {
      const dur = el.duration;
      const maxSeek = (Number.isFinite(dur) && dur > 1) ? Math.max(0, dur - 0.5) : targetSec;
      el.currentTime = Math.min(targetSec, maxSeek);
    } catch {}
  };

  el.src = S.curUrls[i];
  if (targetSec > 1) {
    const onCanPlay = () => {
      el.removeEventListener('canplay', onCanPlay);
      if (el._loadToken === loadToken && el._requestedResumeSec > 1 && el.currentTime < Math.max(1, targetSec - 3)) {
        applyResumeSeek();
      }
    };
    const onMeta = () => {
      el.removeEventListener('loadedmetadata', onMeta);
      if (el._loadToken !== loadToken) return;
      applyResumeSeek();
      el.play().catch(() => { /* error event handles fallback */ });
      if (el._requestedResumeSec > 1 && el.currentTime < Math.max(1, targetSec - 3)) {
        el.addEventListener('canplay', onCanPlay);
      } else {
        el._pendingSeekCleanup = null;
      }
    };
    el._pendingSeekCleanup = () => {
      el.removeEventListener('loadedmetadata', onMeta);
      el.removeEventListener('canplay', onCanPlay);
    };
    el.addEventListener('loadedmetadata', onMeta);
    try { el.load(); } catch {}
    return;
  }
  el.play().catch(() => { /* error event handles fallback */ });
}

function togglePlay() {
  if (!S.queue.length) return;
  if (!curAudio.src) { playIndex(S.oi < 0 ? 0 : S.oi); return; }
  if (curAudio.paused) {
    S._userPaused = false;
    resumeAllAudioContexts();
    curAudio.play().catch(() => {});
    if (automixS.mixing && standbyAudio.src && standbyAudio.paused) {
      standbyAudio.play().catch(() => {});
    }
  } else {
    S._userPaused = true;
    curAudio.pause();
    if (automixS.mixing && standbyAudio.src && !standbyAudio.paused) {
      standbyAudio.pause();
    }
  }
}

async function next(auto = false) {
  if (!S.order.length) return;
  if (!auto) {
    radioFailStreak = 0;
    radioFailCooldownUntil = 0;
  }
  if (!auto && (automixS.mixing || automixS.starting) && automixS.targetPos >= 0) {
    const tPos = automixS.targetPos;
    const swapped = automixS.swappedMeta;
    cancelAutoMix();
    if (!swapped) {
      playIndex(tPos);
      return;
    }
    S.oi = tPos;
  }
  if (auto && settings().repeat === 'one') {
    if (settings().automix) {
      startAutoMix(S.oi, false);
      return;
    }
    clearRecoverySeekState(curAudio);
    curAudio.currentTime = 0;
    curAudio.play().catch(() => {});
    return;
  }
  let pos = S.oi + 1;
  if (pos >= S.order.length) {
    if (settings().repeat === 'all') {
      pos = 0;
    } else if (settings().radio) {
      const seed = curTrack() || (S.queue.length ? S.queue[S.order[S.order.length - 1]] : null);
      toast('Finding similar songs…');
      const added = await fetchRadioTracks(seed, { force: true });
      if (added > 0 && pos < S.order.length) {
        if (settings().automix && !auto && S.playing && curAudio.currentTime > 2) {
          startAutoMix(pos, true);
        } else {
          cancelAutoMix();
          playIndex(pos);
        }
        return;
      } else {
        cancelAutoMix();
        curAudio.pause();
        curAudio.currentTime = curAudio.duration || 0;
        return;
      }
    } else {
      cancelAutoMix();
      curAudio.pause();
      curAudio.currentTime = curAudio.duration || 0;
      return;
    }
  }

  // Smooth Next Track transition when AutoMix is enabled
  if (!auto && settings().automix && S.playing && curAudio.currentTime > 2) {
    startAutoMix(pos, true);
  } else {
    cancelAutoMix();
    playIndex(pos);
  }
}

function prev() {
  cancelAutoMix();
  if (!S.order.length) return;
  if (curAudio.currentTime > 3) { clearRecoverySeekState(curAudio); curAudio.currentTime = 0; return; }
  let pos = S.oi - 1;
  if (pos < 0) pos = settings().repeat === 'all' ? S.order.length - 1 : 0;
  playIndex(pos);
}

function setShuffle(on) {
  settings().shuffle = !!on;
  const curIdx = S.order[S.oi];
  rebuildOrder();
  S.oi = Math.max(0, S.order.indexOf(curIdx));
  updateShuffleRepeatBtns();
  renderQueuePanel();
  if (S.fsOpen && S.fsTab === 'queue') renderFsQueue();
  if (!automixS.mixing && !automixS.starting) {
    automixS.preloadedPos = -1;
    automixS.preloadedId = null;
    automixS.preloadedUrls = null;
  }
  scheduleQueuePreCache();
  saveSettings();
}

function setRepeat(mode) {
  settings().repeat = mode;
  updateShuffleRepeatBtns();
  saveSettings();
}

function setRadio(on) {
  settings().radio = !!on;
  radioFailStreak = 0;
  radioFailCooldownUntil = 0;
  updateShuffleRepeatBtns();
  saveSettings();
  toast('Autoplay ' + (settings().radio ? 'enabled' : 'disabled'));
  if (settings().radio && S.oi >= S.order.length - 1) {
    const seed = curTrack() || (S.queue.length ? S.queue[S.order[S.order.length - 1]] : null);
    if (seed) fetchRadioTracks(seed, { force: true }).catch(() => {});
  }
}

function updateShuffleRepeatBtns() {
  $('#pb-shuffle').classList.toggle('on', !!settings().shuffle);
  const r = settings().repeat;
  const btn = $('#pb-repeat');
  btn.classList.toggle('on', r !== 'off');
  btn.title = 'Repeat: ' + r;
  btn.innerHTML = icon('repeat') + (r === 'one' ? '<span class="rep1">1</span>' : '');

  const radioBtn = $('#pb-radio');
  if (radioBtn) {
    const on = !!settings().radio;
    radioBtn.classList.toggle('on', on);
    radioBtn.title = 'Autoplay / Radio: ' + (on ? 'On' : 'Off');
  }
  const qRadio = $('#q-radio-toggle');
  if (qRadio) {
    const on = !!settings().radio;
    qRadio.classList.toggle('on', on);
  }

  const durLabel = (!settings().automixDuration || settings().automixDuration === 'auto')
    ? 'Auto (Best Mix)'
    : `${settings().automixDuration}s`;

  const mixBtn = $('#pb-automix');
  if (mixBtn) {
    const on = !!settings().automix;
    mixBtn.classList.toggle('on', on);
    mixBtn.title = 'AutoMix: ' + (on ? `Apple Music (${durLabel})` : 'Off');
  }
  const qMix = $('#q-automix-toggle');
  if (qMix) {
    const on = !!settings().automix;
    qMix.classList.toggle('on', on);
    const shortLabel = (!settings().automixDuration || settings().automixDuration === 'auto') ? 'Auto' : `${settings().automixDuration}s`;
    qMix.innerHTML = `${icon('automix')} AutoMix <span class="q-automix-dur-tag">${on ? shortLabel : 'Off'}</span>`;
  }

  const fsShuffle = $('#fs-shuffle');
  if (fsShuffle) fsShuffle.classList.toggle('on', !!settings().shuffle);
  const fsRepeat = $('#fs-repeat');
  if (fsRepeat) {
    fsRepeat.classList.toggle('on', r !== 'off');
    fsRepeat.title = 'Repeat: ' + r;
    fsRepeat.innerHTML = icon('repeat') + (r === 'one' ? '<span class="rep1">1</span>' : '');
  }
  const fsMix = $('#fs-automix');
  if (fsMix) {
    const on = !!settings().automix;
    fsMix.classList.toggle('on', on);
    fsMix.title = 'AutoMix: ' + (on ? `Apple Music (${durLabel})` : 'Off');
  }
}

function updatePlayBtn() {
  $('#pb-play').innerHTML = icon(S.playing ? 'pause' : 'play');
  const fsPlay = $('#fs-play');
  if (fsPlay) fsPlay.innerHTML = icon(S.playing ? 'pause' : 'play');
  if (S.view === 'home' && typeof updateHomeHeroAndCarouselDom === 'function') updateHomeHeroAndCarouselDom();
  if (S.view === 'lyrics' && typeof renderLyricsTabMusicHeader === 'function') renderLyricsTabMusicHeader(curTrack());
  if (typeof syncHudOverlay === 'function') syncHudOverlay(true);
}

function upgradeThumbUrl(url, highRes = true) {
  if (!url || typeof url !== 'string') return '';
  // 1. Google User Content & GGPHT (YouTube Music album art, artist portraits, playlists)
  if (/googleusercontent\.com|ggpht\.com/i.test(url)) {
    if (/=w\d+-h\d+/i.test(url)) {
      return url.replace(/=w\d+-h\d+[^?]*/i, highRes ? '=w1024-h1024-l90-rj' : '=w720-h720-l90-rj');
    }
    if (/=s\d+/i.test(url)) {
      return url.replace(/=s\d+[^?]*/i, highRes ? '=s1024-l90-rj' : '=s720-l90-rj');
    }
    return url;
  }
  // 2. JioSaavn CDN artwork
  if (/saavncdn\.com/i.test(url)) {
    return url.replace(/(?:50x50|150x150|250x250)/g, '500x500').replace(/^http:\/\//i, 'https://');
  }
  // 3. YouTube video thumbnails (i.ytimg.com / img.youtube.com) — prefer HD maxresdefault / sddefault
  if (/ytimg\.com|youtube\.com\/vi/i.test(url)) {
    const clean = url.split('?')[0];
    return clean.replace(
      /\/(?:default|mqdefault|hqdefault|sddefault)\.jpg$/i,
      highRes ? '/maxresdefault.jpg' : '/sddefault.jpg'
    );
  }
  return url;
}

function getPlayerbarThumbUrl(url) {
  if (!url || typeof url !== 'string') return '';
  if (/googleusercontent\.com|ggpht\.com/i.test(url)) {
    if (/=w\d+-h\d+/i.test(url)) return url.replace(/=w\d+-h\d+[^?]*/i, '=w720-h720-l90-rj');
    if (/=s\d+/i.test(url)) return url.replace(/=s\d+[^?]*/i, '=s720-l90-rj');
  }
  if (/saavncdn\.com/i.test(url)) {
    return url.replace(/(?:50x50|150x150|250x250)/g, '500x500').replace(/^http:\/\//i, 'https://');
  }
  if (/ytimg\.com|youtube\.com\/vi/i.test(url)) {
    return upgradeThumbUrl(url.split('?')[0], false);
  }
  return url;
}

function getFullscreenThumbUrl(url) {
  if (!url || typeof url !== 'string') return '';
  // Google User Content (YTM album art): upgrade to maximum 1200x1200
  if (/googleusercontent\.com|ggpht\.com/i.test(url)) {
    if (/=w\d+-h\d+/i.test(url)) return url.replace(/=w\d+-h\d+[^?]*/i, '=w1200-h1200-l90-rj');
    if (/=s\d+/i.test(url)) return url.replace(/=s\d+[^?]*/i, '=s1200-l90-rj');
  }
  // YouTube video thumb: try 1280x720 / 1080p maxresdefault
  if (/ytimg\.com|youtube\.com\/vi/i.test(url)) {
    const clean = url.split('?')[0];
    const match = clean.match(/\/vi\/([a-zA-Z0-9_-]{11})\//);
    if (match && match[1]) {
      return `https://i.ytimg.com/vi/${match[1]}/maxresdefault.jpg`;
    }
  }
  return upgradeThumbUrl(url, true);
}

// In-memory image cache to ensure instant (0ms) thumbnail transitions
const thumbCache = new Map();

function preloadThumb(url) {
  if (!url || typeof url !== 'string' || thumbCache.has(url)) return;
  const img = new Image();
  img.crossOrigin = 'anonymous';
  img.decoding = 'async';
  img.src = url;
  img.onload = () => {
    thumbCache.set(url, img);
    if (thumbCache.size > 200) {
      const first = thumbCache.keys().next().value;
      thumbCache.delete(first);
    }
  };
}

function preloadQueueThumbs() {
  if (!S.queue || !S.queue.length || !S.order) return;
  const nextIndices = S.order.slice(S.oi + 1, S.oi + 6);
  for (const idx of nextIndices) {
    const track = S.queue[idx];
    if (track && track.thumb) {
      preloadThumb(getPlayerbarThumbUrl(track.thumb));
    } else if (track && track.id && /^[A-Za-z0-9_-]{11}$/.test(track.id)) {
      track.thumb = `https://i.ytimg.com/vi/${track.id}/maxresdefault.jpg`;
      preloadThumb(track.thumb);
    }
  }
}

function setNowPlaying(t, opts = false) {
  const restoreOnly = typeof opts === 'boolean' ? opts : !!(opts && opts.restoreOnly);
  const preloadedLyrics = (opts && typeof opts === 'object' && opts.preloadedLyrics) ? opts.preloadedLyrics : null;
  if (!t) return;
  if (!t.thumb && t.id && /^[A-Za-z0-9_-]{11}$/.test(t.id)) {
    t.thumb = `https://i.ytimg.com/vi/${t.id}/maxresdefault.jpg`;
  }
  if (t.thumb) t.thumb = upgradeThumbUrl(t.thumb, true);

  const isTrackChange = S.lyricsId !== t.id;
  if (isTrackChange) {
    S.lyrics = preloadedLyrics || null;
    S.lyricsId = t.id;
    S._lastLy = -1;
    S._lastFsLy = -1;
    if (!preloadedLyrics) {

    if (typeof CosmicEngine !== 'undefined') {
      CosmicEngine.clear();
      CosmicEngine.statusText = 'Loading lyrics…';
    }
    if (typeof dynLyricsRenderer !== 'undefined' && dynLyricsRenderer) {
      dynLyricsRenderer.clear('Loading lyrics…');
      renderDynamicLrcList([]);
    }

    const cineCur = $('#fs-cine-cur');
    if (cineCur) { cineCur.textContent = 'Loading lyrics…'; cineCur.dataset.t = ''; }
    const cinePrev = $('#fs-cine-prev');
    if (cinePrev) { cinePrev.textContent = ''; cinePrev.dataset.t = ''; }
    const cineNext = $('#fs-cine-next');
    if (cineNext) { cineNext.textContent = ''; cineNext.dataset.t = ''; }

    const prevText = $('#fs-ly-preview-text');
    if (prevText) prevText.textContent = 'Loading lyrics…';

    const moodBadge = $('#fs-cinematic-mood-badge');
    if (moodBadge) moodBadge.classList.add('hidden');

    const lyBody = $('#lyricsBody');
    if (lyBody) lyBody.innerHTML = '<div class="ly-load">Loading lyrics…</div>';

    const fsBody = $('#fs-lyrics-body');
    if (fsBody) fsBody.innerHTML = '<div class="fs-lyrics-empty">Loading lyrics…</div>';
    }
  }

  const thumb = $('#np-thumb');
  const targetThumb = getPlayerbarThumbUrl(t.thumb || '');
  if (thumb) {
    if (!thumb._boundError) {
      thumb._boundError = true;
      thumb.onerror = () => {
        if (thumb.src && thumb.src.includes('maxresdefault.jpg')) {
          thumb.src = thumb.src.replace('maxresdefault.jpg', 'hqdefault.jpg');
        } else {
          thumb.removeAttribute('src');
        }
      };
    }
    if (targetThumb) {
      if (thumb.src !== targetThumb && thumb.getAttribute('src') !== targetThumb) {
        thumb.src = targetThumb;
      }
    } else {
      thumb.removeAttribute('src');
    }
  }

  applyAccent(targetThumb || t.thumb);
  const title = $('#np-title');
  if (title) title.textContent = t.title || 'My Music';
  const a = $('#np-artist');
  if (a) {
    a.textContent = t.artist || '';
    a.dataset.artistId = t.artistId || '';
  }
  updateFavBtn();
  if (t.title) document.title = t.title + ' — My Music';
  updateMediaMetadata(t);
  updateFsNowPlaying(t);
  preloadQueueThumbs();

  // highlight the card/row in any visible list
  $$('#content .tcard, #content .trow, #content .sd-tile, #content .qp-col-row, #content .hc-card, #content .yml-row')
    .forEach(row => row.classList.toggle('playing', !!t.id && row.dataset.tid === t.id));
  if (preloadedLyrics) {
    if (S.fsOpen && S.fsTab === 'lyrics') renderFsLyrics(t);
    if (S.lyricsOpen) renderLyricsContent(t);
    if (S.view === 'lyrics') renderLyricsTabStage(t);
  } else if ((S.lyricsOpen || S.fsOpen || S.view === 'lyrics' || S.hudOpen) && !restoreOnly) {
    loadLyrics(t);
  }
  syncHomeWithActiveTrack(t);
  if (S.view === 'automix') drawAutoMixCanvasPreview();
  syncHudOverlay(true);
  syncPresence();
  syncTaskbarTray();
}

function updateFavBtn() {
  const t = curTrack();
  const liked = t ? isFav(t) : false;
  const btn = $('#pb-fav');
  if (btn) {
    btn.classList.toggle('liked', liked);
    btn.innerHTML = icon('heart', liked ? 'filled' : '');
  }
  const fsFav = $('#fs-fav');
  if (fsFav) {
    fsFav.classList.toggle('liked', liked);
    fsFav.innerHTML = icon('heart', liked ? 'filled' : '');
  }
}

async function toggleFav(track) {
  await mutate({ type: 'fav.toggle', track });
  updateFavBtn();
  if (track && track.id) {
    const liked = isFav(track);
    $$(`#content [data-tid="${CSS.escape(track.id)}"] .rheart`).forEach(btn => {
      btn.classList.toggle('liked', liked);
      btn.innerHTML = icon('heart', liked ? 'filled' : '');
    });
  }
  // refresh visible hearts
  $$('#content .tcard, #content .trow').forEach(row => {
    const t = (S.lists[row.dataset.list] || [])[+row.dataset.idx];
    if (!t) return;
    const liked = isFav(t);
    const heart = row.querySelector('.rheart');
    if (heart) {
      heart.classList.toggle('liked', liked);
      heart.innerHTML = icon('heart', liked ? 'filled' : '');
    }
    const actionsTop = row.querySelector('.tcard-actions-top');
    if (actionsTop) actionsTop.classList.toggle('has-liked', liked);
  });
  if (S.view === 'liked' || S.view === 'home') rerenderKeepScroll();
}

function updateMediaMetadata(t) {
  if (!('mediaSession' in navigator)) return;
  navigator.mediaSession.metadata = new MediaMetadata({
    title: t.title,
    artist: t.artist,
    album: t.album || 'My Music',
    artwork: t.thumb ? [{ src: t.thumb, sizes: '512x512', type: 'image/jpeg' }] : []
  });
  const h = {
    play: () => togglePlay(),
    pause: () => togglePlay(),
    previoustrack: () => prev(),
    nexttrack: () => next(),
    seekto: (d) => { if (d && d.seekTime != null && audio.duration) { clearRecoverySeekState(audio); audio.currentTime = d.seekTime; } }
  };
  for (const [k, fn] of Object.entries(h)) {
    try { navigator.mediaSession.setActionHandler(k, fn); } catch { /* unsupported */ }
  }
  navigator.mediaSession.playbackState = S.playing ? 'playing' : 'paused';
}

// ---------- visualizer + track accent ----------
const VIZ_MODES = ['liquid', 'orbit', 'bars', 'wave', 'silk', 'off'];
const vizCanvas = $('#viz');
const vctx = vizCanvas.getContext('2d');
const vizS = {
  mode: 'liquid', raf: 0, sim: false,
  actx: null, analyser: null, freq: null, stream: null,
  zeroFrames: 0, idleFrames: 0, w: 0, h: 0,
  prev: new Float32Array(72), N: 72,
  hue: 258, hueSecondary: 298,
  targetHue: 258, targetHueSecondary: 298,
  caps: new Float32Array(72),
  droplets: [],
  particles: []
};
const ACC_DEFAULT_HUE = 276;
const accCache = new Map();          // thumb url -> hue (null = use default)
let curAccThumb = null;

function applyLowResourceMode(enable) {
  settings().lowResourceMode = !!enable;
  document.body.classList.toggle('low-resource-mode', !!enable);
  if (enable) {
    vizStop();
    if (typeof fsVizStop === 'function') fsVizStop();
    if (typeof CosmicEngine !== 'undefined' && CosmicEngine.running) {
      CosmicEngine.stop();
    }
    if (dynFxCanvas) dynFxCanvas.clear();
  } else {
    if (S.playing && vizS.mode !== 'off') vizStart();
  }
}

function isLegacyMode() {
  return !!(settings() && settings().legacyMode);
}

function isStudioStyleId(styleId) {
  return typeof DynamicLyricsEngine !== 'undefined' && DynamicLyricsEngine.isDynamicStudioStyle(styleId);
}

function getDisplayLyricsStyleValue(rawVal) {
  const pref = rawVal || 'random';
  if (isLegacyMode() && isStudioStyleId(pref)) return 'cinematic';
  return pref;
}

function applyUiThemeMode(legacy) {
  const isLeg = !!legacy;
  if (settings()) settings().legacyMode = isLeg;
  document.body.classList.toggle('legacy-mode', isLeg);
  document.body.classList.toggle('liquid-glass-ui', !isLeg);

  if (isLeg) {
    if (typeof setDynamicStudioOpen === 'function') setDynamicStudioOpen(false);
    if (typeof dynFxCanvas !== 'undefined' && dynFxCanvas) dynFxCanvas.clear();
    if (S.trackLyricStyles) S.trackLyricStyles.clear();
  }

  const studioBtn = $('#fs-lyrics-studio-btn');
  if (studioBtn) {
    studioBtn.classList.toggle('hidden', isLeg);
  }

  const displaySel = getDisplayLyricsStyleValue(settings() && settings().lyricsStyle);
  const fsSel = $('#fs-lyrics-style-select');
  if (fsSel) fsSel.innerHTML = buildLyricsStyleOptionsHtml(displaySel);
  const setSel = $('#settingLyricsStyle');
  if (setSel) setSel.innerHTML = buildLyricsStyleOptionsHtml(displaySel);

  if (typeof renderQuickLyricPills === 'function') {
    renderQuickLyricPills(getEffectiveLyricsStyle(curTrack()));
  }
  if (S.fsOpen && S.fsTab === 'lyrics' && typeof renderFsLyrics === 'function') {
    renderFsLyrics(curTrack());
  }
  if (S.lyricsOpen && curTrack() && typeof renderLyricsContent === 'function') {
    renderLyricsContent(curTrack());
  }
  if (typeof applyThemeMode === 'function') {
    applyThemeMode(S.themeMode || 'dark', { save: false });
  }
  if (S.view === 'home' && typeof render === 'function') {
    render();
  }
}

function vizInit() {
  vizS.mode = VIZ_MODES.includes(settings().viz) ? settings().viz : 'bars';
  const btn = $('#pb-viz');
  btn.title = 'Visualizer: ' + vizS.mode;
  btn.classList.toggle('on', vizS.mode !== 'off');
  vizResize();
  if (typeof ResizeObserver !== 'undefined' && !vizS._ro) {
    vizS._ro = new ResizeObserver(() => vizResize());
    vizS._ro.observe(vizCanvas);
    const pb = $('#pb-liquid-canvas');
    if (pb) vizS._ro.observe(pb);
  }
}

function cycleViz() {
  const i = VIZ_MODES.indexOf(vizS.mode);
  vizS.mode = VIZ_MODES[(i + 1) % VIZ_MODES.length];
  settings().viz = vizS.mode;
  const btn = $('#pb-viz');
  btn.title = 'Visualizer: ' + vizS.mode;
  btn.classList.toggle('on', vizS.mode !== 'off');
  if (vizS.mode === 'off') {
    vctx.clearRect(0, 0, vizS.w, vizS.h);
  } else {
    vizResize();
    vizStart();
  }
  toast('Visualizer: ' + vizS.mode);
  saveSettings();
}

function vizResize() {
  const dpr = Math.min(2, window.devicePixelRatio || 1);
  vizS.w = vizCanvas.clientWidth;
  vizS.h = vizCanvas.clientHeight;
  vizCanvas.width = Math.max(1, Math.round(vizS.w * dpr));
  vizCanvas.height = Math.max(1, Math.round(vizS.h * dpr));
  vctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  pbVizResize();
  if (S.fsOpen) fsVizResize();
}
window.addEventListener('resize', vizResize);

let pbVizCanvas = null;
let pbVizCtx = null;
let pbVizW = 0, pbVizH = 0;
const pbDroplets = [];
const vizGradCache = {
  pbBack: null, pbBackKey: '',
  pbFront: null, pbFrontKey: '',
  pbCrest: null, pbCrestKey: '',
  liq1: null, liq1Key: '',
  liq2: null, liq2Key: '',
  liqStroke: null, liqStrokeKey: '',
  bars: null, barsKey: ''
};
let _fsArtworkWrapEl = null;

function pbVizResize() {
  if (!pbVizCanvas) pbVizCanvas = $('#pb-liquid-canvas');
  if (!pbVizCanvas) return;
  if (!pbVizCtx) pbVizCtx = pbVizCanvas.getContext('2d');
  const dpr = Math.min(2, window.devicePixelRatio || 1);
  pbVizW = pbVizCanvas.clientWidth || window.innerWidth;
  pbVizH = pbVizCanvas.clientHeight || 88;
  pbVizCanvas.width = Math.max(1, Math.round(pbVizW * dpr));
  pbVizCanvas.height = Math.max(1, Math.round(pbVizH * dpr));
  pbVizCtx.setTransform(dpr, 0, 0, dpr, 0, 0);
  vizGradCache.pbBackKey = '';
  vizGradCache.pbFrontKey = '';
  vizGradCache.pbCrestKey = '';
}

// Taps the playing audio for spectrum data without ever routing the audible
// signal through Web Audio — playback cannot be affected by this.
function ensureTap() {
  if (vizS.sim) return;
  try {
    const cap = audio.captureStream || audio.mozCaptureStream;
    if (!cap) throw new Error('captureStream unavailable');
    const tracks = vizS.stream ? vizS.stream.getAudioTracks() : [];
    const live = tracks.length && tracks.every(t => t.readyState === 'live');
    if (vizS.analyser && live) { resumeTap(); return; }
    vizS.stream = cap.call(audio);
    if (!vizS.actx) vizS.actx = new (window.AudioContext || window.webkitAudioContext)();
    if (!vizS.analyser) {
      vizS.analyser = vizS.actx.createAnalyser();
      vizS.analyser.fftSize = 2048;
      vizS.analyser.smoothingTimeConstant = 0.82;
      vizS.freq = new Uint8Array(vizS.analyser.frequencyBinCount);
    }
    vizS.actx.createMediaStreamSource(vizS.stream).connect(vizS.analyser);
    vizS.zeroFrames = 0;
    resumeTap();
    console.log('[viz] spectrum tap engaged');
  } catch (e) {
    const msg = (e && e.message) || String(e);
    console.log('[viz] spectrum tap unavailable:', msg);
    // Transient failures (e.g. "MediaStream has no audio track" right after a
    // play event, before the capture stream is ready) must NOT latch simulated
    // mode — ensureTap() retries on the next play event, so leave sim off.
    if (!/no audio track/i.test(msg)) vizS.sim = true;
  }
}
function resumeTap() { if (vizS.actx && vizS.actx.state === 'suspended') vizS.actx.resume().catch(() => {}); }
function resumeAllAudioContexts() {
  resumeTap();
  try {
    if (typeof autoMixEngine !== 'undefined' && autoMixEngine && autoMixEngine.audioCtx && autoMixEngine.audioCtx.state === 'suspended') {
      autoMixEngine.audioCtx.resume().catch(() => {});
    }
  } catch {}
  try {
    if (typeof dspCtx !== 'undefined' && dspCtx && dspCtx.state === 'suspended') {
      dspCtx.resume().catch(() => {});
    }
  } catch {}
}

function vizStart() {
  if (settings().lowResourceMode) return;
  if (vizS.raf) return;
  vizS.idleFrames = 0;
  vizS.raf = requestAnimationFrame(vizFrame);
}
function vizStop() {
  if (vizS.raf) cancelAnimationFrame(vizS.raf);
  vizS.raf = 0;
  vizS.prev.fill(0);
  if (vizS.caps) vizS.caps.fill(0);
  if (vizS.droplets) vizS.droplets.length = 0;
  vctx.clearRect(0, 0, vizS.w, vizS.h);
  if (pbVizCtx && pbVizCanvas) {
    pbVizCtx.clearRect(0, 0, pbVizW, pbVizH);
  }
  if (_fsArtworkWrapEl) _fsArtworkWrapEl.style.transform = 'scale(1) translate3d(0, 0, 0)';
}

// pseudo-spectrum used when the real one can't be tapped (cross-origin media)
function simBands(t) {
  const N = vizS.N, out = vizS._sim || (vizS._sim = new Float32Array(N));
  const beat = Math.pow(1 - ((t * 0.78) % 1), 3);        // ~78 bpm thump
  const beat2 = Math.pow(1 - ((t * 0.78 + 0.5) % 1), 6); // lighter offbeat
  for (let i = 0; i < N; i++) {
    const f = i / N;
    const env = Math.pow(1 - f, 1.35) * (0.62 + 0.38 * Math.sin(t * (0.9 + f * 2.2) + i * 1.7) * Math.sin(t * 0.53 + i * 0.31));
    const jit = 0.14 * Math.sin(t * (6.5 + i * 0.9) + i * 5.1);
    let bass = 0;
    if (i < N * 0.16) bass = beat * (1 - i / (N * 0.16)) * 0.9;
    else if (i < N * 0.3) bass = beat2 * 0.45;
    out[i] = Math.max(0, Math.min(1, env * 0.62 + jit + bass));
  }
  return out;
}

function vizFrame(ts) {
  vizS.raf = requestAnimationFrame(vizFrame);
  if (document.hidden) return;
  const t = ts / 1000;
  const playing = S.playing && !audio.paused;

  if (vizS.analyser && !vizS.sim) {
    vizS.analyser.getByteFrequencyData(vizS.freq);
    let mx = 0;
    for (let i = 2; i < 96; i++) if (vizS.freq[i] > mx) mx = vizS.freq[i];
    if (playing && mx === 0) {
      if (++vizS.zeroFrames > 240) {
        vizS.sim = true;
        console.log('[viz] tap reads silence (cross-origin) — switching to simulated spectrum');
      }
    } else vizS.zeroFrames = 0;
  }

  let bands;
  if (vizS.analyser && !vizS.sim) {
    const bins = vizS.freq, N = vizS.N;
    bands = vizS._band || (vizS._band = new Float32Array(N));
    for (let i = 0; i < N; i++) {
      const a = Math.floor(Math.pow(i / N, 2.1) * 420) + 2;
      const b = Math.max(a + 1, Math.floor(Math.pow((i + 1) / N, 2.1) * 420) + 2);
      let s = 0;
      for (let j = a; j < b && j < bins.length; j++) if (bins[j] > s) s = bins[j];
      bands[i] = s / 255;
    }
  } else {
    bands = simBands(t);
    if (!playing) bands.fill(0);
  }

  // smooth toward target so bars rise fast and fall gracefully
  const prev = vizS.prev, N = vizS.N;
  for (let i = 0; i < N; i++) prev[i] += (bands[i] - prev[i]) * (bands[i] > prev[i] ? 0.6 : 0.12);

  let bass = 0;
  for (let i = 0; i < 10; i++) bass += prev[i];
  bass /= 10;

  if (S.fsOpen && S.fsTab === 'stage') {
    if (!_fsArtworkWrapEl) _fsArtworkWrapEl = $('.fs-artwork-wrap');
    if (_fsArtworkWrapEl) {
      _fsArtworkWrapEl.style.transform = `scale(${(1 + bass * 0.035).toFixed(4)}) translate3d(0, 0, 0)`;
    }
  }

  // Smoothly interpolate visualizer palette towards song theme hues
  if (vizS.targetHue != null) {
    let diff = (vizS.targetHue - vizS.hue) % 360;
    if (diff > 180) diff -= 360;
    if (diff < -180) diff += 360;
    vizS.hue = (vizS.hue + diff * 0.05 + 360) % 360;
  }
  if (vizS.targetHueSecondary != null) {
    let diff2 = (vizS.targetHueSecondary - vizS.hueSecondary) % 360;
    if (diff2 > 180) diff2 -= 360;
    if (diff2 < -180) diff2 += 360;
    vizS.hueSecondary = (vizS.hueSecondary + diff2 * 0.05 + 360) % 360;
  }

  if (!playing) { if (++vizS.idleFrames > 90) { vizStop(); return; } }
  else vizS.idleFrames = 0;

  // Fullscreen overlay covers the entire window; skip drawing occluded background visualizers.
  if (S.fsOpen) return;

  const w = vizS.w, h = vizS.h;
  if (vizS.mode !== 'off') {
    vctx.clearRect(0, 0, w, h);
    if (vizS.mode === 'liquid') drawLiquid(w, h, t, bass);
    else if (vizS.mode === 'orbit') drawOrbit(w, h, t, bass);
    else if (vizS.mode === 'bars') drawBars(w, h);
    else if (vizS.mode === 'wave') drawWave(w, h, t);
    else if (vizS.mode === 'silk') drawSilk(w, h, t, bass);
  } else {
    vctx.clearRect(0, 0, w, h);
  }

  drawPlayerbarLiquid(t, bass, playing);
}

function drawPlayerbarLiquid(t, bass, playing) {
  if (!pbVizCanvas) pbVizCanvas = $('#pb-liquid-canvas');
  if (!pbVizCanvas) return;
  if (!pbVizCtx) pbVizCtx = pbVizCanvas.getContext('2d');

  const w = pbVizW, h = pbVizH;
  if (w <= 0 || h <= 0) return;

  pbVizCtx.clearRect(0, 0, w, h);

  const N = vizS.N || 72;
  const prev = vizS.prev;
  const h1 = Math.round(vizS.hue != null ? vizS.hue : ACC_DEFAULT_HUE);
  const h2 = Math.round(vizS.hueSecondary != null ? vizS.hueSecondary : (h1 + 40));

  // Layer 1: Ambient back wave
  pbVizCtx.beginPath();
  pbVizCtx.moveTo(0, h);
  const steps1 = 32;
  for (let i = 0; i <= steps1; i++) {
    const f = i / steps1;
    const bandIdx = Math.floor(f * N * 0.65);
    const band = playing ? (prev[bandIdx] || 0) : 0;
    const x = f * w;
    const waveSin = Math.sin(t * 1.6 + f * 5.2);
    const y = h * 0.58 - band * h * 0.38 - waveSin * (playing ? 6 * (1 + bass * 0.5) : 3.5);
    pbVizCtx.lineTo(x, y);
  }
  pbVizCtx.lineTo(w, h);
  pbVizCtx.closePath();

  const backKey = `${w}_${h}_${h1}_${h2}`;
  if (vizGradCache.pbBackKey !== backKey) {
    const gradBack = pbVizCtx.createLinearGradient(0, h * 0.25, 0, h);
    gradBack.addColorStop(0, `hsla(${h2}, 85%, 58%, 0.18)`);
    gradBack.addColorStop(0.5, `hsla(${h2}, 75%, 45%, 0.09)`);
    gradBack.addColorStop(1, `hsla(${h1}, 70%, 25%, 0.02)`);
    vizGradCache.pbBack = gradBack;
    vizGradCache.pbBackKey = backKey;
  }
  pbVizCtx.fillStyle = vizGradCache.pbBack;
  pbVizCtx.fill();

  // Layer 2: Dynamic front liquid wave
  pbVizCtx.beginPath();
  pbVizCtx.moveTo(0, h);
  const steps2 = 48;
  const pts = [];
  for (let i = 0; i <= steps2; i++) {
    const f = i / steps2;
    const bandIdx = Math.floor(f * N * 0.9);
    const band = playing ? (prev[bandIdx] || 0) : 0;
    const x = f * w;
    const waveSin = Math.sin(t * 2.4 + f * 7.5 + 1.2);
    const waveCos = Math.cos(t * 1.3 - f * 3.8);
    const y = h * 0.66 - band * h * 0.46 - (waveSin * 7 + waveCos * 4) * (playing ? (1 + bass * 0.8) : 0.4);
    pts.push({ x, y, band });
    pbVizCtx.lineTo(x, y);
  }
  pbVizCtx.lineTo(w, h);
  pbVizCtx.closePath();

  if (vizGradCache.pbFrontKey !== backKey) {
    const gradFront = pbVizCtx.createLinearGradient(0, h * 0.2, 0, h);
    gradFront.addColorStop(0, `hsla(${h1}, 90%, 65%, 0.28)`);
    gradFront.addColorStop(0.4, `hsla(${h1}, 80%, 50%, 0.14)`);
    gradFront.addColorStop(1, `hsla(${h2}, 75%, 35%, 0.03)`);
    vizGradCache.pbFront = gradFront;
    vizGradCache.pbFrontKey = backKey;
  }
  pbVizCtx.fillStyle = vizGradCache.pbFront;
  pbVizCtx.fill();

  // Layer 3: Illuminated neon liquid crest with soft alpha glow pass (zero shadowBlur)
  if (pts.length > 1) {
    pbVizCtx.beginPath();
    pbVizCtx.moveTo(pts[0].x, pts[0].y);
    for (let i = 1; i < pts.length; i++) {
      const prevPt = pts[i - 1], curPt = pts[i];
      const mx = (prevPt.x + curPt.x) / 2, my = (prevPt.y + curPt.y) / 2;
      pbVizCtx.quadraticCurveTo(prevPt.x, prevPt.y, mx, my);
    }
    pbVizCtx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y);

    if (vizGradCache.pbCrestKey !== backKey) {
      const crestGrad = pbVizCtx.createLinearGradient(0, 0, w, 0);
      crestGrad.addColorStop(0, `hsla(${h1}, 95%, 72%, 0.75)`);
      crestGrad.addColorStop(0.5, `hsla(${h2}, 95%, 76%, 0.9)`);
      crestGrad.addColorStop(1, `hsla(${h1}, 95%, 72%, 0.75)`);
      vizGradCache.pbCrest = crestGrad;
      vizGradCache.pbCrestKey = backKey;
    }

    pbVizCtx.strokeStyle = `hsla(${h1}, 95%, 68%, ${playing ? (0.22 + bass * 0.22) : 0.14})`;
    pbVizCtx.lineWidth = playing ? (6 + bass * 5) : 5;
    pbVizCtx.stroke();

    pbVizCtx.strokeStyle = vizGradCache.pbCrest;
    pbVizCtx.lineWidth = 2.0;
    pbVizCtx.stroke();
  }

  // Layer 4: Rising liquid luminous bubbles / droplets on beats (halo + core, zero shadowBlur)
  if (playing && bass > 0.18 && Math.random() < 0.4 && pbDroplets.length < 24) {
    const randPt = pts[Math.floor(Math.random() * (pts.length - 4)) + 2];
    pbDroplets.push({
      x: randPt.x + (Math.random() - 0.5) * 12,
      y: randPt.y - 2,
      vx: (Math.random() - 0.5) * 1.4,
      vy: -(1.5 + Math.random() * 2.5 * (1 + bass)),
      r: 1.5 + Math.random() * 2.5,
      life: 1.0,
      decay: 0.02 + Math.random() * 0.03,
      hue: Math.random() > 0.5 ? h1 : h2
    });
  }

  for (let i = pbDroplets.length - 1; i >= 0; i--) {
    const d = pbDroplets[i];
    d.x += d.vx;
    d.y += d.vy;
    d.life -= d.decay;
    if (d.life <= 0 || d.y < 0) {
      pbDroplets.splice(i, 1);
      continue;
    }
    const r = d.r * d.life;
    pbVizCtx.beginPath();
    pbVizCtx.arc(d.x, d.y, r * 2.1, 0, Math.PI * 2);
    pbVizCtx.fillStyle = `hsla(${d.hue}, 95%, 70%, ${d.life * 0.20})`;
    pbVizCtx.fill();

    pbVizCtx.beginPath();
    pbVizCtx.arc(d.x, d.y, r, 0, Math.PI * 2);
    pbVizCtx.fillStyle = `hsla(${d.hue}, 95%, 76%, ${d.life * 0.72})`;
    pbVizCtx.fill();
  }
}

const col = (a = 1, light = 62, dh = 0) => `hsla(${(vizS.hue + dh + 360) % 360}, 80%, ${light}%, ${a})`;
const col2 = (a = 1, light = 58, dh = 0) => {
  const h2 = vizS.hueSecondary != null ? vizS.hueSecondary : (vizS.hue + 40);
  return `hsla(${(h2 + dh + 360) % 360}, 78%, ${light}%, ${a})`;
};

function drawLiquid(w, h, t, bass) {
  const N = vizS.N, prev = vizS.prev;
  const h1 = Math.round(vizS.hue != null ? vizS.hue : ACC_DEFAULT_HUE);
  const h2 = Math.round(vizS.hueSecondary != null ? vizS.hueSecondary : (h1 + 40));
  const key = `${w}_${h}_${h1}_${h2}`;

  vctx.beginPath();
  vctx.moveTo(0, h);
  for (let i = 0; i <= 36; i++) {
    const f = i / 36;
    const band = prev[Math.floor(f * N * 0.7)];
    const x = f * w;
    const y = h * 0.68 - band * h * 0.42 - Math.sin(t * 2.1 + f * 4.8) * 7;
    vctx.lineTo(x, y);
  }
  vctx.lineTo(w, h);
  vctx.closePath();
  if (vizGradCache.liq1Key !== key) {
    const g1 = vctx.createLinearGradient(0, h * 0.4, 0, h);
    g1.addColorStop(0, col2(0.32, 54, 0));
    g1.addColorStop(1, col(0.04, 45, 0));
    vizGradCache.liq1 = g1;
    vizGradCache.liq1Key = key;
  }
  vctx.fillStyle = vizGradCache.liq1;
  vctx.fill();

  vctx.beginPath();
  vctx.moveTo(0, h);
  const pts = [];
  for (let i = 0; i <= 48; i++) {
    const f = i / 48;
    const band = prev[Math.floor(f * N * 0.9)];
    const x = f * w;
    const y = h * 0.74 - band * h * 0.5 - Math.sin(t * 2.8 + f * 6.2) * 9 * (1 + bass * 0.6);
    pts.push({ x, y, band });
    vctx.lineTo(x, y);
  }
  vctx.lineTo(w, h);
  vctx.closePath();

  if (vizGradCache.liq2Key !== key) {
    const g2 = vctx.createLinearGradient(0, h * 0.3, 0, h);
    g2.addColorStop(0, col(0.44, 66, -10));
    g2.addColorStop(0.5, col(0.2, 58, 0));
    g2.addColorStop(1, col2(0.03, 50, 0));
    vizGradCache.liq2 = g2;
    vizGradCache.liq2Key = key;
  }
  vctx.fillStyle = vizGradCache.liq2;
  vctx.fill();

  vctx.beginPath();
  vctx.moveTo(pts[0].x, pts[0].y);
  for (let i = 1; i < pts.length; i++) {
    const prevPt = pts[i - 1], curPt = pts[i];
    const mx = (prevPt.x + curPt.x) / 2, my = (prevPt.y + curPt.y) / 2;
    vctx.quadraticCurveTo(prevPt.x, prevPt.y, mx, my);
  }
  vctx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y);
  if (vizGradCache.liqStrokeKey !== key) {
    const strokeGrad = vctx.createLinearGradient(0, 0, w, 0);
    strokeGrad.addColorStop(0, col(0.95, 78, 0));
    strokeGrad.addColorStop(0.5, col2(0.95, 74, 0));
    strokeGrad.addColorStop(1, col(0.95, 78, 0));
    vizGradCache.liqStroke = strokeGrad;
    vizGradCache.liqStrokeKey = key;
  }
  vctx.strokeStyle = col(0.24, 68);
  vctx.lineWidth = 7;
  vctx.stroke();

  vctx.strokeStyle = vizGradCache.liqStroke;
  vctx.lineWidth = 2.4;
  vctx.stroke();

  if (bass > 0.22 && Math.random() < 0.45 && vizS.droplets.length < 32) {
    const randPt = pts[Math.floor(Math.random() * (pts.length - 6)) + 3];
    vizS.droplets.push({
      x: randPt.x + (Math.random() - 0.5) * 16,
      y: randPt.y - 2,
      vx: (Math.random() - 0.5) * 2.2,
      vy: -(2.8 + Math.random() * 3.8 * (1 + bass)),
      r: 2.5 + Math.random() * 3.5,
      life: 1,
      decay: 0.02 + Math.random() * 0.02
    });
  }

  for (let i = vizS.droplets.length - 1; i >= 0; i--) {
    const d = vizS.droplets[i];
    d.x += d.vx;
    d.y += d.vy;
    d.vy += 0.16;
    d.life -= d.decay;
    if (d.life <= 0 || d.y > h) {
      vizS.droplets.splice(i, 1);
      continue;
    }
    vctx.beginPath();
    vctx.arc(d.x, d.y, d.r * 1.6, 0, Math.PI * 2);
    vctx.fillStyle = col2(d.life * 0.22, 62);
    vctx.fill();

    vctx.beginPath();
    vctx.arc(d.x, d.y, d.r, 0, Math.PI * 2);
    vctx.fillStyle = col(d.life * 0.85, 74);
    vctx.fill();

    vctx.beginPath();
    vctx.arc(d.x - d.r * 0.35, d.y - d.r * 0.35, d.r * 0.28, 0, Math.PI * 2);
    vctx.fillStyle = `rgba(255, 255, 255, ${d.life * 0.85})`;
    vctx.fill();
  }
}

function drawOrbit(w, h, t, bass) {
  const N = vizS.N, prev = vizS.prev;
  const cx = w / 2, cy = h * 0.54;
  const R = Math.min(w * 0.13, h * 0.36) * (1 + bass * 0.26);

  vctx.beginPath();
  vctx.arc(cx, cy, R, 0, Math.PI * 2);
  vctx.strokeStyle = col(0.24, 65);
  vctx.lineWidth = 7;
  vctx.stroke();

  vctx.strokeStyle = col(0.9, 70);
  vctx.lineWidth = 2.2;
  vctx.stroke();

  const RAY_COUNT = 64;
  const tipGlowCol = col(0.32, 70);
  const rayColA = col(0.84, 66, 0);
  const rayColB = col2(0.84, 66, 0);
  for (let i = 0; i < RAY_COUNT; i++) {
    const a = (i / RAY_COUNT) * Math.PI * 2 + t * 0.2;
    const band = prev[Math.floor(((i / RAY_COUNT) * N) % N)];
    const len = 5 + band * (h * 0.38);
    const cos = Math.cos(a), sin = Math.sin(a);
    const x1 = cx + cos * (R + 3);
    const y1 = cy + sin * (R + 3);
    const x2 = cx + cos * (R + 3 + len);
    const y2 = cy + sin * (R + 3 + len);

    vctx.beginPath();
    vctx.moveTo(x1, y1);
    vctx.lineTo(x2, y2);
    vctx.strokeStyle = i % 2 === 0 ? rayColA : rayColB;
    vctx.lineWidth = Math.max(1.5, Math.min(3.2, band * 4));
    vctx.stroke();

    const tipR = 2.2 + band * 2;
    vctx.beginPath();
    vctx.arc(x2, y2, tipR * 2.1, 0, Math.PI * 2);
    vctx.fillStyle = tipGlowCol;
    vctx.fill();

    vctx.beginPath();
    vctx.arc(x2, y2, tipR, 0, Math.PI * 2);
    vctx.fillStyle = '#ffffff';
    vctx.fill();
  }

  for (let pass = 0; pass < 2; pass++) {
    const dir = pass === 0 ? 1 : -1;
    const ringR = R * (1.35 + pass * 0.32);
    const P_COUNT = 18;
    for (let j = 0; j < P_COUNT; j++) {
      const pa = (j / P_COUNT) * Math.PI * 2 + t * 0.4 * dir;
      const px = cx + Math.cos(pa) * ringR;
      const py = cy + Math.sin(pa) * ringR * 0.88;
      vctx.beginPath();
      vctx.arc(px, py, 1.8 + Math.sin(t * 3 + j) * 0.8, 0, Math.PI * 2);
      vctx.fillStyle = (pass === 0 ? col : col2)(0.75, 76, 0);
      vctx.fill();
    }
  }
}

function drawBars(w, h) {
  const N = vizS.N, prev = vizS.prev, caps = vizS.caps;
  const bw = w / N;
  vctx.lineCap = 'round';
  vctx.lineWidth = Math.max(3, bw * 0.68);

  const h1 = Math.round(vizS.hue != null ? vizS.hue : ACC_DEFAULT_HUE);
  const h2 = Math.round(vizS.hueSecondary != null ? vizS.hueSecondary : (h1 + 40));
  const barKey = `${h}_${h1}_${h2}`;
  if (vizGradCache.barsKey !== barKey) {
    const g = vctx.createLinearGradient(0, h, 0, 12);
    g.addColorStop(0, col2(0.95, 52, 0));
    g.addColorStop(1, col(0.95, 72, 0));
    vizGradCache.bars = g;
    vizGradCache.barsKey = barKey;
  }

  vctx.strokeStyle = vizGradCache.bars;
  vctx.beginPath();
  for (let i = 0; i < N; i++) {
    const v = prev[i];
    const bh = Math.max(4, v * (h - 16));
    const x = i * bw + bw / 2;
    vctx.moveTo(x, h - 2);
    vctx.lineTo(x, h - 2 - bh);
    if (v >= caps[i]) caps[i] = v;
    else caps[i] = Math.max(0, caps[i] - 0.010);
  }
  vctx.stroke();

  vctx.fillStyle = col(0.28, 70);
  vctx.beginPath();
  for (let i = 0; i < N; i++) {
    const x = i * bw + bw / 2;
    const capH = Math.max(4, caps[i] * (h - 16));
    const capY = Math.max(4, h - 2 - capH - 4);
    vctx.moveTo(x + 4.4, capY);
    vctx.arc(x, capY, 4.4, 0, Math.PI * 2);
  }
  vctx.fill();

  vctx.fillStyle = '#ffffff';
  vctx.beginPath();
  for (let i = 0; i < N; i++) {
    const x = i * bw + bw / 2;
    const capH = Math.max(4, caps[i] * (h - 16));
    const capY = Math.max(4, h - 2 - capH - 4);
    vctx.moveTo(x + 2.2, capY);
    vctx.arc(x, capY, 2.2, 0, Math.PI * 2);
  }
  vctx.fill();
}

function drawWave(w, h, t) {
  const N = vizS.N, prev = vizS.prev;
  const passes = [
    { c: col(0.92, 70), glow: col(0.24, 66), lw: 3, ph: 0 },
    { c: col2(0.72, 64), glow: col2(0.18, 60), lw: 1.8, ph: 2.4 },
    { c: col(0.48, 58, 60), glow: null, lw: 1.4, ph: 4.8 }
  ];
  for (const p of passes) {
    vctx.beginPath();
    let x = 0, y = h * 0.6 - prev[0] * h * 0.44;
    vctx.moveTo(x, y);
    for (let i = 1; i < N; i++) {
      const x2 = (i / (N - 1)) * w;
      const y2 = h * 0.6 - prev[i] * h * 0.44 - Math.sin(t * 1.8 + i * 0.5 + p.ph) * 2.5;
      vctx.quadraticCurveTo(x, y, (x + x2) / 2, (y + y2) / 2);
      x = x2; y = y2;
    }
    if (p.glow) {
      vctx.strokeStyle = p.glow;
      vctx.lineWidth = p.lw * 2.8;
      vctx.stroke();
    }
    vctx.strokeStyle = p.c;
    vctx.lineWidth = p.lw;
    vctx.stroke();
  }
}

function drawSilk(w, h, t, bass) {
  const N = vizS.N, prev = vizS.prev;
  const ribbons = [
    { colFn: col, dh: -15, lw: 2.6, yBase: 0.62, speed: 1.4, amp: 0.42 },
    { colFn: col2, dh: 10, lw: 3.2, yBase: 0.52, speed: 2.0, amp: 0.5 },
    { colFn: col, dh: 35, lw: 2.2, yBase: 0.44, speed: 2.7, amp: 0.38 },
    { colFn: col2, dh: -35, lw: 2.0, yBase: 0.70, speed: 1.1, amp: 0.34 }
  ];
  for (let rIdx = 0; rIdx < ribbons.length; rIdx++) {
    const r = ribbons[rIdx];
    vctx.beginPath();
    let x0 = 0, y0 = h * r.yBase - prev[0] * h * r.amp;
    vctx.moveTo(x0, y0);
    for (let i = 1; i < N; i++) {
      const f = i / (N - 1);
      const x1 = f * w;
      const band = prev[i];
      const y1 = h * r.yBase - band * h * r.amp - Math.sin(t * r.speed + f * 5.5 + rIdx * 1.8) * 12 * (1 + bass * 0.4);
      vctx.quadraticCurveTo(x0, y0, (x0 + x1) / 2, (y0 + y1) / 2);
      x0 = x1; y0 = y1;
    }
    vctx.lineTo(w, y0);
    vctx.strokeStyle = r.colFn(0.22, 62, r.dh);
    vctx.lineWidth = r.lw * 2.8;
    vctx.stroke();

    vctx.strokeStyle = r.colFn(0.85, 68, r.dh);
    vctx.lineWidth = r.lw;
    vctx.stroke();
  }
}

// ---------- Full-Screen Now Playing Visualizer Engine ----------
const fsVizS = {
  raf: 0,
  mode: 'bokeh',
  w: 0,
  h: 0,
  dpr: 1,
  canvas: null,
  ctx: null,
  ro: null,
  bokehSprites: new Map(),
  particles: [],
  stars: [],
  bubbles: [],
  petals: []
};

function getBokehSprite(hueDeg) {
  const bucket = ((Math.round(hueDeg / 8) * 8) % 360 + 360) % 360;
  let sprite = fsVizS.bokehSprites.get(bucket);
  if (sprite) return sprite;
  if (fsVizS.bokehSprites.size >= 60) fsVizS.bokehSprites.clear();
  sprite = document.createElement('canvas');
  sprite.width = 96;
  sprite.height = 96;
  const sctx = sprite.getContext('2d');
  const g = sctx.createRadialGradient(48, 48, 0, 48, 48, 48);
  g.addColorStop(0, `hsla(${bucket}, 85%, 68%, 1)`);
  g.addColorStop(0.58, `hsla(${bucket}, 80%, 55%, 0.42)`);
  g.addColorStop(1, `hsla(${bucket}, 80%, 50%, 0)`);
  sctx.fillStyle = g;
  sctx.fillRect(0, 0, 96, 96);
  fsVizS.bokehSprites.set(bucket, sprite);
  return sprite;
}

function fsVizInit() {
  const c = $('#fsCanvas');
  if (!c) return;
  fsVizResize();
  const w = fsVizS.w || 1200;
  const h = fsVizS.h || 800;

  fsVizS.particles = Array.from({ length: 35 }, () => ({
    x: Math.random() * w,
    y: Math.random() * h,
    baseR: 24 + Math.random() * 60,
    alpha: 0.15 + Math.random() * 0.28,
    vx: (Math.random() - 0.5) * 0.35,
    vy: -0.25 - Math.random() * 0.45,
    phase: Math.random() * Math.PI * 2,
    dh: (Math.random() - 0.5) * 45
  }));

  fsVizS.petals = Array.from({ length: 28 }, () => ({
    x: Math.random() * w,
    y: Math.random() * h,
    size: 10 + Math.random() * 12,
    angle: Math.random() * Math.PI * 2,
    vAngle: (Math.random() - 0.5) * 0.025,
    vx: (Math.random() - 0.5) * 0.4,
    vy: 0.35 + Math.random() * 0.65,
    swayPhase: Math.random() * Math.PI * 2,
    swaySpeed: 0.8 + Math.random() * 1.2,
    alpha: 0.3 + Math.random() * 0.4,
    dh: (Math.random() - 0.5) * 35
  }));

  fsVizS.stars = Array.from({ length: 90 }, () => ({
    x: Math.random() * w,
    y: Math.random() * h,
    size: 1.2 + Math.random() * 2.5,
    baseAlpha: 0.25 + Math.random() * 0.5,
    twinkleSpeed: 1.5 + Math.random() * 3,
    twinklePhase: Math.random() * Math.PI * 2
  }));

  fsVizS.bubbles = Array.from({ length: 36 }, () => ({
    x: Math.random() * w,
    y: Math.random() * h,
    baseR: 12 + Math.random() * 30,
    vx: (Math.random() - 0.5) * 0.3,
    vy: -0.3 - Math.random() * 0.55,
    wobblePhase: Math.random() * Math.PI * 2,
    wobbleSpeed: 1.2 + Math.random() * 2,
    alpha: 0.2 + Math.random() * 0.3,
    dh: (Math.random() - 0.5) * 35
  }));
}

function fsVizResize() {
  const c = fsVizS.canvas || (fsVizS.canvas = $('#fsCanvas'));
  if (!c) return;
  if (!fsVizS.ctx) fsVizS.ctx = c.getContext('2d');
  if (typeof ResizeObserver !== 'undefined' && !fsVizS.ro) {
    fsVizS.ro = new ResizeObserver(() => fsVizResize());
    fsVizS.ro.observe(c);
  }
  const dpr = Math.min(2, window.devicePixelRatio || 1);
  fsVizS.dpr = dpr;
  fsVizS.w = c.clientWidth || window.innerWidth;
  fsVizS.h = c.clientHeight || window.innerHeight;
  c.width = Math.max(1, Math.round(fsVizS.w * dpr));
  c.height = Math.max(1, Math.round(fsVizS.h * dpr));
  if (fsVizS.ctx) fsVizS.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
}

function fsVizStart() {
  if (!S.fsOpen || fsVizS.mode === 'off') return;
  vizStart();
  if (fsVizS.raf) return;
  fsVizResize();
  fsVizS.raf = requestAnimationFrame(fsVizFrame);
}

function fsVizStop() {
  if (fsVizS.raf) cancelAnimationFrame(fsVizS.raf);
  fsVizS.raf = 0;
  const ctx = fsVizS.ctx || (fsVizS.canvas && fsVizS.canvas.getContext('2d'));
  if (ctx) ctx.clearRect(0, 0, fsVizS.w, fsVizS.h);
}

function fsVizFrame(ts) {
  if (!S.fsOpen || fsVizS.mode === 'off') {
    fsVizS.raf = 0;
    return;
  }
  fsVizS.raf = requestAnimationFrame(fsVizFrame);
  if (document.hidden) return;
  const ctx = fsVizS.ctx;
  if (!ctx || fsVizS.w <= 0 || fsVizS.h <= 0) return;

  const w = fsVizS.w;
  const h = fsVizS.h;
  const dpr = fsVizS.dpr || 1;
  const t = ts / 1000;
  const prev = vizS.prev || [];

  // Energy measurements
  let bass = 0;
  for (let i = 0; i < 10 && i < prev.length; i++) bass += prev[i];
  bass = bass / 10;

  let mid = 0;
  for (let i = 15; i < 35 && i < prev.length; i++) mid += prev[i];
  mid = mid / 20;

  let treble = 0;
  for (let i = 40; i < 60 && i < prev.length; i++) treble += prev[i];
  treble = treble / 20;

  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, w, h);
  const hue = (vizS.hue != null ? vizS.hue : 265);
  const hue2 = (vizS.hueSecondary != null ? vizS.hueSecondary : (hue + 42) % 360);

  if (fsVizS.mode === 'bokeh') {
    // 1. Bokeh Orbs (pre-rendered sprite drawImage — zero createRadialGradient per frame)
    for (let i = 0; i < fsVizS.particles.length; i++) {
      const p = fsVizS.particles[i];
      p.y += p.vy * (1 + bass * 0.9);
      p.x += p.vx + Math.sin(t + p.phase) * 0.35;
      if (p.y < -p.baseR * 2) { p.y = h + p.baseR; p.x = Math.random() * w; }
      if (p.x < -p.baseR * 2) p.x = w + p.baseR;
      else if (p.x > w + p.baseR * 2) p.x = -p.baseR;

      const curR = p.baseR * (1 + bass * 0.45);
      const baseH = (i % 2 === 0 ? hue : hue2);
      const hColor = (baseH + p.dh + 360) % 360;
      const sprite = getBokehSprite(hColor);
      ctx.globalAlpha = Math.min(1, p.alpha * (0.6 + bass * 0.5));
      ctx.drawImage(sprite, p.x - curR, p.y - curR, curR * 2, curR * 2);
    }

    // 2. Sakura / Drift Petals (direct transform, zero save/restore overhead)
    for (let i = 0; i < fsVizS.petals.length; i++) {
      const p = fsVizS.petals[i];
      p.y += p.vy * (1 + bass * 0.6);
      p.x += Math.sin(t * p.swaySpeed + p.swayPhase) * (1.2 + mid * 1.5) + p.vx;
      p.angle += p.vAngle * (1 + bass * 0.8);
      if (p.y > h + 30) { p.y = -30; p.x = Math.random() * w; }
      if (p.x < -30) p.x = w + 20;
      else if (p.x > w + 30) p.x = -20;

      const cos = Math.cos(p.angle) * dpr;
      const sin = Math.sin(p.angle) * dpr;
      ctx.setTransform(cos, sin, -sin, cos, p.x * dpr, p.y * dpr);
      const petalBaseH = (i % 2 === 0 ? hue : hue2);
      const petalHColor = (petalBaseH + p.dh + 330) % 360;
      ctx.globalAlpha = 1;
      ctx.fillStyle = `hsla(${petalHColor}, 78%, 74%, ${p.alpha * (0.7 + mid * 0.4)})`;
      ctx.beginPath();
      ctx.moveTo(0, -p.size);
      ctx.bezierCurveTo(p.size * 0.7, -p.size * 0.5, p.size * 0.8, p.size * 0.6, 0, p.size);
      ctx.bezierCurveTo(-p.size * 0.8, p.size * 0.6, -p.size * 0.7, -p.size * 0.5, 0, -p.size);
      ctx.fill();
    }
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.globalAlpha = 1;
  } else if (fsVizS.mode === 'stardust') {
    // 1. Aurora waves
    const ribbons = [
      { hBase: hue, dh: -15, alpha: 0.16 + bass * 0.18, yBase: 0.35, speed: 0.9, amp: 55 },
      { hBase: hue2, dh: 20, alpha: 0.14 + mid * 0.15, yBase: 0.50, speed: 1.3, amp: 70 },
      { hBase: hue, dh: 45, alpha: 0.12 + bass * 0.14, yBase: 0.65, speed: 1.8, amp: 45 }
    ];
    for (let r = 0; r < ribbons.length; r++) {
      const rb = ribbons[r];
      ctx.beginPath();
      ctx.moveTo(0, h);
      for (let x = 0; x <= w; x += 40) {
        const f = x / w;
        const wave = Math.sin(t * rb.speed + f * 5.2 + r * 1.5) * rb.amp * (1 + bass * 0.6);
        const y = h * rb.yBase + wave;
        ctx.lineTo(x, y);
      }
      ctx.lineTo(w, h);
      ctx.closePath();
      const grad = ctx.createLinearGradient(0, h * rb.yBase - 80, 0, h);
      const rHue = (rb.hBase + rb.dh + 360) % 360;
      grad.addColorStop(0, `hsla(${rHue}, 85%, 65%, ${rb.alpha})`);
      grad.addColorStop(1, `hsla(${rHue}, 85%, 65%, 0)`);
      ctx.fillStyle = grad;
      ctx.fill();
    }

    // 2. Stardust Particles
    for (let i = 0; i < fsVizS.stars.length; i++) {
      const s = fsVizS.stars[i];
      const twinkle = s.baseAlpha * (0.3 + 0.7 * Math.sin(t * s.twinkleSpeed + s.twinklePhase) + treble * 0.5);
      if (twinkle <= 0.05) continue;
      const sR = s.size * (1 + treble * 0.8);
      const starBaseH = (i % 2 === 0 ? hue : hue2);
      ctx.fillStyle = `hsla(${(starBaseH + 30) % 360}, 90%, 85%, ${Math.min(1, twinkle)})`;
      ctx.beginPath();
      ctx.arc(s.x, s.y, sR, 0, Math.PI * 2);
      ctx.fill();
    }
  } else if (fsVizS.mode === 'bubbles') {
    for (let i = 0; i < fsVizS.bubbles.length; i++) {
      const b = fsVizS.bubbles[i];
      b.y += b.vy * (1 + bass * 0.8);
      b.x += b.vx + Math.sin(t * b.wobbleSpeed + b.wobblePhase) * (0.4 + mid * 0.6);
      if (b.y < -b.baseR * 2) { b.y = h + b.baseR; b.x = Math.random() * w; }
      if (b.x < -b.baseR) b.x = w + b.baseR;
      else if (b.x > w + b.baseR) b.x = -b.baseR;

      const r = b.baseR * (1 + bass * 0.35) + Math.sin(t * b.wobbleSpeed + b.wobblePhase) * 2;
      const bBaseH = (i % 2 === 0 ? hue : hue2);
      const bHue = (bBaseH + b.dh + 360) % 360;
      ctx.strokeStyle = `hsla(${bHue}, 75%, 75%, ${b.alpha * (0.6 + bass * 0.4)})`;
      ctx.lineWidth = 1.5;
      ctx.beginPath();
      ctx.arc(b.x, b.y, r, 0, Math.PI * 2);
      ctx.stroke();

      ctx.fillStyle = `hsla(${bHue}, 75%, 70%, ${b.alpha * 0.15})`;
      ctx.fill();

      // Specular highlight
      ctx.fillStyle = 'rgba(255, 255, 255, 0.45)';
      ctx.beginPath();
      ctx.arc(b.x - r * 0.35, b.y - r * 0.35, r * 0.22, 0, Math.PI * 2);
      ctx.fill();
    }
  } else if (fsVizS.mode === 'waves') {
    const waveLayers = [
      { hBase: hue, dh: -20, speed: 1.2, yBase: 0.72, amp: 38, alpha: 0.22 + bass * 0.15 },
      { hBase: hue2, dh: 10, speed: 1.7, yBase: 0.78, amp: 48, alpha: 0.26 + mid * 0.18 },
      { hBase: hue, dh: 30, speed: 2.3, yBase: 0.84, amp: 32, alpha: 0.32 + bass * 0.2 }
    ];
    for (let r = 0; r < waveLayers.length; r++) {
      const wl = waveLayers[r];
      ctx.beginPath();
      ctx.moveTo(0, h);
      for (let x = 0; x <= w; x += 30) {
        const f = x / w;
        const wave = Math.sin(t * wl.speed + f * 6.5 + r * 2) * wl.amp * (1 + bass * 0.75);
        ctx.lineTo(x, h * wl.yBase + wave);
      }
      ctx.lineTo(w, h);
      ctx.closePath();
      const wGrad = ctx.createLinearGradient(0, h * wl.yBase - 50, 0, h);
      const wHue = (wl.hBase + wl.dh + 360) % 360;
      wGrad.addColorStop(0, `hsla(${wHue}, 80%, 62%, ${wl.alpha})`);
      wGrad.addColorStop(1, `hsla(${wHue}, 80%, 55%, 0.05)`);
      ctx.fillStyle = wGrad;
      ctx.fill();
    }
  }
}

// ---------- Full-Screen Overlay View & Controls Logic ----------

function getContextTitle() {
  if (S.view === 'localpl' && S.params.id) {
    const pl = S.store && S.store.playlists && S.store.playlists.find(p => p.id === S.params.id);
    if (pl) return pl.name;
  }
  if (S.view === 'liked') return 'Liked Songs';
  if (S.view === 'album' && S.params.id) return S.params.title || 'Album';
  if (S.view === 'artist' && S.params.id) return S.params.name || 'Artist';
  if (S.view === 'recent') return 'Recently Played';
  if (S.view === 'downloads') return 'Downloads';
  return 'Queue';
}

function updateFsNowPlaying(t) {
  if (!t) return;
  const thumb = $('#fs-thumb');
  if (thumb) {
    if (!thumb._boundError) {
      thumb._boundError = true;
      thumb.onerror = () => {
        const curSrc = thumb.src || '';
        const raw = (t && t.thumb) || '';
        if (curSrc.includes('maxresdefault.jpg')) {
          thumb.src = curSrc.replace('maxresdefault.jpg', 'hqdefault.jpg');
        } else if (raw && curSrc !== raw) {
          thumb.src = raw;
        } else if (t && t.id && /^[A-Za-z0-9_-]{11}$/.test(t.id) && !curSrc.includes('hqdefault.jpg')) {
          thumb.src = `https://i.ytimg.com/vi/${t.id}/hqdefault.jpg`;
        } else {
          thumb.removeAttribute('src');
        }
      };
    }

    if (S.fsOpen) {
      const npThumb = $('#np-thumb');
      const npSrc = npThumb ? (npThumb.currentSrc || npThumb.src || '') : '';
      const rawThumb = t.thumb || npSrc;
      const fsThumb = getFullscreenThumbUrl(rawThumb);

      // Instant 0ms handover: if #np-thumb has an active image and #fs-thumb doesn't yet, copy immediately
      if (npSrc && (!thumb.getAttribute('src') || !thumb.src)) {
        thumb.src = npSrc;
      }

      if (fsThumb) {
        if (thumb.src !== fsThumb) {
          // Preload high-res image before swapping to prevent flicker or blank gaps
          const highRes = new Image();
          highRes.src = fsThumb;
          highRes.onload = () => {
            const cur = curTrack();
            if (cur && cur.id === t.id && thumb) {
              thumb.src = fsThumb;
            }
          };
          highRes.onerror = () => {
            if (fsThumb.includes('maxresdefault.jpg')) {
              const hqUrl = fsThumb.replace('maxresdefault.jpg', 'hqdefault.jpg');
              if (thumb.src !== hqUrl) thumb.src = hqUrl;
            } else if (rawThumb && thumb.src !== rawThumb) {
              thumb.src = rawThumb;
            }
          };
          // If we don't even have a low-res source yet, set immediately so loading starts
          if (!thumb.getAttribute('src')) {
            thumb.src = fsThumb;
          }
        }
      } else if (rawThumb) {
        if (thumb.src !== rawThumb) thumb.src = rawThumb;
      } else if (t.id && /^[A-Za-z0-9_-]{11}$/.test(t.id)) {
        thumb.src = `https://i.ytimg.com/vi/${t.id}/hqdefault.jpg`;
      } else {
        thumb.removeAttribute('src');
      }
    }
  }
  const title = $('#fs-title');
  if (title) title.textContent = t.title || 'My Music';
  const a = $('#fs-artist');
  if (a) a.textContent = t.artist || '';
  const ctxTitle = $('#fs-context-title');
  if (ctxTitle) ctxTitle.textContent = getContextTitle();
  updateFavBtn();
  updateFsLyricsPreview(t);
  if (S.fsTab === 'lyrics') renderFsLyrics(t);
  if (S.fsTab === 'queue') renderFsQueue();
}

function updateFsLyricsPreview(t) {
  const prevText = $('#fs-ly-preview-text');
  if (!prevText) return;
  if (S.lyrics && S.lyrics.synced && S.lyrics.synced.length) {
    const lines = $$('#fs-lyrics-body .fs-ly-row');
    const onLine = lines.find(l => l.classList.contains('on'));
    if (onLine) prevText.textContent = onLine.textContent;
    else prevText.textContent = S.lyrics.synced[0].text || '…';
  } else if (S.lyrics && S.lyrics.plain) {
    prevText.textContent = S.lyrics.plain.split('\n')[0] || '…';
  } else if (S.lyrics === null) {
    prevText.textContent = 'Loading lyrics…';
  } else {
    prevText.textContent = 'No lyrics for this one yet';
  }
}

const LYRIC_ICONS = {
  heart: '❤️', hearts: '💕', love: '💖', baby: '👶', kiss: '💋', lips: '💋',
  sun: '☀️', sunshine: '☀️', morning: '🌅', day: '☀️', light: '💡', lights: '💡',
  night: '🌙', midnight: '🌙', dark: '🌑', moon: '🌕',
  star: '⭐', stars: '✨', sky: '🌌', space: '🪐',
  rain: '🌧️', rainy: '🌧️', tear: '💧', tears: '💧', cry: '😢', crying: '😭', ocean: '🌊', sea: '🌊',
  fire: '🔥', flame: '🔥', burn: '🔥', burning: '🔥', hot: '🔥', smoke: '💨',
  car: '🚗', drive: '🏎️', driving: '🚘', ride: '🚗', road: '🛣️', fast: '⚡',
  money: '💵', cash: '💰', rich: '💎', diamond: '💎', gold: '🏆', dollar: '💵',
  phone: '📱', call: '📞', calling: '📞', ring: '💍',
  time: '⏳', clock: '⏰', hours: '⌛', forever: '♾️', wait: '⏳',
  eye: '👁️', eyes: '👀', see: '👁️', look: '👀', watch: '👀',
  home: '🏠', house: '🏡', city: '🏙️', town: '🏘️', street: '🛣️',
  music: '🎵', song: '🎶', dance: '💃', dancing: '🕺', sing: '🎤', sound: '🔊',
  alone: '🥀', lonely: '🥀', rose: '🌹', flower: '🌸', dead: '💀', die: '💀', death: '💀',
  dream: '💭', dreaming: '💭', sleep: '💤', wake: '⏰', bed: '🛏️',
  friend: '🤝', friends: '🤝', girl: '👧', boy: '👦', man: '👨',
  mind: '🧠', head: '👤', thought: '💭', thoughts: '💭', soul: '✨',
  run: '🏃', running: '🏃', fly: '🕊️', flying: '✈️', fall: '🍂', falling: '🍂',
  king: '👑', queen: '👑', crown: '👑', angel: '👼', devil: '😈', god: '✨'
};

function formatLyricWords(text) {
  return esc(text).split(/(\s+)/).map(w => {
    if (!w.trim()) return w;
    const clean = w.toLowerCase().replace(/[^a-z]/g, '');
    const icon = LYRIC_ICONS[clean];
    const iconHtml = icon ? `<span class="ly-float-icon">${icon}</span>` : '';
    return `<span class="ly-w ${icon ? 'has-icon' : ''}" data-word="${clean}">${w}${iconHtml}</span>`;
  }).join('');
}

const LYRIC_STYLE_POOL = [
  'dynamic-stage',
  'stl-spatial-roulette',
  'stl-silk-vinyl',
  'stl-rainbow-party',
  'stl-sky-ring',
  'stl-apple-glass',
  'stl-tiktok-stack',
  'stl-rainbow-per-line',
  'stl-word-constellation',
  'stl-tokyo-neon',
  'stl-bass-shake',
  'cinematic',
  'apple-music',
  'neon-pulse',
  'vinyl-sleeve',
  'waveform-beat',
  'glass-focus',
  'verci-visual',
  'verci-chat',
  'verci-notifications',
  'verci-fisheye',
  'verci-code',
  'verci-constellation'
];

const LYRIC_STYLE_LABELS = {
  'random': 'Auto-Randomize per Song',
  'dynamic-stage': 'Dynamic Stage v5 (Custom Studio)',
  'stl-spatial-roulette': 'Spatial Roulette (Studio v5)',
  'stl-silk-vinyl': 'Silk Thread & Vinyl (Studio v5)',
  'stl-rainbow-party': 'Rainbow Flow Party (Studio v5)',
  'stl-sky-ring': '3D Sky Ring (Studio v5)',
  'stl-apple-glass': 'Apple Glass Karaoke (Studio v5)',
  'stl-tiktok-stack': 'TikTok Kinetic Stack (Studio v5)',
  'stl-rainbow-per-line': 'Rainbow Per-Line (Studio v5)',
  'stl-word-constellation': 'Word Constellation (Studio v5)',
  'stl-tokyo-neon': 'Tokyo Neon Bloom (Studio v5)',
  'stl-ghost-whisper': 'Ghost Whisper (Studio v5)',
  'stl-bass-shake': 'Bass Shake Hype (Studio v5)',
  'stl-minimal-studio': 'Minimalist Studio (Studio v5)',
  'stl-minecraft-hud': 'Minecraft HUD (Classic)',
  'stl-kinetic-video': 'Kinetic Lyric Video (Classic)',
  'stl-alternate-sides': 'Alternate Sides (Classic)',
  'stl-typewriter-minimal': 'Typewriter Minimal (Classic)',
  'stl-pvp-words': 'PvP Words (Classic)',
  'stl-scatter-ring': '3D Scatter Ring (Classic)',
  'stl-kangetsu-beat': 'Kangetsu Beat Edit (Classic)',
  'stl-cyber-terminal': 'Cyber Terminal (Classic)',
  'cinematic': 'Cinematic Story (My Music Cosmic Engine)',
  'apple-music': 'Apple Music Kinetic Blur',
  'neon-pulse': 'Neon Synthwave Pulse',
  'vinyl-sleeve': 'Editorial Vinyl Liner',
  'waveform-beat': 'Rhythmic Beat Bars',
  'glass-focus': 'Liquid Glass Spotlight',
  'verci-visual': 'Verci Visual (Animated Emojis)',
  'verci-chat': 'Verci iMessage Conversation',
  'verci-notifications': 'Verci iOS Lock-Screen Notifications',
  'verci-fisheye': 'Verci 3D Fisheye Lens Stack',
  'verci-code': 'Verci Code Terminal & Cursor',
  'verci-constellation': 'Verci Constellation Star Nodes',
  'karaoke': 'Classic Karaoke',
  'minimal': 'Minimalist Clean'
};

const CLASSIC_LYRIC_STYLE_POOL = [
  'cinematic',
  'apple-music',
  'neon-pulse',
  'vinyl-sleeve',
  'waveform-beat',
  'glass-focus',
  'verci-visual',
  'verci-chat',
  'verci-notifications',
  'verci-fisheye',
  'verci-code',
  'verci-constellation'
];

const QUICK_LYRIC_CHIPS = [
  { id: 'dynamic-stage', label: '🎬 Studio v5' },
  { id: 'stl-spatial-roulette', label: '🎲 Spatial' },
  { id: 'stl-silk-vinyl', label: '🪡 Silk Vinyl' },
  { id: 'cinematic', label: '✨ Cinematic' },
  { id: 'apple-music', label: '🎵 Apple Blur' }
];

const LEGACY_QUICK_LYRIC_CHIPS = [
  { id: 'cinematic', label: '✨ Cinematic' },
  { id: 'apple-music', label: '🎵 Apple Blur' },
  { id: 'verci-visual', label: '✨ Verci Visual' },
  { id: 'neon-pulse', label: '⚡ Neon Pulse' },
  { id: 'minimal', label: '📄 Minimal' }
];

function getEffectiveLyricsStyle(t) {
  const pref = (settings().lyricsStyle) || 'random';
  const legacy = isLegacyMode();
  const poolSource = legacy ? CLASSIC_LYRIC_STYLE_POOL : LYRIC_STYLE_POOL;
  if (pref === 'random') {
    if (!S.trackLyricStyles) S.trackLyricStyles = new Map();
    const trackId = (t && t.id) || (curTrack() && curTrack().id) || 'curr';
    const existing = S.trackLyricStyles.get(trackId);
    if (!existing || (legacy && isStudioStyleId(existing))) {
      const pool = poolSource.filter(s => s !== S._lastRandomLyricStyle);
      const chosen = pool[Math.floor(Math.random() * pool.length)] || poolSource[0];
      S._lastRandomLyricStyle = chosen;
      S.trackLyricStyles.set(trackId, chosen);
      if (S.trackLyricStyles.size > 100) {
        const firstKey = S.trackLyricStyles.keys().next().value;
        S.trackLyricStyles.delete(firstKey);
      }
    }
    return S.trackLyricStyles.get(trackId);
  }
  if (legacy && isStudioStyleId(pref)) {
    return 'cinematic';
  }
  return pref;
}


// ---------- Dynamic Lyrics Studio v5 Multilingual Controller ----------
let dynFxCanvas = null;
let dynLyricsRenderer = null;
let dynBezierEditor = null;
let dynActiveAccent = '#38bdf8';
let dynLastFxTs = 0;
let dynLastTimelineIdx = -1;

function isDynamicStyle(styleId) {
  if (isLegacyMode()) return false;
  return isStudioStyleId(styleId);
}

function hslToHexColor(h, s, l) {
  const hue = ((Number(h) || 0) % 360 + 360) % 360;
  const sat = Math.max(0, Math.min(100, Number(s) || 0)) / 100;
  const lig = Math.max(0, Math.min(100, Number(l) || 0)) / 100;
  const a = sat * Math.min(lig, 1 - lig);
  const f = (n) => {
    const k = (n + hue / 30) % 12;
    const col = lig - a * Math.max(Math.min(k - 3, 9 - k, 1), -1);
    return Math.round(255 * col).toString(16).padStart(2, '0');
  };
  return '#' + f(0) + f(8) + f(4);
}

function resolveCurrentAlbumHex() {
  return hslToHexColor(vizS.hue || 258, 84, 66);
}

function getDynamicConfigForStyle(styleId) {
  if (typeof DynamicLyricsEngine === 'undefined') return {};
  const saved = DynamicLyricsEngine.normalizeConfig(settings().dynamicLyricsConfig || DynamicLyricsEngine.DEFAULT_CONFIG);
  const preset = DynamicLyricsEngine.getPresetByStyleId(styleId);
  if (preset) {
    return DynamicLyricsEngine.normalizeConfig({
      ...preset.config,
      backdropMode: preset.styleId === 'stl-minecraft-hud' ? 'hud' : (saved.backdropMode || preset.config.backdropMode || 'app'),
      presetName: preset.name
    });
  }
  return saved;
}

function copyDynamicText(text, okMsg) {
  const val = String(text || '');
  if (navigator.clipboard && typeof navigator.clipboard.writeText === 'function') {
    navigator.clipboard.writeText(val).then(() => toast(okMsg)).catch(() => fallbackCopy(val, okMsg));
  } else {
    fallbackCopy(val, okMsg);
  }
}

function fallbackCopy(val, okMsg) {
  const temp = document.createElement('textarea');
  temp.value = val;
  temp.style.position = 'fixed';
  temp.style.opacity = '0';
  document.body.appendChild(temp);
  temp.select();
  try {
    document.execCommand('copy');
    toast(okMsg);
  } catch {
    toast('Could not copy automatically');
  }
  document.body.removeChild(temp);
}

function buildLrcTextFromLyrics(syncedArr) {
  if (!Array.isArray(syncedArr) || !syncedArr.length) return '';
  return syncedArr.map(l => {
    const sec = Math.max(0, Number(l.t) || 0);
    const m = Math.floor(sec / 60);
    const s = (sec % 60).toFixed(2).padStart(5, '0');
    return `[${String(m).padStart(2, '0')}:${s}] ${l.text || ''}`;
  }).join('\n');
}

function renderDynamicLrcList(lines) {
  const listEl = $('#fs-stl-lrc-list');
  if (!listEl) return;
  dynLastTimelineIdx = -1;
  if (!Array.isArray(lines) || !lines.length) {
    listEl.innerHTML = '<div class="stl-lrc-empty">No synced timestamps available for this track.</div>';
    return;
  }
  listEl.innerHTML = lines.map((line, idx) =>
    `<button type="button" class="stl-lrc-row" data-t="${line.startTime}" data-idx="${idx}"><span class="stl-lrc-time">${fmtDur(line.startTime)}</span><span class="stl-lrc-text">${esc(line.text)}</span></button>`
  ).join('');
}

function highlightDynamicLrcRow(activeIdx) {
  if (activeIdx === dynLastTimelineIdx) return;
  dynLastTimelineIdx = activeIdx;
  const rows = $$('#fs-stl-lrc-list .stl-lrc-row');
  rows.forEach((row, idx) => row.classList.toggle('active', idx === activeIdx));
  if (activeIdx >= 0 && rows[activeIdx] && S.dynamicLrcDrawerOpen) {
    rows[activeIdx].scrollIntoView({ block: 'nearest', behavior: 'smooth' });
  }
}

function setStlTogglePill(id, isOn) {
  const btn = $('#' + id);
  if (!btn) return;
  btn.setAttribute('aria-pressed', String(!!isOn));
  const pill = btn.querySelector('.stl-status-pill');
  if (!pill) return;
  pill.textContent = isOn ? 'ON' : 'OFF';
  pill.classList.toggle('on', !!isOn);
}

function syncDynamicStudioUI() {
  if (!dynLyricsRenderer || typeof DynamicLyricsEngine === 'undefined') return;
  const c = dynLyricsRenderer.config;
  const presetLabel = $('#fs-stl-telemetry-preset');
  if (presetLabel) presetLabel.textContent = c.presetName || 'Custom Mix';

  setStlTogglePill('stl-toggle-prev-ghost', c.prevGhost);
  setStlTogglePill('stl-toggle-next-preview', c.nextPreview);
  setStlTogglePill('stl-toggle-countdown', c.countdown);
  setStlTogglePill('stl-toggle-karaoke', c.karaokeFill);
  setStlTogglePill('stl-toggle-outline', c.outline);
  setStlTogglePill('stl-toggle-notes-sparkles', c.notesAndSparkles);
  setStlTogglePill('stl-toggle-beat-shockwave', c.beatShockwave);
  setStlTogglePill('stl-toggle-spectrum-bars', c.spectrumBars);
  setStlTogglePill('stl-toggle-party-mode', c.partyMode);

  const spreadEl = $('#stl-slider-spawn-spread');
  if (spreadEl) spreadEl.value = String(c.spawnSpread);
  const spreadVal = $('#stl-val-spawn-spread');
  if (spreadVal) spreadVal.textContent = c.spawnSpread + '%';

  $('#stl-btn-cluster-line')?.classList.toggle('active', c.clusterMode !== 'word');
  $('#stl-btn-cluster-word')?.classList.toggle('active', c.clusterMode === 'word');

  $$('#stl-pool-entrances .stl-pool-chip').forEach(ch => {
    ch.classList.toggle('active', (c.entrancePool || []).includes(ch.dataset.id));
  });
  $$('#stl-pool-motions .stl-chip-pool .stl-pool-chip, #stl-pool-motions .stl-pool-chip').forEach(ch => {
    ch.classList.toggle('active', (c.motionPool || []).includes(ch.dataset.id));
  });

  const fontScaleEl = $('#stl-slider-font-scale');
  if (fontScaleEl) fontScaleEl.value = String(c.fontScale);
  const fontScaleVal = $('#stl-val-font-scale');
  if (fontScaleVal) fontScaleVal.textContent = c.fontScale.toFixed(2) + 'x';

  const syncOffEl = $('#stl-slider-sync-offset');
  if (syncOffEl) syncOffEl.value = String(c.syncOffsetMs);
  const syncOffVal = $('#stl-val-sync-offset');
  if (syncOffVal) syncOffVal.textContent = (c.syncOffsetMs > 0 ? '+' : '') + c.syncOffsetMs + ' ms';

  const envSel = $('#stl-ctrl-env'); if (envSel) envSel.value = c.stageEnv || 'ambient';
  const lbSel = $('#stl-ctrl-lyric-backdrop'); if (lbSel) lbSel.value = c.lyricBackdrop || 'none';
  const entSel = $('#stl-ctrl-entrance'); if (entSel) entSel.value = c.entranceOverride || c.entrance;
  const motSel = $('#stl-ctrl-motion'); if (motSel) motSel.value = c.motionOverride || c.motion;
  const exitSel = $('#stl-ctrl-exit'); if (exitSel) exitSel.value = c.exit;
  const durEl = $('#stl-slider-entrance-dur'); if (durEl) durEl.value = String(c.entranceDurMs);
  const durVal = $('#stl-val-entrance-dur'); if (durVal) durVal.textContent = c.entranceDurMs + ' ms';

  const colMode = $('#stl-ctrl-color-mode'); if (colMode) colMode.value = c.colorMode;
  const fontFam = $('#stl-ctrl-font-family'); if (fontFam) fontFam.value = c.fontFamily;
  const glowSel = $('#stl-ctrl-glow'); if (glowSel) glowSel.value = c.glowStrength;

  const sparkEl = $('#stl-slider-sparkle-amount'); if (sparkEl) sparkEl.value = String(c.sparkleAmount);
  const sparkVal = $('#stl-val-sparkle-amount'); if (sparkVal) sparkVal.textContent = c.sparkleAmount + '%';

  const resolvedHex = dynLyricsRenderer.getResolvedAccent();
  const hexLabel = $('#stl-accent-hex-label');
  if (hexLabel) hexLabel.textContent = c.accentColor === 'auto' ? `AUTO (${resolvedHex.toUpperCase()})` : c.accentColor.toUpperCase();
  const picker = $('#stl-custom-color-picker');
  if (picker) picker.value = resolvedHex;

  $$('.stl-swatch-btn').forEach(sw => {
    const match = sw.dataset.stlColor && sw.dataset.stlColor.toLowerCase() === String(c.accentColor).toLowerCase();
    sw.classList.toggle('active', !!match);
  });

  $$('.stl-layout-card').forEach(btn => {
    btn.classList.toggle('active', btn.dataset.stlLayout === c.layout);
  });

  $$('.stl-backdrop-btn').forEach(btn => {
    btn.classList.toggle('active', btn.dataset.stlBackdrop === (c.backdropMode || 'app'));
  });

  $$('.stl-curve-btn').forEach(btn => {
    const vals = (btn.dataset.curve || '').split(',').map(Number);
    const same = vals.length === 4 && c.bezier.every((v, i) => Math.abs(v - vals[i]) < 0.02);
    btn.classList.toggle('active', same);
  });

  if (dynBezierEditor) dynBezierEditor.setValues(c.bezier, false);

  const codeInp = $('#stl-look-code-input');
  if (codeInp) codeInp.value = DynamicLyricsEngine.generateLookCode(c, resolveCurrentAlbumHex());
}

function applyDynamicStudioPatch(partial, retriggerEntrance = false, presetName = null, targetStyleId = 'dynamic-stage') {
  if (typeof DynamicLyricsEngine === 'undefined') return;
  const base = dynLyricsRenderer ? dynLyricsRenderer.config : getDynamicConfigForStyle(getEffectiveLyricsStyle(curTrack()));
  const nextCfg = DynamicLyricsEngine.normalizeConfig({
    ...base,
    ...partial,
    ...(presetName ? { presetName } : {})
  });

  settings().dynamicLyricsConfig = nextCfg;
  if (targetStyleId) {
    settings().lyricsStyle = targetStyleId;
  }

  mutate({
    type: 'settings.set',
    patch: {
      ...(targetStyleId ? { lyricsStyle: targetStyleId } : {}),
      dynamicLyricsConfig: nextCfg
    }
  });

  const styleSel = $('#fs-lyrics-style-select');
  if (styleSel && targetStyleId) styleSel.value = targetStyleId;
  const setSel = $('#settingLyricsStyle');
  if (setSel && targetStyleId) setSel.value = targetStyleId;
  renderQuickLyricPills(targetStyleId || getEffectiveLyricsStyle(curTrack()));

  if (dynLyricsRenderer) {
    dynLyricsRenderer.applyConfig(nextCfg, retriggerEntrance);
    dynActiveAccent = dynLyricsRenderer.getResolvedAccent();
  }
  syncDynamicStudioUI();

  if (S.fsOpen && S.fsTab === 'lyrics') {
    const dynStage = $('#fs-dynamic-stage');
    if (dynStage && dynStage.classList.contains('hidden')) {
      renderFsLyrics(curTrack());
    } else {
      if (nextCfg.backdropMode === 'hud') {
        fsVizStop();
      } else if (fsVizS.mode !== 'off') {
        fsVizStart();
      }
      highlightLyric(curAudio ? curAudio.currentTime : 0);
    }
  }
}

function setDynamicStudioOpen(open) {
  const legacy = isLegacyMode();
  S.dynamicStudioOpen = legacy ? false : !!open;
  const drawer = $('#fs-studio-drawer');
  const btn = $('#fs-lyrics-studio-btn');
  if (drawer) drawer.classList.toggle('hidden', !S.dynamicStudioOpen);
  if (btn) {
    btn.classList.toggle('hidden', legacy);
    btn.classList.toggle('active', S.dynamicStudioOpen);
  }
  if (dynFxCanvas) setTimeout(() => dynFxCanvas.resize(), 40);
}

function initDynamicLyricsStage() {
  if (typeof DynamicLyricsEngine === 'undefined') return;
  const dynRoot = $('#fs-dynamic-stage');
  const stageEl = $('#fs-stl-stage');
  const fxCanvasEl = $('#fs-dynamic-fx-canvas');
  if (!dynRoot || !stageEl || !fxCanvasEl || dynLyricsRenderer) return;

  dynFxCanvas = new DynamicLyricsEngine.StageFxCanvas(fxCanvasEl);
  dynLyricsRenderer = new DynamicLyricsEngine.DynamicLyricsEngineV5({
    rootEl: dynRoot,
    stageEl,
    prevGhostEl: $('#fs-stl-prev-ghost'),
    countdownEl: $('#fs-stl-countdown'),
    countdownLabelEl: $('#fs-stl-countdown-label'),
    nextPreviewEl: $('#fs-stl-next-preview'),
    emptyEl: $('#fs-stl-empty'),
    plainEl: $('#fs-stl-plain'),
    resolveAutoAccent: resolveCurrentAlbumHex,
    onSpawnBurst: (anchor, color, cfg) => {
      if (!dynFxCanvas) return;
      const reduced = !!settings().lowResourceMode || (typeof window !== 'undefined' && window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
      if (reduced) return;
      dynFxCanvas.triggerSpawnBurst(anchor, color, cfg.beatShockwave !== false, cfg.notesAndSparkles !== false);
    },
    onTelemetry: (() => {
      let progEl = null, zoneEl = null, scriptEl = null;
      let lastPct = -1, lastZone = '', lastScript = '';
      return (telemetry) => {
        if (!progEl) progEl = $('#fs-stl-telemetry-progress');
        if (!zoneEl) zoneEl = $('#fs-stl-telemetry-zone');
        if (!scriptEl) scriptEl = $('#fs-stl-script-badge');
        const nextPct = Math.round(telemetry.pct || 0);
        if (progEl && nextPct !== lastPct) {
          lastPct = nextPct;
          progEl.textContent = nextPct + '%';
        }
        const nextZone = telemetry.zoneText || 'Center';
        if (zoneEl && nextZone !== lastZone) {
          lastZone = nextZone;
          zoneEl.textContent = nextZone;
        }
        const nextScript = telemetry.scriptText || 'Latin (English)';
        if (scriptEl && nextScript !== lastScript) {
          lastScript = nextScript;
          scriptEl.textContent = nextScript;
        }
        dynActiveAccent = telemetry.liveColor || dynLyricsRenderer.getResolvedAccent();
        highlightDynamicLrcRow(telemetry.activeIdx);
      };
    })()
  });

  // Populate Featured v5, Community v5, Legacy v2 & 9 Layout grids
  const officialGrid = $('#stl-official-presets-grid');
  if (officialGrid) {
    officialGrid.innerHTML = DynamicLyricsEngine.OFFICIAL_PRESETS.map(p =>
      `<button type="button" class="stl-preset-card" data-stl-preset="${p.styleId}"><div class="stl-preset-name">${esc(p.name)}</div><div class="stl-preset-desc">${esc(p.desc)}</div></button>`
    ).join('');
    officialGrid.addEventListener('click', (e) => {
      const card = e.target.closest('[data-stl-preset]');
      if (!card) return;
      const preset = DynamicLyricsEngine.getPresetByStyleId(card.dataset.stlPreset);
      if (!preset) return;
      applyDynamicStudioPatch(preset.config, true, preset.name, 'dynamic-stage');
      toast('Applied "' + preset.name + '"');
    });
  }

  const communityList = $('#stl-community-presets-list');
  if (communityList) {
    communityList.innerHTML = DynamicLyricsEngine.COMMUNITY_PRESETS.map(p =>
      `<button type="button" class="stl-community-card" data-stl-preset="${p.styleId}">
        <div class="stl-community-top"><span class="stl-preset-name">${esc(p.name)}</span><span class="stl-creator-tag">${esc(p.creator)}</span></div>
        <div class="stl-preset-desc">${esc(p.desc)}</div>
      </button>`
    ).join('');
    communityList.addEventListener('click', (e) => {
      const card = e.target.closest('[data-stl-preset]');
      if (!card) return;
      const preset = DynamicLyricsEngine.getPresetByStyleId(card.dataset.stlPreset);
      if (!preset) return;
      applyDynamicStudioPatch(preset.config, true, preset.name, 'dynamic-stage');
      toast('Loaded "' + preset.name + '"');
    });
  }

  const legacyList = $('#stl-legacy-presets-list');
  if (legacyList && Array.isArray(DynamicLyricsEngine.LEGACY_PRESETS)) {
    legacyList.innerHTML = DynamicLyricsEngine.LEGACY_PRESETS.map(p =>
      `<button type="button" class="stl-preset-card" data-stl-preset="${p.styleId}"><div class="stl-preset-name">${esc(p.name)}</div><div class="stl-preset-desc">${esc(p.desc)}</div></button>`
    ).join('');
    legacyList.addEventListener('click', (e) => {
      const card = e.target.closest('[data-stl-preset]');
      if (!card) return;
      const preset = DynamicLyricsEngine.getPresetByStyleId(card.dataset.stlPreset);
      if (!preset) return;
      applyDynamicStudioPatch(preset.config, true, preset.name, 'dynamic-stage');
      toast('Applied "' + preset.name + '"');
    });
  }

  const layoutGrid = $('#stl-layout-grid');
  if (layoutGrid) {
    layoutGrid.innerHTML = DynamicLyricsEngine.ALL_LAYOUTS.map(l =>
      `<button type="button" class="stl-layout-card" data-stl-layout="${l.id}"><div class="stl-preset-name">${esc(l.label)}</div><div class="stl-preset-desc">${esc(l.desc)}</div></button>`
    ).join('');
    layoutGrid.addEventListener('click', (e) => {
      const card = e.target.closest('[data-stl-layout]');
      if (!card) return;
      applyDynamicStudioPatch({ layout: card.dataset.stlLayout }, true, 'Custom Mix', 'dynamic-stage');
    });
  }

  // Populate Spatial Roulette Entrance & Motion Multi-Select Chip Pools
  const entPoolEl = $('#stl-pool-entrances');
  if (entPoolEl && Array.isArray(DynamicLyricsEngine.ENTRANCE_OPTIONS)) {
    entPoolEl.innerHTML = DynamicLyricsEngine.ENTRANCE_OPTIONS.map(opt =>
      `<button type="button" class="stl-pool-chip" data-id="${opt.id}">${esc(opt.label)}</button>`
    ).join('');
    entPoolEl.addEventListener('click', (e) => {
      const chip = e.target.closest('.stl-pool-chip');
      if (!chip || !dynLyricsRenderer) return;
      const cur = [...(dynLyricsRenderer.config.entrancePool || [])];
      const id = chip.dataset.id;
      const idx = cur.indexOf(id);
      if (idx >= 0 && cur.length > 1) cur.splice(idx, 1);
      else if (idx === -1) cur.push(id);
      applyDynamicStudioPatch({ entrancePool: cur, entranceOverride: 'roulette' }, true, 'Custom Mix', 'dynamic-stage');
    });
  }

  const motPoolEl = $('#stl-pool-motions');
  if (motPoolEl && Array.isArray(DynamicLyricsEngine.MOTION_OPTIONS)) {
    motPoolEl.innerHTML = DynamicLyricsEngine.MOTION_OPTIONS.map(opt =>
      `<button type="button" class="stl-pool-chip" data-id="${opt.id}">${esc(opt.label)}</button>`
    ).join('');
    motPoolEl.addEventListener('click', (e) => {
      const chip = e.target.closest('.stl-pool-chip');
      if (!chip || !dynLyricsRenderer) return;
      const cur = [...(dynLyricsRenderer.config.motionPool || [])];
      const id = chip.dataset.id;
      const idx = cur.indexOf(id);
      if (idx >= 0 && cur.length > 1) cur.splice(idx, 1);
      else if (idx === -1) cur.push(id);
      applyDynamicStudioPatch({ motionPool: cur, motionOverride: 'roulette' }, true, 'Custom Mix', 'dynamic-stage');
    });
  }

  // Interactive SVG Cubic-Bezier Editor
  const bezSvg = $('#stl-bezier-svg');
  if (bezSvg) {
    dynBezierEditor = new DynamicLyricsEngine.CubicBezierEditor({
      svgEl: bezSvg,
      pathEl: $('#stl-bezier-path'),
      lineP1: $('#stl-bezier-line-p1'),
      lineP2: $('#stl-bezier-line-p2'),
      handleP1: $('#stl-bezier-handle-p1'),
      handleP2: $('#stl-bezier-handle-p2'),
      readoutEl: $('#stl-bezier-readout'),
      onChange: (newBezier) => applyDynamicStudioPatch({ bezier: newBezier }, true, 'Custom Mix', 'dynamic-stage')
    });
  }

  // Studio Drawer Tabs & Close
  $('#fs-studio-close-btn')?.addEventListener('click', () => setDynamicStudioOpen(false));
  $$('.stl-tab-btn').forEach(btn => {
    btn.addEventListener('click', () => {
      const target = btn.dataset.stlTab;
      $$('.stl-tab-btn').forEach(b => b.classList.toggle('active', b.dataset.stlTab === target));
      $$('.stl-tab-panel').forEach(p => p.classList.toggle('hidden', p.id !== 'stl-panel-' + target));
    });
  });

  // Shareable STL5 Code, Import (STL5/STL2), Export TS + Indic, Reset
  const copyLook = () => {
    const code = $('#stl-look-code-input')?.value || DynamicLyricsEngine.generateLookCode(dynLyricsRenderer.config, resolveCurrentAlbumHex());
    copyDynamicText(code, 'Copied STL5 look code to clipboard');
  };
  $('#stl-btn-copy-code')?.addEventListener('click', copyLook);
  $('#fs-stl-copy-quick-btn')?.addEventListener('click', copyLook);

  const importBox = $('#stl-import-box');
  const importTa = $('#stl-import-textarea');
  $('#stl-btn-toggle-import')?.addEventListener('click', () => {
    if (!importBox) return;
    const isHidden = importBox.classList.toggle('hidden');
    if (!isHidden && importTa) {
      importTa.value = '';
      importTa.focus();
    }
  });
  $('#stl-btn-cancel-import')?.addEventListener('click', () => importBox?.classList.add('hidden'));
  $('#stl-btn-apply-import')?.addEventListener('click', () => {
    const parsed = DynamicLyricsEngine.parseLookCode(importTa ? importTa.value : '');
    if (!parsed) {
      toast('Invalid STL5 or STL2 look code format');
      return;
    }
    applyDynamicStudioPatch(parsed, true, 'Imported Look', 'dynamic-stage');
    importBox?.classList.add('hidden');
    toast('Imported look configuration successfully');
  });
  $('#stl-btn-export-ts')?.addEventListener('click', () => {
    const ts = DynamicLyricsEngine.exportTypeScriptPreset(dynLyricsRenderer.config, resolveCurrentAlbumHex());
    copyDynamicText(ts, 'Copied TypeScript v5 preset + Indic cluster tokenizer');
  });
  $('#stl-btn-reset-default')?.addEventListener('click', () => {
    applyDynamicStudioPatch({ ...DynamicLyricsEngine.DEFAULT_CONFIG }, true, 'Spatial Roulette', 'dynamic-stage');
    toast('Reset Studio v5 to Spatial Roulette');
  });

  // Spatial Roulette Controls
  const triggerReroll = () => {
    if (!dynLyricsRenderer) return;
    if (dynLyricsRenderer.config.layout !== 'random-spawn') {
      applyDynamicStudioPatch({ layout: 'random-spawn' }, true, 'Spatial Roulette', 'dynamic-stage');
    } else {
      dynLyricsRenderer.rerollCurrent();
    }
    toast('Rerolled spatial zone & animation');
  };
  $('#stl-btn-reroll-now')?.addEventListener('click', triggerReroll);
  $('#fs-stl-reroll-btn')?.addEventListener('click', triggerReroll);

  $('#stl-slider-spawn-spread')?.addEventListener('input', (e) => applyDynamicStudioPatch({ spawnSpread: parseInt(e.target.value, 10) }, true, 'Custom Mix', 'dynamic-stage'));
  $('#stl-btn-cluster-line')?.addEventListener('click', () => applyDynamicStudioPatch({ layout: 'random-spawn', clusterMode: 'line' }, true, 'Custom Mix', 'dynamic-stage'));
  $('#stl-btn-cluster-word')?.addEventListener('click', () => applyDynamicStudioPatch({ layout: 'random-spawn', clusterMode: 'word' }, true, 'Custom Mix', 'dynamic-stage'));

  // Backdrop, Environment & Lyric Backdrop Pills
  $$('.stl-backdrop-btn').forEach(btn => {
    btn.addEventListener('click', () => {
      applyDynamicStudioPatch({ backdropMode: btn.dataset.stlBackdrop }, false, null, 'dynamic-stage');
    });
  });
  $('#stl-ctrl-env')?.addEventListener('change', (e) => applyDynamicStudioPatch({ stageEnv: e.target.value }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-ctrl-lyric-backdrop')?.addEventListener('change', (e) => applyDynamicStudioPatch({ lyricBackdrop: e.target.value }, false, 'Custom Mix', 'dynamic-stage'));

  // Layout & Context Toggles & Sliders
  $('#stl-toggle-prev-ghost')?.addEventListener('click', () => applyDynamicStudioPatch({ prevGhost: !dynLyricsRenderer.config.prevGhost }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-toggle-next-preview')?.addEventListener('click', () => applyDynamicStudioPatch({ nextPreview: !dynLyricsRenderer.config.nextPreview }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-toggle-countdown')?.addEventListener('click', () => applyDynamicStudioPatch({ countdown: !dynLyricsRenderer.config.countdown }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-toggle-karaoke')?.addEventListener('click', () => applyDynamicStudioPatch({ karaokeFill: !dynLyricsRenderer.config.karaokeFill }, false, 'Custom Mix', 'dynamic-stage'));

  $('#stl-slider-font-scale')?.addEventListener('input', (e) => applyDynamicStudioPatch({ fontScale: parseFloat(e.target.value) }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-slider-sync-offset')?.addEventListener('input', (e) => applyDynamicStudioPatch({ syncOffsetMs: parseInt(e.target.value, 10) }, false, 'Custom Mix', 'dynamic-stage'));

  // Animation Controls
  $('#stl-ctrl-entrance')?.addEventListener('change', (e) => {
    const val = e.target.value;
    applyDynamicStudioPatch({ entranceOverride: val, ...(val !== 'roulette' ? { entrance: val } : {}) }, true, 'Custom Mix', 'dynamic-stage');
  });
  $('#stl-ctrl-motion')?.addEventListener('change', (e) => {
    const val = e.target.value;
    applyDynamicStudioPatch({ motionOverride: val, ...(val !== 'roulette' ? { motion: val } : {}) }, false, 'Custom Mix', 'dynamic-stage');
  });
  $('#stl-ctrl-exit')?.addEventListener('change', (e) => applyDynamicStudioPatch({ exit: e.target.value }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-slider-entrance-dur')?.addEventListener('input', (e) => applyDynamicStudioPatch({ entranceDurMs: parseInt(e.target.value, 10) }, true, 'Custom Mix', 'dynamic-stage'));
  $$('.stl-curve-btn').forEach(btn => {
    btn.addEventListener('click', () => {
      const vals = (btn.dataset.curve || '').split(',').map(Number);
      if (vals.length === 4) applyDynamicStudioPatch({ bezier: vals }, true, 'Custom Mix', 'dynamic-stage');
    });
  });

  // Style & FX Controls
  $('#stl-ctrl-color-mode')?.addEventListener('change', (e) => applyDynamicStudioPatch({ colorMode: e.target.value }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-ctrl-font-family')?.addEventListener('change', (e) => applyDynamicStudioPatch({ fontFamily: e.target.value }, false, 'Custom Mix', 'dynamic-stage'));
  $$('.stl-swatch-btn').forEach(sw => {
    sw.addEventListener('click', () => applyDynamicStudioPatch({ accentColor: sw.dataset.stlColor }, false, 'Custom Mix', 'dynamic-stage'));
  });
  $('#stl-custom-color-picker')?.addEventListener('input', (e) => applyDynamicStudioPatch({ accentColor: e.target.value }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-ctrl-glow')?.addEventListener('change', (e) => applyDynamicStudioPatch({ glowStrength: e.target.value }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-toggle-notes-sparkles')?.addEventListener('click', () => applyDynamicStudioPatch({ notesAndSparkles: !dynLyricsRenderer.config.notesAndSparkles }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-toggle-beat-shockwave')?.addEventListener('click', () => applyDynamicStudioPatch({ beatShockwave: !dynLyricsRenderer.config.beatShockwave }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-toggle-spectrum-bars')?.addEventListener('click', () => applyDynamicStudioPatch({ spectrumBars: !dynLyricsRenderer.config.spectrumBars }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-slider-sparkle-amount')?.addEventListener('input', (e) => applyDynamicStudioPatch({ sparkleAmount: parseInt(e.target.value, 10) }, false, 'Custom Mix', 'dynamic-stage'));
  $('#stl-toggle-party-mode')?.addEventListener('click', () => applyDynamicStudioPatch({ partyMode: !dynLyricsRenderer.config.partyMode }, false, 'Custom Mix', 'dynamic-stage'));

  // Seek by clicking Previous Ghost or Next Preview on stage
  const seekByStageTs = (el) => {
    if (!el || !el.dataset.t) return;
    const ts = parseFloat(el.dataset.t);
    if (isNaN(ts)) return;
    const tTrack = curTrack();
    const curOff = (tTrack && S.store && S.store.lyricsOffsets && S.store.lyricsOffsets[tTrack.id]) || 0;
    const fineOff = dynLyricsRenderer ? (dynLyricsRenderer.config.syncOffsetMs || 0) : 0;
    curAudio.currentTime = Math.max(0, ts - ((curOff + fineOff) / 1000));
    syncPresence();
    highlightLyric(curAudio.currentTime);
  };
  $('#fs-stl-prev-ghost')?.addEventListener('click', (e) => seekByStageTs(e.currentTarget));
  $('#fs-stl-next-preview')?.addEventListener('click', (e) => seekByStageTs(e.currentTarget));

  // .LRC Timeline Seeker Drawer
  const lrcDrawer = $('#fs-stl-lrc-drawer');
  const setLrcDrawerOpen = (open) => {
    S.dynamicLrcDrawerOpen = !!open;
    if (lrcDrawer) lrcDrawer.classList.toggle('hidden', !S.dynamicLrcDrawerOpen);
    $('#fs-stl-timeline-btn')?.classList.toggle('active', S.dynamicLrcDrawerOpen);
    if (dynFxCanvas) setTimeout(() => dynFxCanvas.resize(), 40);
  };
  $('#fs-stl-timeline-btn')?.addEventListener('click', () => setLrcDrawerOpen(!S.dynamicLrcDrawerOpen));
  $('#fs-stl-close-lrc-btn')?.addEventListener('click', () => setLrcDrawerOpen(false));
  $('#fs-stl-copy-lrc-btn')?.addEventListener('click', () => {
    const t = curTrack();
    const r = (S.showTranslated && t && S.translatedLyrics.get(t.id)) ? S.translatedLyrics.get(t.id) : S.lyrics;
    if (!r || !r.synced || !r.synced.length) {
      toast('No synced .LRC lines available');
      return;
    }
    copyDynamicText(buildLrcTextFromLyrics(r.synced), 'Copied synced .LRC lyrics');
  });
  $('#fs-stl-lrc-list')?.addEventListener('click', (e) => {
    const row = e.target.closest('.stl-lrc-row');
    if (row) seekByStageTs(row);
  });

  syncDynamicStudioUI();
}

function renderFsLyrics(t) {
  t = t || curTrack();
  S._lastFsLy = -1;
  const body = $('#fs-lyrics-body');
  if (!body) return;

  if (!body._scrollBound) {
    body._scrollBound = true;
    body.addEventListener('wheel', () => { body._userScrolling = Date.now(); }, { passive: true });
    body.addEventListener('touchstart', () => { body._userScrolling = Date.now(); }, { passive: true });
  }

  const r = (S.showTranslated && t && S.translatedLyrics.get(t.id)) ? S.translatedLyrics.get(t.id) : S.lyrics;
  const offVal = $('#fs-ly-off-val');
  const curOff = (t && S.store && S.store.lyricsOffsets && S.store.lyricsOffsets[t.id]) || 0;
  if (offVal) offVal.textContent = (curOff > 0 ? '+' : '') + curOff + 'ms';

  const isRandom = (settings().lyricsStyle || 'random') === 'random';
  const curStyle = getEffectiveLyricsStyle(t);
  const styleSel = $('#fs-lyrics-style-select');
  if (styleSel) {
    const randomOpt = styleSel.querySelector('option[value="random"]');
    if (randomOpt) {
      const activeLabel = LYRIC_STYLE_LABELS[curStyle] || curStyle;
      randomOpt.textContent = isRandom ? `🔀 Auto-Randomize (${activeLabel})` : '🔀 Auto-Randomize per Song';
    }
    styleSel.value = isRandom ? 'random' : curStyle;
  }
  renderQuickLyricPills(curStyle);

  const hasLyrics = !!(r && ((r.synced && r.synced.length) || (r.plain && typeof r.plain === 'string' && r.plain.trim().length > 0)));

  // Feed My Music Cosmic Engine
  if (typeof CosmicEngine !== 'undefined') {
    if (hasLyrics) {
      CosmicEngine.setLyrics(r, t ? t.id : '');
    } else {
      CosmicEngine.clear();
      CosmicEngine.statusText = r === null ? 'Loading lyrics…' : 'No lyrics found for this track';
    }
    const mood = CosmicEngine.getMood();
    const moodBadge = $('#fs-cinematic-mood-badge');
    if (moodBadge) {
      moodBadge.classList.toggle('hidden', !hasLyrics);
      const moodText = $('#fs-mood-text');
      if (moodText) moodText.textContent = `${mood.icon} ${mood.name}`;
      moodBadge.style.color = mood.accent;
      moodBadge.style.borderColor = mood.accent;
    }
  }

  if (r === null) {
    body.innerHTML = '<div class="fs-lyrics-empty">Loading lyrics…</div>';
    S._fsLines = [];
  } else if (hasLyrics && r.synced && r.synced.length) {
    body.innerHTML = r.synced.map((l, idx) => {
      const words = formatLyricWords(l.text);
      const lineNum = String(idx + 1).padStart(2, '0');
      const isAlt = idx % 2 === 1;
      const ts = l.t != null ? fmtDur(l.t) : '';
      return `<div class="fs-ly-row ${isAlt ? 'bubble-out' : 'bubble-in'}" data-t="${l.t != null ? l.t : ''}" data-idx="${idx}"><span class="ly-ts-pill">${ts}</span><span class="verci-code-prefix"><span class="code-ln">${lineNum}</span> <span class="code-kw">const</span> <span class="code-fn">verse_${lineNum}</span> = </span><span class="ly-beat-bars" aria-hidden="true"><i></i><i></i><i></i><i></i></span><span class="ly-text-content">${words}</span><span class="code-cursor">█</span><div class="verci-chat-tail"></div></div>`;
    }).join('');
    S._fsLines = Array.from(body.querySelectorAll('.fs-ly-row')).map(row => ({
      el: row,
      t: parseFloat(row.dataset.t) || 0,
      words: Array.from(row.querySelectorAll('.ly-w')),
      lastLit: -1
    }));
  } else if (hasLyrics && r.plain) {
    body.innerHTML = `<div class="fs-lyrics-plain" style="font-size:25px;line-height:1.85;white-space:pre-wrap;color:rgba(255,255,255,0.88);">${esc(r.plain)}</div>`;
    S._fsLines = [];
  } else {
    body.innerHTML = '<div class="fs-lyrics-empty">No lyrics found for this track</div>';
    S._fsLines = [];
  }

  // Seeking on lyric click
  (S._fsLines || []).forEach(item => {
    item.el.addEventListener('click', () => {
      if (!isNaN(item.t)) {
        curAudio.currentTime = Math.max(0, item.t - (curOff / 1000));
        syncPresence();
        highlightLyric(curAudio.currentTime);
      }
    });
  });

  const cineStage = $('#fs-cinematic-stage');
  const dynStage = $('#fs-dynamic-stage');
  const studioBtn = $('#fs-lyrics-studio-btn');
  const isDyn = isDynamicStyle(curStyle);
  if (studioBtn) {
    studioBtn.classList.toggle('hidden', isLegacyMode());
    studioBtn.classList.toggle('active', S.dynamicStudioOpen && isDyn);
  }

  if (isDyn) {
    initDynamicLyricsStage();
    cineStage?.classList.add('hidden');
    body.classList.add('hidden');
    dynStage?.classList.remove('hidden');
    if (typeof CosmicEngine !== 'undefined') CosmicEngine.stop();

    const activeCfg = getDynamicConfigForStyle(curStyle);
    if (dynLyricsRenderer) {
      const dur = (curAudio && Number.isFinite(curAudio.duration) && curAudio.duration > 0) ? curAudio.duration : (t && t.duration) || 0;
      dynLyricsRenderer.applyConfig({ ...activeCfg, outline: false }, false);
      dynLyricsRenderer.setSublineOptions({
        showRomanization: !!S.showRomanization,
        showTranslation: !!S.showTranslated,
        translatedLines: (t && S.translatedLyrics.get(t.id)?.synced) ? S.translatedLyrics.get(t.id).synced.map(x => x.text) : null,
        romanizerFn: typeof window !== 'undefined' ? window.romanizeText : null
      });
      dynLyricsRenderer.setLyricsData(S.lyrics || r, dur, r === null ? 'Loading lyrics…' : 'No lyrics found for this track');
      dynActiveAccent = dynLyricsRenderer.getResolvedAccent();
      renderDynamicLrcList(dynLyricsRenderer.lines);
      syncDynamicStudioUI();
    }
    setDynamicStudioOpen(S.dynamicStudioOpen);
    if (dynFxCanvas) setTimeout(() => dynFxCanvas.resize(), 40);

    if (activeCfg.backdropMode === 'hud') {
      fsVizStop();
    } else if (S.fsOpen && fsVizS.mode !== 'off') {
      fsVizStart();
    }
  } else if (curStyle === 'cinematic') {
    dynStage?.classList.add('hidden');
    $('#fs-studio-drawer')?.classList.add('hidden');
    if (dynFxCanvas) dynFxCanvas.clear();
    cineStage?.classList.remove('hidden');
    body.classList.add('hidden');
    fsVizStop();
    if (typeof CosmicEngine !== 'undefined') {
      const c = $('#fs-cinematic-canvas');
      if (c && (!CosmicEngine.canvas || CosmicEngine.canvas !== c)) {
        CosmicEngine.init(c);
        ensureTap();
        if (vizS.analyser) CosmicEngine.setAudioSource(vizS.analyser);
      }
      CosmicEngine.resize();
      CosmicEngine.start();
    }
  } else {
    dynStage?.classList.add('hidden');
    $('#fs-studio-drawer')?.classList.add('hidden');
    if (dynFxCanvas) dynFxCanvas.clear();
    cineStage?.classList.add('hidden');
    body.classList.remove('hidden');
    if (typeof CosmicEngine !== 'undefined') CosmicEngine.stop();
    body.className = `fs-lyrics-scroll-body lyrics-style-${curStyle}`;
    if (S.fsOpen && fsVizS.mode !== 'off') {
      fsVizStart();
    }
  }

  highlightLyric(curAudio ? curAudio.currentTime : audio.currentTime);
}

function renderFsQueue() {
  const body = $('#fs-queue-body');
  if (!body) return;
  const cur = curTrack();
  const upcoming = S.order.slice(S.oi + 1).map((orderIdx, offset) => ({
    track: S.queue[orderIdx],
    index: offset
  })).filter(x => x.track);

  let html = '';
  if (cur) {
    html += `
      <div style="font-size:11px;font-weight:700;color:var(--accent);letter-spacing:1px;margin-bottom:8px;text-transform:uppercase;">Now Playing</div>
      <div class="fs-queue-row playing" data-action="fs-q-jump" data-idx="-1">
        <img class="fs-queue-thumb" src="${esc(cur.thumb || '')}" alt="" loading="lazy" decoding="async">
        <div class="fs-queue-meta">
          <div class="fs-queue-title">${esc(cur.title)}</div>
          <div class="fs-queue-artist">${esc(cur.artist || 'Unknown')}</div>
        </div>
        <div class="fs-queue-dur">${fmtDur(cur.duration)}</div>
      </div>
      <div style="font-size:11px;font-weight:700;color:rgba(255,255,255,0.5);letter-spacing:1px;margin:20px 0 8px;text-transform:uppercase;">Next Up (${upcoming.length})</div>
    `;
  }
  if (upcoming.length) {
    html += upcoming.map(item => `
      <div class="fs-queue-row" data-action="fs-q-jump" data-idx="${item.index}">
        <img class="fs-queue-thumb" src="${esc(item.track.thumb || '')}" alt="" loading="lazy" decoding="async">
        <div class="fs-queue-meta">
          <div class="fs-queue-title">${esc(item.track.title)}</div>
          <div class="fs-queue-artist">${esc(item.track.artist || 'Unknown')}</div>
        </div>
        <div class="fs-queue-dur">${fmtDur(item.track.duration)}</div>
      </div>
    `).join('');
  } else {
    html += '<div class="fs-lyrics-empty" style="padding-top:40px;">No more tracks in queue</div>';
  }
  body.innerHTML = html;
}

function shuffleRemaining() {
  if (S.oi >= S.order.length - 1) return;
  const api = getAutoplayApi();
  if (api) {
    S.order = api.buildUpcomingOrder({
      queue: S.queue,
      order: S.order,
      oi: S.oi,
      shuffle: true,
      isPinnedFn: (t) => !!(t && t._playNext)
    });
  } else {
    const cur = S.order.slice(0, S.oi + 1);
    const remaining = S.order.slice(S.oi + 1);
    const pinned = remaining.filter(i => S.queue[i] && S.queue[i]._playNext);
    const unpinned = remaining.filter(i => !S.queue[i] || !S.queue[i]._playNext);
    const anchorIdx = pinned.length ? pinned[pinned.length - 1] : (cur.length ? cur[cur.length - 1] : -1);
    const anchorTrack = anchorIdx >= 0 ? S.queue[anchorIdx] : null;
    S.order = cur.concat(pinned, diversifyOrderIndices(unpinned, S.queue, anchorTrack));
  }
  if (!automixS.mixing && !automixS.starting) {
    automixS.preloadedPos = -1;
    automixS.preloadedId = null;
    automixS.preloadedUrls = null;
  }
  renderQueuePanel();
  if (S.fsOpen && S.fsTab === 'queue') renderFsQueue();
  saveLastQueue();
  scheduleQueuePreCache();
}

function openNowPlayingOverlay() {
  const overlay = $('#nowPlayingOverlay');
  if (!overlay) return;
  S.fsOpen = true;
  document.body.classList.add('fs-open');
  overlay.classList.remove('hidden', 'fs-leaving');
  overlay.classList.add('fs-entering');
  setTimeout(() => overlay.classList.remove('fs-entering'), 360);

  const t = curTrack();
  if (t) {
    // 0ms handover: copy active playerbar thumbnail directly into fullscreen thumbnail immediately
    const npThumb = $('#np-thumb');
    const fsThumb = $('#fs-thumb');
    if (npThumb && fsThumb && (npThumb.currentSrc || npThumb.src)) {
      const activeSrc = npThumb.currentSrc || npThumb.src;
      if (!fsThumb.getAttribute('src')) {
        fsThumb.src = activeSrc;
      }
    }

    if (S.lyricsId !== t.id) {
      S.lyrics = null;
      S.lyricsId = t.id;
      if (typeof CosmicEngine !== 'undefined') CosmicEngine.clear();
      if (dynLyricsRenderer) dynLyricsRenderer.clear('Loading lyrics…');
    }
    updateFsNowPlaying(t);
    if (!S.lyrics || S.lyricsId !== t.id) {
      loadLyrics(t);
    }
  }

  fsVizResize();
  const curStyleNow = getEffectiveLyricsStyle(t);
  const skipBgViz = S.fsTab === 'lyrics' && (curStyleNow === 'cinematic' || (isDynamicStyle(curStyleNow) && getDynamicConfigForStyle(curStyleNow).backdropMode === 'hud'));
  if (!skipBgViz) fsVizStart();
  checkLyricsLoop();
}

function closeNowPlayingOverlay() {
  const overlay = $('#nowPlayingOverlay');
  if (!overlay || overlay.classList.contains('hidden')) return;
  S.fsOpen = false;
  document.body.classList.remove('fs-open');
  checkLyricsLoop();
  overlay.classList.remove('fs-entering');
  overlay.classList.add('fs-leaving');
  setTimeout(() => {
    overlay.classList.remove('fs-leaving');
    overlay.classList.add('hidden');
    fsVizStop();
    if (typeof CosmicEngine !== 'undefined') CosmicEngine.stop();
    if (dynFxCanvas) dynFxCanvas.clear();
  }, 250);
}

function switchFsTab(tabName) {
  S.fsTab = tabName;
  if (tabName !== 'lyrics' && S.dynamicStudioOpen) {
    setDynamicStudioOpen(false);
  }
  $$('.fs-tab-btn').forEach(b => {
    const isAct = b.dataset.tab === tabName;
    b.classList.toggle('active', isAct);
    b.setAttribute('aria-selected', isAct ? 'true' : 'false');
  });
  $$('.fs-tab-view').forEach(v => v.classList.toggle('active', v.id === `fs-view-${tabName}`));
  const t = curTrack();
  if (tabName === 'lyrics') {
    renderFsLyrics(t);
  } else {
    if (typeof CosmicEngine !== 'undefined') CosmicEngine.stop();
    if (dynFxCanvas) dynFxCanvas.clear();
    if (fsVizS.mode !== 'off') {
      fsVizStart();
    }
  }
  if (tabName === 'queue') renderFsQueue();
  checkLyricsLoop();
}

function syncFullscreenButtonUi(isFs) {
  const active = !!isFs || !!document.fullscreenElement;
  S.isWindowFullscreen = active;
  document.body.classList.toggle('is-fullscreen', active);
  const fsBtn = $('#fs-fullscreen-btn');
  if (fsBtn) {
    fsBtn.innerHTML = icon(active ? 'contract' : 'expand');
    fsBtn.title = active ? 'Exit Fullscreen (F11)' : 'Toggle Fullscreen (F11)';
    fsBtn.setAttribute('aria-pressed', active ? 'true' : 'false');
  }
  if (S.fsOpen) {
    setTimeout(() => fsVizResize(), 60);
  }
}

async function toggleWindowFullscreen(force) {
  const target = typeof force === 'boolean' ? force : !(S.isWindowFullscreen || !!document.fullscreenElement);
  try {
    if (window.api) {
      const next = await call('window:setFullScreen', typeof force === 'boolean' ? { enable: force } : {});
      syncFullscreenButtonUi(!!next);
      return !!next;
    }
  } catch (err) {
    console.warn('[fullscreen] native toggle failed, falling back to DOM fullscreen:', err);
  }
  try {
    if (target && !document.fullscreenElement) {
      await document.documentElement.requestFullscreen();
    } else if (!target && document.fullscreenElement) {
      await document.exitFullscreen();
    }
    syncFullscreenButtonUi(!!document.fullscreenElement);
    return !!document.fullscreenElement;
  } catch (err) {
    console.warn('[fullscreen] DOM fullscreen failed:', err);
    return false;
  }
}

function bindNowPlayingOverlayEvents() {
  $('#fs-collapse')?.addEventListener('click', closeNowPlayingOverlay);

  // Tab switching
  $$('.fs-tab-btn').forEach(btn => {
    btn.addEventListener('click', () => {
      switchFsTab(btn.dataset.tab);
    });
  });

  // Lyrics card click switches to lyrics tab
  $('#fs-lyrics-card')?.addEventListener('click', () => {
    switchFsTab('lyrics');
  });

  // Lyrics style selector
  $('#fs-lyrics-style-select')?.addEventListener('change', (e) => {
    setLyricsStyle(e.target.value);
  });

  // Studio v2 drawer toggle button
  $('#fs-lyrics-studio-btn')?.addEventListener('click', () => {
    if (isLegacyMode()) return;
    initDynamicLyricsStage();
    const t = curTrack();
    const curStyle = getEffectiveLyricsStyle(t);
    if (!isDynamicStyle(curStyle)) {
      const nextOpen = !S.dynamicStudioOpen;
      S.dynamicStudioOpen = nextOpen;
      if (nextOpen) {
        setLyricsStyle('dynamic-stage');
        return;
      }
    }
    setDynamicStudioOpen(!S.dynamicStudioOpen);
  });

  // Subtitle seeking in cinematic mode
  $('#fs-cinematic-subtitles')?.addEventListener('click', (e) => {
    const sub = e.target.closest('.cine-sub-line');
    if (!sub || !sub.dataset.t) return;
    const ts = parseFloat(sub.dataset.t);
    const tTrack = curTrack();
    const curOff = (tTrack && S.store && S.store.lyricsOffsets && S.store.lyricsOffsets[tTrack.id]) || 0;
    if (!isNaN(ts)) {
      audio.currentTime = Math.max(0, ts - (curOff / 1000));
      syncPresence();
      highlightLyric(audio.currentTime);
    }
  });

  // Visualizer select
  const vizSel = $('#fs-viz-select');
  if (vizSel) {
    vizSel.value = settings().fsViz || 'bokeh';
    fsVizS.mode = vizSel.value;
    vizSel.addEventListener('change', (e) => {
      fsVizS.mode = e.target.value;
      mutate({ type: 'settings.set', patch: { fsViz: fsVizS.mode } });
      if (fsVizS.mode !== 'off') {
        fsVizResize();
        fsVizStart();
      } else {
        fsVizStop();
      }
      toast('Visualizer: ' + vizSel.options[vizSel.selectedIndex].text);
    });
  }

  // Fullscreen button
  $('#fs-fullscreen-btn')?.addEventListener('click', () => {
    toggleWindowFullscreen();
  });
  document.addEventListener('fullscreenchange', () => {
    syncFullscreenButtonUi(S.isWindowFullscreen || !!document.fullscreenElement);
  });

  // Transport controls
  $('#fs-play')?.addEventListener('click', () => togglePlay());
  $('#fs-prev')?.addEventListener('click', () => prev());
  $('#fs-next')?.addEventListener('click', () => next());
  $('#fs-shuffle')?.addEventListener('click', () => setShuffle(!settings().shuffle));
  $('#fs-repeat')?.addEventListener('click', () => {
    const next = { off: 'all', all: 'one', one: 'off' }[settings().repeat] || 'off';
    setRepeat(next);
  });
  $('#fs-fav')?.addEventListener('click', () => {
    const t = curTrack();
    if (t) toggleFav(t);
  });
  $('#fs-automix')?.addEventListener('click', () => setAutomix(!settings().automix));

  // Volume
  $('#fs-vol-btn')?.addEventListener('click', () => {
    if (audio.volume > 0) { S.lastVol = audio.volume; setVolume(0); }
    else setVolume(S.lastVol || 0.8);
  });
  $('#fs-vol')?.addEventListener('input', (e) => setVolume(parseFloat(e.target.value)));

  // Seek
  const fsSeek = $('#fs-seek');
  if (fsSeek) {
    fsSeek.addEventListener('input', (e) => {
      S.fsSeeking = true;
      const pct = parseFloat(e.target.value);
      fsSeek.style.setProperty('--fill', pct + '%');
      $('#fs-t-cur').textContent = fmtDur((pct / 100) * (audio.duration || 0));
    });
    fsSeek.addEventListener('change', (e) => {
      clearRecoverySeekState(audio);
      audio.currentTime = (parseFloat(e.target.value) / 100) * (audio.duration || 0);
      S.fsSeeking = false;
      syncPresence();
    });
  }

  // Lyrics Offset controls
  $$('#fs-lyrics-offset-bar .fs-off-btn').forEach(btn => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      const t = curTrack();
      if (!t) return;
      const dir = parseInt(btn.dataset.dir, 10);
      adjustLyricsOffset(t, dir * 500);
      renderFsLyrics(t);
    });
  });
  $('#fs-ly-off-reset')?.addEventListener('click', (e) => {
    e.stopPropagation();
    const t = curTrack();
    if (!t) return;
    resetLyricsOffset(t);
    renderFsLyrics(t);
  });

  // Lyrics translate
  $('#fs-lyrics-trans-btn')?.addEventListener('click', async () => {
    const t = curTrack();
    if (t) {
      await toggleTranslateLyrics(t);
      renderFsLyrics(t);
    }
  });

  // Queue row click
  $('#fs-queue-body')?.addEventListener('click', (e) => {
    const row = e.target.closest('.fs-queue-row');
    if (!row) return;
    const idx = parseInt(row.dataset.idx, 10);
    if (!isNaN(idx)) jumpQueue(idx);
  });
  $('#fs-q-shuffle')?.addEventListener('click', () => {
    shuffleRemaining();
    renderFsQueue();
    toast('Queue shuffled');
  });
}

// ---------- album-art accent ----------
function extractHueFromPixels(data) {
  const bins = new Array(24).fill(0);
  let satWeight = 0;
  let count = 0;
  for (let i = 0; i < data.length; i += 4) {
    const r = data[i] / 255, g = data[i + 1] / 255, b = data[i + 2] / 255;
    const mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (mx + mn) / 2;
    const sat = mx === mn ? 0 : (mx - mn) / (1 - Math.abs(2 * l - 1) || 1);
    // Ignore near-black, near-white, and washed-out gray tones
    if (sat < 0.20 || (mx - mn) < 0.14 || l < 0.08 || l > 0.90 || mx < 0.14 || mn > 0.88) continue;
    let hh;
    if (mx === r) hh = ((g - b) / (mx - mn)) * 60;
    else if (mx === g) hh = 120 + ((b - r) / (mx - mn)) * 60;
    else hh = 240 + ((r - g) / (mx - mn)) * 60;
    if (hh < 0) hh += 360;
    bins[Math.min(23, Math.floor(hh / 15))] += sat * sat * sat;
    satWeight += sat;
    count++;
  }
  let bi = -1, bv = 0;
  bins.forEach((v, i) => { if (v > bv) { bv = v; bi = i; } });
  if (bi < 0 || satWeight <= 0) return null;
  const primaryHue = Math.round(bi * 15 + 7.5);

  let bi2 = -1, bv2 = 0;
  bins.forEach((v, i) => {
    const dist = Math.min(Math.abs(i - bi), 24 - Math.abs(i - bi));
    if (dist >= 2 && v > bv2) {
      bv2 = v;
      bi2 = i;
    }
  });

  const secondaryHue = (bi2 >= 0 && bv2 >= bv * 0.06)
    ? Math.round(bi2 * 15 + 7.5)
    : Math.round((primaryHue + 38) % 360);

  const avgSat = count > 0 ? (satWeight / count) : 0.75;

  return {
    hue: primaryHue,
    hueSecondary: secondaryHue,
    sat: avgSat
  };
}

async function extractPaletteFromUrl(url) {
  if (!url) return null;
  // Fast path: if already cached/preloaded in memory, extract directly from Image with zero network fetch
  if (thumbCache && thumbCache.has(url)) {
    try {
      const cachedImg = thumbCache.get(url);
      if (cachedImg && cachedImg.complete && cachedImg.naturalWidth > 0) {
        const c = document.createElement('canvas');
        c.width = 32; c.height = 32;
        const ctx = c.getContext('2d');
        ctx.drawImage(cachedImg, 0, 0, 32, 32);
        const d = ctx.getImageData(0, 0, 32, 32).data;
        const pal = extractHueFromPixels(d);
        if (pal) return pal;
      }
    } catch {}
  }
  // Method 1: fetch + createImageBitmap (bypasses DOM CORS taint, fastest & cleanest in Electron)
  try {
    const resp = await fetch(url);
    if (resp.ok) {
      const blob = await resp.blob();
      const bmp = await createImageBitmap(blob);
      const c = document.createElement('canvas');
      c.width = 32; c.height = 32;
      const ctx = c.getContext('2d');
      ctx.drawImage(bmp, 0, 0, 32, 32);
      if (typeof bmp.close === 'function') bmp.close();
      const d = ctx.getImageData(0, 0, 32, 32).data;
      const pal = extractHueFromPixels(d);
      if (pal) return pal;
    }
  } catch {}

  // Method 2: Image element with crossOrigin anonymous fallback
  return new Promise((resolve) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => {
      try {
        const c = document.createElement('canvas');
        c.width = 32; c.height = 32;
        const x = c.getContext('2d');
        x.drawImage(img, 0, 0, 32, 32);
        const d = x.getImageData(0, 0, 32, 32).data;
        resolve(extractHueFromPixels(d));
      } catch { resolve(null); }
    };
    img.onerror = () => resolve(null);
    img.src = url;
  });
}

function applyAccent(thumb) {
  if (settings().ambientColors === false) {
    const fixedHue = settings().accentHue !== 'auto' && settings().accentHue != null
      ? settings().accentHue : ACC_DEFAULT_HUE;
    setHue(fixedHue === 'auto' ? ACC_DEFAULT_HUE : fixedHue);
    return;
  }
  // When ambientColors is on (default), we ALWAYS extract palette from the playing track's artwork
  if (!thumb) {
    curAccThumb = null;
    const fallbackHue = settings().accentHue !== 'auto' && settings().accentHue != null
      ? settings().accentHue : ACC_DEFAULT_HUE;
    setHue(fallbackHue);
    return;
  }
  curAccThumb = thumb;
  if (accCache.has(thumb)) {
    const cached = accCache.get(thumb);
    setHue(cached ?? ACC_DEFAULT_HUE);
    return;
  }

  (async () => {
    const captured = thumb;
    let palette = await extractPaletteFromUrl(thumb);
    if (!palette && captured === curAccThumb) {
      const bust = thumb + (thumb.includes('?') ? '&' : '?') + '_cb=' + Date.now();
      palette = await extractPaletteFromUrl(bust);
    }
    accCache.set(thumb, palette);
    if (curAccThumb === captured) {
      setHue(palette ?? ACC_DEFAULT_HUE);
    }
  })();
}

function setHue(input, secHue) {
  let h, h2;
  if (typeof input === 'object' && input !== null) {
    h = input.hue;
    h2 = input.hueSecondary;
  } else {
    h = input;
    h2 = secHue;
  }
  if (h == null) h = ACC_DEFAULT_HUE;
  if (h2 == null) h2 = (h + 38) % 360;

  vizS.targetHue = h;
  vizS.targetHueSecondary = h2;
  if (!vizS.raf) {
    vizS.hue = h;
    vizS.hueSecondary = h2;
  }

  const s = document.documentElement.style;
  const isAmbient = settings().ambientColors !== false;

  const accLight = (typeof input === 'object' && input && input.light != null)
    ? input.light
    : ((h >= 205 && h <= 265) ? 50 : (h >= 30 && h <= 75 ? 58 : 56));
  s.setProperty('--hue', h);
  s.setProperty('--accent-hue', h);
  s.setProperty('--hue-2', h2);
  s.setProperty('--accent', `hsl(${h}, 78%, ${accLight}%)`);
  s.setProperty('--accent-2', `hsl(${h2}, 72%, 52%)`);
  s.setProperty('--accent-3', `hsl(${(h + 120) % 360}, 80%, 58%)`);
  s.setProperty('--playing', `hsl(${h}, 85%, 72%)`);
  s.setProperty('--accent-soft', `hsla(${h}, 85%, 60%, 0.28)`);
  s.setProperty('--accent-glow', `hsla(${h}, 90%, 62%, 0.52)`);
  const contrastInk = (typeof MyMusicUiViews !== 'undefined')
    ? MyMusicUiViews.computeContrastInkFromHsl(h, 78, accLight)
    : '#ffffff';
  const [rRgb, gRgb, bRgb] = (typeof MyMusicUiViews !== 'undefined')
    ? MyMusicUiViews.hslToRgb(h, 78, accLight)
    : [168, 85, 247];
  const accentHex = (typeof MyMusicUiViews !== 'undefined')
    ? MyMusicUiViews.rgbToHex(rRgb, gRgb, bRgb)
    : '#a855f7';
  S.activeAccentHex = accentHex;
  S.activeAccentContrast = contrastInk;
  s.setProperty('--accent-hex', accentHex);
  s.setProperty('--accent-contrast', contrastInk);
  const isLight = S.themeMode === 'light' && !isLegacyMode();

  s.setProperty('--glass-brd', isLight ? 'rgba(15, 23, 42, 0.11)' : `hsla(${h}, 50%, 80%, 0.12)`);
  s.setProperty('--glass-brd-hover', isLight ? 'rgba(15, 23, 42, 0.24)' : `hsla(${h}, 60%, 85%, 0.24)`);
  if (dynLyricsRenderer && dynLyricsRenderer.config && dynLyricsRenderer.config.accentColor === 'auto') {
    dynLyricsRenderer.applyConfig({}, false);
    dynActiveAccent = dynLyricsRenderer.getResolvedAccent();
    syncDynamicStudioUI();
  }
  if (typeof tabDynRenderer !== 'undefined' && tabDynRenderer && tabDynRenderer.config && tabDynRenderer.config.accentColor === 'auto') {
    tabDynRenderer.applyConfig({}, false);
  }

  if (isLight) {
    s.setProperty('--bg', isAmbient ? `hsl(${h}, 32%, 96%)` : '#f3f5fa');
    s.setProperty('--bg2', '#ffffff');
    s.setProperty('--bg3', 'rgba(15, 23, 42, 0.06)');
    s.setProperty('--panel', 'rgba(255, 255, 255, 0.78)');
    s.setProperty('--panel-card', 'rgba(255, 255, 255, 0.90)');
    s.setProperty('--panel-opaque', 'rgba(255, 255, 255, 0.94)');
    s.setProperty('--sidebar-bg', isAmbient ? `hsla(${h}, 36%, 97%, 0.80)` : 'rgba(255, 255, 255, 0.76)');
    s.setProperty('--playerbar-bg', 'rgba(255, 255, 255, 0.86)');
    if (isAmbient) {
      s.setProperty('--ambient-wash', `hsla(${h}, 75%, 82%, 0.30)`);
      s.setProperty('--ambient-wash-2', `hsla(${h2}, 70%, 84%, 0.22)`);
    } else {
      s.removeProperty('--ambient-wash');
      s.removeProperty('--ambient-wash-2');
    }
  } else if (isAmbient) {
    // Dynamic background and surface theming derived from song cover art
    s.setProperty('--bg', `hsl(${h}, 30%, 5.5%)`);
    s.setProperty('--bg2', `hsl(${h}, 22%, 8.5%)`);
    s.setProperty('--bg3', `hsla(${h}, 30%, 85%, 0.08)`);
    s.setProperty('--panel', `hsla(${h}, 20%, 11%, 0.72)`);
    s.setProperty('--panel-card', `hsla(${h}, 22%, 10%, 0.54)`);
    s.setProperty('--panel-opaque', `hsla(${h}, 24%, 8%, 0.72)`);
    s.setProperty('--sidebar-bg', `hsla(${h}, 25%, 7%, 0.68)`);
    s.setProperty('--playerbar-bg', `hsla(${h}, 28%, 7%, 0.72)`);
    s.setProperty('--ambient-wash', `hsla(${h}, 70%, 25%, 0.35)`);
    s.setProperty('--ambient-wash-2', `hsla(${h2}, 65%, 20%, 0.25)`);
  } else {
    // Reset to neutral dark theme when ambient is off
    s.setProperty('--bg', '#07090e');
    s.setProperty('--bg2', '#0d1017');
    s.setProperty('--bg3', 'rgba(255, 255, 255, 0.075)');
    s.setProperty('--panel', 'rgba(14, 18, 28, 0.65)');
    s.setProperty('--panel-card', 'rgba(14, 18, 28, 0.52)');
    s.setProperty('--panel-opaque', 'rgba(11, 14, 22, 0.68)');
    s.setProperty('--sidebar-bg', 'rgba(11, 14, 22, 0.62)');
    s.setProperty('--playerbar-bg', 'rgba(10, 13, 20, 0.65)');
    s.removeProperty('--ambient-wash');
    s.removeProperty('--ambient-wash-2');
  }
  if (typeof syncHudOverlay === 'function') syncHudOverlay();
}

// ---------- Discord RPC & Mini mode ----------
const syncPresence = debounce(() => {
  const t = curTrack();
  if (!t) {
    call('presence:update', null);
    return;
  }
  const deck = curAudio || audio;
  call('presence:update', {
    id: t.id,
    title: t.title,
    artist: t.artist,
    album: t.album,
    thumb: t.thumb,
    duration: (deck && deck.duration) || t.duration || 0,
    progress: (deck && deck.currentTime) || 0,
    playing: S.playing && deck && !deck.paused
  });
}, 400);

async function toggleMiniMode(force) {
  try {
    const payload = typeof force === 'boolean' ? { enable: force } : {};
    const isMini = await call('window:setMiniMode', payload);
    document.body.classList.toggle('mini-mode', isMini);
    $('#pb-mini')?.classList.toggle('on', isMini);
    const pbMiniBtn = $('#pb-mini');
    if (pbMiniBtn) {
      pbMiniBtn.title = isMini ? 'Return to Full App (Esc)' : 'Mini Mode (Floating Player)';
      pbMiniBtn.setAttribute('aria-label', isMini ? 'Return to Full App' : 'Mini Mode');
    }
    toast(isMini ? 'Mini player active (click Full App or Esc to exit)' : 'Full window restored');
  } catch (e) {
    console.error('[mini] toggle failed:', e);
  }
}

// ---------- audio events ----------
function bindDeckEvents(deckEl) {
  let stallWatchTimer = null;
  let heartbeatTimer = null;
  let lastHeartbeatCt = -1;
  let lastHeartbeatMovedAt = 0;

  function stopHeartbeatWatch() {
    if (heartbeatTimer) {
      clearInterval(heartbeatTimer);
      heartbeatTimer = null;
    }
  }

  function startHeartbeatWatch() {
    if (heartbeatTimer) return;
    lastHeartbeatCt = deckEl.currentTime || 0;
    lastHeartbeatMovedAt = Date.now();
    heartbeatTimer = setInterval(() => {
      if (deckEl !== curAudio || !S.playing || deckEl.paused || deckEl.ended || automixS.mixing || automixS.starting) {
        return;
      }
      const ct = deckEl.currentTime || 0;
      if (Math.abs(ct - lastHeartbeatCt) > 0.05) {
        lastHeartbeatCt = ct;
        lastHeartbeatMovedAt = Date.now();
        return;
      }
      if ((Date.now() - lastHeartbeatMovedAt) >= 10500) {
        lastHeartbeatMovedAt = Date.now();
        recoverMidTrackStream('Frozen playback heartbeat');
      }
    }, 3500);
  }

  function clearStallWatch() {
    if (stallWatchTimer) {
      clearTimeout(stallWatchTimer);
      stallWatchTimer = null;
    }
  }
  function recoverMidTrackStream(reasonLabel) {
    clearStallWatch();
    if (deckEl !== curAudio) return;
    const token = S.playToken;
    const t = curTrack();
    if (!t || t.localPath || (deckEl._errRetry && deckEl._errRetry >= 3)) {
      handleUnrecoverableError(t, token);
      return;
    }
    deckEl._errRetry = (deckEl._errRetry || 0) + 1;
    const resumeSec = getResumeTimeSec(deckEl, t);
    deckEl._recoverAnchorSec = resumeSec;
    console.log(`[player] ${reasonLabel} at ${resumeSec.toFixed(1)}s, recovering stream for ${t.title}...`);
    call('ytm:stream', {
      id: t.id,
      title: t.title,
      artist: t.artist,
      duration: t.duration || 0,
      quality: getEffectiveQuality(),
      forceRefresh: true
    }).then(r => {
      if (token === S.playToken && r && r.urls && r.urls.length) {
        S.curUrls = r.urls;
        startUrl(0, resumeSec);
        return;
      }
      handleUnrecoverableError(t, token);
    }).catch(() => handleUnrecoverableError(t, token));
  }
  deckEl._recoverPlayback = recoverMidTrackStream;

  deckEl.addEventListener('play', () => {
    if (deckEl !== curAudio && !automixS.mixing) return;
    S.playing = true;
    startHeartbeatWatch();
    updatePlayBtn();
    ensureTap();
    ensureDspGraph();
    resumeAllAudioContexts();
    applySpeedAndPitch();
    vizStart();
    if (S.fsOpen && fsVizS.mode !== 'off') {
      const curStyle = getEffectiveLyricsStyle(curTrack());
      if (S.fsTab !== 'lyrics' || curStyle !== 'cinematic') {
        fsVizStart();
      }
    }
    syncPresence();
    syncTaskbarTray();
    checkLyricsLoop();
    const t = curTrack();
    if (t && !S.recorded.has(t.id)) {
      S.recorded.add(t.id);
      if (S.recorded.size > 300) S.recorded = new Set([...S.recorded].slice(-100));
      mutate({ type: 'recent.add', track: t }).then(() => { if (S.view === 'recent' || S.view === 'home') rerenderKeepScroll(); });
    }
    if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'playing';
  });

  deckEl.addEventListener('pause', () => {
    if (deckEl !== curAudio && !automixS.mixing) return;
    if (curAudio.paused && (!automixS.mixing || standbyAudio.paused)) {
      stopHeartbeatWatch();
      S.playing = false;
      updatePlayBtn();
      syncPresence();
      syncTaskbarTray();
      checkLyricsLoop();
      if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'paused';
    }
  });

  deckEl.addEventListener('ended', () => {
    clearStallWatch();
    stopHeartbeatWatch();
    if (deckEl !== curAudio) return;
    checkLyricsLoop();
    const t = curTrack();
    const d = deckEl.duration || 0;
    const ct = deckEl.currentTime || 0;
    if (d > 20 && ct > 5 && ct < d - 10 && !automixS.mixing && !automixS.starting && (!deckEl._errRetry || deckEl._errRetry < 2)) {
      recoverMidTrackStream('Premature stream end');
      return;
    }
    if (t) recordListening(t, deckEl.duration || deckEl.currentTime);
    syncPresence();
    syncTaskbarTray();
    if (automixS.mixing || automixS.starting) {
      const mixElapsedMs = performance.now() - (automixS.startTime || 0);
      if (automixS.mixing && mixElapsedMs > ((automixS.duration || 6) + 3) * 1000) {
        const nextIdx = S.order[automixS.targetPos];
        const nextTrack = nextIdx != null ? S.queue[nextIdx] : null;
        if (nextTrack && standbyAudio.src && !standbyAudio.error) {
          finishAutoMix(automixS.targetPos, nextTrack);
          return;
        }
        cancelAutoMix();
      } else {
        return;
      }
    }
    next(true);
  });

  deckEl.addEventListener('loadedmetadata', () => {
    if (deckEl === curAudio) {
      $('#t-total').textContent = fmtDur(deckEl.duration);
      syncPresence();
    }
  });

  deckEl.addEventListener('error', () => {
    if (deckEl !== curAudio) return;
    const token = S.playToken;
    const t = curTrack();
    const resumeSec = getResumeTimeSec(deckEl, t);
    if (S.curUrls && S.curUrlIdx + 1 < S.curUrls.length) {
      startUrl(S.curUrlIdx + 1, resumeSec > 1.5 ? resumeSec : 0);
      return;
    }

    // Resilient Mid-Track Recovery: If playback dropped mid-song (>5s played), refresh the stream URL and resume
    if (t && !t.localPath && resumeSec > 5 && (!deckEl._errRetry || deckEl._errRetry < 3)) {
      recoverMidTrackStream('Stream error');
      return;
    }

    handleUnrecoverableError(t, token);
  });

  function handleUnrecoverableError(t, token) {
    clearStallWatch();
    stopHeartbeatWatch();
    S.playing = false;
    updatePlayBtn();
    syncPresence();
    checkLyricsLoop();
    if (t && S.order.length > 1 && ++S.errStreak <= 3) {
      toast('Could not play "' + t.title + '" — skipping');
      setTimeout(() => { if (token === S.playToken) next(true); }, 400);
    }
  }

  function armStallWatch() {
    if (deckEl !== curAudio || !S.playing || curAudio.paused || curAudio.currentTime <= 1.5) return;
    if (!netState.waitingStartedAt) netState.waitingStartedAt = Date.now();
    if (stallWatchTimer) return;
    const token = S.playToken;
    stallWatchTimer = setTimeout(() => {
      stallWatchTimer = null;
      if (deckEl !== curAudio || token !== S.playToken || !S.playing || curAudio.paused) return;
      if (netState.waitingStartedAt && (Date.now() - netState.waitingStartedAt) >= 8500) {
        recordPlaybackStall();
        recoverMidTrackStream('Hung buffer stall');
      }
    }, 9000);
  }

  deckEl.addEventListener('waiting', armStallWatch);

  deckEl.addEventListener('stalled', armStallWatch);

  deckEl.addEventListener('playing', () => {
    clearStallWatch();
    if (deckEl === curAudio) {
      if (netState.waitingStartedAt && (Date.now() - netState.waitingStartedAt) >= 2800) {
        recordPlaybackStall();
      }
      netState.waitingStartedAt = 0;
      if (deckEl._recoverAnchorSec == null) {
        deckEl._errRetry = 0;
      }
      S.errStreak = 0;
      checkLyricsLoop();
    }
  });

  deckEl.addEventListener('seeked', () => {
    if (deckEl === curAudio) {
      if (deckEl._requestedResumeSec > 1 && deckEl.currentTime >= Math.max(1, deckEl._requestedResumeSec - 3)) {
        deckEl._requestedResumeSec = 0;
      }
      highlightLyric(curAudio.currentTime);
      checkLyricsLoop();
    }
  });

  deckEl.addEventListener('timeupdate', () => {
    if (deckEl !== curAudio) return;
    if (S.seeking) return;
    const d = deckEl.duration || 0;
    const ct = deckEl.currentTime || 0;
    const activeAnchor = (deckEl._recoverAnchorSec != null && deckEl._recoverAnchorSec > 5)
      ? deckEl._recoverAnchorSec
      : ((deckEl._requestedResumeSec > 5) ? deckEl._requestedResumeSec : 0);
    if (activeAnchor > 5 && ct < 2) {
      // Never let a silent seek failure or 0:00 reset overwrite _lastGoodTime.
      if (!deckEl.seeking && !deckEl.paused && !deckEl.ended) {
        if (deckEl._resetRetriedForToken !== deckEl._loadToken) {
          deckEl._resetRetriedForToken = deckEl._loadToken;
          try {
            const maxSeek = (Number.isFinite(d) && d > 1) ? Math.max(0, d - 0.5) : activeAnchor;
            deckEl.currentTime = Math.min(activeAnchor, maxSeek);
          } catch {}
        } else if (ct >= 0.3) {
          if (S.curUrls && S.curUrlIdx + 1 < S.curUrls.length) {
            startUrl(S.curUrlIdx + 1, activeAnchor);
          } else {
            recoverMidTrackStream('Recovery reset to start');
          }
        }
      }
      return;
    }
    if (deckEl._requestedResumeSec > 1 && ct >= Math.max(1, deckEl._requestedResumeSec - 3)) {
      deckEl._requestedResumeSec = 0;
    }
    if (!deckEl.paused && !deckEl.ended && ct > 0) {
      const activeTrack = curTrack();
      if (activeTrack && activeTrack.id) {
        deckEl._lastGoodTrackId = activeTrack.id;
        deckEl._lastGoodTime = ct;
      }
      if (deckEl._recoverAnchorSec != null && ct - deckEl._recoverAnchorSec >= 12) {
        deckEl._recoverAnchorSec = null;
        deckEl._errRetry = 0;
        deckEl._resetRetriedForToken = 0;
      }
    }
    const pct = d ? (ct / d) * 100 : 0;
    const seek = $('#seek');
    if (seek) {
      seek.value = pct;
      seek.style.setProperty('--fill', pct + '%');
    }
    const tCur = $('#t-cur');
    if (tCur) tCur.textContent = fmtDur(ct);
    if (S.lyricsOpen || S.fsOpen) highlightLyric(ct);
    if (S.fsOpen && !S.fsSeeking) {
      const fsSeek = $('#fs-seek');
      if (fsSeek) {
        fsSeek.value = pct;
        fsSeek.style.setProperty('--fill', pct + '%');
      }
      const fsCur = $('#fs-t-cur');
      if (fsCur) fsCur.textContent = fmtDur(ct);
      const fsTot = $('#fs-t-total');
      if (fsTot) fsTot.textContent = fmtDur(d);
    }
    if (ct >= 30) {
      const t = curTrack();
      if (t) recordListening(t, ct);
    }
    const now = Date.now();
    if (now - lastQueueSave > 10000 && deckEl.src) { lastQueueSave = now; saveLastQueue(); }
    if (now - lastPresenceSave > 15000 && deckEl.src) { lastPresenceSave = now; syncPresence(); }

    // Pre-warm next track audio stream when within 30s of track completion
    if (d && (d - ct) <= 30 && S.order && S.oi < S.order.length - 1) {
      const nextIdx = S.order[S.oi + 1];
      const nextTrack = S.queue[nextIdx];
      if (nextTrack && nextTrack.id && !nextTrack.localPath && S._prewarmedId !== nextTrack.id) {
        S._prewarmedId = nextTrack.id;
        call('ytm:stream', { id: nextTrack.id, title: nextTrack.title, artist: nextTrack.artist, duration: nextTrack.duration || 0, quality: getEffectiveQuality() }).catch(() => {});
      }
    }

    handleAutomixTimeupdate(ct, d);
  });
}

bindDeckEvents(deckA);
bindDeckEvents(deckB);

// Throttle visualizers and animations when window is minimized or hidden
document.addEventListener('visibilitychange', () => {
  if (document.hidden) {
    if (vizS.raf) { cancelAnimationFrame(vizS.raf); vizS.raf = 0; vizS._wasRunning = true; }
    if (fsVizS.raf) { cancelAnimationFrame(fsVizS.raf); fsVizS.raf = 0; fsVizS._wasRunning = true; }
    if (typeof CosmicEngine !== 'undefined' && CosmicEngine.running) {
      CosmicEngine.stop();
      CosmicEngine._wasRunning = true;
    }
    if (dynFxCanvas) dynFxCanvas.clear();
  } else {
    if (vizS._wasRunning) { vizS._wasRunning = false; vizStart(); }
    if (fsVizS._wasRunning && S.fsOpen && fsVizS.mode !== 'off') {
      const curStyle = getEffectiveLyricsStyle(curTrack());
      if (S.fsTab !== 'lyrics' || curStyle !== 'cinematic') {
        fsVizS._wasRunning = false;
        fsVizStart();
      }
    }
    if (typeof CosmicEngine !== 'undefined' && CosmicEngine._wasRunning && S.fsOpen && S.fsTab === 'lyrics' && getEffectiveLyricsStyle(curTrack()) === 'cinematic') {
      CosmicEngine._wasRunning = false;
      CosmicEngine.start();
    }
  }
  syncLyricsKeepAwake();
});

// ---------- queue panel ----------
function renderQueuePanel() {
  const body = $('#queueBody');
  if (!body) return;
  const cur = curTrack();
  const upcoming = S.order.slice(S.oi + 1).map(i => S.queue[i]).filter(Boolean);
  body.innerHTML = `
    <div class="q-sec">Now playing</div>
    ${cur ? qRow(cur, 'q-cur', -1) : '<div class="q-empty">Nothing playing</div>'}
    <div class="q-sec">Next up</div>
    ${upcoming.length ? upcoming.map((t, i) => qRow(t, '', i)).join('') : '<div class="q-empty">Queue is empty</div>'}`;
  preloadQueueThumbs();
}

function qRow(t, cls, i) {
  return `<div class="qrow ${cls}" data-q="${i}">
    <img src="${esc(t.thumb)}" alt="" loading="lazy" decoding="async">
    <div class="qmeta">
      <div class="qtitle">${esc(t.title)}</div>
      <div class="qsub">${esc(t.artist)}</div>
    </div>
    ${i >= 0 ? `<button class="qx" data-action="q-remove" data-i="${i}" title="Remove">${icon('close')}</button>` : ''}
  </div>`;
}

function jumpQueue(i) {
  if (i === -1) { playIndex(S.oi); return; }
  playIndex(S.oi + 1 + i);
}

function removeQueue(i) {
  const pos = S.oi + 1 + i;
  const qi = S.order[pos];
  if (qi == null) return;
  S.queue.splice(qi, 1);
  S.order = S.order.filter(x => x !== qi).map(x => (x > qi ? x - 1 : x));
  renderQueuePanel();
  saveLastQueue();
}

// ---------- lyrics panel ----------
function toggleLyrics(force) {
  S.lyricsOpen = force != null ? force : !S.lyricsOpen;
  $('#lyricsPanel').classList.toggle('hidden', !S.lyricsOpen);
  $('#pb-lyrics').classList.toggle('on', S.lyricsOpen);
  const t = curTrack();
  if (S.lyricsOpen && t) loadLyrics(t);
  checkLyricsLoop();
}

function renderLyricsHeader(t) {
  const head = $('#lyricsPanel .panel-head');
  if (!head) return;
  const hasLyrics = S.lyrics && (S.lyrics.synced?.length || S.lyrics.plain);
  const mood = (typeof CosmicEngine !== 'undefined') ? CosmicEngine.getMood() : null;
  const moodHtml = (mood && hasLyrics) ? `<span class="ly-mood-badge" style="color:${mood.accent};border-color:${mood.accent};">${mood.icon} ${mood.name}</span>` : '';
  head.innerHTML = `
    <div style="display:flex;align-items:center;gap:8px;">
      <div class="ly-head-title">Lyrics</div>
      ${moodHtml}
    </div>
    <div class="ly-head-actions">
      ${hasLyrics ? `<button id="btnTransLyrics" class="ghostbtn ly-trans-btn" title="Translate lyrics to English">${icon('translate')} <span>${S.showTranslated ? 'Original' : 'Translate'}</span></button>` : ''}
      <button class="iconbtn" data-action="panel-close" data-panel="lyricsPanel">${icon('close')}</button>
    </div>`;
  $('#btnTransLyrics')?.addEventListener('click', () => toggleTranslateLyrics(t));
}

function renderLyricsContent(t) {
  S._lastLy = -1;
  const el = $('#lyricsBody');
  if (!el) return;
  if (!el._scrollBound) {
    el._scrollBound = true;
    el.addEventListener('wheel', () => { el._userScrolling = Date.now(); }, { passive: true });
    el.addEventListener('touchstart', () => { el._userScrolling = Date.now(); }, { passive: true });
  }
  const r = (S.showTranslated && S.translatedLyrics.get(t.id)) ? S.translatedLyrics.get(t.id) : S.lyrics;
  const curStyle = getEffectiveLyricsStyle(t);
  el.className = 'panel-body lyrics-style-' + curStyle;

  if (typeof CosmicEngine !== 'undefined' && r) {
    CosmicEngine.setLyrics(r, t ? t.id : '');
  }

  if (!r) {
    el.innerHTML = '<div class="ly-load">No lyrics found.</div>';
    return;
  }
  const curOff = (t && S.store && S.store.lyricsOffsets && S.store.lyricsOffsets[t.id]) || 0;
  let offsetBarHtml = '';
  if (r.synced && r.synced.length) {
    offsetBarHtml = `
      <div class="ly-offset-bar">
        <span class="ly-off-label">Sync Offset:</span>
        <button class="ly-off-btn" data-dir="-1" title="-500ms">-0.5s</button>
        <span class="ly-off-val">${curOff > 0 ? '+' : ''}${curOff}ms</span>
        <button class="ly-off-btn" data-dir="1" title="+500ms">+0.5s</button>
        ${curOff !== 0 ? '<button class="ly-off-reset" title="Reset offset">Reset</button>' : ''}
      </div>`;
  }
  if (r.synced && r.synced.length) {
    el.innerHTML = offsetBarHtml + r.synced.map((l, idx) => {
      const words = formatLyricWords(l.text);
      const lineNum = String(idx + 1).padStart(2, '0');
      const isAlt = idx % 2 === 1;
      const ts = l.t != null ? fmtDur(l.t) : '';
      return `<div class="ly-line ${isAlt ? 'bubble-out' : 'bubble-in'}" data-t="${l.t != null ? l.t : ''}" data-idx="${idx}"><span class="ly-ts-pill">${ts}</span><span class="verci-code-prefix"><span class="code-ln">${lineNum}</span> </span><span class="ly-beat-bars" aria-hidden="true"><i></i><i></i><i></i></span><span class="ly-text-content">${words}</span><span class="code-cursor">█</span><div class="verci-chat-tail"></div></div>`;
    }).join('');
    S._spLines = Array.from(el.querySelectorAll('.ly-line')).map(row => ({
      el: row,
      t: parseFloat(row.dataset.t) || 0,
      words: Array.from(row.querySelectorAll('.ly-w')),
      lastLit: -1
    }));
  } else if (r.plain) {
    el.innerHTML = `<div class="ly-plain">${esc(r.plain)}</div>`;
    S._spLines = [];
  } else {
    el.innerHTML = '<div class="ly-load">No lyrics found for this track.</div>';
    S._spLines = [];
  }

  el.querySelectorAll('.ly-off-btn').forEach(btn => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      const dir = parseInt(btn.dataset.dir, 10);
      adjustLyricsOffset(t, dir * 500);
    });
  });
  el.querySelector('.ly-off-reset')?.addEventListener('click', (e) => {
    e.stopPropagation();
    resetLyricsOffset(t);
  });
}

async function adjustLyricsOffset(t, delta) {
  const cur = (S.store && S.store.lyricsOffsets && S.store.lyricsOffsets[t.id]) || 0;
  const next = Math.max(-10000, Math.min(10000, cur + delta));
  await mutate({ type: 'lyricsOffset.set', id: t.id, offset: next });
  renderLyricsContent(t);
  toast(`Sync offset: ${next > 0 ? '+' : ''}${next}ms`);
}

async function resetLyricsOffset(t) {
  await mutate({ type: 'lyricsOffset.set', id: t.id, offset: 0 });
  renderLyricsContent(t);
  toast('Sync offset reset');
}

async function toggleTranslateLyrics(t) {
  if (!t || !S.lyrics) return;
  if (S.showTranslated) {
    S.showTranslated = false;
    renderLyricsHeader(t);
    renderLyricsContent(t);
    return;
  }
  if (S.translatedLyrics.has(t.id)) {
    S.showTranslated = true;
    renderLyricsHeader(t);
    renderLyricsContent(t);
    return;
  }
  const btn = $('#btnTransLyrics');
  if (btn) btn.innerHTML = `${icon('translate')} <span>Translating…</span>`;
  try {
    let transObj = { synced: null, plain: null };
    if (S.lyrics.synced && S.lyrics.synced.length) {
      const full = S.lyrics.synced.map(l => l.text).join('\n');
      const tr = await call('ytm:translate', { text: full, targetLang: 'en' });
      if (tr) {
        const transLines = tr.split('\n');
        transObj.synced = S.lyrics.synced.map((l, i) => ({
          t: l.t,
          text: transLines[i] ? transLines[i].trim() : l.text
        }));
      }
    } else if (S.lyrics.plain) {
      const tr = await call('ytm:translate', { text: S.lyrics.plain, targetLang: 'en' });
      transObj.plain = tr || S.lyrics.plain;
    }
    S.translatedLyrics.set(t.id, transObj);
    S.showTranslated = true;
    renderLyricsHeader(t);
    renderLyricsContent(t);
    toast('Lyrics translated to English');
  } catch (e) {
    toast('Translation failed: ' + ((e && e.message) || e));
    renderLyricsHeader(t);
  }
}

async function loadLyrics(t) {
  S.lyricsId = t.id;
  S.showTranslated = false;
  renderLyricsHeader(t);
  const el = $('#lyricsBody');
  if (el) el.innerHTML = '<div class="ly-load">Loading lyrics…</div>';
  try {
    const r = await call('ytm:lyrics', { track: t });
    if (S.lyricsId !== t.id) return;
    S.lyrics = r;
    renderLyricsHeader(t);
    renderLyricsContent(t);
    updateFsLyricsPreview(t);
    if (S.fsTab === 'lyrics') renderFsLyrics(t);
    if (S.view === 'lyrics') renderLyricsTabStage(t);
    syncHudOverlay(true);
  } catch {
    if (S.lyricsId === t.id) {
      S.lyrics = { synced: null, plain: null };
      if (typeof CosmicEngine !== 'undefined') {
        CosmicEngine.clear();
        CosmicEngine.statusText = 'Lyrics unavailable';
      }
      renderLyricsHeader(t);
      if (el) el.innerHTML = '<div class="ly-load">Lyrics unavailable.</div>';
      updateFsLyricsPreview(t);
      if (S.fsTab === 'lyrics') renderFsLyrics(t);
      if (S.view === 'lyrics') renderLyricsTabStage(t);
      syncHudOverlay(true);
    }
  }
}

function smoothScrollToCenter(container, targetEl, duration = 420) {
  if (!container || !targetEl) return;
  if (container._userScrolling && Date.now() - container._userScrolling < 2000) return;

  const cRect = container.getBoundingClientRect();
  const tRect = targetEl.getBoundingClientRect();
  const targetTop = container.scrollTop + (tRect.top - cRect.top) - (cRect.height / 2) + (tRect.height / 2);
  const startTop = container.scrollTop;
  const distance = targetTop - startTop;
  if (Math.abs(distance) < 2) return;

  if (container._scrollRaf) cancelAnimationFrame(container._scrollRaf);
  const startTime = performance.now();

  function step(now) {
    const elapsed = now - startTime;
    const p = Math.min(elapsed / duration, 1);
    // Smooth easeInOutSine for natural, fluid acceleration and deceleration
    const ease = 0.5 * (1 - Math.cos(Math.PI * p));
    container.scrollTop = startTop + (distance * ease);
    if (p < 1) {
      container._scrollRaf = requestAnimationFrame(step);
    } else {
      container._scrollRaf = null;
    }
  }
  container._scrollRaf = requestAnimationFrame(step);
}

let lyricsRafId = null;
let _keepAwakeOn = false;
function syncLyricsKeepAwake() {
  const want = Boolean(!document.hidden && S.playing && (S.lyricsOpen || (S.fsOpen && S.fsTab === 'lyrics')));
  if (_keepAwakeOn === want) return;
  _keepAwakeOn = want;
  try {
    Promise.resolve(call('window:setKeepAwake', { enable: want })).catch(() => {});
  } catch (_) {}
}

function checkLyricsLoop() {
  syncLyricsKeepAwake();
  const shouldRun = (S.lyricsOpen || S.fsOpen || S.view === 'lyrics' || S.hudOpen) && S.playing && curAudio && !curAudio.paused;
  if (!shouldRun && dynFxCanvas) dynFxCanvas.clear();
  if (shouldRun && !lyricsRafId) {
    function tick() {
      if ((S.lyricsOpen || S.fsOpen || S.view === 'lyrics' || S.hudOpen) && S.playing && curAudio && !curAudio.paused) {
        highlightLyric(curAudio.currentTime);
        lyricsRafId = requestAnimationFrame(tick);
      } else {
        lyricsRafId = null;
      }
    }
    lyricsRafId = requestAnimationFrame(tick);
  } else if (!shouldRun && lyricsRafId) {
    cancelAnimationFrame(lyricsRafId);
    lyricsRafId = null;
  }
}

function findActiveLyricIndex(cachedLines, adjustedTime) {
  if (!cachedLines || !cachedLines.length) return -1;
  let low = 0, high = cachedLines.length - 1, best = -1;
  while (low <= high) {
    const mid = (low + high) >> 1;
    if (cachedLines[mid].t <= adjustedTime) {
      best = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  return best;
}

function updateWordHighlight(cachedLine, adjustedTime, nextTime) {
  if (!cachedLine || !cachedLine.words || !cachedLine.words.length) return;
  const words = cachedLine.words;
  const startT = cachedLine.t;
  const dur = Math.max(0.6, (nextTime != null && !isNaN(nextTime) ? nextTime : (startT + 3.2)) - startT);
  const elapsed = Math.max(0, adjustedTime - startT);
  const pct = Math.min(1, elapsed / dur);
  const count = words.length;
  const litIdx = Math.floor(pct * count);
  if (cachedLine.lastLit === litIdx) return;
  cachedLine.lastLit = litIdx;
  for (let i = 0; i < count; i++) {
    words[i].classList.toggle('lit', i <= litIdx);
  }
}

const _lyDomCache = {
  cineCur: null, cinePrev: null, cineNext: null,
  lastCineKey: '', lastPreviewText: '', pText: null, lyricsBody: null, fsLyricsBody: null
};

function highlightLyric(time) {
  const tTrack = curTrack();
  const offsetMs = (tTrack && S.store && S.store.lyricsOffsets && S.store.lyricsOffsets[tTrack.id]) || 0;
  const currentT = time != null ? time : (curAudio ? curAudio.currentTime : 0);
  const adjustedTime = currentT + (offsetMs / 1000);

  // Sync My Music Cosmic Engine
  if (typeof CosmicEngine !== 'undefined') {
    CosmicEngine.syncTime(adjustedTime);

    // Update subtitles in cinematic stage only when active line or lyrics load state changes
    const cineCur = _lyDomCache.cineCur || (_lyDomCache.cineCur = $('#fs-cine-cur'));
    if (cineCur) {
      const cinePrev = _lyDomCache.cinePrev || (_lyDomCache.cinePrev = $('#fs-cine-prev'));
      const cineNext = _lyDomCache.cineNext || (_lyDomCache.cineNext = $('#fs-cine-next'));
      const lines = CosmicEngine.lineAnalysis;
      const idx = CosmicEngine.activeLineIdx;
      const cineKey = `${tTrack ? tTrack.id : ''}:${idx}:${lines ? lines.length : 0}:${S.lyrics === null ? 'L' : 'R'}`;
      if (cineKey !== _lyDomCache.lastCineKey) {
        _lyDomCache.lastCineKey = cineKey;
        if (lines && lines.length && idx >= 0 && lines[idx]) {
          if (cinePrev) {
            cinePrev.textContent = idx > 0 ? (lines[idx - 1].raw || '') : '';
            cinePrev.dataset.t = idx > 0 ? lines[idx - 1].t : '';
          }
          cineCur.textContent = lines[idx].raw || '…';
          cineCur.dataset.t = lines[idx].t != null ? lines[idx].t : '';
          if (cineNext) {
            cineNext.textContent = idx < lines.length - 1 ? (lines[idx + 1].raw || '') : '';
            cineNext.dataset.t = idx < lines.length - 1 ? lines[idx + 1].t : '';
          }
        } else if (lines && lines.length && idx === -1) {
          if (cinePrev) { cinePrev.textContent = ''; cinePrev.dataset.t = ''; }
          cineCur.textContent = '…';
          cineCur.dataset.t = '';
          if (cineNext) {
            cineNext.textContent = lines[0] ? (lines[0].raw || '') : '';
            cineNext.dataset.t = lines[0] && lines[0].t != null ? lines[0].t : '';
          }
        } else {
          if (cinePrev) { cinePrev.textContent = ''; cinePrev.dataset.t = ''; }
          cineCur.textContent = S.lyrics === null ? 'Loading lyrics…' : '…';
          cineCur.dataset.t = '';
          if (cineNext) { cineNext.textContent = ''; cineNext.dataset.t = ''; }
        }
      }
    }
  }

  // Sidepanel lyrics (high-performance cached loop)
  if (S.lyricsOpen && S._spLines && S._spLines.length) {
    const active = findActiveLyricIndex(S._spLines, adjustedTime);
    if (active !== S._lastLy) {
      const lyBody = _lyDomCache.lyricsBody || (_lyDomCache.lyricsBody = $('#lyricsBody'));
      if (S._lastLy >= 0 && S._spLines[S._lastLy]) S._spLines[S._lastLy].el.classList.remove('on');
      if (active >= 0 && S._spLines[active]) {
        S._spLines[active].el.classList.add('on');
        smoothScrollToCenter(lyBody, S._spLines[active].el);
      }
      for (let i = 0; i < S._spLines.length; i++) {
        const item = S._spLines[i];
        const isPast = i < active;
        item.el.classList.toggle('ly-past', isPast);
        item.el.classList.toggle('ly-prev', i === active - 1);
        item.el.classList.toggle('ly-prev2', i === active - 2);
        item.el.classList.toggle('ly-next', i === active + 1);
        item.el.classList.toggle('ly-next2', i === active + 2);
        if (isPast && item.lastLit !== item.words.length) {
          item.lastLit = item.words.length;
          item.words.forEach(w => w.classList.add('lit'));
        } else if (i > active && item.lastLit !== -1) {
          item.lastLit = -1;
          item.words.forEach(w => w.classList.remove('lit'));
        }
      }
      S._lastLy = active;
    }
    if (active >= 0 && S._spLines[active]) {
      const nextT = (active < S._spLines.length - 1) ? S._spLines[active + 1].t : null;
      updateWordHighlight(S._spLines[active], adjustedTime, nextT);
    }
  }

  // Dynamic Lyrics Studio v5 60fps Sync & Reactive Canvas FX
  if (S.fsOpen && S.fsTab === 'lyrics' && dynLyricsRenderer && isDynamicStyle(getEffectiveLyricsStyle(tTrack))) {
    const nowTs = performance.now();
    const dt = dynLastFxTs ? Math.min(0.1, (nowTs - dynLastFxTs) / 1000) : 0.016;
    dynLastFxTs = nowTs;
    dynLyricsRenderer.update(adjustedTime);
    if (dynFxCanvas) {
      const reduced = !!settings().lowResourceMode || (typeof window !== 'undefined' && window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
      const isLivePlaying = S.playing && curAudio && !curAudio.paused;
      let freqData = null;
      if (!reduced && isLivePlaying) {
        const analyserNode = vizS.analyser || (typeof autoMixEngine !== 'undefined' && autoMixEngine && typeof autoMixEngine.getAnalyser === 'function' ? autoMixEngine.getAnalyser() : null);
        if (analyserNode) {
          if (!vizS.freq || vizS.freq.length !== analyserNode.frequencyBinCount) {
            vizS.freq = new Uint8Array(analyserNode.frequencyBinCount);
          }
          try {
            analyserNode.getByteFrequencyData(vizS.freq);
            freqData = vizS.freq;
          } catch {}
        }
      }
      dynFxCanvas.step(dt, dynLyricsRenderer.config, dynActiveAccent, dynLyricsRenderer.activeIndex >= 0, reduced, {
        currentTime: adjustedTime,
        isPlaying: isLivePlaying,
        freqData
      });
    }
  } else {
    dynLastFxTs = 0;
  }

  if (S.view === 'lyrics' && typeof tabDynRenderer !== 'undefined' && tabDynRenderer) {
    tabDynRenderer.update(adjustedTime);
  }
  if (S.hudOpen) {
    syncHudOverlay(false);
  }

  // Keep preview card updated even on Stage tab or Dynamic mode (without redundant writes)
  if (S.fsOpen && S.lyrics && Array.isArray(S.lyrics.synced) && S.lyrics.synced.length) {
    const pText = _lyDomCache.pText || (_lyDomCache.pText = $('#fs-ly-preview-text'));
    if (pText && (!S._fsLines || !S._fsLines.length)) {
      const pIdx = findActiveLyricIndex(S.lyrics.synced, adjustedTime);
      if (pIdx >= 0 && S.lyrics.synced[pIdx]) {
        const nextLine = S.lyrics.synced[pIdx].text;
        if (_lyDomCache.lastPreviewText !== nextLine) {
          _lyDomCache.lastPreviewText = nextLine;
          pText.textContent = nextLine;
        }
      }
    }
  }

  // Full-screen overlay lyrics (high-performance cached loop)
  let fsActive = -1;
  if (S.fsOpen && S._fsLines && S._fsLines.length) {
    fsActive = findActiveLyricIndex(S._fsLines, adjustedTime);
    if (fsActive !== S._lastFsLy) {
      const fsBody = _lyDomCache.fsLyricsBody || (_lyDomCache.fsLyricsBody = $('#fs-lyrics-body'));
      if (S._lastFsLy >= 0 && S._fsLines[S._lastFsLy]) S._fsLines[S._lastFsLy].el.classList.remove('on');
      if (fsActive >= 0 && S._fsLines[fsActive]) {
        S._fsLines[fsActive].el.classList.add('on');
        smoothScrollToCenter(fsBody, S._fsLines[fsActive].el);
      }
      for (let i = 0; i < S._fsLines.length; i++) {
        const item = S._fsLines[i];
        const isPast = i < fsActive;
        item.el.classList.toggle('ly-past', isPast);
        item.el.classList.toggle('ly-prev', i === fsActive - 1);
        item.el.classList.toggle('ly-prev2', i === fsActive - 2);
        item.el.classList.toggle('ly-next', i === fsActive + 1);
        item.el.classList.toggle('ly-next2', i === fsActive + 2);
        if (isPast && item.lastLit !== item.words.length) {
          item.lastLit = item.words.length;
          item.words.forEach(w => w.classList.add('lit'));
        } else if (i > fsActive && item.lastLit !== -1) {
          item.lastLit = -1;
          item.words.forEach(w => w.classList.remove('lit'));
        }
      }
      // Update preview card text ONLY when active line changes
      const prevText = _lyDomCache.pText || (_lyDomCache.pText = $('#fs-ly-preview-text'));
      if (prevText && fsActive >= 0 && S._fsLines[fsActive]) {
        const nextTxt = S._fsLines[fsActive].el.textContent;
        _lyDomCache.lastPreviewText = nextTxt;
        prevText.textContent = nextTxt;
      }
      S._lastFsLy = fsActive;
    }
    if (fsActive >= 0 && S._fsLines[fsActive]) {
      const nextT = (fsActive < S._fsLines.length - 1) ? S._fsLines[fsActive + 1].t : null;
      updateWordHighlight(S._fsLines[fsActive], adjustedTime, nextT);
    }
  }
}

function renderQuickLyricPills(activeStyle) {
  const wrap = $('#fs-lyrics-quick-pills');
  if (!wrap) return;
  const chips = isLegacyMode() ? LEGACY_QUICK_LYRIC_CHIPS : QUICK_LYRIC_CHIPS;
  wrap.innerHTML = chips.map(c =>
    `<button class="fs-ly-chip ${activeStyle === c.id ? 'active' : ''}" data-ly-chip="${c.id}">${c.label}</button>`
  ).join('');
  wrap.querySelectorAll('.fs-ly-chip').forEach(btn => {
    btn.addEventListener('click', () => setLyricsStyle(btn.dataset.lyChip));
  });
}

function setLyricsStyle(style) {
  const validStyles = [
    'random', 'dynamic-stage',
    'stl-spatial-roulette', 'stl-silk-vinyl', 'stl-rainbow-party', 'stl-sky-ring',
    'stl-apple-glass', 'stl-tiktok-stack', 'stl-rainbow-per-line', 'stl-word-constellation',
    'stl-tokyo-neon', 'stl-ghost-whisper', 'stl-bass-shake', 'stl-minimal-studio',
    'stl-minecraft-hud', 'stl-kinetic-video', 'stl-alternate-sides', 'stl-typewriter-minimal',
    'stl-pvp-words', 'stl-scatter-ring', 'stl-kangetsu-beat', 'stl-cyber-terminal',
    'cinematic', 'apple-music', 'neon-pulse', 'vinyl-sleeve', 'waveform-beat', 'glass-focus',
    'verci-visual', 'verci-chat', 'verci-notifications',
    'verci-fisheye', 'verci-code', 'verci-constellation', 'karaoke', 'minimal'
  ];
  if (!validStyles.includes(style)) return;
  if (isLegacyMode() && isStudioStyleId(style)) {
    toast('Turn off Legacy Mode to use Dynamic Lyrics Studio v5');
    return;
  }
  settings().lyricsStyle = style;
  mutate({ type: 'settings.set', patch: { lyricsStyle: style } });

  const t = curTrack();
  if (style === 'random' && t && S.trackLyricStyles) {
    S.trackLyricStyles.delete(t.id);
  }
  const effective = getEffectiveLyricsStyle(t);

  const styleSel = $('#fs-lyrics-style-select');
  if (styleSel) {
    const randomOpt = styleSel.querySelector('option[value="random"]');
    if (randomOpt) {
      const activeLabel = LYRIC_STYLE_LABELS[effective] || effective;
      randomOpt.textContent = style === 'random' ? `🔀 Auto-Randomize (${activeLabel})` : '🔀 Auto-Randomize per Song';
    }
    styleSel.value = style;
  }
  const setSel = $('#settingLyricsStyle');
  if (setSel) setSel.value = style;

  if (S.fsOpen && S.fsTab === 'lyrics') renderFsLyrics(t);
  if (S.lyricsOpen && t) renderLyricsContent(t);

  const activeLabel = style === 'random' ? `Auto-Randomize (${LYRIC_STYLE_LABELS[effective] || effective})` : (LYRIC_STYLE_LABELS[style] || style);
  toast('Lyrics Style: ' + activeLabel);
}

function isSpeedDialPinned(id) {
  return !!(id && (settings()?.speedDialPins || []).some(p => p && p.id === id));
}

async function toggleSpeedDialPin(item) {
  if (!item || !item.id) return;
  const pins = Array.isArray(settings()?.speedDialPins) ? settings().speedDialPins.slice() : [];
  const idx = pins.findIndex(p => p && p.id === item.id);
  let nextPins;
  if (idx >= 0) {
    nextPins = pins.filter(p => p && p.id !== item.id);
    toast('Unpinned from Speed dial');
  } else {
    const clean = {
      id: item.id,
      kind: item.kind || item.type || 'song',
      title: item.title || item.name || 'Untitled',
      subtitle: item.subtitle || item.artist || item.owner || '',
      artist: item.artist || '',
      artistId: item.artistId || null,
      album: item.album || '',
      albumId: item.albumId || null,
      duration: item.duration || 0,
      thumb: item.thumb || '',
      cardShape: item.cardShape || 'square',
      pinnedAt: Date.now()
    };
    nextPins = [clean, ...pins.filter(p => p && p.id !== clean.id)].slice(0, 30);
    toast('Pinned to Speed dial');
  }
  settings().speedDialPins = nextPins;
  await mutate({ type: 'settings.set', patch: { speedDialPins: nextPins } });
  if (S.view === 'home') renderHomeShelvesIntoDom();
}

async function hideFromHome(id) {
  if (!id) return;
  const cur = Array.isArray(settings()?.homeHiddenIds) ? settings().homeHiddenIds : [];
  const next = [...new Set([...cur, id])].slice(0, 200);
  settings().homeHiddenIds = next;
  const pins = Array.isArray(settings()?.speedDialPins) ? settings().speedDialPins.filter(p => p && p.id !== id) : [];
  settings().speedDialPins = pins;
  await mutate({ type: 'settings.set', patch: { homeHiddenIds: next, speedDialPins: pins } });
  toast('Hidden from Home');
  if (S.view === 'home') renderHomeShelvesIntoDom();
}

function openSpeedDialMenu(x, y, item) {
  if (!item || !item.id) return;
  S.menuTrack = item;
  S.menuExtra = { speedDialItem: item };
  const pinned = isSpeedDialPinned(item.id);
  const isTrack = (item.kind || item.type || 'song') === 'song' || (item.kind || item.type) === 'video';
  const fav = isTrack ? isFav(item) : false;
  menuEl.innerHTML = `
    <button data-m="sd-play">${icon('play')} Play</button>
    <button data-m="sd-pin">${icon('sparkles')} ${pinned ? 'Unpin from Speed dial' : 'Pin to Speed dial'}</button>
    <button data-m="sd-play-next">${icon('next')} Play Next</button>
    <button data-m="sd-hide">${icon('close')} Hide from Home</button>
    ${isTrack ? `<div class="m-sep"></div><button data-m="fav">${icon('heart', fav ? 'filled' : '')} ${fav ? 'Remove from Liked' : 'Add to Liked'}</button>` : ''}`;
  menuEl.classList.remove('hidden');
  const r = menuEl.getBoundingClientRect();
  menuEl.style.left = Math.min(x, window.innerWidth - r.width - 8) + 'px';
  menuEl.style.top = Math.min(y, window.innerHeight - r.height - 8) + 'px';
}

// ---------- context menu ----------
const menuEl = $('#ctxmenu');
function openMenu(x, y, track, extra = {}) {
  S.menuTrack = track;
  S.menuExtra = extra;
  const fav = isFav(track);
  const pinned = isSpeedDialPinned(track.id);
  const pls = S.store.playlists;
  menuEl.innerHTML = `
    <button data-m="play">${icon('play')} Play</button>
    <button data-m="play-next">${icon('next')} Play next</button>
    <button data-m="sd-pin">${icon('sparkles')} ${pinned ? 'Unpin from Speed dial' : 'Pin to Speed dial'}</button>
    <button data-m="fav">${icon('heart', fav ? 'filled' : '')} ${fav ? 'Remove from Liked' : 'Add to Liked'}</button>
    ${S.view === 'home' ? `<button data-m="sd-hide">${icon('close')} Hide from Home</button>` : ''}
    <div class="m-sep"></div>
    ${pls.map(p => `<button data-m="pl:${esc(p.id)}">${icon('plus')} ${esc(p.name)}</button>`).join('')}
    <button data-m="pl:new">${icon('plus')} New playlist…</button>
    <div class="m-sep"></div>
    ${track.albumId ? `<button data-m="album">${icon('music')} Go to album</button>` : ''}
    ${track.artistId ? `<button data-m="artist">${icon('music')} Go to artist</button>` : ''}
    <button data-m="download">${icon('download')} Download offline</button>
    ${extra.plId ? `<button data-m="pl-remove" style="color:#ff6b6b">${icon('trash')} Remove from this playlist</button>` : ''}`;
  menuEl.classList.remove('hidden');
  const r = menuEl.getBoundingClientRect();
  menuEl.style.left = Math.min(x, window.innerWidth - r.width - 8) + 'px';
  menuEl.style.top = Math.min(y, window.innerHeight - r.height - 8) + 'px';
}
function closeMenu() { menuEl.classList.add('hidden'); S.menuTrack = null; }

async function resolveTracksForCollectionItem(item) {
  if (!item || !item.id) return [];
  const kind = item.kind || item.type || 'song';
  if (kind === 'song' || kind === 'video') return [item];
  if (S.contentFilter === 'offline') {
    const offlineItems = S.offlineSummary?.items || [];
    if (kind === 'album') {
      const target = (item.title || '').toLowerCase();
      return offlineItems.filter(t => (t.album || 'Music/My Music').toLowerCase() === target);
    }
    if (kind === 'artist') {
      const target = (item.title || item.name || '').toLowerCase();
      return offlineItems.filter(t => (t.artist || 'Local File').toLowerCase() === target);
    }
  }
  try {
    if (kind === 'album') {
      const al = await call('ytm:album', { id: item.id });
      return (al && al.tracks) || [];
    }
    if (kind === 'playlist') {
      if (item.id.startsWith('pl_')) {
        const localPl = (S.store?.playlists || []).find(p => p.id === item.id);
        return (localPl && localPl.tracks) || [];
      }
      const pl = await call('ytm:playlist', { id: item.id });
      return (pl && pl.tracks) || [];
    }
    if (kind === 'artist') {
      const ar = await call('ytm:artist', { id: item.id });
      return (ar && ar.songs) || [];
    }
  } catch {}
  return [];
}

async function menuAction(m) {
  const t = S.menuTrack;
  const extra = S.menuExtra || {};
  closeMenu();
  if (!t || !m) return;
  if (m === 'sd-play') {
    const item = extra.speedDialItem || t;
    const idx = S.speedDialItems.findIndex(x => x.id === item.id);
    if (idx >= 0) await playSpeedDialItem(idx);
    else {
      const tracks = await resolveTracksForCollectionItem(item);
      if (tracks.length) playContext(tracks, 0);
    }
  } else if (m === 'sd-pin') {
    await toggleSpeedDialPin(extra.speedDialItem || t);
  } else if (m === 'sd-hide') {
    await hideFromHome((extra.speedDialItem || t).id);
  } else if (m === 'sd-play-next') {
    const item = extra.speedDialItem || t;
    const tracks = await resolveTracksForCollectionItem(item);
    if (!tracks.length) { toast('No playable tracks found'); return; }
    const qi = S.order[S.oi] != null ? S.order[S.oi] : -1;
    const inserted = tracks.map(tr => ({ ...tr, _playNext: true }));
    S.queue.splice(qi + 1, 0, ...inserted);
    S.order = S.order.map(x => (x > qi ? x + inserted.length : x));
    const newIndices = inserted.map((_, k) => qi + 1 + k);
    S.order.splice(S.oi + 1, 0, ...newIndices);
    if (!automixS.mixing && !automixS.starting) {
      automixS.preloadedPos = -1;
      automixS.preloadedId = null;
      automixS.preloadedUrls = null;
    }
    renderQueuePanel();
    if (S.fsOpen && S.fsTab === 'queue') renderFsQueue();
    saveLastQueue();
    scheduleQueuePreCache();
    toast('Playing next: ' + (item.title || item.name));
  } else if (m === 'play') {
    S.errStreak = 0;
    radioFailStreak = 0;
    radioFailCooldownUntil = 0;
    radioLastSeedKey = '';
    S.searchPool = null;
    const copy = { ...t };
    delete copy._playNext;
    S.queue = [copy];
    S.order = [0]; S.oi = 0;
    playIndex(0);
  } else if (m === 'play-next') {
    const qi = S.order[S.oi] != null ? S.order[S.oi] : -1;
    const queuedTrack = { ...t, _playNext: true };
    S.queue.splice(qi + 1, 0, queuedTrack);
    S.order = S.order.map(x => (x > qi ? x + 1 : x));
    S.order.splice(S.oi + 1, 0, qi + 1);
    if (!automixS.mixing && !automixS.starting) {
      automixS.preloadedPos = -1;
      automixS.preloadedId = null;
      automixS.preloadedUrls = null;
    }
    renderQueuePanel();
    if (S.fsOpen && S.fsTab === 'queue') renderFsQueue();
    saveLastQueue();
    scheduleQueuePreCache();
    toast('Playing next: ' + t.title);
  } else if (m === 'fav') {
    toggleFav(t);
  } else if (m === 'download') {
    toast('Downloading "' + t.title + '"…');
    call('download:start', { track: t }).then(() => {
      toast('Downloaded "' + t.title + '" to Music/My Music');
      if (S.view === 'downloads') rerenderKeepScroll();
    }).catch(err => {
      toast('Download failed: ' + (err && err.message ? err.message : err));
    });
  } else if (m === 'pl:new') {
    menuPrompt('Playlist name', async (name) => {
      const st = await mutate({ type: 'playlist.create', name });
      const pl = st.playlists[0];
      await mutate({ type: 'playlist.add', id: pl.id, track: t });
      toast('Added to "' + pl.name + '"');
      renderSidebarPlaylists();
    });
    return; // menu reopened as prompt
  } else if (m.startsWith('pl:')) {
    const plId = m.slice(3);
    await mutate({ type: 'playlist.add', id: plId, track: t });
    const pl = S.store.playlists.find(p => p.id === plId);
    toast('Added to "' + (pl ? pl.name : 'playlist') + '"');
  } else if (m === 'album') {
    go('album', { id: t.albumId });
  } else if (m === 'artist') {
    go('artist', { id: t.artistId });
  } else if (m === 'pl-remove') {
    await mutate({ type: 'playlist.remove', id: S.menuExtra.plId, track: t });
    rerenderKeepScroll();
    toast('Removed from playlist');
  }
}

// tiny prompt inside the context menu position
function menuPrompt(label, cb) {
  menuEl.innerHTML = `<input type="text" placeholder="${esc(label)}" spellcheck="false">`;
  menuEl.classList.remove('hidden');
  const input = menuEl.querySelector('input');
  input.focus();
  const done = async (ok) => {
    const v = input.value.trim();
    closeMenu();
    if (ok && v) await cb(v);
  };
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') done(true);
    if (e.key === 'Escape') done(false);
  });
  input.addEventListener('blur', () => setTimeout(() => closeMenu(), 100));
}

// ---------- toast + modal ----------
let toastT;
function toast(msg) {
  const el = $('#toast');
  el.textContent = msg;
  el.classList.add('show');
  clearTimeout(toastT);
  toastT = setTimeout(() => el.classList.remove('show'), 2600);
}

function modal({ title, message, input, value = '', confirmText = 'Confirm', danger = false }) {
  return new Promise((resolve) => {
    const m = $('#modal');
    m.innerHTML = `<div class="modal-box">
      <h3>${esc(title)}</h3>
      ${message ? `<p>${esc(message)}</p>` : ''}
      ${input ? `<input id="modalInput" type="text" value="${esc(value)}" spellcheck="false">` : ''}
      <div class="modal-btns">
        <button data-mm="cancel">Cancel</button>
        <button data-mm="ok" class="primary" ${danger ? 'style="background:#d94848"' : ''}>${esc(confirmText)}</button>
      </div>
    </div>`;
    m.classList.remove('hidden');
    const inp = $('#modalInput');
    if (inp) { inp.focus(); inp.select(); }
    m.onclick = (e) => {
      const b = e.target.closest('[data-mm]');
      if (!b && e.target !== m) return;
      const val = inp ? inp.value.trim() : true;
      m.classList.add('hidden');
      resolve(b && b.dataset.mm === 'ok' ? val : null);
    };
    if (inp) inp.addEventListener('keydown', (e) => {
      if (e.key === 'Enter') { const val = inp.value.trim(); m.classList.add('hidden'); resolve(val); }
      if (e.key === 'Escape') { m.classList.add('hidden'); resolve(null); }
    });
  });
}

function handleUpdateDownloaded(info) {
  const version = String(info && info.version || 'new version');
  const isPlaying = S.playing && !audio.paused;

  const host = $('#updateModal');
  if (host && !host.classList.contains('hidden')) {
    const status = $('#updateStatus', host);
    const now = $('#updateNow', host);
    const later = $('#updateLater', host);
    const fill = $('#updateProgressFill', host);
    if (fill) fill.style.width = '100%';
    if (status) {
      status.textContent = isPlaying
        ? `Update ${version} downloaded! It will automatically install when you exit My Music so your music won't be interrupted.`
        : `Update ${version} downloaded and ready to install.`;
    }
    if (now) {
      now.disabled = false;
      now.textContent = isPlaying ? 'Restart now anyway' : 'Restart & install';
      now.onclick = async () => {
        if (isPlaying) {
          const ok = confirm('Music is currently playing. Restarting will stop playback. Restart now?');
          if (!ok) return;
        }
        try { await call('updates:install', { force: true }); }
        catch (e) { toast(e.message || 'Restart failed'); }
      };
    }
    if (later) {
      later.disabled = false;
      later.textContent = 'Install on exit';
      later.onclick = () => host.classList.add('hidden');
    }
    return;
  }

  toast(
    isPlaying
      ? `Update ${version} downloaded in background — will install on exit`
      : `Update ${version} ready to install`
  );

  updateSettingsUpdateCard();
}

function showUpdatePrompt(info) {
  const version = String(info && info.version || 'new version').slice(0, 32);
  const host = $('#updateModal');
  if (!host) return;
  host.innerHTML = `<div class="update-box" role="dialog" aria-modal="true" aria-labelledby="updateTitle">
    <div class="update-icon">${icon('download')}</div>
    <h3 id="updateTitle">A new version is available</h3>
    <p>My Music ${esc(version)} is available. Download in the background without interrupting your music?</p>
    <div class="update-progress hidden" id="updateProgressTrack"><div id="updateProgressFill"></div></div>
    <div class="update-status" id="updateStatus">Downloads quietly in the background. Music listening continues uninterrupted.</div>
    <div class="update-actions">
      <button id="updateLater">Later</button>
      <button id="updateNow" class="primary">Download & Update</button>
    </div>
  </div>`;
  host.classList.remove('hidden');
  $('#updateLater', host).addEventListener('click', async () => {
    host.classList.add('hidden');
    try { await call('updates:defer', { version }); } catch (e) { console.warn('Could not defer update:', e.message); }
  });
  $('#updateNow', host).addEventListener('click', async (event) => {
    const button = event.currentTarget;
    button.disabled = true;
    button.textContent = 'Downloading…';
    $('#updateLater', host).disabled = true;
    $('#updateStatus', host).textContent = 'Downloading update in background. Music listening will not be interrupted.';
    $('#updateProgressTrack', host).classList.remove('hidden');
    try {
      await call('updates:install', { background: true });
    } catch (e) {
      button.disabled = false;
      button.textContent = 'Retry download';
      $('#updateLater', host).disabled = false;
      $('#updateStatus', host).textContent = 'The update could not start. Check your connection and try again.';
      toast(e.message || 'Could not start the update');
    }
  });
}

function updateProgress(info) {
  const progress = Math.max(0, Math.min(100, Number(info && info.percent) || 0));
  const rounded = Math.round(progress);
  const host = $('#updateModal');
  if (host && !host.classList.contains('hidden')) {
    const fill = $('#updateProgressFill', host);
    if (fill) fill.style.width = `${progress}%`;
    const status = $('#updateStatus', host);
    if (status) status.textContent = `Downloading update in background… ${rounded}%`;
  }
  const checkBtn = $('#checkUpdatesBtn');
  if (checkBtn && checkBtn.dataset.downloading === 'true') {
    checkBtn.textContent = `Downloading ${rounded}%…`;
  }
}

function showUpdateError(info) {
  if (info && info.manual) toast(info.message || 'Update check failed');
  const host = $('#updateModal');
  if (!host || host.classList.contains('hidden')) return;
  const status = $('#updateStatus', host);
  const now = $('#updateNow', host);
  const later = $('#updateLater', host);
  if (status) status.textContent = 'Download failed. Check your connection, then retry.';
  if (now) { now.disabled = false; now.textContent = 'Retry download'; }
  if (later) later.disabled = false;
}

async function updateSettingsUpdateCard() {
  const checkBtn = $('#checkUpdatesBtn');
  const desc = $('#updateDetailText');
  if (!checkBtn) return;
  try {
    const st = await call('updates:get-status');
    if (!st || !st.supported) return;
    if (st.downloaded) {
      if (desc) desc.textContent = `Update ${st.version ? `v${st.version} ` : ''}downloaded in background. It will automatically install when you close My Music.`;
      checkBtn.textContent = 'Restart & install now';
      checkBtn.disabled = false;
      checkBtn.dataset.downloading = 'false';
      checkBtn.classList.remove('ghostbtn');
      checkBtn.classList.add('primary');
      checkBtn.style.background = 'var(--accent)';
      checkBtn.style.color = '#fff';
      checkBtn.onclick = async () => {
        const isPlaying = S.playing && !audio.paused;
        if (isPlaying) {
          const ok = confirm('Music is currently playing. Restarting will stop playback. Restart now?');
          if (!ok) return;
        }
        try {
          await call('updates:install', { force: true });
        } catch (e) {
          toast(e.message || 'Could not apply update');
        }
      };
    } else if (st.downloading) {
      if (desc) desc.textContent = 'Downloading update quietly in the background…';
      checkBtn.disabled = true;
      checkBtn.dataset.downloading = 'true';
      checkBtn.textContent = 'Downloading…';
    }
  } catch {}
}

// ---------- misc UI ----------
function updateVolFill() {
  const v = $('#vol');
  const mVol = Math.min(1, Math.max(0, settings().volume ?? 0.8));
  if (v) {
    v.value = mVol;
    v.style.setProperty('--fill', (mVol * 100) + '%');
  }
  const pbVol = $('#pb-vol');
  if (pbVol) pbVol.innerHTML = icon(mVol === 0 ? 'volmute' : 'vol');

  const fsVol = $('#fs-vol');
  if (fsVol) {
    fsVol.value = mVol;
    fsVol.style.setProperty('--fill', (mVol * 100) + '%');
  }
  const fsVolBtn = $('#fs-vol-btn');
  if (fsVolBtn) fsVolBtn.innerHTML = icon(mVol === 0 ? 'volmute' : 'vol');
}

function setVolume(v) {
  const mVol = Math.min(1, Math.max(0, v));
  settings().volume = mVol;
  if (automixS.mixing) {
    const theta = automixS.progress * (Math.PI / 2);
    curAudio.volume = Math.max(0, Math.min(1, mVol * Math.cos(theta)));
    standbyAudio.volume = Math.max(0, Math.min(1, mVol * Math.sin(theta)));
  } else {
    curAudio.volume = mVol;
    standbyAudio.volume = 0;
  }
  updateVolFill();
  saveSettings();
}

// ---------- event wiring ----------
function bindShellEvents() {
  // suggestions & search input
  const input = $('#searchInput');
  const sugg = $('#sugg');
  let suggIdx = -1;

  const doSuggestions = debounce(async () => {
    const q = input.value.trim();
    if (!q) { sugg.classList.remove('open'); suggIdx = -1; return; }
    try {
      const list = await call('ytm:suggestions', { query: q });
      if (!list.length || input.value.trim() !== q) { sugg.classList.remove('open'); return; }
      suggIdx = -1;
      sugg.innerHTML = list.map(s => `<button data-sugg="${esc(s)}">${esc(s)}</button>`).join('');
      sugg.classList.add('open');
    } catch { sugg.classList.remove('open'); }
  }, 180);

  const doLiveSearch = debounce(() => {
    const q = input.value.trim();
    if (S.view === 'search' && q && q !== S.search.q) {
      doSearch(q, { live: true });
    }
  }, 400);

  const searchClearBtn = $('#searchClearBtn');
  const syncSearchClear = () => {
    if (searchClearBtn) searchClearBtn.classList.toggle('hidden', !input.value.trim());
  };
  syncSearchClear();

  input.addEventListener('input', () => {
    suggIdx = -1;
    syncSearchClear();
    doSuggestions();
    doLiveSearch();
  });
  input.addEventListener('keydown', (e) => {
    const items = $$('#sugg button');
    if (sugg.classList.contains('open') && items.length) {
      if (e.key === 'ArrowDown') {
        e.preventDefault();
        suggIdx = (suggIdx + 1) % items.length;
        items.forEach((b, i) => b.classList.toggle('sel', i === suggIdx));
        if (items[suggIdx]) input.value = items[suggIdx].dataset.sugg;
        return;
      }
      if (e.key === 'ArrowUp') {
        e.preventDefault();
        suggIdx = (suggIdx - 1 + items.length) % items.length;
        items.forEach((b, i) => b.classList.toggle('sel', i === suggIdx));
        if (items[suggIdx]) input.value = items[suggIdx].dataset.sugg;
        return;
      }
    }
    if (e.key === 'Enter') {
      e.preventDefault();
      suggIdx = -1;
      sugg.classList.remove('open');
      doSearch(input.value);
    }
    if (e.key === 'Escape') {
      suggIdx = -1;
      sugg.classList.remove('open');
      input.blur();
    }
  });
  sugg.addEventListener('mousedown', (e) => {
    const b = e.target.closest('[data-sugg]');
    if (b) {
      e.preventDefault();
      const val = b.dataset.sugg;
      input.value = val;
      sugg.classList.remove('open');
      doSearch(val);
    }
  });
  const searchBtn = $('#searchBtn');
  if (searchBtn) {
    searchBtn.addEventListener('click', () => {
      sugg.classList.remove('open');
      doSearch(input.value);
    });
  }
  document.addEventListener('click', (e) => {
    if (!e.target.closest('#searchWrap')) sugg.classList.remove('open');
  });

  // expand full-screen now playing overlay when clicking bottom playerbar song info
  $('.pb-left')?.addEventListener('click', (e) => {
    if (e.target.closest('#pb-fav')) return;
    if (document.body.classList.contains('mini-mode')) { toggleMiniMode(false); return; }
    openNowPlayingOverlay();
  });

  // player controls
  $('#pb-play').addEventListener('click', togglePlay);
  $('#pb-next').addEventListener('click', () => next());
  $('#pb-prev').addEventListener('click', prev);
  $('#pb-shuffle').addEventListener('click', () => setShuffle(!settings().shuffle));
  $('#pb-repeat').addEventListener('click', () => {
    const order = ['off', 'all', 'one'];
    setRepeat(order[(order.indexOf(settings().repeat) + 1) % 3]);
  });
  $('#pb-automix')?.addEventListener('click', () => setAutomix(!settings().automix));
  $('#pb-radio')?.addEventListener('click', () => setRadio(!settings().radio));
  $('#pb-fav').addEventListener('click', () => { const t = curTrack(); if (t) toggleFav(t); });
  $('#pb-device')?.addEventListener('click', () => openDeviceModal());
  $('#pb-queue').addEventListener('click', () => {
    $('#queuePanel').classList.toggle('hidden');
    $('#pb-queue').classList.toggle('on', !$('#queuePanel').classList.contains('hidden'));
    renderQueuePanel();
  });
  $('#pb-lyrics').addEventListener('click', () => toggleLyrics());
  $('#pb-viz').addEventListener('click', cycleViz);
  $('#pb-mini')?.addEventListener('click', toggleMiniMode);
  $('#pb-vol').addEventListener('click', () => {
    if (audio.volume > 0) { S.lastVol = audio.volume; setVolume(0); }
    else setVolume(S.lastVol || 0.8);
  });
  $('#vol').addEventListener('input', (e) => setVolume(parseFloat(e.target.value)));

  const seek = $('#seek');
  seek.addEventListener('input', (e) => { S.seeking = true; $('#t-cur').textContent = fmtDur((parseFloat(e.target.value) / 100) * (audio.duration || 0)); });
  seek.addEventListener('change', (e) => {
    clearRecoverySeekState(audio);
    audio.currentTime = (parseFloat(e.target.value) / 100) * (audio.duration || 0);
    S.seeking = false;
    syncPresence();
  });

  // delegated clicks (nav, actions)
  document.addEventListener('click', onClick);
  $('#sidebarBackdrop')?.addEventListener('click', () => toggleMobileMenu(false));

  // right-click on cards/rows opens context menu
  document.addEventListener('contextmenu', (e) => {
    const sdTile = e.target.closest('.sd-tile');
    if (sdTile) {
      e.preventDefault();
      const idx = parseInt(sdTile.dataset.sdIdx, 10);
      const item = (S.speedDialItems || [])[idx];
      if (item) openSpeedDialMenu(e.clientX, e.clientY, item);
      return;
    }
    const row = e.target.closest('.tcard, .trow, .yml-row');
    if (!row) return;
    e.preventDefault();
    const t = (S.lists[row.dataset.list] || [])[+row.dataset.idx];
    if (t) openMenu(e.clientX, e.clientY, t, { plId: S.view === 'localpl' ? S.params.id : null });
  });

  // keyboard
  document.addEventListener('keydown', (e) => {
    const typing = Boolean(e.target && typeof e.target.matches === 'function' && e.target.matches('input, textarea'));
    if ((e.key === '/' && !typing) || ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k')) {
      e.preventDefault();
      if (!isLegacyMode()) {
        openQuickSearchModal();
      } else if (input) {
        input.focus(); input.select();
      }
    }
    else if (e.code === 'Space' && !typing && !e.target.closest('button')) { e.preventDefault(); togglePlay(); }
    else if (!typing && e.key === 'ArrowRight') {
      if (!isLegacyMode() && S.view === 'home' && S.homeCarouselList.length > 1) {
        e.preventDefault();
        stepHomeCarousel(1);
      } else if (audio.duration) {
        audio.currentTime += 5;
      }
    }
    else if (!typing && e.key === 'ArrowLeft') {
      if (!isLegacyMode() && S.view === 'home' && S.homeCarouselList.length > 1) {
        e.preventDefault();
        stepHomeCarousel(-1);
      } else if (audio.duration) {
        audio.currentTime -= 5;
      }
    }
    else if (e.key === 'F11' && !e.altKey && !e.ctrlKey && !e.metaKey && !e.shiftKey) {
      e.preventDefault();
      toggleWindowFullscreen();
    }
    else if (e.key === 'Escape') {
      if (document.body.classList.contains('mini-mode')) { toggleMiniMode(false); return; }
      if (S.isWindowFullscreen || document.fullscreenElement) {
        if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
        if (S.isWindowFullscreen) toggleWindowFullscreen(false);
        return;
      }
      if (S.theaterMode) { toggleTheaterMode(false); return; }
      if (S.quickSearchOpen) { closeQuickSearchModal(); return; }
      if (S.fsOpen) { closeNowPlayingOverlay(); return; }
      closeMenu();
      sugg.classList.remove('open');
    }
  });

  // Crop 4:3 YouTube thumbnails cleanly on square cards so black letterbox bars never show
  document.addEventListener('load', (e) => {
    const img = e.target;
    if (!img || img.tagName !== 'IMG') return;
    if (img.closest('.tcard-thumb, .card-thumb') && /ytimg\.com/i.test(img.currentSrc || img.src)) {
      const ratio = img.naturalHeight ? (img.naturalWidth / img.naturalHeight) : 1.77;
      if (ratio > 0 && ratio < 1.45) {
        img.classList.add('yt-box-crop');
      } else {
        img.classList.remove('yt-box-crop');
      }
    }
  }, true);

  // Cascade HD thumbnails gracefully before hiding broken thumbnails
  document.addEventListener('error', (e) => {
    const img = e.target;
    if (!img || img.tagName !== 'IMG') return;
    const src = img.getAttribute('src') || '';
    if (src.includes('/maxresdefault.jpg') && img.dataset.thumbStep !== 'sd' && img.dataset.thumbStep !== 'hq') {
      img.dataset.thumbStep = 'sd';
      img.src = src.replace('/maxresdefault.jpg', '/sddefault.jpg');
      return;
    }
    if (src.includes('/sddefault.jpg') && img.dataset.thumbStep !== 'hq') {
      img.dataset.thumbStep = 'hq';
      img.src = src.replace('/sddefault.jpg', '/hqdefault.jpg');
      return;
    }
    if ((src.includes('=w1024') || src.includes('=w1200') || src.includes('=s1024') || src.includes('=s1200')) && img.dataset.thumbStep !== '544') {
      img.dataset.thumbStep = '544';
      img.src = src
        .replace(/=w\d+-h\d+[^?]*/i, '=w544-h544-l90-rj')
        .replace(/=s\d+[^?]*/i, '=s544-l90-rj');
      return;
    }
    img.style.opacity = '0';
  }, true);
}

function doSearch(q, opts = {}) {
  q = (q || '').trim();
  if (!q) return;
  const input = $('#searchInput');
  if (input && document.activeElement !== input) input.value = q;
  const sugg = $('#sugg');
  if (sugg && !opts.live) sugg.classList.remove('open');

  const queryChanged = S.search.q !== q;
  if (queryChanged) {
    if (S.search.observer) {
      try { S.search.observer.disconnect(); } catch {}
    }
    S.search = { q, filter: S.search.filter || 'songs', results: {}, loadingMore: false, observer: null, tok: S.search.tok };
  }

  // Live in-place search update when already on search view
  if (S.view === 'search' && opts.live) {
    S.params.q = q;
    const titleEl = $('#content .page-title');
    if (titleEl) titleEl.textContent = `Results for “${q}”`;
    loadSearch(S.search.filter || 'songs');
    return;
  }

  if (S.view !== 'search' || S.params.q !== q) {
    go('search', { q });
  } else {
    loadSearch(S.search.filter || 'songs');
  }
}

function fastTrackThumbFromRow(row) {
  if (!row) return;
  const rowImg = row.querySelector('.rthumb');
  if (rowImg && rowImg.src) {
    const list = S.lists[row.dataset.list];
    const t = list && list[+row.dataset.idx];
    if (t) {
      const pbUrl = getPlayerbarThumbUrl(t.thumb || rowImg.src);
      if (rowImg.complete && rowImg.naturalWidth > 0) {
        thumbCache.set(pbUrl, rowImg);
      }
      const npThumb = $('#np-thumb');
      if (npThumb) {
        npThumb.src = rowImg.currentSrc || rowImg.src;
      }
      const fsThumb = $('#fs-thumb');
      if (fsThumb && S.fsOpen) {
        fsThumb.src = rowImg.currentSrc || rowImg.src;
      }
    }
  }
}

function onClick(e) {
  const menuBtn = e.target.closest('#ctxmenu [data-m]');
  if (menuBtn) { menuAction(menuBtn.dataset.m); return; }
  if (!e.target.closest('#ctxmenu')) closeMenu();

  const qbtn = e.target.closest('.qrow');
  if (qbtn && qbtn.dataset.q != null) {
    const rm = e.target.closest('[data-action="q-remove"]');
    if (rm) { removeQueue(+rm.dataset.i); return; }
    jumpQueue(+qbtn.dataset.q);
    return;
  }

  const nav = e.target.closest('[data-nav]');
  if (nav) {
    const v = nav.dataset.nav;
    if (v === 'search') {
      $('#searchInput').focus();
      if (S.search.q) {
        if (document.activeElement !== $('#searchInput')) $('#searchInput').value = S.search.q;
        go('search', { q: S.search.q });
      } else {
        go('search', {});
      }
      return;
    }
    go(v, {});
    return;
  }

  const ly = e.target.closest('.ly-line');
  if (ly && ly.dataset.t) {
    const t = parseFloat(ly.dataset.t);
    const tTrack = curTrack();
    const offsetMs = (tTrack && S.store && S.store.lyricsOffsets && S.store.lyricsOffsets[tTrack.id]) || 0;
    if (!isNaN(t)) {
      clearRecoverySeekState(audio);
      audio.currentTime = Math.max(0, t - (offsetMs / 1000));
      syncPresence();
      return;
    }
  }

  const row = e.target.closest('.tcard, .trow');
  if (row) {
    const nonPlayInteractive = e.target.closest('.rheart, .rmenu, [data-action="row-fav"], [data-action="row-menu"], [data-action="dl-reveal"], a[data-action="artist"], a[data-action="album"]');
    if (!nonPlayInteractive) {
      const listKey = row.dataset.list || '';
      const list = S.lists[listKey];
      if (list) {
        fastTrackThumbFromRow(row);
        const idx = +row.dataset.idx;
        if (listKey.startsWith('search-') && list[idx]) {
          playFromSearch(list[idx], list);
        } else {
          playContext(list, idx);
        }
      }
      return;
    }
  }

  const el = e.target.closest('[data-action]');
  if (!el) return;
  const action = el.dataset.action;

  switch (action) {
    case 'pb-device':
    case 'open-device': openDeviceModal(); break;
    case 'pb-eq':
    case 'open-eq': openEqModal(); break;
    case 'pl-import': openImportModal(); break;
    case 'dl-open-folder': call('download:reveal', {}).catch(() => {}); break;
    case 'dl-reveal': {
      const item = S.lists['downloads'] && S.lists['downloads'][+el.dataset.idx];
      if (item && item.localPath) call('download:reveal', { path: item.localPath });
      break;
    }
    case 'set-wallpaper': {
      settings().wallpaper = el.dataset.url;
      applyWallpaper();
      mutate({ type: 'settings.set', patch: { wallpaper: el.dataset.url } });
      if (S.view === 'settings') updateSettingsAppearanceUi();
      break;
    }
    case 'set-accent': {
      const hue = el.dataset.hue === 'auto' ? 'auto' : +el.dataset.hue;
      settings().accentHue = hue;
      if (hue === 'auto') {
        settings().ambientColors = true;
        accCache.clear(); // flush so new extractor runs fresh
        const cur = curTrack();
        applyAccent(cur ? cur.thumb : null);
        mutate({ type: 'settings.set', patch: { accentHue: 'auto', ambientColors: true } });
      } else {
        settings().ambientColors = false;
        setHue(hue);
        mutate({ type: 'settings.set', patch: { accentHue: hue, ambientColors: false } });
      }
      if (S.view === 'settings') updateSettingsAppearanceUi();
      break;
    }
    case 'stats-play': {
      const t = S.lists['top_stats'] && S.lists['top_stats'][+el.dataset.idx];
      if (t) {
        S.errStreak = 0;
        radioFailStreak = 0;
        radioFailCooldownUntil = 0;
        radioLastSeedKey = '';
        S.searchPool = null;
        const copy = { ...t };
        delete copy._playNext;
        S.queue = [copy]; S.order = [0]; S.oi = 0;
        playIndex(0);
      }
      break;
    }
    case 'toggle-automix':
    case 'pb-automix': setAutomix(!settings().automix); break;
    case 'toggle-radio': setRadio(!settings().radio); break;
    case 'toggle-sidebar': {
      const next = !settings().sidebarCollapsed;
      settings().sidebarCollapsed = next;
      applySidebarCollapsed(next);
      mutate({ type: 'settings.set', patch: { sidebarCollapsed: next } });
      break;
    }
    case 'toggle-mobile-menu': toggleMobileMenu(); break;
    case 'search-clear': {
      const inp = $('#searchInput');
      if (inp) { inp.value = ''; inp.focus(); }
      $('#searchClearBtn')?.classList.add('hidden');
      $('#sugg')?.classList.remove('open');
      break;
    }
    case 'home-mood': {
      const mood = el.dataset.mood || 'all';
      const label = el.dataset.moodLabel || el.textContent.trim() || 'All';
      if (S.view === 'new') {
        if (S.newInfinite) S.newInfinite.mood = mood;
        render();
        break;
      }
      const chips = getMoodChipRegistry();
      const match = chips.find(m => m.id === mood || m.label.toLowerCase() === label.toLowerCase());
      if (S.homeInfinite) {
        S.homeInfinite.mood = match ? match.id : mood;
        S.homeInfinite.page = 0;
        S.homeInfinite.ytmExhausted = false;
        S.homeInfinite.seenIds = new Set();
        S.homeInfinite.seenTitles = new Set();
      }
      S.homeActiveMoodLabel = match ? match.label : label;
      S.homeActiveMoodEndpoint = match ? match.endpoint : null;
      S.homeHeroCtxKey = '';
      S._manualCarouselPicked = false;
      $$('.home-mood-chip').forEach(btn => {
        const bLabel = String(btn.dataset.moodLabel || btn.textContent || '').trim().toLowerCase();
        btn.classList.toggle('active', bLabel === String(S.homeActiveMoodLabel || 'All').toLowerCase());
      });
      loadRichHomeFeed({ showSkeleton: true, force: true });
      break;
    }
    case 'home-refresh':
      S.homeQuoteOffset = (S.homeQuoteOffset || 0) + 1;
      S.homeHeroCtxKey = '';
      S._manualCarouselPicked = false;
      if (S.view === 'new') {
        render();
      } else {
        ensureShuffledMoodTiles(true);
        loadRichHomeFeed({ showSkeleton: !S.homeBundle, force: true, reshuffleMoods: true });
      }
      break;
    case 'sd-play': {
      const idx = parseInt(el.dataset.sdIdx, 10);
      if (!Number.isNaN(idx)) playSpeedDialItem(idx);
      break;
    }
    case 'sd-menu': {
      const idx = parseInt(el.dataset.sdIdx, 10);
      const item = (S.speedDialItems || [])[idx];
      if (item) {
        const r = el.getBoundingClientRect();
        openSpeedDialMenu(r.left, r.bottom + 4, item);
      }
      break;
    }
    case 'sd-page-prev':
      if (S.homeSpeedDialPage > 0) {
        S.homeSpeedDialPage -= 1;
        const sdEl = $('#homeSpeedDial');
        if (sdEl) sdEl.innerHTML = renderSpeedDialSection();
      }
      break;
    case 'sd-page-next':
      S.homeSpeedDialPage = (S.homeSpeedDialPage || 0) + 1;
      const sdElNext = $('#homeSpeedDial');
      if (sdElNext) sdElNext.innerHTML = renderSpeedDialSection();
      break;
    case 'home-shelf-more': {
      const moreKey = el.dataset.moreKey;
      const info = S.homeMoreMap[moreKey];
      go('browse', { moreKey, title: info?.title || 'Discover' });
      break;
    }
    case 'mood-tile-select': {
      const idx = parseInt(el.dataset.tileIdx, 10);
      const tile = (S.shuffledMoodTiles || [])[idx];
      if (!tile) break;
      const chipMatch = getMoodChipRegistry().find(c => c.label.toLowerCase() === String(tile.title || '').toLowerCase());
      S.homeActiveMoodLabel = tile.title;
      S.homeActiveMoodEndpoint = tile.endpoint || chipMatch?.endpoint || null;
      S.homeHeroCtxKey = '';
      S._manualCarouselPicked = false;
      if (S.homeInfinite) {
        S.homeInfinite.mood = String(tile.title || 'all').toLowerCase().replace(/[^a-z0-9]+/g, '');
        S.homeInfinite.page = 0;
        S.homeInfinite.ytmExhausted = false;
        S.homeInfinite.seenIds = new Set();
        S.homeInfinite.seenTitles = new Set();
      }
      const barWrap = $('.home-mood-bar-wrap');
      if (barWrap) barWrap.outerHTML = buildHomeMoodChipsHtml();
      loadRichHomeFeed({ showSkeleton: true, force: true });
      $('#homeSpeedDial')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
      break;
    }
    case 'mood-tile-play': {
      const idx = parseInt(el.dataset.tileIdx, 10);
      const tile = (S.shuffledMoodTiles || [])[idx];
      if (!tile) break;
      toast(`Loading ${tile.title} queue…`);
      call('ytm:search', { query: `${tile.title} music`, filter: 'songs' }).then(res => {
        const list = (res && res.songs) || [];
        if (list.length) playContext(list, 0);
        else toast('No tracks found for ' + tile.title);
      }).catch(() => toast('Could not load mood queue'));
      break;
    }
    case 'open-home-customize':
      openHomeCustomizeModal();
      break;
    case 'offline-album':
      go('browse', { kind: 'offline-album', title: el.dataset.label || '' });
      break;
    case 'offline-artist':
      go('browse', { kind: 'offline-artist', title: el.dataset.label || '' });
      break;
    case 'home-play-all': {
      const list = S.lists[el.dataset.list];
      if (list && list.length) playContext(list, 0);
      break;
    }
    case 'search-submit': doSearch($('#searchInput').value); break;
    case 'history-back': navBack(); break;
    case 'history-fwd': navFwd(); break;
    case 'open-auth-modal': openAuthModal(); break;
    case 'tab': loadSearch(el.dataset.tab); break;
    case 'search-load-more': loadMoreSearch(); break;
     case 'home-artist-search': doSearch(el.dataset.query); break;
     case 'retry-home-feed': {
       const elFeed = $('#homeFeed');
       if (elFeed) {
         elFeed.innerHTML = `<div class="home-skeleton">${[0, 1, 2, 3].map(() => '<div class="skel-row"></div>').join('')}</div>`;
       }
       loadRichHomeFeed({ showSkeleton: true, force: true });
       break;
     }
    case 'row-play': {
      const row = el.closest('.tcard, .trow');
      const listKey = (row && row.dataset.list) || '';
      const list = row && S.lists[listKey];
      if (list) {
        fastTrackThumbFromRow(row);
        const idx = +row.dataset.idx;
        if (listKey.startsWith('search-') && list[idx]) {
          playFromSearch(list[idx], list);
        } else {
          playContext(list, idx);
        }
      }
      break;
    }
    case 'row-fav': {
      const row = el.closest('.tcard, .trow');
      const t = row && (S.lists[row.dataset.list] || [])[+row.dataset.idx];
      if (t) toggleFav(t);
      break;
    }
    case 'row-menu': {
      const row = el.closest('.tcard, .trow');
      const t = row && (S.lists[row.dataset.list] || [])[+row.dataset.idx];
      if (t) {
        const r = el.getBoundingClientRect();
        openMenu(r.left, r.bottom + 4, t, { plId: S.view === 'localpl' ? S.params.id : null });
      }
      break;
    }
    case 'ctx-play': {
      const list = S.lists[el.dataset.list];
      if (list) playContext(list, 0);
      break;
    }
    case 'card-play': {
      const id = el.dataset.id;
      const kind = el.dataset.kind || 'album';
      const title = el.dataset.label || '';
      if (!id) break;
      toast(`Loading ${title || kind}…`);
      resolveTracksForCollectionItem({ id, kind, title }).then(tracks => {
        if (tracks && tracks.length) playContext(tracks, 0);
        else toast('No playable tracks found');
      }).catch(() => toast('Could not load tracks'));
      break;
    }
    case 'album': go('album', { id: el.dataset.id }); break;
    case 'artist': go('artist', { id: el.dataset.id }); break;
    case 'ytplaylist': go('ytplaylist', { id: el.dataset.id }); break;
    case 'local-pl': go('localpl', { id: el.dataset.id }); break;
    case 'open-quick-search': openQuickSearchModal(); break;
    case 'close-quick-search': closeQuickSearchModal(); break;
    case 'toggle-hud': toggleHudOverlay(); break;
    case 'toggle-theme-mode': toggleThemeMode(); break;
    case 'toggle-theater': toggleTheaterMode(); break;
    case 'win-minimize': call('window:minimize').catch(() => {}); break;
    case 'win-maximize': call('window:maximize').then(r => { const b = $('#winMaxBtn'); if (b && r) b.textContent = r.maximized ? '❐' : '□'; }).catch(() => {}); break;
    case 'win-close': call('window:close').catch(() => {}); break;
    case 'set-content-filter': setContentFilter(el.dataset.filter || 'music'); break;
    case 'carousel-prev': stepHomeCarousel(-1); break;
    case 'carousel-next': stepHomeCarousel(1); break;
    case 'carousel-dot': setHomeCarouselIndex(parseInt(el.dataset.idx, 10) || 0); break;
    case 'hero-play': {
      const t = S.homeCarouselList[S.homeCarouselIdx];
      if (!t) break;
      const kind = t.kind || t.type || 'song';
      if (kind === 'playlist' || kind === 'album') {
        toast(`Loading ${t.title}…`);
        resolveTracksForCollectionItem(t).then(tracks => {
          if (tracks && tracks.length) playContext(tracks, 0);
          else toast('No playable tracks found');
        }).catch(() => toast('Could not load mix'));
      } else {
        const trackQueue = (S.homeCarouselList || []).filter(x => !x.kind || x.kind === 'song' || x.kind === 'video');
        const idx = trackQueue.findIndex(x => x.id === t.id);
        if (curTrack()?.id === t.id) togglePlay();
        else playContext(trackQueue.length ? trackQueue : [t], Math.max(0, idx));
      }
      break;
    }
    case 'hero-open': {
      const t = S.homeCarouselList[S.homeCarouselIdx];
      if (!t) break;
      if (t.kind === 'playlist') go('ytplaylist', { id: t.id });
      else if (t.kind === 'album') go('album', { id: t.id });
      break;
    }
    case 'hero-fav': {
      const t = S.homeCarouselList[S.homeCarouselIdx];
      if (t) toggleFav(t);
      break;
    }
    case 'hero-download': {
      const t = S.homeCarouselList[S.homeCarouselIdx];
      if (t) downloadTrackAction(t);
      break;
    }
    case 'row-download': {
      const row = el.closest('.yml-row, .tcard, .trow');
      const t = row && (S.lists[row.dataset.list] || [])[+row.dataset.idx];
      if (t) downloadTrackAction(t);
      break;
    }
    case 'tab-ly-roman': toggleRomanizationMode(); break;
    case 'lyrics-pick-play': {
      const list = S.lists['lyrics-picks'] || [];
      const idx = parseInt(el.dataset.idx, 10) || 0;
      if (list.length) playContext(list, idx);
      break;
    }
    case 'lyrics-tab-play': {
      const t = curTrack();
      if (t) togglePlay();
      else {
        const list = S.lists['lyrics-picks'] || getFilteredHomeTracks();
        if (list.length) playContext(list, 0);
      }
      break;
    }
    case 'lyrics-tab-prev': prev(); break;
    case 'lyrics-tab-next': next(); break;
    case 'lyrics-tab-fav': { const t = curTrack(); if (t) { toggleFav(t); renderLyricsTabMusicHeader(t); } break; }
    case 'tab-ly-trans': {
      const t = curTrack();
      if (t) toggleTranslateLyrics(t).then(() => { if (S.view === 'lyrics') renderLyricsTabStage(t); });
      break;
    }
    case 'automix-test-transition': runAutoMixTestTransition(); break;
    case 'lib-tab': S.libraryTab = el.dataset.tab || 'offline'; render(); break;
    case 'lib-layout': S.libraryLayout = el.dataset.layout || 'list'; render(); break;
    case 'panel-close': {
      const p = document.getElementById(el.dataset.panel);
      if (p) p.classList.add('hidden');
      $('#pb-queue').classList.toggle('on', !$('#queuePanel').classList.contains('hidden'));
      if (el.dataset.panel === 'lyricsPanel') toggleLyrics(false);
      break;
    }
    case 'pl-create': {
      modal({ title: 'New playlist', input: true, value: 'My Playlist', confirmText: 'Create' }).then(async (name) => {
        if (!name) return;
        await mutate({ type: 'playlist.create', name });
        renderSidebarPlaylists();
        const pl = S.store.playlists[0];
        go('localpl', { id: pl.id });
      });
      break;
    }
    case 'pl-rename': {
      const pl = S.store.playlists.find(p => p.id === S.params.id);
      if (!pl) break;
      modal({ title: 'Rename playlist', input: true, value: pl.name, confirmText: 'Rename' }).then(async (name) => {
        if (!name) return;
        await mutate({ type: 'playlist.rename', id: pl.id, name });
        rerenderKeepScroll();
        renderSidebarPlaylists();
      });
      break;
    }
    case 'pl-delete': {
      const pl = S.store.playlists.find(p => p.id === S.params.id);
      if (!pl) break;
      modal({ title: 'Delete playlist?', message: `"${pl.name}" will be removed. The songs themselves are not deleted from YouTube Music.`, confirmText: 'Delete', danger: true }).then(async (ok) => {
        if (ok == null) return;
        await mutate({ type: 'playlist.delete', id: pl.id });
        renderSidebarPlaylists();
        go('home', {});
        toast('Playlist deleted');
      });
      break;
    }
  }
}


// ==========================================================================
// Hidara Feature Implementations: Equalizer DSP, Importer, Stats, Downloads, Wallpaper
// ==========================================================================

const EQ_FREQS = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
const EQ_PRESETS = {
  flat: { name: 'Flat', gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0] },
  bass: { name: 'Bass Boost', gains: [2.5, 5.2, 6.0, 2.4, -1.4, 0, 0.4, 0.8, 1.2, 1.4] },
  bass_reduce: { name: 'Bass Reducer', gains: [-8, -6, -4, -2, 0, 0, 0, 0, 0, 0] },
  rock: { name: 'Rock', gains: [0, 2.5, 1.5, 0, -1, -1, 1, 2, 3, 3.5] },
  pop: { name: 'Pop', gains: [0, 1, 2.5, 3.5, 2.5, 1, -1, -1, 1, 2] },
  vocal: { name: 'Vocal', gains: [-2, -2, -1, 1, 3, 4, 3, 1, 0, -1] },
  acoustic: { name: 'Acoustic', gains: [0, 1.5, 1, 1, 1, 1, 2, 2, 2.5, 2.5] },
  electronic: { name: 'Electronic', gains: [1.5, 3.2, 4.4, 1.6, -1.2, 1.0, 1.5, 2.5, 3.0, 3.0] },
  club: { name: 'Club', gains: [2.0, 4.2, 5.0, 2.0, -1.2, 0, 1.2, 1.8, 2.2, 2.4] },
  classical: { name: 'Classical', gains: [0, 2.5, 2, 1.5, -1, -1, 0, 2, 2.5, 2.5] }
};

let dspCtx = null;
let dspSource = null;
let dspFilters = [];
let dspEqFilters = [];
let dspSubsonicFilter = null;
let dspSubsonicFilter2 = null;
let dspPreGain = null;
let dspActive = false;
let liveDjStudioInstance = null;
let modalVuRaf = 0;

function updateEqHeadroom() {
  if (!dspPreGain || !dspPreGain.context) return;
  const currentGains = (settings().eq && settings().eq.length) ? settings().eq : [];
  let maxBoost = 0;
  for (let i = 0; i < currentGains.length; i++) {
    if (currentGains[i] > maxBoost) maxBoost = currentGains[i];
  }
  const now = dspPreGain.context.currentTime || 0;
  if (maxBoost > 0) {
    // Dynamic Headroom Compensation: scales down pre-gain to prevent digital clipping & compressor distortion
    const headroomDb = -Math.min(4.5, maxBoost * 0.7);
    const linearGain = Math.pow(10, headroomDb / 20);
    dspPreGain.gain.setTargetAtTime(linearGain, now, 0.025);
  } else {
    dspPreGain.gain.setTargetAtTime(1.0, now, 0.025);
  }
}

window.getDspEqChain = function(ctx) {
  if (!ctx) return null;
  if (!dspEqFilters || !dspEqFilters.length || dspEqFilters[0].context !== ctx) {
    // 1. Dual-stage steep Subsonic Protection (42Hz Butterworth):
    // Removes inaudible DC/subsonic rumble (<40Hz) that over-excurses small speaker cones and causes mechanical buzzing
    dspSubsonicFilter = ctx.createBiquadFilter();
    dspSubsonicFilter.type = 'highpass';
    dspSubsonicFilter.frequency.value = 42;
    dspSubsonicFilter.Q.value = 0.707;

    dspSubsonicFilter2 = ctx.createBiquadFilter();
    dspSubsonicFilter2.type = 'highpass';
    dspSubsonicFilter2.frequency.value = 38;
    dspSubsonicFilter2.Q.value = 0.707;

    // 2. Pre-Gain Node for clean headroom staging
    dspPreGain = ctx.createGain();
    dspPreGain.gain.value = 1.0;

    dspEqFilters = EQ_FREQS.map((freq, i) => {
      const f = ctx.createBiquadFilter();
      if (i === 0) { f.type = 'peaking'; f.Q.value = 1.0; } // Peaking prevents infinite low-end shelf boost below 30Hz
      else if (i === EQ_FREQS.length - 1) f.type = 'highshelf';
      else { f.type = 'peaking'; f.Q.value = 1.35; }
      f.frequency.value = freq;
      const g = (settings().eq && settings().eq[i]) != null ? settings().eq[i] : 0;
      f.gain.value = g;
      return f;
    });

    dspPreGain.connect(dspSubsonicFilter);
    dspSubsonicFilter.connect(dspSubsonicFilter2);
    dspSubsonicFilter2.connect(dspEqFilters[0]);
    for (let i = 0; i < dspEqFilters.length - 1; i++) {
      dspEqFilters[i].connect(dspEqFilters[i + 1]);
    }
    dspFilters = dspEqFilters;
    updateEqHeadroom();
  }
  return {
    in: dspPreGain || dspSubsonicFilter || dspEqFilters[0],
    out: dspEqFilters[dspEqFilters.length - 1]
  };
};

function getLiveDjStudio() {
  if (liveDjStudioInstance && liveDjStudioInstance.initialized) return liveDjStudioInstance;
  initAutoMixEngine();
  const ctx = (autoMixEngine && autoMixEngine.audioCtx) || dspCtx;
  if (!ctx || typeof LiveDJStudio === 'undefined') return null;
  const s = settings();
  liveDjStudioInstance = new LiveDJStudio(ctx, {
    orbitMode: s.dj8DMode || 'off',
    orbitIntensity: s.dj8DIntensity != null ? s.dj8DIntensity : 1.0,
    stereoWidth: s.djStereoWidth != null ? s.djStereoWidth : 1.0,
    djFilter: s.djFilter || 0.0,
    bassPunch: !!s.djBassPunch,
    bassBoost: s.djBassBoost != null ? s.djBassBoost : 0.0,
    reverbPreset: s.djReverbPreset || 'off',
    reverbLevel: s.djReverbLevel != null ? s.djReverbLevel : 0.25
  });
  liveDjStudioInstance.init();
  window.liveDjStudioInstance = liveDjStudioInstance;
  if (autoMixEngine && typeof autoMixEngine.relinkMasterDsp === 'function') {
    autoMixEngine.relinkMasterDsp();
  }
  return liveDjStudioInstance;
}

function updateEqBadge() {
  const btn = $('#pb-eq');
  if (!btn) return;
  const dj = window.liveDjStudioInstance;
  const is8d = dj ? dj.is8DActive() : ((settings().dj8DMode || 'off') !== 'off');
  const isBass = dj ? (dj.bassPunch || (dj.bassBoost || 0) > 0.05) : (!!settings().djBassPunch || (settings().djBassBoost || 0) > 0.05);
  const isDj = dj ? dj.isDjActive() : (is8d || isBass);

  let badge = btn.querySelector('.pb-eq-badge');
  if (is8d || isBass || isDj) {
    if (!badge) {
      badge = document.createElement('span');
      badge.className = 'pb-eq-badge';
      btn.appendChild(badge);
    }
    badge.textContent = is8d ? '8D' : (isBass ? 'BASS' : 'DJ');
    btn.classList.add('dj-active');
    btn.title = is8d ? 'Live DJ Studio: Ear-to-Ear 8D Spatial Active' : (isBass ? 'Live DJ Studio: Sub-Bass Boost Active' : 'Live DJ Studio: DSP Active');
  } else {
    if (badge) badge.remove();
    btn.classList.remove('dj-active');
    btn.title = 'Equalizer & Live DJ Studio';
  }
  const navDjBadge = $('#navDjBadge');
  if (navDjBadge) {
    navDjBadge.textContent = is8d ? '8D' : (isBass ? 'BASS' : '');
    navDjBadge.classList.toggle('hidden', !is8d && !isBass);
  }
}

function ensureDspGraph() {
  if (typeof window !== 'undefined' && (window.AndroidNative || (typeof navigator !== 'undefined' && /Android/i.test(navigator.userAgent)))) {
    return;
  }
  if (dspCtx && dspCtx.state === 'suspended') { dspCtx.resume().catch(() => {}); }
  if (dspActive) return;
  initAutoMixEngine();
  if (autoMixEngine && autoMixEngine.audioCtx) {
    dspCtx = autoMixEngine.audioCtx;
    if (dspCtx.state === 'suspended') { dspCtx.resume().catch(() => {}); }
    getLiveDjStudio();
    dspActive = true;
    updateEqBadge();
    if (settings().lowResourceMode === undefined) {
      const isLowEnd = (typeof navigator !== 'undefined') && (
        (navigator.hardwareConcurrency && navigator.hardwareConcurrency <= 4) ||
        (navigator.deviceMemory && navigator.deviceMemory <= 4) ||
        /Android.*(Go|Lite)/i.test(navigator.userAgent)
      );
      settings().lowResourceMode = !!isLowEnd;
    }
    applyLowResourceMode(settings().lowResourceMode);
    applyUiThemeMode(settings().legacyMode);
    return;
  }
  try {
    const AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return;
    dspCtx = new AC();
    const savedDevId = settings().outputDeviceId || 'default';
    if (savedDevId && typeof dspCtx.setSinkId === 'function') {
      dspCtx.setSinkId(savedDevId).catch(() => {});
    }
    audio.crossOrigin = 'anonymous';
    dspSource = dspCtx.createMediaElementSource(audio);

    const eqChain = window.getDspEqChain(dspCtx);
    let prevNode = dspSource;
    if (eqChain) {
      prevNode.connect(eqChain.in);
      prevNode = eqChain.out;
    }

    const limiter = dspCtx.createDynamicsCompressor();
    limiter.threshold.value = -1.2;
    limiter.knee.value = 8.0;
    limiter.ratio.value = 8.0;
    limiter.attack.value = 0.012;
    limiter.release.value = 0.18;

    const dj = getLiveDjStudio();
    if (dj && dj.initialized) {
      prevNode.connect(dj.inputNode);
      dj.outputNode.connect(limiter);
    } else {
      prevNode.connect(limiter);
    }
    limiter.connect(dspCtx.destination);
    dspActive = true;
    updateEqBadge();
    if (settings().lowResourceMode === undefined) {
      const isLowEnd = (typeof navigator !== 'undefined') && (
        (navigator.hardwareConcurrency && navigator.hardwareConcurrency <= 4) ||
        (navigator.deviceMemory && navigator.deviceMemory <= 4) ||
        /Android.*(Go|Lite)/i.test(navigator.userAgent)
      );
      settings().lowResourceMode = !!isLowEnd;
    }
    applyLowResourceMode(settings().lowResourceMode);
    applyUiThemeMode(settings().legacyMode);
    console.log('[dsp] Web Audio equalizer & Live DJ Studio graph connected');
  } catch (e) {
    console.log('[dsp] Web Audio graph fallback:', (e && e.message) || e);
  }
}

function applyEqGains(gains) {
  ensureDspGraph();
  const filters = dspEqFilters && dspEqFilters.length ? dspEqFilters : dspFilters;
  if (filters && filters.length) {
    for (let i = 0; i < filters.length; i++) {
      if (filters[i] && filters[i].gain) {
        filters[i].gain.value = gains[i] != null ? gains[i] : 0;
      }
    }
  }
  updateEqHeadroom();
}

function applySpeedAndPitch() {
  const spd = settings().speed || 1.0;
  const pitchLock = settings().pitchLock !== false;
  audio.playbackRate = spd;
  audio.preservesPitch = pitchLock;
}

function buildStudioConsoleHtml(activeTab = 'dj', opts = {}) {
  const isPage = !!opts.isPage;
  const s = settings();
  const curGains = s.eq || [0,0,0,0,0,0,0,0,0,0];
  const curPreset = s.eqPreset || 'flat';
  const curSpeed = s.speed != null ? s.speed : 1.0;
  const curPitchLock = s.pitchLock !== false;
  const curAutomix = !!s.automix;
  const curAutomixMode = s.automixMode || 'smart';
  const curAutomixStyle = s.automixStyle || 'smart';
  const curAutomixDuration = s.automixDuration || 'auto';
  const cur8D = s.dj8DMode || 'off';
  const cur8DIntensity = s.dj8DIntensity != null ? s.dj8DIntensity : 1.0;
  const curWidth = s.djStereoWidth != null ? s.djStereoWidth : 1.0;
  const curFilter = s.djFilter != null ? s.djFilter : 0;
  const curBassPunch = !!s.djBassPunch;
  const curBassBoost = s.djBassBoost != null ? s.djBassBoost : 0;
  const curReverb = s.djReverbPreset || 'off';
  const curReverbLvl = s.djReverbLevel != null ? s.djReverbLevel : 0.25;

  const presetHtml = Object.entries(EQ_PRESETS).map(([k, p]) =>
    `<button class="eq-preset-btn ${curPreset === k ? 'active' : ''}" data-eq-preset="${k}">${p.name}</button>`
  ).join('');

  const slidersHtml = EQ_FREQS.map((freq, i) => `
    <div class="eq-band">
      <div class="eq-band-gain" id="eq-gain-${i}">${curGains[i] > 0 ? '+' : ''}${curGains[i]} dB</div>
      <div class="eq-slider-wrap">
        <input type="range" class="eq-slider" min="-12" max="12" step="1" value="${curGains[i]}" data-band="${i}">
      </div>
      <div class="eq-band-freq">${freq >= 1000 ? (freq / 1000) + 'k' : freq + 'Hz'}</div>
    </div>
  `).join('');

  const outTrack = curTrack() || S.homeCarouselList[0] || DESKTOP_CURATED_SEED_TRACKS[0];
  const nextIdx = S.order[S.oi + 1];
  const inTrack = (nextIdx != null ? S.queue[nextIdx] : null) || S.homeCarouselList[1] || DESKTOP_CURATED_SEED_TRACKS[1];

  return `
    <div class="mstudio-console ${isPage ? 'is-page' : 'is-modal'}">
      <div class="dj-tabs mstudio-tabs">
        <button class="dj-tab-item ${activeTab === 'dj' ? 'active' : ''}" data-tab="dj">${icon('dj')} 8D &amp; Spatial Studio</button>
        <button class="dj-tab-item ${activeTab === 'eq' ? 'active' : ''}" data-tab="eq">${icon('eq')} 10-Band EQ &amp; Speed</button>
        <button class="dj-tab-item ${activeTab === 'automix' ? 'active' : ''}" data-tab="automix">${icon('automix')} AutoMix Deck</button>
      </div>

      <div class="dj-tab-page ${activeTab === 'dj' ? 'active' : ''}" id="tabDjPage">
        <div class="dj-master-bar mstudio-card">
          <div class="dj-master-title">
            <span class="dj-led active"></span>
            <span class="dj-master-label">Audio DSP &amp; 8D Spatial Engine Active</span>
          </div>
          <div class="dj-vu-meters">
            <span class="dj-vu-lbl">L</span>
            <div class="dj-vu-track"><div id="djVuL" class="dj-vu-fill"></div></div>
            <div class="dj-vu-track"><div id="djVuR" class="dj-vu-fill"></div></div>
            <span class="dj-vu-lbl">R</span>
          </div>
        </div>

        <div class="dj-studio-grid">
          <div class="dj-radar-card mstudio-card">
            <div class="dj-section-head">
              <span>8D Spatial Orbit</span>
              <span class="dj-azimuth-badge" id="djAzimuthText">${cur8D === 'off' ? 'Center (0 deg)' : 'Orbiting'}</span>
            </div>
            <div class="dj-radar-wrap">
              <canvas id="djRadarCanvas" width="180" height="180"></canvas>
            </div>
            <div class="dj-orbit-modes">
              <button class="dj-orbit-btn ${cur8D === 'off' ? 'active' : ''}" data-8d-mode="off">Center (Off)</button>
              <button class="dj-orbit-btn ${cur8D === 'ear2ear' ? 'active' : ''}" data-8d-mode="ear2ear">Ear-to-Ear</button>
              <button class="dj-orbit-btn ${cur8D === 'slow' ? 'active' : ''}" data-8d-mode="slow">Slow 16s</button>
              <button class="dj-orbit-btn ${cur8D === 'club' ? 'active' : ''}" data-8d-mode="club">Club 10s</button>
              <button class="dj-orbit-btn ${cur8D === 'fast' ? 'active' : ''}" data-8d-mode="fast">Hyperspace 5s</button>
            </div>
            <div class="dj-ctrl-section mstudio-subcard" style="width:100%;margin-top:8px;padding:10px 12px;">
              <div class="dj-ctrl-header" style="margin-bottom:4px;">
                <span class="dj-ctrl-name" style="font-size:11.5px;">8D Spatial Depth</span>
                <span class="dj-ctrl-val" id="dj8DIntVal">${Math.round(cur8DIntensity * 100)}%</span>
              </div>
              <input type="range" id="dj8DIntInput" class="dj-slider" min="0.4" max="1.6" step="0.05" value="${cur8DIntensity}">
            </div>
          </div>

          <div class="dj-controls-col">
            <div class="dj-ctrl-section mstudio-card">
              <div class="dj-ctrl-header">
                <div class="dj-ctrl-label-wrap">
                  <span class="dj-ctrl-name">Stereo Field Expander</span>
                  <span class="dj-ctrl-badge">Mono to 3D Stereo</span>
                </div>
                <span class="dj-ctrl-val" id="djStereoVal">${Math.round(curWidth * 100)}%</span>
              </div>
              <div class="dj-stereo-pills">
                <button class="dj-pill ${curWidth === 0 ? 'active' : ''}" data-width="0">Mono</button>
                <button class="dj-pill ${curWidth === 1.0 ? 'active' : ''}" data-width="1.0">Standard 100%</button>
                <button class="dj-pill ${curWidth === 1.6 ? 'active' : ''}" data-width="1.6">Wide 160%</button>
                <button class="dj-pill ${curWidth === 2.5 ? 'active' : ''}" data-width="2.5">Ultra Club 250%</button>
              </div>
              <input type="range" id="djStereoInput" class="dj-slider" min="0" max="2.5" step="0.05" value="${curWidth}">
            </div>

            <div class="dj-ctrl-section mstudio-card">
              <div class="dj-ctrl-header">
                <span class="dj-ctrl-name">DJ Resonance Filter Sweep</span>
                <div class="dj-filter-actions">
                  <span class="dj-ctrl-val" id="djFilterVal">${curFilter === 0 ? 'Center (Flat)' : (curFilter < 0 ? 'Low-Pass ' + Math.round(curFilter * 100) + '%' : 'High-Pass +' + Math.round(curFilter * 100) + '%')}</span>
                  <button id="djFilterReset" class="ghostbtn dj-mini-btn">Reset</button>
                </div>
              </div>
              <div class="dj-bipolar-labels">
                <span>Low-Pass Dub</span>
                <span>Center</span>
                <span>High-Pass Buildup</span>
              </div>
              <input type="range" id="djFilterInput" class="dj-slider dj-bipolar-slider" min="-1.0" max="1.0" step="0.02" value="${curFilter}">
            </div>

            <div class="dj-ctrl-section mstudio-card">
              <div class="dj-ctrl-header">
                <div class="dj-ctrl-label-wrap">
                  <span class="dj-ctrl-name">Club Sub-Bass Boost</span>
                  <span class="dj-ctrl-badge">62Hz Sub + 105Hz Kick</span>
                </div>
                <span class="dj-ctrl-val" id="djBassBoostVal">${Math.round(curBassBoost * 100)}%</span>
              </div>
              <div class="dj-bass-pills" style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:8px;">
                <button class="dj-pill ${curBassBoost === 0 ? 'active' : ''}" data-bass="0">Off</button>
                <button class="dj-pill ${Math.abs(curBassBoost - 0.35) < 0.05 ? 'active' : ''}" data-bass="0.35">Warm</button>
                <button class="dj-pill ${Math.abs(curBassBoost - 0.65) < 0.05 ? 'active' : ''}" data-bass="0.65">Deep Club</button>
                <button class="dj-pill ${curBassBoost >= 0.95 ? 'active' : ''}" data-bass="1.0">Subwoofer</button>
              </div>
              <input type="range" id="djBassBoostInput" class="dj-slider" min="0" max="1" step="0.05" value="${curBassBoost}">
            </div>

            <div class="dj-ctrl-row">
              <button id="djBassPunchBtn" class="dj-punch-btn mstudio-card ${curBassPunch ? 'active' : ''}">
                <span class="dj-punch-icon">BASS</span>
                <div class="dj-punch-meta">
                  <span class="dj-punch-title">Club Sub-Bass Punch</span>
                  <span class="dj-punch-sub">+5.5dB @ 62Hz &amp; 105Hz</span>
                </div>
                <span class="dj-punch-led ${curBassPunch ? 'on' : ''}"></span>
              </button>

              <div class="dj-reverb-box mstudio-card">
                <div class="dj-ctrl-header" style="margin-bottom:6px;">
                  <span class="dj-ctrl-name">Room Ambience</span>
                  <span class="dj-ctrl-val" id="djReverbVal">${curReverb === 'off' ? 'Dry' : curReverb.toUpperCase()}</span>
                </div>
                <div class="dj-reverb-pills">
                  <button class="dj-pill ${curReverb === 'off' ? 'active' : ''}" data-reverb="off">Dry</button>
                  <button class="dj-pill ${curReverb === 'studio' ? 'active' : ''}" data-reverb="studio">Studio</button>
                  <button class="dj-pill ${curReverb === 'club' ? 'active' : ''}" data-reverb="club">Club</button>
                  <button class="dj-pill ${curReverb === 'arena' ? 'active' : ''}" data-reverb="arena">Arena</button>
                </div>
                <div class="dj-ctrl-header" style="margin:8px 0 4px;">
                  <span class="dj-ctrl-name" style="font-size:11px;">Reverb Wet Mix</span>
                  <span class="dj-ctrl-val" id="djReverbLvlVal">${Math.round(curReverbLvl * 100)}%</span>
                </div>
                <input type="range" id="djReverbLvlInput" class="dj-slider" min="0" max="0.8" step="0.05" value="${curReverbLvl}">
              </div>
            </div>
          </div>
        </div>
      </div>

      <div class="dj-tab-page ${activeTab === 'eq' ? 'active' : ''}" id="tabEqPage">
        <div class="mstudio-card">
          <div class="eq-presets">${presetHtml}</div>
          <div class="eq-sliders">${slidersHtml}</div>
        </div>
        <div class="eq-dsp-row mstudio-card">
          <div class="eq-dsp-group">
            <span class="eq-dsp-label">Playback Speed</span>
            <input type="range" id="eqSpeedInput" class="eq-speed-slider" min="0.5" max="2.0" step="0.05" value="${curSpeed}">
            <span id="eqSpeedVal" class="eq-dsp-val">${curSpeed.toFixed(2)}x</span>
            <button id="eqSpeedReset" class="ghostbtn" style="padding:4px 8px;font-size:11px;">1.0x</button>
          </div>
          <label class="eq-checkbox-label">
            <input type="checkbox" id="eqPitchLock" ${curPitchLock ? 'checked' : ''}>
            <span>Lock Pitch (Timestretch)</span>
          </label>
        </div>
      </div>

      <div class="dj-tab-page ${activeTab === 'automix' ? 'active' : ''}" id="tabAutomixPage">
        <div class="am-card mstudio-card">
          <div class="am-decks-row">
            <div>
              <div style="font-size:11px;font-weight:800;color:var(--muted);letter-spacing:0.08em;">OUTGOING DECK</div>
              <div style="font-weight:800;font-size:16px;margin-top:4px;">${esc(outTrack.title)}</div>
              <div style="font-size:12.5px;color:var(--muted);">${esc(outTrack.artist || '')}</div>
            </div>
            <button id="btnAutomixTest" type="button" class="hero-play-pill" data-action="automix-test-transition">
              ${icon('automix')} <span>Test Transition</span>
            </button>
            <div style="text-align:right;">
              <div style="font-size:11px;font-weight:800;color:var(--muted);letter-spacing:0.08em;">INCOMING DECK</div>
              <div style="font-weight:800;font-size:16px;margin-top:4px;">${esc(inTrack.title)}</div>
              <div style="font-size:12.5px;color:var(--muted);">${esc(inTrack.artist || '')}</div>
            </div>
          </div>
          <div style="margin-top:14px;">
            <canvas id="automixWaveformCanvas" class="am-waveform-canvas" width="900" height="170"></canvas>
          </div>
          <div id="amTestStatus" style="margin-top:8px;font-size:12.5px;color:var(--muted);">Equal-power midpoint handoff ready · 50% visual &amp; color swap</div>
        </div>

        <div class="automix-section mstudio-card" style="margin-top:0;">
          <div class="automix-header">
            <div class="automix-title">
              ${icon('automix')} Song Transitions &amp; AutoMix
              <span class="automix-badge">Apple Music Style</span>
            </div>
          </div>
          <div class="automix-modes">
            <button class="automix-mode-btn ${curAutomix && curAutomixMode === 'smart' ? 'active' : ''}" data-automix-mode="smart">
              AutoMix (Apple Music)
            </button>
            <button class="automix-mode-btn ${curAutomix && curAutomixMode === 'crossfade' ? 'active' : ''}" data-automix-mode="crossfade">
              Manual Crossfade
            </button>
            <button class="automix-mode-btn ${!curAutomix ? 'active' : ''}" data-automix-mode="off">
              Off (Gapless)
            </button>
          </div>
          <div class="automix-style-row ${curAutomix ? '' : 'hidden'}" id="automixStyleWrap" style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin:10px 0;">
            <span style="font-size:12px;font-weight:600;color:var(--muted);">Transition Style:</span>
            <button class="dj-pill ${curAutomixStyle === 'smart' ? 'active' : ''}" data-automix-style="smart">Smart DJ</button>
            <button class="dj-pill ${curAutomixStyle === 'club' ? 'active' : ''}" data-automix-style="club">Club Bass-Swap</button>
            <button class="dj-pill ${curAutomixStyle === 'echo' ? 'active' : ''}" data-automix-style="echo">Echo Fade</button>
            <button class="dj-pill ${curAutomixStyle === 'quick' ? 'active' : ''}" data-automix-style="quick">Quick Cut</button>
          </div>
          <div class="automix-duration-row ${curAutomix ? '' : 'hidden'}" id="automixDurWrap">
            <span style="font-size:12px;font-weight:600;">Transition Duration</span>
            <select id="modalAutomixPreset" class="fs-select" style="padding:4px 8px;border-radius:6px;background:var(--bg3);border:1px solid var(--line);color:var(--text);font-size:11.5px;font-weight:600;">
              <option value="auto" ${curAutomixDuration === 'auto' ? 'selected' : ''}>Auto (Best Mix)</option>
              <option value="1" ${String(curAutomixDuration) === '1' ? 'selected' : ''}>1s (Instant)</option>
              <option value="3" ${String(curAutomixDuration) === '3' ? 'selected' : ''}>3s (Fast)</option>
              <option value="5" ${String(curAutomixDuration) === '5' ? 'selected' : ''}>5s (Quick Blend)</option>
              <option value="6" ${String(curAutomixDuration) === '6' ? 'selected' : ''}>6s (Apple Music)</option>
              <option value="8" ${String(curAutomixDuration) === '8' ? 'selected' : ''}>8s (Standard)</option>
              <option value="10" ${String(curAutomixDuration) === '10' ? 'selected' : ''}>10s (Extended)</option>
              <option value="12" ${String(curAutomixDuration) === '12' ? 'selected' : ''}>12s (Deep Mix)</option>
              <option value="15" ${String(curAutomixDuration) === '15' ? 'selected' : ''}>15s (Max)</option>
              <option value="custom" ${curAutomixDuration !== 'auto' && ![1,3,5,6,8,10,12,15].includes(Number(curAutomixDuration)) ? 'selected' : ''}>Custom</option>
            </select>
            <input type="range" id="automixDurInput" class="automix-duration-slider" min="1" max="15" step="1" value="${curAutomixDuration === 'auto' ? 6 : (Number(curAutomixDuration) || 6)}">
            <span id="automixDurVal" style="font-weight:700;color:var(--accent);min-width:38px;font-size:12px;">${curAutomixDuration === 'auto' ? 'Auto' : curAutomixDuration + 's'}</span>
          </div>
          <div class="automix-desc" id="automixDesc">
            ${!curAutomix ? 'Standard continuous playback with no track overlap or fading.' : (curAutomixDuration === 'auto' ? 'Dynamic Apple Music mix: intelligently analyzes track tempos, trims outro silence, and blends with asymmetric DJ curves (4s-8.5s).' : `Apple Music DJ transition: blends tracks using asymmetric DJ loudness curves over ${curAutomixDuration}s with zero dead-air.`)}
          </div>
        </div>
      </div>
    </div>
  `;
}

function bindStudioConsole(rootEl, opts = {}) {
  const isPage = !!opts.isPage;
  let dj = getLiveDjStudio();
  if (!dj) {
    try { ensureDspGraph(); dj = getLiveDjStudio(); } catch {}
  }
  let curTab = opts.initialTab || settings().mstudioTab || settings().eqModalTab || 'dj';
  const radarCanvas = $('#djRadarCanvas', rootEl);
  const azimuthBadge = $('#djAzimuthText', rootEl);
  if (dj && radarCanvas && curTab === 'dj') {
    dj.attachRadarCanvas(radarCanvas);
    dj.onAngleChange = (_angle, text) => {
      if (azimuthBadge) azimuthBadge.textContent = text;
    };
  }
  if (curTab === 'automix' || isPage) {
    drawAutoMixCanvasPreview(0);
  }

  const vuL = $('#djVuL', rootEl);
  const vuR = $('#djVuR', rootEl);
  function runVuLoop() {
    const active = isPage ? S.view === 'automix' : ($('#eqModal') && !$('#eqModal').classList.contains('hidden'));
    if (!active) return;
    if (dj && vuL && vuR) {
      const levels = dj.getVuLevels();
      vuL.style.width = Math.round(levels.l * 100) + '%';
      vuR.style.width = Math.round(levels.r * 100) + '%';
    }
    const rafId = requestAnimationFrame(runVuLoop);
    if (isPage) S.mstudioVuRaf = rafId;
    else modalVuRaf = rafId;
  }
  if (isPage) {
    if (S.mstudioVuRaf) cancelAnimationFrame(S.mstudioVuRaf);
    S.mstudioVuRaf = requestAnimationFrame(runVuLoop);
  } else {
    if (modalVuRaf) cancelAnimationFrame(modalVuRaf);
    modalVuRaf = requestAnimationFrame(runVuLoop);
  }

  rootEl.querySelectorAll('.dj-tab-item').forEach(tabBtn => {
    tabBtn.addEventListener('click', () => {
      const tabId = tabBtn.dataset.tab;
      curTab = tabId;
      S.mstudioTab = tabId;
      settings().mstudioTab = tabId;
      settings().eqModalTab = tabId;
      mutate({ type: 'settings.set', patch: { mstudioTab: tabId, eqModalTab: tabId } });
      rootEl.querySelectorAll('.dj-tab-item').forEach(b => b.classList.toggle('active', b === tabBtn));
      rootEl.querySelectorAll('.dj-tab-page').forEach(p => p.classList.remove('active'));
      if (tabId === 'dj') {
        $('#tabDjPage', rootEl)?.classList.add('active');
        if (dj && radarCanvas) {
          dj.attachRadarCanvas(radarCanvas);
          dj.onAngleChange = (_angle, text) => { if (azimuthBadge) azimuthBadge.textContent = text; };
        }
      } else if (tabId === 'eq') {
        $('#tabEqPage', rootEl)?.classList.add('active');
        if (dj) dj.detachRadarCanvas();
      } else if (tabId === 'automix') {
        $('#tabAutomixPage', rootEl)?.classList.add('active');
        if (dj) dj.detachRadarCanvas();
        drawAutoMixCanvasPreview(0);
      }
      if (typeof opts.onTabChange === 'function') opts.onTabChange(tabId);
    });
  });

  rootEl.querySelectorAll('.dj-orbit-btn').forEach(btn => {
    btn.addEventListener('click', () => {
      const mode = btn.dataset['8dMode'];
      rootEl.querySelectorAll('.dj-orbit-btn').forEach(b => b.classList.toggle('active', b === btn));
      if (dj) dj.set8DMode(mode);
      settings().dj8DMode = mode;
      mutate({ type: 'settings.set', patch: { dj8DMode: mode } });
      updateEqBadge();
    });
  });
  const intInput = $('#dj8DIntInput', rootEl);
  const intVal = $('#dj8DIntVal', rootEl);
  if (intInput && intVal) {
    intInput.addEventListener('input', (e) => {
      const val = parseFloat(e.target.value);
      intVal.textContent = Math.round(val * 100) + '%';
      if (dj) dj.set8DIntensity(val);
      settings().dj8DIntensity = val;
      mutate({ type: 'settings.set', patch: { dj8DIntensity: val } });
    });
  }

  const bassBoostInput = $('#djBassBoostInput', rootEl);
  const bassBoostVal = $('#djBassBoostVal', rootEl);
  rootEl.querySelectorAll('.dj-bass-pills .dj-pill').forEach(pill => {
    pill.addEventListener('click', () => {
      const b = parseFloat(pill.dataset.bass);
      rootEl.querySelectorAll('.dj-bass-pills .dj-pill').forEach(p => p.classList.toggle('active', p === pill));
      if (bassBoostInput) bassBoostInput.value = b;
      if (bassBoostVal) bassBoostVal.textContent = Math.round(b * 100) + '%';
      if (dj) dj.setBassBoost(b);
      settings().djBassBoost = b;
      mutate({ type: 'settings.set', patch: { djBassBoost: b } });
      updateEqBadge();
    });
  });
  if (bassBoostInput && bassBoostVal) {
    bassBoostInput.addEventListener('input', (e) => {
      const b = parseFloat(e.target.value);
      bassBoostVal.textContent = Math.round(b * 100) + '%';
      rootEl.querySelectorAll('.dj-bass-pills .dj-pill').forEach(p => {
        p.classList.toggle('active', Math.abs(parseFloat(p.dataset.bass) - b) < 0.04);
      });
      if (dj) dj.setBassBoost(b);
      settings().djBassBoost = b;
      mutate({ type: 'settings.set', patch: { djBassBoost: b } });
      updateEqBadge();
    });
  }

  const stInput = $('#djStereoInput', rootEl);
  const stVal = $('#djStereoVal', rootEl);
  rootEl.querySelectorAll('.dj-stereo-pills .dj-pill').forEach(pill => {
    pill.addEventListener('click', () => {
      const w = parseFloat(pill.dataset.width);
      rootEl.querySelectorAll('.dj-stereo-pills .dj-pill').forEach(p => p.classList.toggle('active', p === pill));
      if (stInput) stInput.value = w;
      if (stVal) stVal.textContent = Math.round(w * 100) + '%';
      if (dj) dj.applyStereoWidth(w);
      settings().djStereoWidth = w;
      mutate({ type: 'settings.set', patch: { djStereoWidth: w } });
    });
  });
  if (stInput && stVal) {
    stInput.addEventListener('input', (e) => {
      const w = parseFloat(e.target.value);
      stVal.textContent = Math.round(w * 100) + '%';
      rootEl.querySelectorAll('.dj-stereo-pills .dj-pill').forEach(p => {
        p.classList.toggle('active', Math.abs(parseFloat(p.dataset.width) - w) < 0.05);
      });
      if (dj) dj.applyStereoWidth(w);
      settings().djStereoWidth = w;
      mutate({ type: 'settings.set', patch: { djStereoWidth: w } });
    });
  }

  const fltInput = $('#djFilterInput', rootEl);
  const fltVal = $('#djFilterVal', rootEl);
  const fltReset = $('#djFilterReset', rootEl);
  const updateFltText = (v) => {
    if (!fltVal) return;
    fltVal.textContent = Math.abs(v) < 0.03 ? 'Center (Flat)' : (v < 0 ? 'Low-Pass ' + Math.round(v * 100) + '%' : 'High-Pass +' + Math.round(v * 100) + '%');
  };
  if (fltInput) {
    fltInput.addEventListener('input', (e) => {
      const v = parseFloat(e.target.value);
      updateFltText(v);
      if (dj) dj.applyDjFilter(v);
      settings().djFilter = v;
      mutate({ type: 'settings.set', patch: { djFilter: v } });
    });
  }
  if (fltReset && fltInput) {
    fltReset.addEventListener('click', () => {
      fltInput.value = 0;
      updateFltText(0);
      if (dj) dj.applyDjFilter(0);
      settings().djFilter = 0;
      mutate({ type: 'settings.set', patch: { djFilter: 0 } });
    });
  }

  const punchBtn = $('#djBassPunchBtn', rootEl);
  if (punchBtn) {
    punchBtn.addEventListener('click', () => {
      const next = !settings().djBassPunch;
      punchBtn.classList.toggle('active', next);
      punchBtn.querySelector('.dj-punch-led')?.classList.toggle('on', next);
      if (dj) dj.setBassPunch(next);
      settings().djBassPunch = next;
      mutate({ type: 'settings.set', patch: { djBassPunch: next } });
      updateEqBadge();
    });
  }

  const revVal = $('#djReverbVal', rootEl);
  const revLvlInput = $('#djReverbLvlInput', rootEl);
  const revLvlVal = $('#djReverbLvlVal', rootEl);
  rootEl.querySelectorAll('.dj-reverb-pills .dj-pill').forEach(pill => {
    pill.addEventListener('click', () => {
      const preset = pill.dataset.reverb;
      rootEl.querySelectorAll('.dj-reverb-pills .dj-pill').forEach(p => p.classList.toggle('active', p === pill));
      if (revVal) revVal.textContent = preset === 'off' ? 'Dry' : preset.toUpperCase();
      const lvl = settings().djReverbLevel != null ? settings().djReverbLevel : 0.25;
      if (dj) dj.applyReverb(preset, lvl);
      settings().djReverbPreset = preset;
      mutate({ type: 'settings.set', patch: { djReverbPreset: preset } });
    });
  });
  if (revLvlInput && revLvlVal) {
    revLvlInput.addEventListener('input', (e) => {
      const lvl = parseFloat(e.target.value);
      revLvlVal.textContent = Math.round(lvl * 100) + '%';
      const preset = settings().djReverbPreset || 'off';
      if (dj) dj.applyReverb(preset, lvl);
      settings().djReverbLevel = lvl;
      mutate({ type: 'settings.set', patch: { djReverbLevel: lvl } });
    });
  }

  rootEl.querySelectorAll('.eq-slider').forEach(sl => {
    sl.addEventListener('input', (e) => {
      const idx = parseInt(e.target.dataset.band, 10);
      const val = parseInt(e.target.value, 10);
      const gainLabel = $(`#eq-gain-${idx}`, rootEl);
      if (gainLabel) gainLabel.textContent = `${val > 0 ? '+' : ''}${val} dB`;
      const gains = [...(settings().eq || [0,0,0,0,0,0,0,0,0,0])];
      gains[idx] = val;
      settings().eq = gains;
      settings().eqPreset = 'custom';
      rootEl.querySelectorAll('.eq-preset-btn').forEach(b => b.classList.remove('active'));
      applyEqGains(gains);
      mutate({ type: 'settings.set', patch: { eq: gains, eqPreset: 'custom' } });
    });
  });

  rootEl.querySelectorAll('.eq-preset-btn').forEach(btn => {
    btn.addEventListener('click', () => {
      const pId = btn.dataset.eqPreset;
      const preset = EQ_PRESETS[pId];
      if (!preset) return;
      rootEl.querySelectorAll('.eq-preset-btn').forEach(b => b.classList.toggle('active', b === btn));
      const gains = [...preset.gains];
      settings().eq = gains;
      settings().eqPreset = pId;
      rootEl.querySelectorAll('.eq-slider').forEach((sl, i) => {
        sl.value = gains[i];
        const gainLabel = $(`#eq-gain-${i}`, rootEl);
        if (gainLabel) gainLabel.textContent = `${gains[i] > 0 ? '+' : ''}${gains[i]} dB`;
      });
      applyEqGains(gains);
      mutate({ type: 'settings.set', patch: { eq: gains, eqPreset: pId } });
    });
  });

  const spdInput = $('#eqSpeedInput', rootEl);
  const spdVal = $('#eqSpeedVal', rootEl);
  if (spdInput && spdVal) {
    spdInput.addEventListener('input', (e) => {
      const val = parseFloat(e.target.value);
      spdVal.textContent = val.toFixed(2) + 'x';
      settings().speed = val;
      applySpeedAndPitch();
      mutate({ type: 'settings.set', patch: { speed: val } });
    });
  }
  const spdReset = $('#eqSpeedReset', rootEl);
  if (spdReset && spdInput && spdVal) {
    spdReset.addEventListener('click', () => {
      spdInput.value = 1.0;
      spdVal.textContent = '1.00x';
      settings().speed = 1.0;
      applySpeedAndPitch();
      mutate({ type: 'settings.set', patch: { speed: 1.0 } });
    });
  }
  const pLock = $('#eqPitchLock', rootEl);
  if (pLock) {
    pLock.addEventListener('change', (e) => {
      settings().pitchLock = !!e.target.checked;
      applySpeedAndPitch();
      mutate({ type: 'settings.set', patch: { pitchLock: settings().pitchLock } });
    });
  }

  const durWrap = $('#automixDurWrap', rootEl);
  const durPreset = $('#modalAutomixPreset', rootEl);
  const durInput = $('#automixDurInput', rootEl);
  const durVal = $('#automixDurVal', rootEl);
  const descEl = $('#automixDesc', rootEl);
  const styleWrap = $('#automixStyleWrap', rootEl);

  function updateAutomixDesc() {
    if (!descEl) return;
    if (!settings().automix) {
      descEl.textContent = 'Standard continuous playback with no track overlap or fading.';
      return;
    }
    const dur = settings().automixDuration;
    if (!dur || dur === 'auto') {
      descEl.textContent = 'Dynamic Apple Music mix: intelligently analyzes track tempos, trims outro silence, and blends with asymmetric DJ curves (4s-8.5s).';
    } else {
      descEl.textContent = `Apple Music DJ transition: blends tracks using asymmetric DJ loudness curves over ${dur}s with zero dead-air.`;
    }
  }

  rootEl.querySelectorAll('.automix-mode-btn').forEach(btn => {
    btn.addEventListener('click', () => {
      const mode = btn.dataset.automixMode;
      rootEl.querySelectorAll('.automix-mode-btn').forEach(b => b.classList.toggle('active', b === btn));
      if (mode === 'off') {
        settings().automix = false;
        durWrap?.classList.add('hidden');
        styleWrap?.classList.add('hidden');
        updateAutomixDesc();
        mutate({ type: 'settings.set', patch: { automix: false } });
      } else {
        settings().automix = true;
        settings().automixMode = mode;
        durWrap?.classList.remove('hidden');
        styleWrap?.classList.remove('hidden');
        updateAutomixDesc();
        mutate({ type: 'settings.set', patch: { automix: true, automixMode: mode } });
      }
      updateShuffleRepeatBtns();
    });
  });

  rootEl.querySelectorAll('[data-automix-style]').forEach(btn => {
    btn.addEventListener('click', () => {
      const st = btn.dataset.automixStyle;
      rootEl.querySelectorAll('[data-automix-style]').forEach(b => b.classList.toggle('active', b === btn));
      settings().automixStyle = st;
      mutate({ type: 'settings.set', patch: { automixStyle: st } });
    });
  });

  if (durPreset) {
    durPreset.addEventListener('change', (e) => {
      const val = e.target.value;
      if (val === 'auto') {
        settings().automixDuration = 'auto';
        if (durVal) durVal.textContent = 'Auto';
        if (durInput) durInput.value = 6;
      } else if (val !== 'custom') {
        const secs = Math.max(1, Math.min(15, parseInt(val, 10) || 6));
        settings().automixDuration = secs;
        settings().crossfadeDuration = secs;
        if (durVal) durVal.textContent = secs + 's';
        if (durInput) durInput.value = secs;
      }
      updateAutomixDesc();
      mutate({ type: 'settings.set', patch: { automixDuration: settings().automixDuration, crossfadeDuration: settings().crossfadeDuration } });
      updateShuffleRepeatBtns();
    });
  }
  if (durInput && durVal) {
    durInput.addEventListener('input', (e) => {
      const secs = Math.round(parseFloat(e.target.value));
      durVal.textContent = secs + 's';
      settings().automixDuration = secs;
      settings().crossfadeDuration = secs;
      if (durPreset) durPreset.value = [1, 3, 5, 6, 8, 10, 12, 15].includes(secs) ? String(secs) : 'custom';
      updateAutomixDesc();
      mutate({ type: 'settings.set', patch: { automixDuration: secs, crossfadeDuration: secs } });
      updateShuffleRepeatBtns();
    });
  }

  return {
    resetActiveTab() {
      if (curTab === 'dj') {
        if (dj) {
          dj.set8DMode('off');
          dj.set8DIntensity(1.0);
          dj.applyStereoWidth(1.0);
          dj.applyDjFilter(0);
          dj.setBassPunch(false);
          dj.setBassBoost(0.0);
          dj.applyReverb('off', 0.25);
        }
        settings().dj8DMode = 'off';
        settings().dj8DIntensity = 1.0;
        settings().djStereoWidth = 1.0;
        settings().djFilter = 0;
        settings().djBassPunch = false;
        settings().djBassBoost = 0.0;
        settings().djReverbPreset = 'off';
        settings().djReverbLevel = 0.25;
        mutate({ type: 'settings.set', patch: { dj8DMode: 'off', dj8DIntensity: 1.0, djStereoWidth: 1.0, djFilter: 0, djBassPunch: false, djBassBoost: 0.0, djReverbPreset: 'off', djReverbLevel: 0.25 } });
        if (isPage) renderAutoMixTabView();
        else openEqModal();
      } else if (curTab === 'eq') {
        rootEl.querySelector('[data-eq-preset="flat"]')?.click();
      } else if (curTab === 'automix') {
        rootEl.querySelector('[data-automix-mode="smart"]')?.click();
      }
      updateEqBadge();
    }
  };
}

function openEqModal() {
  const modalEl = $('#eqModal');
  if (!modalEl) return;
  const curTab = settings().eqModalTab || settings().mstudioTab || 'dj';
  modalEl.innerHTML = `
    <div class="eq-box dj-studio-box">
      <div class="eq-header">
        <h3>${icon('dj')} Mstudio &amp; Sound Engine</h3>
        <div style="display:flex;align-items:center;gap:8px;">
          <button id="eqOpenMstudioBtn" class="ghostbtn" style="padding:5px 12px;font-size:12px;">Open Mstudio</button>
          <button class="iconbtn" data-action="eq-close">${icon('close')}</button>
        </div>
      </div>
      ${buildStudioConsoleHtml(curTab, { isPage: false })}
      <div class="eq-footer">
        <button id="eqResetBtn" class="ghostbtn" style="padding:6px 14px;border-radius:999px;">Reset Active Tab</button>
        <button class="primary" data-action="eq-close" style="padding:8px 20px;border-radius:999px;background:var(--accent);color:var(--accent-contrast);font-weight:700;">Done</button>
      </div>
    </div>
  `;
  modalEl.classList.remove('hidden');
  const controller = bindStudioConsole(modalEl, { isPage: false, initialTab: curTab });
  $('#eqOpenMstudioBtn', modalEl)?.addEventListener('click', () => {
    modalEl.classList.add('hidden');
    if (modalVuRaf) { cancelAnimationFrame(modalVuRaf); modalVuRaf = 0; }
    go('automix');
  });
  $('#eqResetBtn', modalEl)?.addEventListener('click', () => controller.resetActiveTab());
  modalEl.onclick = (e) => {
    if (e.target === modalEl || e.target.closest('[data-action="eq-close"]')) {
      modalEl.classList.add('hidden');
      const dj = getLiveDjStudio();
      if (dj && S.view !== 'automix') dj.detachRadarCanvas();
      if (modalVuRaf) { cancelAnimationFrame(modalVuRaf); modalVuRaf = 0; }
      updateEqBadge();
    }
  };
}

function openImportModal() {
  const modalEl = $('#importModal');
  if (!modalEl) return;
  modalEl.innerHTML = `
    <div class="import-box">
      <div class="eq-header">
        <h3>${icon('import')} Import Playlist</h3>
        <button class="iconbtn" data-action="import-close">${icon('close')}</button>
      </div>
      <div class="import-tabs">
        <button class="import-tab active" data-tab="url">YouTube / Spotify URL</button>
        <button class="import-tab" data-tab="csv">CSV / Text List</button>
      </div>
      <div id="importUrlTab" class="import-tab-content">
        <p style="margin:0;font-size:13px;color:var(--muted)">Paste any public YouTube Music, YouTube, or Spotify playlist link to extract and match its tracks.</p>
        <input type="text" id="importUrlInput" placeholder="https://www.youtube.com/playlist?list=... or Spotify link" spellcheck="false">
        <div id="importUrlStatus" class="import-status"></div>
        <div class="modal-btns">
          <button data-action="import-close">Cancel</button>
          <button id="importUrlSubmit" class="primary" style="background:var(--accent);color:#fff;font-weight:600">Resolve & Import</button>
        </div>
      </div>
      <div id="importCsvTab" class="import-tab-content hidden">
        <p style="margin:0;font-size:13px;color:var(--muted)">Paste CSV tracks (Title, Artist) or track names one per line.</p>
        <input type="text" id="importCsvName" placeholder="Playlist Name (e.g. My Imported Mix)" spellcheck="false">
        <textarea id="importCsvInput" placeholder="Blinding Lights, The Weeknd&#10;Starboy, The Weeknd&#10;As It Was, Harry Styles"></textarea>
        <div id="importCsvStatus" class="import-status"></div>
        <div class="modal-btns">
          <button data-action="import-close">Cancel</button>
          <button id="importCsvSubmit" class="primary" style="background:var(--accent);color:#fff;font-weight:600">Match & Create Playlist</button>
        </div>
      </div>
    </div>
  `;
  modalEl.classList.remove('hidden');

  modalEl.querySelectorAll('.import-tab').forEach(tab => {
    tab.addEventListener('click', () => {
      modalEl.querySelectorAll('.import-tab').forEach(t => t.classList.toggle('active', t === tab));
      const isUrl = tab.dataset.tab === 'url';
      $('#importUrlTab', modalEl).classList.toggle('hidden', !isUrl);
      $('#importCsvTab', modalEl).classList.toggle('hidden', isUrl);
    });
  });

  const urlSubmit = $('#importUrlSubmit', modalEl);
  if (urlSubmit) {
    urlSubmit.addEventListener('click', async () => {
      const url = $('#importUrlInput', modalEl).value.trim();
      if (!url) { toast('Please enter a URL'); return; }
      const statusEl = $('#importUrlStatus', modalEl);
      statusEl.textContent = 'Resolving playlist via yt-dlp…';
      urlSubmit.disabled = true;
      try {
        const res = await call('import:url', { url });
        if (!res || !res.tracks || !res.tracks.length) {
          statusEl.textContent = 'No tracks found in URL.';
          urlSubmit.disabled = false;
          return;
        }
        statusEl.textContent = `Found "${res.title}" with ${res.tracks.length} tracks. Creating playlist…`;
        const st = await mutate({ type: 'playlist.create', name: res.title || 'Imported Playlist' });
        const newPl = st.playlists[0];
        let added = 0;
        for (const t of res.tracks) {
          if (t && t.id) {
            await mutate({ type: 'playlist.add', id: newPl.id, track: t });
            added++;
          }
        }
        statusEl.textContent = `Successfully imported ${added} tracks into "${newPl.name}"!`;
        renderSidebarPlaylists();
        setTimeout(() => {
          modalEl.classList.add('hidden');
          go('localpl', { id: newPl.id });
          toast(`Imported ${added} tracks`);
        }, 800);
      } catch (err) {
        statusEl.textContent = `Import failed: ${err.message}`;
        urlSubmit.disabled = false;
      }
    });
  }

  const csvSubmit = $('#importCsvSubmit', modalEl);
  if (csvSubmit) {
    csvSubmit.addEventListener('click', async () => {
      const text = $('#importCsvInput', modalEl).value.trim();
      const name = $('#importCsvName', modalEl).value.trim() || 'Imported CSV';
      if (!text) { toast('Please enter track lines'); return; }
      const statusEl = $('#importCsvStatus', modalEl);
      statusEl.textContent = 'Parsing and matching tracks…';
      csvSubmit.disabled = true;
      try {
        const parsed = await call('import:csv', { text });
        if (!parsed.length) {
          statusEl.textContent = 'No valid rows found in text.';
          csvSubmit.disabled = false;
          return;
        }
        statusEl.textContent = `Matching ${parsed.length} items with YouTube Music…`;
        const matched = await call('import:match', { rows: parsed });
        if (!matched.length) {
          statusEl.textContent = 'No matching tracks found.';
          csvSubmit.disabled = false;
          return;
        }
        const st = await mutate({ type: 'playlist.create', name });
        const newPl = st.playlists[0];
        for (const t of matched) {
          await mutate({ type: 'playlist.add', id: newPl.id, track: t });
        }
        statusEl.textContent = `Added ${matched.length} matched tracks into "${newPl.name}"!`;
        renderSidebarPlaylists();
        setTimeout(() => {
          modalEl.classList.add('hidden');
          go('localpl', { id: newPl.id });
          toast(`Imported ${matched.length} tracks`);
        }, 800);
      } catch (err) {
        statusEl.textContent = `Import failed: ${err.message}`;
        csvSubmit.disabled = false;
      }
    });
  }

  modalEl.onclick = (e) => {
    if (e.target === modalEl || e.target.closest('[data-action="import-close"]')) {
      modalEl.classList.add('hidden');
    }
  };
}

// ---------- User Accounts & Cloud Sync ----------
function updateAuthButtonUi() {
  const targets = [
    { btn: $('#tbAuthBtn'), avatar: $('#tbAuthAvatar'), nameEl: $('#tbAuthName'), dot: $('#tbSyncDot') },
    { btn: $('#topbarAuthBtn'), avatar: $('#topbarAuthAvatar'), nameEl: $('#topbarAuthName'), dot: $('#topbarSyncDot') }
  ];
  const st = S.syncStatus || { status: 'idle' };
  const isSignedIn = !!(S.user && (S.user.email || S.user.id));

  for (const { btn, avatar, nameEl, dot } of targets) {
    if (!btn || !avatar || !nameEl) continue;
    if (dot) dot.className = 'topbar-sync-dot ' + (st.status || 'idle');
    btn.classList.toggle('signed-in', isSignedIn);

    if (isSignedIn) {
      const displayName = S.user.name || (S.user.email ? S.user.email.split('@')[0] : 'Account');
      const initial = displayName[0].toUpperCase();
      const avatarUrl = S.user.avatarUrl || '';
      if (avatarUrl) {
        avatar.innerHTML = `<img class="auth-avatar-img" src="${esc(avatarUrl)}" alt="${esc(displayName)}">`;
        const imgEl = avatar.querySelector('img');
        if (imgEl) {
          imgEl.onerror = () => {
            avatar.textContent = initial;
            avatar.classList.add('has-letter');
          };
        }
        avatar.classList.remove('has-letter');
      } else {
        avatar.textContent = initial;
        avatar.classList.add('has-letter');
      }
      nameEl.textContent = displayName;
      const statusLabel = st.status === 'synced' ? 'Synced with cloud' : (st.status === 'syncing' ? 'Syncing...' : (st.status === 'offline' ? 'Offline' : 'Ready'));
      btn.title = `Signed in as ${S.user.email || displayName} (${statusLabel})`;
    } else {
      avatar.innerHTML = icon('user');
      avatar.classList.remove('has-letter');
      nameEl.textContent = 'Sign In';
      btn.title = 'Account & Cloud Sync (Sign In)';
    }
  }
  if (S.view === 'home') updateHomeHeroGreeting();
}

window.openAuthModal = openAuthModal;
async function openAuthModal(defaultTab = 'signin') {
  const m = $('#authModal');
  if (!m) return;

  let activeTab = defaultTab;
  let cfg = { supabaseUrl: '', supabaseAnonKey: '', demoMode: false };
  try {
    cfg = await call('auth:get-config');
  } catch {}

  function renderModalContent() {
    const isLogged = !!(S.user && S.user.email);
    const st = S.syncStatus || { status: 'idle' };
    const lastSyncStr = st.lastSyncedAt
      ? new Date(st.lastSyncedAt).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })
      : 'Never';

    if (isLogged) {
      const initial = (S.user.name || S.user.email)[0].toUpperCase();
      const favCount = (S.store && S.store.favorites && S.store.favorites.length) || 0;
      const plCount = (S.store && S.store.playlists && S.store.playlists.length) || 0;
      const totalPlays = (S.store && S.store.playStats && S.store.playStats.totalPlays) || 0;
      let loggedSubtab = activeTab === 'signin' ? 'overview' : activeTab;
      if (!['overview', 'profile', 'security', 'data', 'danger'].includes(loggedSubtab)) {
        loggedSubtab = 'overview';
      }

      m.innerHTML = `
        <div class="auth-box">
          <div class="auth-header">
            <div class="auth-title-group">
              <span class="auth-badge">${icon('cloudCheck')} CLOUD ACCOUNT ACTIVE</span>
              <h2 class="auth-title">Account Management</h2>
              <p class="auth-sub">Manage your profile, cloud library sync, security, and storage.</p>
            </div>
            <button class="iconbtn" data-action="auth-close" title="Close">${icon('close')}</button>
          </div>

          <div class="auth-subtabs">
            <button class="auth-subtab ${loggedSubtab === 'overview' ? 'active' : ''}" data-subtab="overview">${icon('cloud')} Overview</button>
            <button class="auth-subtab ${loggedSubtab === 'profile' ? 'active' : ''}" data-subtab="profile">${icon('user')} Profile</button>
            <button class="auth-subtab ${loggedSubtab === 'security' ? 'active' : ''}" data-subtab="security">${icon('lock')} Security</button>
            <button class="auth-subtab ${loggedSubtab === 'data' ? 'active' : ''}" data-subtab="data">${icon('sync')} Cloud Data</button>
            <button class="auth-subtab ${loggedSubtab === 'danger' ? 'active' : ''}" data-subtab="danger" style="color:${loggedSubtab === 'danger' ? '#fff' : '#fca5a5'}">${icon('shield')} Danger</button>
          </div>

          <div id="authAlertArea"></div>

          ${loggedSubtab === 'overview' ? `
            <div class="auth-profile-card">
              <div class="auth-large-avatar">${esc(initial)}</div>
              <div class="auth-profile-meta">
                <span class="auth-profile-name">${esc(S.user.name || 'User')}</span>
                <span class="auth-profile-email">${esc(S.user.email)}</span>
              </div>
            </div>

            <div class="auth-sync-status-row">
              <div>
                <div style="font-size:11px;color:var(--muted);text-transform:uppercase;font-weight:700;letter-spacing:0.04em">Cloud Status</div>
                <div class="auth-sync-pill ${st.status}">
                  <span class="topbar-sync-dot ${st.status}" style="display:inline-block"></span>
                  <span>${st.status === 'synced' ? 'Synchronized' : (st.status === 'syncing' ? 'Syncing now…' : (st.status === 'offline' ? 'Offline (Local Safe)' : 'Sync Error'))}</span>
                </div>
              </div>
              <div style="text-align:right">
                <div style="font-size:11px;color:var(--muted);text-transform:uppercase;font-weight:700;letter-spacing:0.04em">Last Synced</div>
                <div style="font-size:12px;font-weight:600">${lastSyncStr}</div>
              </div>
            </div>

            <div style="display:grid;grid-template-columns:1fr 1fr 1fr;gap:8px;font-size:11.5px;background:rgba(255,255,255,0.03);padding:10px 12px;border-radius:10px;border:1px solid rgba(255,255,255,0.06);text-align:center;">
              <div><div style="color:var(--muted)">Playlists</div><strong style="font-size:14px">${plCount}</strong></div>
              <div><div style="color:var(--muted)">Liked Songs</div><strong style="font-size:14px">${favCount}</strong></div>
              <div><div style="color:var(--muted)">Plays</div><strong style="font-size:14px">${totalPlays}</strong></div>
            </div>

            ${st.error ? `<div class="auth-error">${esc(st.error)}</div>` : ''}

            <div class="auth-btn-row">
              <button id="authSyncNowBtn" class="auth-btn-primary" style="flex:1">${icon('sync')} Sync Now</button>
              <button id="authSignOutBtn" class="auth-btn-secondary" style="flex:1">${icon('logOut')} Sign Out</button>
            </div>
          ` : ''}

          ${loggedSubtab === 'profile' ? `
            <form id="authEditProfileForm" class="auth-form">
              <div class="auth-field">
                <label for="authEditName">Display Name</label>
                <input id="authEditName" class="auth-input" type="text" value="${esc(S.user.name || '')}" required>
              </div>
              <div class="auth-field">
                <label>Email Address</label>
                <input class="auth-input" type="text" value="${esc(S.user.email)}" disabled style="opacity:0.6;cursor:not-allowed">
              </div>
              <div class="auth-field">
                <label>Account ID</label>
                <input class="auth-input" type="text" value="${esc(S.user.id || 'N/A')}" disabled style="opacity:0.6;font-size:11.5px;cursor:not-allowed">
              </div>
              <button id="authSaveProfileBtn" type="submit" class="auth-btn-primary">${icon('check')} Save Changes</button>
            </form>
          ` : ''}

          ${loggedSubtab === 'security' ? `
            <form id="authChangePassForm" class="auth-form">
              <p style="font-size:12px;color:var(--muted);margin:0">Update your account password securely.</p>
              <div class="auth-field">
                <label for="authNewPass">New Password (min 6 characters)</label>
                <input id="authNewPass" class="auth-input" type="password" placeholder="••••••••" required minlength="6" autocomplete="new-password">
              </div>
              <div class="auth-field">
                <label for="authConfirmPass">Confirm New Password</label>
                <input id="authConfirmPass" class="auth-input" type="password" placeholder="••••••••" required minlength="6" autocomplete="new-password">
              </div>
              <button id="authChangePassBtn" type="submit" class="auth-btn-primary">${icon('lock')} Update Password</button>
            </form>
          ` : ''}

          ${loggedSubtab === 'data' ? `
            <div style="display:flex;flex-direction:column;gap:10px">
              <p style="font-size:12px;color:var(--muted);margin:0">Manage manual cloud sync overrides between this device and your Supabase cloud library.</p>
              
              <div class="auth-action-card">
                <div class="auth-action-info">
                  <span class="auth-action-title">Upload Local to Cloud</span>
                  <span class="auth-action-desc">Force overwrite the cloud library with this computer's current playlists and likes.</span>
                </div>
                <button id="authForcePushBtn" class="auth-card-btn">${icon('cloud')} Upload</button>
              </div>

              <div class="auth-action-card">
                <div class="auth-action-info">
                  <span class="auth-action-title">Download Cloud to Local</span>
                  <span class="auth-action-desc">Replace this computer's local library with the cloud snapshot.</span>
                </div>
                <button id="authForcePullBtn" class="auth-card-btn">${icon('download')} Download</button>
              </div>

              <div class="auth-action-card">
                <div class="auth-action-info">
                  <span class="auth-action-title">Clear Cloud Library</span>
                  <span class="auth-action-desc">Delete cloud-stored library data while keeping local playback safe.</span>
                </div>
                <button id="authClearCloudBtn" class="auth-card-btn danger">${icon('trash')} Clear</button>
              </div>
            </div>
          ` : ''}

          ${loggedSubtab === 'danger' ? `
            <div style="display:flex;flex-direction:column;gap:10px">
              <div class="auth-action-card">
                <div class="auth-action-info">
                  <span class="auth-action-title">Sign Out on this PC</span>
                  <span class="auth-action-desc">Switch back to local guest mode. Local playlists and downloaded files remain safe.</span>
                </div>
                <button id="authDangerSignOutBtn" class="auth-card-btn">${icon('logOut')} Sign Out</button>
              </div>

              <div class="auth-action-card" style="border-color:rgba(239,68,68,0.25)">
                <div class="auth-action-info">
                  <span class="auth-action-title" style="color:#fca5a5">Delete Account</span>
                  <span class="auth-action-desc">Permanently remove your account and delete your cloud library data.</span>
                </div>
                <button id="authDangerDeleteAccountBtn" class="auth-card-btn danger">${icon('trash')} Delete Account</button>
              </div>
            </div>
          ` : ''}
        </div>
      `;

      // Subtab switching
      m.querySelectorAll('.auth-subtab').forEach(btn => {
        btn.onclick = () => {
          activeTab = btn.dataset.subtab;
          renderModalContent();
        };
      });

      // Actions: Overview
      $('#authSyncNowBtn', m)?.addEventListener('click', async (e) => {
        const btn = e.currentTarget;
        btn.disabled = true;
        btn.textContent = 'Syncing…';
        try {
          await call('auth:sync-now');
          toast('Cloud sync complete');
        } catch (err) {
          toast('Sync error: ' + err.message);
        } finally {
          btn.disabled = false;
          renderModalContent();
        }
      });

      const handleSignOut = async () => {
        const ok = await modal({
          title: 'Sign Out?',
          message: 'Your local playlists and songs will remain safe on this computer in guest mode.',
          confirmText: 'Sign Out',
          danger: true
        });
        if (ok) {
          await call('auth:signout');
          m.classList.add('hidden');
          toast('Signed out. Local library preserved.');
        }
      };

      $('#authSignOutBtn', m)?.addEventListener('click', handleSignOut);
      $('#authDangerSignOutBtn', m)?.addEventListener('click', handleSignOut);

      // Actions: Edit Profile
      $('#authEditProfileForm', m)?.addEventListener('submit', async (e) => {
        e.preventDefault();
        const newName = $('#authEditName', m).value.trim();
        const btn = $('#authSaveProfileBtn', m);
        const alert = $('#authAlertArea', m);
        btn.disabled = true;
        btn.textContent = 'Saving…';
        alert.innerHTML = '';

        try {
          const res = await call('auth:update-profile', { name: newName });
          if (res && res.user) {
            S.user = res.user.user;
            updateAuthButtonUi();
            alert.innerHTML = `<div class="auth-success">Profile updated successfully!</div>`;
          }
        } catch (err) {
          alert.innerHTML = `<div class="auth-error">${esc(err.message)}</div>`;
        } finally {
          btn.disabled = false;
          btn.innerHTML = `${icon('check')} Save Changes`;
        }
      });

      // Actions: Security Password Change
      $('#authChangePassForm', m)?.addEventListener('submit', async (e) => {
        e.preventDefault();
        const newPass = $('#authNewPass', m).value;
        const confirmPass = $('#authConfirmPass', m).value;
        const btn = $('#authChangePassBtn', m);
        const alert = $('#authAlertArea', m);

        if (newPass !== confirmPass) {
          alert.innerHTML = `<div class="auth-error">Passwords do not match.</div>`;
          return;
        }

        btn.disabled = true;
        btn.textContent = 'Updating…';
        alert.innerHTML = '';

        try {
          const res = await call('auth:update-password', { newPassword: newPass });
          alert.innerHTML = `<div class="auth-success">${esc(res.message || 'Password updated successfully!')}</div>`;
          $('#authNewPass', m).value = '';
          $('#authConfirmPass', m).value = '';
        } catch (err) {
          alert.innerHTML = `<div class="auth-error">${esc(err.message)}</div>`;
        } finally {
          btn.disabled = false;
          btn.innerHTML = `${icon('lock')} Update Password`;
        }
      });

      // Actions: Data Sync Controls
      $('#authForcePushBtn', m)?.addEventListener('click', async () => {
        const ok = await modal({
          title: 'Upload to Cloud?',
          message: 'This will overwrite your cloud backup with the current playlists and liked songs on this PC.',
          confirmText: 'Upload',
          danger: false
        });
        if (!ok) return;

        const alert = $('#authAlertArea', m);
        alert.innerHTML = '';
        try {
          const res = await call('auth:force-push');
          alert.innerHTML = `<div class="auth-success">${esc(res.message || 'Local library uploaded to cloud.')}</div>`;
          toast('Cloud backup updated');
        } catch (err) {
          alert.innerHTML = `<div class="auth-error">${esc(err.message)}</div>`;
        }
      });

      $('#authForcePullBtn', m)?.addEventListener('click', async () => {
        const ok = await modal({
          title: 'Download from Cloud?',
          message: 'This will replace the playlists and liked songs on this PC with the cloud snapshot.',
          confirmText: 'Download',
          danger: true
        });
        if (!ok) return;

        const alert = $('#authAlertArea', m);
        alert.innerHTML = '';
        try {
          const res = await call('auth:force-pull');
          alert.innerHTML = `<div class="auth-success">${esc(res.message || 'Cloud library loaded.')}</div>`;
          toast('Local library refreshed from cloud');
        } catch (err) {
          alert.innerHTML = `<div class="auth-error">${esc(err.message)}</div>`;
        }
      });

      $('#authClearCloudBtn', m)?.addEventListener('click', async () => {
        const ok = await modal({
          title: 'Clear Cloud Library?',
          message: 'This will delete all playlists and favorites stored in the cloud. Local files and playlists on this PC will NOT be deleted.',
          confirmText: 'Clear Cloud Data',
          danger: true
        });
        if (!ok) return;

        const alert = $('#authAlertArea', m);
        alert.innerHTML = '';
        try {
          const res = await call('auth:delete-cloud-data');
          alert.innerHTML = `<div class="auth-success">${esc(res.message || 'Cloud library data deleted.')}</div>`;
          toast('Cloud library cleared');
        } catch (err) {
          alert.innerHTML = `<div class="auth-error">${esc(err.message)}</div>`;
        }
      });

      // Actions: Danger Zone Delete Account
      $('#authDangerDeleteAccountBtn', m)?.addEventListener('click', async () => {
        const ok = await modal({
          title: 'Delete Account Permanently?',
          message: 'This will permanently remove your cloud sync account and wipe all cloud library data from Supabase. This action cannot be undone.',
          confirmText: 'Delete Account',
          danger: true
        });
        if (!ok) return;

        try {
          await call('auth:delete-account');
          m.classList.add('hidden');
          toast('Account permanently deleted. Reverted to guest mode.');
        } catch (err) {
          $('#authAlertArea', m).innerHTML = `<div class="auth-error">${esc(err.message)}</div>`;
        }
      });

      return;
    }

    // Unauthenticated: Sign In / Create Account tabs
    m.innerHTML = `
      <div class="auth-box">
        <div class="auth-header">
          <div class="auth-title-group">
            <span class="auth-badge">${icon('cloud')} CROSS-PLATFORM CLOUD SYNC</span>
            <h2 class="auth-title">${activeTab === 'signup' ? 'Create Account' : (activeTab === 'recover' ? 'Reset Password' : 'Sign In')}</h2>
            <p class="auth-sub">Keep your playlists, favorites, and music stats in sync across Windows, Linux, and Android.</p>
          </div>
          <button class="iconbtn" data-action="auth-close" title="Close">${icon('close')}</button>
        </div>

        <div class="auth-tabs">
          <button class="auth-tab ${activeTab === 'signin' ? 'active' : ''}" data-tab="signin">Sign In</button>
          <button class="auth-tab ${activeTab === 'signup' ? 'active' : ''}" data-tab="signup">Create Account</button>
        </div>

        <div id="authAlertArea"></div>

        ${(activeTab === 'signin' || activeTab === 'signup') ? `
          <button id="authGoogleBtn" type="button" class="auth-btn-google">
            <svg viewBox="0 0 24 24" style="width:18px;height:18px">
              <path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z"/>
              <path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"/>
              <path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l2.85-2.22.81-.63z"/>
              <path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06l3.66 2.84c.87-2.6 3.3-4.52 6.16-4.52z"/>
            </svg>
            <span>Continue with Google</span>
          </button>
          <div class="auth-divider"><span>or with email</span></div>
        ` : ''}

        ${activeTab === 'signin' ? `
          <form id="authSignInForm" class="auth-form">
            <div class="auth-field">
              <label for="authInEmail">Email Address</label>
              <input id="authInEmail" class="auth-input" type="email" placeholder="you@example.com" required autocomplete="email">
            </div>
            <div class="auth-field">
              <label for="authInPass">Password</label>
              <input id="authInPass" class="auth-input" type="password" placeholder="••••••••" required autocomplete="current-password">
            </div>
            <div style="display:flex;justify-content:space-between;align-items:center;font-size:12px;">
              <span style="color:var(--muted)">Offline-first with cloud backup</span>
              <a href="#" id="authForgotLink" style="color:var(--accent);text-decoration:none;font-weight:600">Forgot password?</a>
            </div>
            <button id="authInSubmit" type="submit" class="auth-btn-primary">${icon('logIn')} Sign In & Sync</button>
          </form>
        ` : ''}

        ${activeTab === 'signup' ? `
          <form id="authSignUpForm" class="auth-form">
            <div class="auth-field">
              <label for="authUpName">Display Name</label>
              <input id="authUpName" class="auth-input" type="text" placeholder="Your Name" required>
            </div>
            <div class="auth-field">
              <label for="authUpEmail">Email Address</label>
              <input id="authUpEmail" class="auth-input" type="email" placeholder="you@example.com" required autocomplete="email">
            </div>
            <div class="auth-field">
              <label for="authUpPass">Password (min 6 characters)</label>
              <input id="authUpPass" class="auth-input" type="password" placeholder="••••••••" required minlength="6" autocomplete="new-password">
            </div>
            <button id="authUpSubmit" type="submit" class="auth-btn-primary">${icon('user')} Create Account & Sync</button>
          </form>
        ` : ''}

        ${activeTab === 'recover' ? `
          <form id="authRecoverForm" class="auth-form">
            <div class="auth-field">
              <label for="authRecEmail">Your Email Address</label>
              <input id="authRecEmail" class="auth-input" type="email" placeholder="you@example.com" required autocomplete="email">
            </div>
            <button id="authRecSubmit" type="submit" class="auth-btn-primary">${icon('sync')} Send Reset Instructions</button>
            <button id="authBackToSignIn" type="button" class="auth-btn-secondary" style="margin-top:4px">Back to Sign In</button>
          </form>
        ` : ''}
      </div>
    `;

    // Bind Tab switching
    m.querySelectorAll('.auth-tab').forEach(tabBtn => {
      tabBtn.onclick = () => {
        activeTab = tabBtn.dataset.tab;
        renderModalContent();
      };
    });

    $('#authForgotLink', m)?.addEventListener('click', (e) => {
      e.preventDefault();
      activeTab = 'recover';
      renderModalContent();
    });

    $('#authBackToSignIn', m)?.addEventListener('click', () => {
      activeTab = 'signin';
      renderModalContent();
    });

    // Google Sign-In Handler
    $('#authGoogleBtn', m)?.addEventListener('click', async () => {
      const btn = $('#authGoogleBtn', m);
      const alert = $('#authAlertArea', m);
      btn.disabled = true;
      btn.style.opacity = '0.7';
      alert.innerHTML = '<div style="color:var(--text-muted);font-size:13px;margin:8px 0;text-align:center;">Opening default browser for Google sign-in... Complete authentication in your browser window.</div>';

      try {
        const res = await call('auth:signin-google');
        if (res && res.user && res.user.user) {
          S.user = res.user.user;
          S.syncStatus = res.user.sync;
          updateAuthButtonUi();
          m.classList.add('hidden');
          toast(`Signed in as ${S.user.name || S.user.email}`);
        } else if (res && res.canceled) {
          alert.innerHTML = '';
          btn.disabled = false;
          btn.style.opacity = '1';
        }
      } catch (err) {
        alert.innerHTML = `<div class="auth-error">${esc(err.message)}</div>`;
        btn.disabled = false;
        btn.style.opacity = '1';
      }
    });

    // Form Handlers
    $('#authSignInForm', m)?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const email = $('#authInEmail', m).value.trim();
      const password = $('#authInPass', m).value;
      const btn = $('#authInSubmit', m);
      const alert = $('#authAlertArea', m);
      btn.disabled = true;
      btn.textContent = 'Signing in…';
      alert.innerHTML = '';

      try {
        const res = await call('auth:signin', { email, password });
        if (res && res.user) {
          S.user = res.user.user;
          S.syncStatus = res.user.sync;
          updateAuthButtonUi();
          m.classList.add('hidden');
          toast(`Signed in as ${S.user.name || S.user.email}`);
        }
      } catch (err) {
        alert.innerHTML = `<div class="auth-error">${esc(err.message)}</div>`;
        btn.disabled = false;
        btn.innerHTML = `${icon('logIn')} Sign In & Sync`;
      }
    });

    $('#authSignUpForm', m)?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const name = $('#authUpName', m).value.trim();
      const email = $('#authUpEmail', m).value.trim();
      const password = $('#authUpPass', m).value;
      const btn = $('#authUpSubmit', m);
      const alert = $('#authAlertArea', m);
      btn.disabled = true;
      btn.textContent = 'Creating account…';
      alert.innerHTML = '';

      try {
        const res = await call('auth:signup', { email, password, name });
        if (res && res.user && res.user.user) {
          S.user = res.user.user;
          S.syncStatus = res.user.sync;
          updateAuthButtonUi();
          m.classList.add('hidden');
          toast(`Welcome, ${S.user.name || S.user.email}! Account created & synced.`);
        } else if (res && res.confirmNeeded) {
          alert.innerHTML = `<div class="auth-success">${esc(res.message)}</div>`;
          btn.disabled = false;
          btn.innerHTML = `${icon('user')} Create Account & Sync`;
        }
      } catch (err) {
        alert.innerHTML = `<div class="auth-error">${esc(err.message)}</div>`;
        btn.disabled = false;
        btn.innerHTML = `${icon('user')} Create Account & Sync`;
      }
    });

    $('#authRecoverForm', m)?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const email = $('#authRecEmail', m).value.trim();
      const btn = $('#authRecSubmit', m);
      const alert = $('#authAlertArea', m);
      btn.disabled = true;
      btn.textContent = 'Sending…';
      alert.innerHTML = '';

      try {
        const res = await call('auth:reset-password', { email });
        alert.innerHTML = `<div class="auth-success">${esc(res.message || 'Reset email sent.')}</div>`;
        btn.disabled = false;
        btn.textContent = 'Send Again';
      } catch (err) {
        alert.innerHTML = `<div class="auth-error">${esc(err.message)}</div>`;
        btn.disabled = false;
        btn.innerHTML = `${icon('sync')} Send Reset Instructions`;
      }
    });

    $('#authConfigForm', m)?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const url = $('#authCfgUrl', m).value.trim();
      const key = $('#authCfgKey', m).value.trim();
      const demo = $('#authCfgDemo', m).checked;
      const btn = $('#authCfgSubmit', m);
      btn.disabled = true;
      btn.textContent = 'Saving…';

      try {
        await call('auth:set-config', { supabaseUrl: url, supabaseAnonKey: key, demoMode: demo });
        cfg = { supabaseUrl: url, supabaseAnonKey: key, demoMode: demo };
        toast('Server configuration saved');
        activeTab = 'signin';
        renderModalContent();
      } catch (err) {
        $('#authAlertArea', m).innerHTML = `<div class="auth-error">${esc(err.message)}</div>`;
        btn.disabled = false;
        btn.innerHTML = `${icon('check')} Save Server Settings`;
      }
    });
  }

  renderModalContent();
  m.classList.remove('hidden');

  m.onclick = (e) => {
    if (e.target === m || e.target.closest('[data-action="auth-close"]')) {
      m.classList.add('hidden');
    }
  };
}

async function renderDownloads(tok) {
  set(`<div class="skeleton" style="height:320px"></div>`);
  try {
    const list = await call('download:list');
    if (tok !== S.viewTok) return;

    if (!list || !list.length) {
      set(`
        <div class="downloads-view">
          <div class="downloads-header">
            <div>
              <h1 class="vh-title" style="margin:0 0 4px">Downloads</h1>
              <p class="vh-sub" style="margin:0">Offline tracks saved to Music/My Music</p>
            </div>
            <button class="dl-folder-btn" data-action="dl-open-folder">${icon('folder')} Open Downloads Folder</button>
          </div>
          <div class="q-empty" style="margin-top:40px;display:flex;flex-direction:column;align-items:center;gap:12px;text-align:center;">
            <div style="width:52px;height:52px;border-radius:50%;background:var(--bg3);display:flex;align-items:center;justify-content:center;color:var(--muted)">
              ${icon('download')}
            </div>
            <div style="font-size:16px;font-weight:600">No offline downloads yet</div>
            <div style="font-size:13px;color:var(--muted);max-width:400px;line-height:1.5">
              Right-click any song or click the (⋯) menu and choose "Download offline" to save high-quality audio files for offline playback.
            </div>
          </div>
        </div>
      `);
      return;
    }

    S.lists['downloads'] = list;
    set(`
      <div class="downloads-view">
        <div class="downloads-header">
          <div>
            <h1 class="vh-title" style="margin:0 0 4px">Downloads</h1>
            <p class="vh-sub" style="margin:0">${list.length} offline tracks ready to play without internet</p>
          </div>
          <button class="dl-folder-btn" data-action="dl-open-folder">${icon('folder')} Open Downloads Folder</button>
        </div>
        <div style="margin-top:14px">${rowsBlock(list, 'downloads', { isDownloads: true })}</div>
      </div>
    `);
  } catch (err) {
    if (tok !== S.viewTok) return;
    set(`<div class="err-box">Failed to load downloads: ${esc(err.message)}</div>`);
  }
}

function recordListening(t, seconds = 30) {
  if (!t || !t.id) return;
  const key = `${t.id}:${Math.floor(Date.now() / 60000)}`;
  if (S.recorded.has(key)) return;
  S.recorded.add(key);
  mutate({
    type: 'stats.record',
    track: { id: t.id, title: t.title, artist: t.artist, artistId: t.artistId, artistThumb: t.artistThumb, thumb: t.thumb, duration: t.duration },
    seconds: Math.round(seconds)
  }).catch(() => {});
}

function renderStats(tok, opts = {}) {
  const stats = (S.store && S.store.playStats) || {
    totalPlays: 0,
    totalSeconds: 0,
    tracks: {},
    artists: {}
  };

  const totalHours = (stats.totalSeconds / 3600).toFixed(1);
  const totalMins = Math.round(stats.totalSeconds / 60);
  const timeDisplay = totalHours >= 1 ? `${totalHours} Hours` : `${totalMins} Mins`;

  const topTracksList = Object.entries(stats.tracks || {})
    .sort((a, b) => (b[1].plays || 0) - (a[1].plays || 0))
    .slice(0, 10);

  const topArtistsList = Object.entries(stats.artists || {})
    .sort((a, b) => (b[1].plays || 0) - (a[1].plays || 0))
    .slice(0, 10);

  const topArtistName = topArtistsList[0] ? topArtistsList[0][0] : 'None yet';
  const topTrackTitle = topTracksList[0] ? topTracksList[0][1].title : 'None yet';

  S.lists['top_stats'] = topTracksList.map(([id, t]) => ({
    id,
    title: t.title,
    artist: t.artist,
    thumb: t.thumb,
    duration: t.duration
  }));

  const topTracksHtml = topTracksList.length
    ? `<div class="track-grid">${topTracksList.map(([id, t], i) => trackCard(S.lists['top_stats'][i], 'top_stats', i, { badge: `#${i + 1}`, metaLine: `${t.plays} plays` })).join('')}</div>`
    : '<div class="q-empty" style="padding:16px 0">Play some songs to build your top tracks list!</div>';

  const topArtistsHtml = topArtistsList.length ? `<div class="grid">${topArtistsList.map(([artist, a], i) => {
    const thumb = a.thumb || (S.artistThumbs && S.artistThumbs[artist]);
    const hdThumb = thumb ? upgradeThumbUrl(thumb, true) : '';
    const thumbHtml = hdThumb
      ? `<img class="artist-img" src="${esc(hdThumb)}" alt="${esc(artist)}" loading="lazy" decoding="async">`
      : `<div class="artist-avatar" style="width:100%;height:100%;border-radius:50%;display:flex;align-items:center;justify-content:center;font-size:32px;font-weight:800;background:linear-gradient(135deg,var(--accent),var(--accent-2,var(--accent)));color:#fff">${esc(artist.slice(0, 1).toUpperCase())}</div>`;
    return `
      <button class="card round artist-chip" data-action="${a.id ? 'artist' : 'home-artist-search'}" data-id="${esc(a.id || '')}" data-query="${esc(artist)}">
        <div class="card-thumb" data-artist-thumb-stat="${esc(artist)}">${thumbHtml}</div>
        <div class="card-title">#${i + 1} · ${esc(artist)}</div>
        <div class="card-sub">${a.plays} plays · ${Math.round(a.seconds / 60)} min</div>
      </button>
    `;
  }).join('')}</div>` : '<div class="q-empty" style="padding:16px 0">Listen to music to see your top artists!</div>';

  set(`
    <div class="stats-view">
      <div>
        <h1 class="vh-title" style="margin:0 0 4px">Listening Analytics</h1>
        <p class="vh-sub" style="margin:0">Your listening history, mini-wrapped trends, and favorite music</p>
      </div>

      <div class="stat-cards">
        <div class="stat-card">
          <div class="stat-card-title">Listening Time</div>
          <div class="stat-card-val">${timeDisplay}</div>
          <div class="stat-card-sub">${totalMins} total minutes</div>
        </div>
        <div class="stat-card">
          <div class="stat-card-title">Total Tracks Played</div>
          <div class="stat-card-val">${stats.totalPlays || 0}</div>
          <div class="stat-card-sub">${Object.keys(stats.tracks || {}).length} unique songs</div>
        </div>
        <div class="stat-card">
          <div class="stat-card-title">Top Artist</div>
          <div class="stat-card-val" style="font-size:20px;text-overflow:ellipsis;overflow:hidden;white-space:nowrap">${esc(topArtistName)}</div>
          <div class="stat-card-sub">${topArtistsList[0] ? topArtistsList[0][1].plays + ' plays' : '—'}</div>
        </div>
        <div class="stat-card">
          <div class="stat-card-title">Top Song</div>
          <div class="stat-card-val" style="font-size:20px;text-overflow:ellipsis;overflow:hidden;white-space:nowrap">${esc(topTrackTitle)}</div>
          <div class="stat-card-sub">${topTracksList[0] ? topTracksList[0][1].plays + ' plays' : '—'}</div>
        </div>
      </div>

      <div class="stats-grid">
        <div class="stat-section">
          <h3>Top Songs</h3>
          <div class="top-list">${topTracksHtml}</div>
        </div>
        <div class="stat-section">
          <h3>Top Artists</h3>
          <div class="top-list">${topArtistsHtml}</div>
        </div>
      </div>
    </div>
  `, opts);
  loadTopArtistThumbs(topArtistsList);
}

const WALLPAPER_PRESETS = [
  { id: 'none', name: 'None (Default)', url: '' },
  { id: 'dark_studio', name: 'Dark Studio', url: 'https://images.unsplash.com/photo-1598488035139-bdbb2231ce04?q=80&w=1600' },
  { id: 'cyber_neon', name: 'Cyber Neon', url: 'https://images.unsplash.com/photo-1508739773434-c26b3d09e071?q=80&w=1600' },
  { id: 'sunset_waves', name: 'Sunset Waves', url: 'https://images.unsplash.com/photo-1507525428034-b723cf961d3e?q=80&w=1600' },
  { id: 'vinyl_lounge', name: 'Vinyl Lounge', url: 'https://images.unsplash.com/photo-1539185441755-769473a23570?q=80&w=1600' }
];

const ACCENT_PRESETS = [
  { id: 'auto', name: 'Album Dynamic', hue: 'auto', color: 'linear-gradient(135deg, #8b5cf6, #ec4899)' },
  { id: 'violet', name: 'Violet', hue: 258, color: '#8b5cf6' },
  { id: 'cyan', name: 'Cyber Cyan', hue: 190, color: '#06b6d4' },
  { id: 'emerald', name: 'Emerald', hue: 155, color: '#10b981' },
  { id: 'orange', name: 'Sunset Orange', hue: 25, color: '#f97316' },
  { id: 'rose', name: 'Rose', hue: 340, color: '#f43f5e' }
];

function applyWallpaper() {
  const s = settings();
  const wp = $('#wallpaperBackdrop');
  if (!wp) return;
  if (s && s.wallpaper) {
    wp.style.backgroundImage = `url("${s.wallpaper}")`;
    wp.style.opacity = '1';
    const dim = (s.wallpaperDim != null ? s.wallpaperDim : 60) / 100;
    wp.style.filter = `brightness(${Math.max(0.05, 1 - dim)})`;
  } else {
    wp.style.backgroundImage = 'none';
    wp.style.opacity = '0';
  }
}

function getSyncStatusUiMeta() {
  const raw = (S.syncStatus && S.syncStatus.status) || '';
  if (raw === 'synced') return { label: 'Synchronized with cloud', color: '#10b981' };
  if (raw === 'syncing') return { label: 'Syncing…', color: '#60a5fa' };
  if (raw === 'offline') return { label: 'Offline', color: '#f59e0b' };
  if (raw === 'error') return { label: 'Sync error', color: '#ef4444' };
  return { label: raw || 'Active', color: '#60a5fa' };
}

function buildAccountSyncCardInnerHtml() {
  const syncMeta = getSyncStatusUiMeta();
  return `
    <h3>${icon('cloud')} Account & Cloud Sync</h3>
    ${S.user ? `
      <div class="settings-row">
        <div class="settings-label">
          <span class="settings-title">Signed In as <strong id="settingAccountDisplayName">${esc(S.user.name || S.user.email)}</strong></span>
          <span class="settings-desc">${esc(S.user.email)} • Status: <strong id="settingSyncStatusBadge" style="color:${syncMeta.color}">${esc(syncMeta.label)}</strong></span>
        </div>
        <div style="display:flex;gap:8px">
          <button class="settings-btn" id="settingSyncNowBtn">${icon('sync')} Sync Now</button>
          <button class="settings-btn" id="settingManageAccountBtn">${icon('user')} Manage</button>
        </div>
      </div>
    ` : `
      <div class="settings-row">
        <div class="settings-label">
          <span class="settings-title">Guest Mode (Local Library Only)</span>
          <span class="settings-desc">Playlists, favorites, and settings are currently stored only on this PC. Sign in to synchronize your music library across Linux, Android, and other computers.</span>
        </div>
        <button class="settings-btn" id="settingSignInBtn" style="background:var(--accent);color:#fff;border:none;box-shadow:0 2px 10px var(--accent-soft)">${icon('logIn')} Sign In / Create Account</button>
      </div>
    `}
  `;
}

function wireAccountSyncCardHandlers() {
  const settingSignInBtn = $('#settingSignInBtn');
  if (settingSignInBtn) {
    settingSignInBtn.onclick = () => openAuthModal('signin');
  }
  const settingManageAccountBtn = $('#settingManageAccountBtn');
  if (settingManageAccountBtn) {
    settingManageAccountBtn.onclick = () => openAuthModal();
  }
  const settingSyncNowBtn = $('#settingSyncNowBtn');
  if (settingSyncNowBtn) {
    settingSyncNowBtn.onclick = async () => {
      settingSyncNowBtn.disabled = true;
      settingSyncNowBtn.textContent = 'Syncing…';
      try {
        await call('auth:sync-now');
        toast('Library synchronized with cloud');
      } catch (err) {
        toast('Sync error: ' + err.message);
      } finally {
        const curBtn = $('#settingSyncNowBtn');
        if (curBtn) {
          curBtn.disabled = false;
          curBtn.innerHTML = `${icon('sync')} Sync Now`;
        }
        updateSettingsAccountUi();
      }
    };
  }
}

function updateSettingsAccountUi() {
  if (S.view !== 'settings') return;
  const card = $('#cardAccountSync');
  if (!card) return;
  const signedInStr = String(!!S.user);
  const emailStr = String((S.user && S.user.email) || '');
  const badge = $('#settingSyncStatusBadge');
  if (card.dataset.signedIn === signedInStr && card.dataset.userEmail === emailStr && (!S.user || badge)) {
    if (S.user && badge) {
      const syncMeta = getSyncStatusUiMeta();
      badge.style.color = syncMeta.color;
      badge.textContent = syncMeta.label;
      const nameEl = $('#settingAccountDisplayName');
      if (nameEl) nameEl.textContent = S.user.name || S.user.email;
    }
    return;
  }
  card.dataset.signedIn = signedInStr;
  card.dataset.userEmail = emailStr;
  card.innerHTML = buildAccountSyncCardInnerHtml();
  wireAccountSyncCardHandlers();
}

function updateSettingsUiExperienceCard() {
  if (S.view !== 'settings') return;
  const legacyMode = isLegacyMode();
  const badge = $('#uiModeBadge');
  if (badge) {
    badge.className = `ui-mode-badge ${legacyMode ? 'is-legacy' : 'is-liquid'}`;
    badge.textContent = legacyMode ? 'Classic Legacy UI · Old Lyrics' : 'Liquid Glass UI · Dynamic Studio v5';
  }
  const desc = $('#uiExperienceDesc');
  if (desc) {
    desc.textContent = legacyMode
      ? 'Legacy Mode is active. Using the classic My Music layout and classic lyrics styles without the Dynamic Lyrics Engine.'
      : 'Liquid Glass UI is active with translucent glass panels and the Dynamic Lyrics Engine (Studio v5). Enable Legacy Mode anytime if you prefer the classic interface and old lyrics mode.';
  }
  const btn = $('#legacyModeBtn');
  if (btn) {
    btn.className = legacyMode ? 'settings-btn' : 'ghostbtn';
    btn.style.background = legacyMode ? 'var(--accent)' : '';
    btn.style.color = legacyMode ? '#fff' : '';
    btn.style.border = legacyMode ? 'none' : '';
    btn.textContent = legacyMode ? 'Switch to Liquid Glass UI' : 'Switch to Legacy Mode';
  }
  const tog = $('#legacyModeToggle');
  if (tog) tog.checked = legacyMode;
  const lyDesc = $('#settingLyricsStyleDesc');
  if (lyDesc) {
    lyDesc.textContent = legacyMode
      ? 'Legacy Mode active: classic Cosmic Engine, Apple Music blur, Verci styles, and Karaoke are enabled (Dynamic Studio v5 is disabled)'
      : 'Choose Dynamic Lyrics Studio v5 (Multilingual Indic-safe), AI cinematic canvas, Apple Music blur, Verci styles, or classic karaoke';
  }
}

function updateSettingsAppearanceUi() {
  if (S.view !== 'settings') return;
  const s = settings();
  const curWp = s.wallpaper || '';
  const curHue = s.accentHue != null ? s.accentHue : 'auto';
  const ambientColors = s.ambientColors !== false;

  const ambientEl = $('#ambientColorsToggle');
  if (ambientEl) ambientEl.checked = ambientColors;

  $$('.accent-chip').forEach((chip) => {
    chip.classList.toggle('active', String(curHue) === String(chip.dataset.hue));
  });
  $$('.wallpaper-thumb-card').forEach((card) => {
    card.classList.toggle('active', String(curWp) === String(card.dataset.url || ''));
  });
  const wpInp = $('#customWpInput');
  if (wpInp && document.activeElement !== wpInp) {
    wpInp.value = curWp;
  }
}

function syncSettingsFromStore() {
  if (S.view !== 'settings' || !$('#cardUiExperience')) return;
  const s = settings();
  updateSettingsUiExperienceCard();
  updateSettingsAccountUi();
  updateSettingsAppearanceUi();

  const curDim = s.wallpaperDim != null ? s.wallpaperDim : 60;
  const wpDimInput = $('#wpDimInput');
  const wpDimVal = $('#wpDimVal');
  if (wpDimInput && document.activeElement !== wpDimInput) wpDimInput.value = curDim;
  if (wpDimVal) wpDimVal.textContent = curDim + '%';

  const aq = $('#settingAudioQuality');
  if (aq && document.activeElement !== aq) aq.value = getAudioQualityPreference();
  const pc = $('#settingPreCacheCount');
  if (pc && document.activeElement !== pc) pc.value = String(getNormalizedPreCacheCount());
  syncAudioOutputSelect();

  const automix = $('#settingAutomix');
  if (automix) automix.checked = s.automix !== false;
  const automixDur = $('#settingAutomixDuration');
  if (automixDur && document.activeElement !== automixDur) {
    const durVal = s.automixDuration || 'auto';
    automixDur.value = (durVal === 'auto' || [1, 3, 5, 6, 8, 10, 12, 15].includes(Number(durVal))) ? String(durVal) : 'custom';
  }
  const automixSlider = $('#settingAutomixSlider');
  const automixVal = $('#settingAutomixVal');
  const automixHint = $('#settingAutomixHint');
  const automixRow = $('#settingAutomixSliderRow');
  if (automixSlider && document.activeElement !== automixSlider) {
    automixSlider.value = (s.automixDuration || 'auto') === 'auto' ? 6 : Number(s.automixDuration);
  }
  if (automixVal) automixVal.textContent = (s.automixDuration || 'auto') === 'auto' ? 'Auto' : s.automixDuration + 's';
  if (automixHint) {
    automixHint.textContent = (s.automixDuration || 'auto') === 'auto'
      ? 'Best Mix dynamically tunes transition duration between 4.0s and 8.5s based on track BPM and length'
      : `Transition length fixed at ${s.automixDuration}s`;
  }
  if (automixRow) {
    automixRow.style.opacity = s.automix === false ? '0.5' : '1';
    automixRow.style.pointerEvents = s.automix === false ? 'none' : 'auto';
  }

  const lowRes = $('#lowResourceToggle');
  if (lowRes) lowRes.checked = !!s.lowResourceMode;
  const lySel = $('#settingLyricsStyle');
  if (lySel && document.activeElement !== lySel) {
    lySel.innerHTML = buildLyricsStyleOptionsHtml(s.lyricsStyle || 'random');
  }
  const tray = $('#settingCloseToTray');
  if (tray) tray.checked = !!s.closeToTray;
  const dp = $('#settingDiscordPresence');
  if (dp) dp.checked = s.discordPresence !== false;
  const dApp = $('#settingDiscordAppId');
  if (dApp && document.activeElement !== dApp) dApp.value = s.discordAppId || '';
  const dTs = $('#settingDiscordTimestamps');
  if (dTs) dTs.checked = s.discordShowTimestamps !== false;
  const dP = $('#settingDiscordPaused');
  if (dP) dP.checked = !!s.discordShowWhenPaused;
  const dBtn = $('#settingDiscordButtons');
  if (dBtn) dBtn.checked = s.discordShowButtons !== false;
  const autoUpd = $('#settingAutoUpdate');
  if (autoUpd) autoUpd.checked = s.autoUpdate !== false;
  updateNetworkUiStatus();
}

function renderSettings(tok, opts = {}) {
  if (!audioOutputDevices || audioOutputDevices.length === 0) {
    getAudioOutputDevices().then(devs => {
      if (S.view === 'settings' && devs && devs.length) {
        syncAudioOutputSelect(devs);
      }
    }).catch(() => {});
  }
  const s = settings();
  const curWp = s.wallpaper || '';
  const curDim = s.wallpaperDim != null ? s.wallpaperDim : 60;
  const curHue = s.accentHue != null ? s.accentHue : 'auto';
  const closeToTray = !!s.closeToTray;
  const autoUpdate = s.autoUpdate !== false;
  const ambientColors = s.ambientColors !== false;
  const legacyMode = !!s.legacyMode;

  const wpCards = WALLPAPER_PRESETS.map(p => `
    <div class="wallpaper-thumb-card ${curWp === p.url ? 'active' : ''}"
         data-action="set-wallpaper" data-url="${esc(p.url)}"
         style="${p.url ? `background-image:url('${p.url}')` : 'background:#131722'}">
      <div class="wallpaper-thumb-label">${esc(p.name)}</div>
    </div>
  `).join('');

  const accentChips = ACCENT_PRESETS.map(a => `
    <div class="accent-chip ${String(curHue) === String(a.hue) ? 'active' : ''}"
         data-action="set-accent" data-hue="${a.hue}" title="${esc(a.name)}"
         style="background:${a.color}"></div>
  `).join('');

  set(`
    <div class="settings-view">
      <div>
        <h1 class="vh-title" style="margin:0 0 4px">Settings & Customization</h1>
        <p class="vh-sub" style="margin:0">Personalize your themes, audio processing, and Windows system preferences</p>
      </div>

      <!-- UI Experience & Legacy Mode Card -->
      <div class="settings-card" id="cardUiExperience">
        <div style="display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap">
          <h3 style="margin:0">${icon('sparkles')} UI Experience &amp; Legacy Mode</h3>
          <span id="uiModeBadge" class="ui-mode-badge ${legacyMode ? 'is-legacy' : 'is-liquid'}">
            ${legacyMode ? 'Classic Legacy UI · Old Lyrics' : 'Liquid Glass UI · Dynamic Studio v5'}
          </span>
        </div>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Legacy Mode (Classic UI &amp; Old Lyrics)</span>
            <span id="uiExperienceDesc" class="settings-desc">${legacyMode
              ? 'Legacy Mode is active. Using the classic My Music layout and classic lyrics styles without the Dynamic Lyrics Engine.'
              : 'Liquid Glass UI is active with translucent glass panels and the Dynamic Lyrics Engine (Studio v5). Enable Legacy Mode anytime if you prefer the classic interface and old lyrics mode.'}</span>
          </div>
          <div style="display:flex;align-items:center;gap:12px;flex-shrink:0">
            <button id="legacyModeBtn" class="${legacyMode ? 'settings-btn' : 'ghostbtn'}" style="${legacyMode ? 'background:var(--accent);color:#fff;border:none;' : ''}padding:7px 14px;border-radius:10px;font-weight:600;cursor:pointer">
              ${legacyMode ? 'Switch to Liquid Glass UI' : 'Switch to Legacy Mode'}
            </button>
            <label class="toggle-wrap" title="Legacy Mode">
              <input type="checkbox" id="legacyModeToggle" ${legacyMode ? 'checked' : ''}>
              <span class="toggle-track"><span class="toggle-thumb"></span></span>
            </label>
          </div>
        </div>
      </div>

      <!-- Account & Cloud Sync Card -->
      <div class="settings-card" id="cardAccountSync" data-signed-in="${!!S.user}" data-user-email="${esc((S.user && S.user.email) || '')}">
        ${buildAccountSyncCardInnerHtml()}
      </div>

      <div class="settings-card">
        <h3>${icon('palette')} Custom Appearance & Wallpaper</h3>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">${icon('radio')} Ambient Colors</span>
            <span class="settings-desc">Theme and visualizer colors shift automatically to match each track's album art</span>
          </div>
          <label class="toggle-wrap" title="Ambient Colors">
            <input type="checkbox" id="ambientColorsToggle" ${ambientColors ? 'checked' : ''}>
            <span class="toggle-track"><span class="toggle-thumb"></span></span>
          </label>
        </div>
        <div style="height:1px;background:var(--line);margin:4px 0"></div>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Accent Color</span>
            <span class="settings-desc">Choose a vibrant accent color or match automatically from album artwork</span>
          </div>
          <div class="accent-palette">${accentChips}</div>
        </div>
        <div style="height:1px;background:var(--line);margin:4px 0"></div>
        <div class="settings-label">
          <span class="settings-title">Wallpaper Backdrop</span>
          <span class="settings-desc">Select a backdrop aesthetic behind the player</span>
        </div>
        <div class="wallpaper-presets">${wpCards}</div>
        <div class="settings-row" style="margin-top:8px">
          <div class="settings-label" style="flex:1">
            <span class="settings-title">Custom Wallpaper URL</span>
            <span class="settings-desc">Paste an online image URL or local image file path</span>
          </div>
          <div style="display:flex;gap:8px;width:340px">
            <input type="text" id="customWpInput" value="${esc(curWp)}" placeholder="https://... or C:\\images\\bg.jpg" spellcheck="false" style="padding:6px 10px;border-radius:6px;background:var(--bg3);border:1px solid var(--line);flex:1">
            <button id="customWpBtn" class="primary" style="padding:6px 14px;border-radius:6px;background:var(--accent);color:#fff;font-weight:600">Apply</button>
          </div>
        </div>
        <div class="settings-row" style="margin-top:8px">
          <div class="settings-label">
            <span class="settings-title">Backdrop Dimming</span>
            <span class="settings-desc">Adjust overlay opacity to keep text clear and readable</span>
          </div>
          <div style="display:flex;align-items:center;gap:12px">
            <input type="range" id="wpDimInput" min="0" max="90" step="5" value="${curDim}" style="accent-color:var(--accent);width:140px">
            <span id="wpDimVal" style="font-size:12px;font-weight:700;color:var(--accent);min-width:35px">${curDim}%</span>
          </div>
        </div>
      </div>

      <div class="settings-card">
        <h3>${icon('radio')} Network, Audio Quality &amp; Pre-Cache</h3>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Streaming Quality</span>
            <span class="settings-desc">Auto drops quality on slow networks and raises it on fast connections, or pick a fixed tier.</span>
            <span id="networkQualityStatus" class="settings-desc" style="color:var(--accent);margin-top:4px;font-weight:600">Checking connection…</span>
          </div>
          <select id="settingAudioQuality" class="settings-select" style="padding:7px 12px;border-radius:8px;background:var(--bg3);color:var(--text);border:1px solid var(--line);font-size:13px">
            <option value="auto" ${getAudioQualityPreference() === 'auto' ? 'selected' : ''}>Auto (Adaptive)</option>
            <option value="low" ${getAudioQualityPreference() === 'low' ? 'selected' : ''}>Low (Data Saver · ≤96 kbps)</option>
            <option value="medium" ${getAudioQualityPreference() === 'medium' ? 'selected' : ''}>Medium (Balanced · 160 kbps)</option>
            <option value="high" ${getAudioQualityPreference() === 'high' ? 'selected' : ''}>High (Best · up to 320 kbps)</option>
          </select>
        </div>
        <div style="height:1px;background:var(--line);margin:4px 0"></div>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Pre-Cache Upcoming Songs</span>
            <span class="settings-desc">Download upcoming queue tracks quietly in the background so skips play instantly without buffering.</span>
            <span id="preCacheStatusText" class="settings-desc" style="color:var(--accent);margin-top:4px;font-weight:600">Checking cache…</span>
          </div>
          <div style="display:flex;align-items:center;gap:8px">
            <select id="settingPreCacheCount" class="settings-select" style="padding:7px 12px;border-radius:8px;background:var(--bg3);color:var(--text);border:1px solid var(--line);font-size:13px">
              <option value="0" ${getNormalizedPreCacheCount() === 0 ? 'selected' : ''}>Off</option>
              <option value="5" ${getNormalizedPreCacheCount() === 5 ? 'selected' : ''}>Next 5 songs</option>
              <option value="10" ${getNormalizedPreCacheCount() === 10 ? 'selected' : ''}>Next 10 songs</option>
            </select>
            <button id="clearPreCacheBtn" class="ghostbtn" style="padding:7px 12px;font-size:12px">Clear</button>
          </div>
        </div>
      </div>

      <div class="settings-card" id="cardAudioOutput">
        <h3>${icon('headphones')} Audio Output Device</h3>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Active Output Device</span>
            <span class="settings-desc">Choose which speakers, headphones, or audio interface plays your sound</span>
          </div>
          <div style="display:flex;align-items:center;gap:10px">
            <select id="settingAudioOutput" class="fs-select" style="padding:7px 14px;border-radius:8px;background:var(--bg3);border:1px solid var(--line);color:var(--text);font-weight:600;min-width:240px">
              ${(audioOutputDevices && audioOutputDevices.length ? audioOutputDevices : [{ deviceId: 'default', label: 'Default System Output' }]).map(d => `
                <option value="${esc(d.deviceId)}" ${(s.outputDeviceId || 'default') === d.deviceId ? 'selected' : ''}>
                  ${esc(d.label || (d.deviceId === 'default' ? 'Default System Output' : d.deviceId))}
                </option>
              `).join('')}
            </select>
            <button class="ghostbtn" id="testOutputBtn" title="Play test tone" style="padding:7px 12px;border-radius:8px;display:flex;align-items:center;gap:6px">
              ${icon('vol')} Test
            </button>
          </div>
        </div>
      </div>

      <div class="settings-card">
        <h3>${icon('eq')} Audio DSP & Equalizer</h3>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">10-Band Graphic Equalizer</span>
            <span class="settings-desc">Hardware-accelerated frequency tuning, bass boost, and presets</span>
          </div>
          <button class="ghostbtn" data-action="open-eq" style="padding:8px 16px;border-radius:8px;display:flex;align-items:center;gap:8px">
            ${icon('eq')} Configure EQ
          </button>
        </div>
      </div>

      <div class="settings-card">
        <h3>${icon('automix')} AutoMix & Song Transitions</h3>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Apple Music AutoMix</span>
            <span class="settings-desc">Seamlessly blend songs with asymmetric DJ volume curves, dead-air trimming, and beat matching</span>
          </div>
          <label class="toggle-wrap" title="AutoMix">
            <input type="checkbox" id="settingAutomix" ${s.automix !== false ? 'checked' : ''}>
            <span class="toggle-track"><span class="toggle-thumb"></span></span>
          </label>
        </div>
        <div style="height:1px;background:var(--line);margin:4px 0"></div>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Transition Duration</span>
            <span class="settings-desc">Keep default dynamic "Best Mix" or select a custom blend duration (1s–15s)</span>
          </div>
          <div style="display:flex;align-items:center;gap:10px">
            <select id="settingAutomixDuration" class="fs-select" style="padding:6px 12px;border-radius:8px;background:var(--bg3);border:1px solid var(--line);color:var(--text);font-weight:600;font-size:12px">
              <option value="auto" ${(s.automixDuration || 'auto') === 'auto' ? 'selected' : ''}>✨ Auto (Best Mix)</option>
              <option value="1" ${String(s.automixDuration) === '1' ? 'selected' : ''}>1s (Instant Blend)</option>
              <option value="3" ${String(s.automixDuration) === '3' ? 'selected' : ''}>3s (Fast Transition)</option>
              <option value="5" ${String(s.automixDuration) === '5' ? 'selected' : ''}>5s (Quick Blend)</option>
              <option value="6" ${String(s.automixDuration) === '6' ? 'selected' : ''}>6s (Apple Music Standard)</option>
              <option value="8" ${String(s.automixDuration) === '8' ? 'selected' : ''}>8s (Standard DJ)</option>
              <option value="10" ${String(s.automixDuration) === '10' ? 'selected' : ''}>10s (Extended)</option>
              <option value="12" ${String(s.automixDuration) === '12' ? 'selected' : ''}>12s (Deep Blend)</option>
              <option value="15" ${String(s.automixDuration) === '15' ? 'selected' : ''}>15s (Max Extended)</option>
              <option value="custom" ${s.automixDuration !== 'auto' && ![1,3,5,6,8,10,12,15].includes(Number(s.automixDuration)) ? 'selected' : ''}>Custom</option>
            </select>
          </div>
        </div>
        <div class="settings-row" id="settingAutomixSliderRow" style="margin-top:6px;${s.automix === false ? 'opacity:0.5;pointer-events:none;' : ''}">
          <div class="settings-label">
            <span class="settings-title" style="font-size:12.5px">Fine-Tune Transition Time</span>
            <span class="settings-desc" id="settingAutomixHint">${(s.automixDuration || 'auto') === 'auto' ? 'Best Mix dynamically tunes transition duration between 4.0s and 8.5s based on track BPM and length' : `Transition length fixed at ${s.automixDuration}s`}</span>
          </div>
          <div style="display:flex;align-items:center;gap:12px">
            <input type="range" id="settingAutomixSlider" min="1" max="15" step="1" value="${(s.automixDuration || 'auto') === 'auto' ? 6 : Number(s.automixDuration)}" style="accent-color:var(--accent);width:120px">
            <span id="settingAutomixVal" style="font-size:12px;font-weight:700;color:var(--accent);min-width:35px">${(s.automixDuration || 'auto') === 'auto' ? 'Auto' : s.automixDuration + 's'}</span>
          </div>
        </div>
      </div>

            <div class="settings-card" id="cardLowResource">
        <h3> Performance & Battery Saver</h3>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Low Resource Mode</span>
            <span class="settings-desc">Disables real-time 60fps canvas visualizers, animated aurora backgrounds, and blur shaders. Highly recommended for low-end smartphones to maximize battery life and deliver fluid 60 FPS scrolling.</span>
          </div>
          <label class="toggle-wrap" title="Low Resource Mode">
            <input type="checkbox" id="lowResourceToggle" ${s.lowResourceMode ? 'checked' : ''}>
            <span class="toggle-track"><span class="toggle-thumb"></span></span>
          </label>
        </div>
      </div>
<div class="settings-card">
        <h3>${icon('lyrics')} Lyrics &amp; Visual Animation</h3>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Lyrics Animation Style</span>
            <span id="settingLyricsStyleDesc" class="settings-desc">${legacyMode
              ? 'Legacy Mode active: classic Cosmic Engine, Apple Music blur, Verci styles, and Karaoke are enabled (Dynamic Studio v5 is disabled)'
              : 'Choose Dynamic Lyrics Studio v5 (Multilingual Indic-safe), AI cinematic canvas, Apple Music blur, Verci styles, or classic karaoke'}</span>
          </div>
          <select id="settingLyricsStyle" class="fs-select" style="padding:7px 14px;border-radius:8px;background:var(--bg3);border:1px solid var(--line);color:var(--text);font-weight:600">
            ${buildLyricsStyleOptionsHtml(s.lyricsStyle || 'random')}
          </select>
        </div>
      </div>

      <div class="settings-card">
        <h3>${icon('music')} Windows Integration</h3>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Close to System Tray</span>
            <span class="settings-desc">Keep music playing in the background when clicking the window close (X) button</span>
          </div>
          <label class="eq-checkbox-label">
            <input type="checkbox" id="settingCloseToTray" ${closeToTray ? 'checked' : ''}>
            <span style="font-weight:600">Enabled</span>
          </label>
        </div>
        <div style="height:1px;background:var(--line);margin:4px 0"></div>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Taskbar Thumbnail Controls</span>
            <span class="settings-desc">Previous, Play/Pause, and Next buttons active in Windows taskbar preview</span>
          </div>
          <span style="font-size:12px;color:#34d399;font-weight:700">Active</span>
        </div>
      </div>

      <div class="settings-card" id="cardDiscordPresence">
        <div class="discord-card-header">
          <h3 style="margin:0">${icon('radio')} Discord Rich Presence</h3>
          <span id="discordStatusBadge" class="discord-status-badge" data-state="${esc((S.presenceStatus && S.presenceStatus.state) || 'off')}">Checking…</span>
        </div>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Share Listening Activity on Discord</span>
            <span class="settings-desc" id="discordStatusText">Show your currently playing song, artist, album artwork, and progress timer on your Discord profile</span>
          </div>
          <label class="toggle-wrap" title="Discord Rich Presence">
            <input type="checkbox" id="settingDiscordPresence" ${s.discordPresence !== false ? 'checked' : ''}>
            <span class="toggle-track"><span class="toggle-thumb"></span></span>
          </label>
        </div>
        <div style="height:1px;background:var(--line);margin:4px 0"></div>
        <div class="settings-row">
          <div class="settings-label" style="flex:1">
            <span class="settings-title">Discord Application ID</span>
            <span class="settings-desc">Create an app named <strong>My Music</strong> in the Discord Developer Portal (no bot or OAuth needed) and paste its 17–22 digit Application ID.</span>
          </div>
          <div class="discord-appid-controls">
            <input type="text" id="settingDiscordAppId" class="discord-appid-input" value="${esc(s.discordAppId || '')}" placeholder="1234567890123456789" spellcheck="false" inputmode="numeric">
            <button type="button" id="saveDiscordAppIdBtn" class="ghostbtn" style="padding:7px 12px;border-radius:8px;font-weight:700">Save ID</button>
            <button type="button" id="refreshDiscordBtn" class="ghostbtn" style="padding:7px 12px;border-radius:8px">Reconnect</button>
            <button type="button" id="openDiscordPortalBtn" class="ghostbtn" style="padding:7px 12px;border-radius:8px">Developer Portal</button>
          </div>
        </div>
        <div style="height:1px;background:var(--line);margin:4px 0"></div>
        <div class="discord-subtoggles">
          <label class="eq-checkbox-label">
            <input type="checkbox" id="settingDiscordTimestamps" ${s.discordShowTimestamps !== false ? 'checked' : ''}>
            <span>Show Track Progress Timer</span>
          </label>
          <label class="eq-checkbox-label">
            <input type="checkbox" id="settingDiscordPaused" ${s.discordShowWhenPaused ? 'checked' : ''}>
            <span>Show Presence When Paused</span>
          </label>
          <label class="eq-checkbox-label">
            <input type="checkbox" id="settingDiscordButtons" ${s.discordShowButtons !== false ? 'checked' : ''}>
            <span>Show Listen / Download Buttons</span>
          </label>
        </div>
      </div>

      <div class="settings-card">
        <h3>${icon('download')} App Updates</h3>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Check for updates automatically</span>
            <span class="settings-desc" id="updateSupportText">Checks GitHub Releases at startup and every 6 hours. Update prompts let you install now or later.</span>
          </div>
          <label class="eq-checkbox-label">
            <input type="checkbox" id="settingAutoUpdate" ${autoUpdate ? 'checked' : ''}>
            <span>Enabled</span>
          </label>
        </div>
        <div class="settings-row" style="margin-top:10px">
          <span class="settings-desc" id="updateDetailText">Automatic updates download quietly in the background so your music is never interrupted, and install when you exit.</span>
          <button class="ghostbtn" id="checkUpdatesBtn" style="padding:7px 14px;border-radius:999px">Check now</button>
        </div>
      </div>

      <div class="settings-card">
        <h3>${icon('download')} Storage & Offline Music</h3>
        <div class="settings-row">
          <div class="settings-label">
            <span class="settings-title">Offline Music Folder</span>
            <span class="settings-desc">Downloaded tracks are stored in high-fidelity format with artwork in Music/My Music</span>
          </div>
          <button class="dl-folder-btn" data-action="dl-open-folder">${icon('folder')} Open Folder</button>
        </div>
      </div>

      <div class="settings-card" style="border:1px solid rgba(139, 92, 246, 0.3); background: linear-gradient(135deg, rgba(139, 92, 246, 0.08), rgba(6, 182, 212, 0.05));">
        <div style="display:flex;align-items:center;justify-content:space-between;gap:16px;flex-wrap:wrap">
          <div>
            <div style="display:flex;align-items:center;gap:8px;margin-bottom:4px">
              <span style="background:rgba(139, 92, 246, 0.2);color:#c4b5fd;font-weight:700;font-size:11px;padding:2px 8px;border-radius:999px;border:1px solid rgba(139, 92, 246, 0.4)">v1.5.0-beta.1 BETA</span>
              <h3 style="margin:0;font-size:15px;font-weight:700">What's New in MyMusic</h3>
            </div>
            <p class="settings-desc" style="margin:0">Full Liquid Glass UI/UX shell with structured YouTube Music &amp; BitChord Home shelves (Speed Dial, Quick Picks, Carousels, Moods), clean daily Hero Banner without Now Playing conflict, click-through Floating Game HUD, Music / Offline toggle, outline-free Sinhala/Tamil/Hindi lyrics with offline Romanizer, dynamic contrast ink theming, and single-fire 50% AutoMix handoff.</p>
          </div>
          <button id="relaunchIntroBtn" class="primarybtn" style="background:linear-gradient(135deg,#7c3aed,#06b6d4);color:#fff;font-weight:600;padding:8px 18px;border-radius:999px;border:none;cursor:pointer;display:inline-flex;align-items:center;gap:6px">
            <svg class="ic" viewBox="0 0 24 24" fill="currentColor" style="width:16px;height:16px"><polygon points="5 3 19 12 5 21 5 3"/></svg> Watch Premiere Intro
          </button>
        </div>
      </div>
    </div>
  `, opts);

  const outputSel = $('#settingAudioOutput');
  if (outputSel) {
    outputSel.addEventListener('change', async (e) => {
      await setAudioOutputDevice(e.target.value, true);
      toast('Audio output device updated');
    });
  }
  const testOutputBtn = $('#testOutputBtn');
  if (testOutputBtn) {
    testOutputBtn.addEventListener('click', () => {
      playTestChime();
    });
  }

  const customWpBtn = $('#customWpBtn');
  if (customWpBtn) {
    customWpBtn.addEventListener('click', () => {
      const url = $('#customWpInput').value.trim();
      settings().wallpaper = url;
      applyWallpaper();
      mutate({ type: 'settings.set', patch: { wallpaper: url } });
      toast('Wallpaper applied');
    });
  }

  const relaunchIntroBtn = $('#relaunchIntroBtn');
  if (relaunchIntroBtn) {
    relaunchIntroBtn.onclick = () => {
      if (typeof window.openV117Intro === 'function') {
        window.openV117Intro({ force: true });
      }
    };
  }

  wireAccountSyncCardHandlers();

  const wpDimInput = $('#wpDimInput');
  const wpDimVal = $('#wpDimVal');
  if (wpDimInput && wpDimVal) {
    wpDimInput.addEventListener('input', (e) => {
      const val = parseInt(e.target.value, 10);
      wpDimVal.textContent = val + '%';
      settings().wallpaperDim = val;
      applyWallpaper();
      mutate({ type: 'settings.set', patch: { wallpaperDim: val } });
    });
  }

  const trayCheck = $('#settingCloseToTray');
  if (trayCheck) {
    trayCheck.addEventListener('change', (e) => {
      settings().closeToTray = !!e.target.checked;
      mutate({ type: 'settings.set', patch: { closeToTray: settings().closeToTray } });
      toast('Close to tray ' + (settings().closeToTray ? 'enabled' : 'disabled'));
    });
  }

  const updateCheck = $('#settingAutoUpdate');
  if (updateCheck) {
    updateCheck.addEventListener('change', (e) => {
      const enabled = !!e.target.checked;
      settings().autoUpdate = enabled;
      mutate({ type: 'settings.set', patch: { autoUpdate: enabled } });
      toast(`Automatic update checks ${enabled ? 'enabled' : 'disabled'}`);
      if (enabled) call('updates:check', { manual: false }).catch((err) => console.warn('Update check failed:', err.message));
    });
  }

  const lyricsStyleSel = $('#settingLyricsStyle');
  if (lyricsStyleSel) {
    lyricsStyleSel.addEventListener('change', (e) => {
      setLyricsStyle(e.target.value);
    });
  }

  const setLegacyModeState = async (enable) => {
    const next = !!enable;
    settings().legacyMode = next;
    applyUiThemeMode(next);
    updateSettingsUiExperienceCard();
    await mutate({ type: 'settings.set', patch: { legacyMode: next } });
    toast(next ? 'Legacy Mode enabled (Classic UI & Old Lyrics)' : 'Liquid Glass UI & Dynamic Lyrics Studio enabled');
  };
  const legacyModeToggle = $('#legacyModeToggle');
  if (legacyModeToggle) {
    legacyModeToggle.addEventListener('change', (e) => {
      setLegacyModeState(e.target.checked);
    });
  }
  const legacyModeBtn = $('#legacyModeBtn');
  if (legacyModeBtn) {
    legacyModeBtn.addEventListener('click', () => {
      setLegacyModeState(!isLegacyMode());
    });
  }

  const lowResourceToggle = $('#lowResourceToggle');
  if (lowResourceToggle) {
    lowResourceToggle.addEventListener('change', async (e) => {
      const enabled = !!e.target.checked;
      applyLowResourceMode(enabled);
      await mutate({ type: 'settings.set', patch: { lowResourceMode: enabled } });
      toast('Low Resource Mode ' + (enabled ? 'enabled' : 'disabled'));
    });
  }

  const audioQualitySel = $('#settingAudioQuality');
  if (audioQualitySel) {
    audioQualitySel.addEventListener('change', async (e) => {
      const nextPref = ['auto', 'low', 'medium', 'high'].includes(e.target.value) ? e.target.value : 'auto';
      settings().audioQuality = nextPref;
      await mutate({ type: 'settings.set', patch: { audioQuality: nextPref } });
      refreshNetworkQuality();
      updateNetworkUiStatus();
      automixS.preloadedId = null;
      automixS.preloadedPos = -1;
      scheduleQueuePreCache();
      toast('Audio quality: ' + (nextPref === 'auto' ? 'Auto (Adaptive)' : formatQualityTierLabel(nextPref)));
    });
  }

  const preCacheSel = $('#settingPreCacheCount');
  if (preCacheSel) {
    preCacheSel.addEventListener('change', async (e) => {
      const val = Number(e.target.value);
      const count = val <= 0 ? 0 : (val >= 8 ? 10 : 5);
      settings().preCacheCount = count;
      await mutate({ type: 'settings.set', patch: { preCacheCount: count } });
      if (count <= 0) cancelQueuePreCache();
      else scheduleQueuePreCache();
      updateNetworkUiStatus();
      toast(count <= 0 ? 'Queue pre-cache turned off' : `Pre-caching next ${count} songs`);
    });
  }

  const clearPreCacheBtn = $('#clearPreCacheBtn');
  if (clearPreCacheBtn) {
    clearPreCacheBtn.addEventListener('click', async () => {
      cancelQueuePreCache();
      await call('ytm:precache-clear').catch(() => {});
      updateNetworkUiStatus();
      toast('Cleared audio pre-cache');
    });
  }

  updateNetworkUiStatus();
  syncProxyNetworkStats().catch(() => {});

  const checkUpdatesBtn = $('#checkUpdatesBtn');
  if (checkUpdatesBtn) {
    checkUpdatesBtn.addEventListener('click', async () => {
      if (checkUpdatesBtn.dataset.hasAction === 'restart') return;
      checkUpdatesBtn.disabled = true;
      checkUpdatesBtn.textContent = 'Checking…';
      try { await call('updates:check', { manual: true }); }
      catch (err) { toast(err.message || 'Update check failed'); }
      finally {
        checkUpdatesBtn.disabled = false;
        checkUpdatesBtn.textContent = 'Check now';
        updateSettingsUpdateCard();
      }
    });
    call('updates:get-status').then((status) => {
      if (!status.supported) {
        checkUpdatesBtn.disabled = true;
        checkUpdatesBtn.title = 'Automatic updates are available only in the installed Windows Setup version';
        const note = $('#updateSupportText');
        if (note) note.textContent = 'Update checks are active in the installed Windows Setup version. Portable, ZIP, and development builds cannot self-update.';
        return;
      }
      updateSettingsUpdateCard();
    }).catch(() => {});
  }

  const ambientCheck = $('#ambientColorsToggle');
  if (ambientCheck) {
    ambientCheck.addEventListener('change', (e) => {
      const on = !!e.target.checked;
      settings().ambientColors = on;
      if (on) settings().accentHue = 'auto';
      mutate({ type: 'settings.set', patch: { ambientColors: on, accentHue: on ? 'auto' : settings().accentHue } });
      accCache.clear();
      if (on) {
        const cur = curTrack();
        applyAccent(cur ? cur.thumb : null);
      } else {
        const fixedHue = settings().accentHue !== 'auto' && settings().accentHue != null
          ? settings().accentHue : ACC_DEFAULT_HUE;
        setHue(fixedHue === 'auto' ? ACC_DEFAULT_HUE : fixedHue);
      }
      updateSettingsAppearanceUi();
      toast('Ambient colors ' + (on ? 'on' : 'off'));
    });
  }

  const settingAutomixToggle = $('#settingAutomix');
  const settingAutomixDuration = $('#settingAutomixDuration');
  const settingAutomixSlider = $('#settingAutomixSlider');
  const settingAutomixVal = $('#settingAutomixVal');
  const settingAutomixHint = $('#settingAutomixHint');
  const settingAutomixSliderRow = $('#settingAutomixSliderRow');

  if (settingAutomixToggle) {
    settingAutomixToggle.addEventListener('change', (e) => {
      const enabled = !!e.target.checked;
      settings().automix = enabled;
      mutate({ type: 'settings.set', patch: { automix: enabled } });
      if (settingAutomixSliderRow) {
        settingAutomixSliderRow.style.opacity = enabled ? '1' : '0.5';
        settingAutomixSliderRow.style.pointerEvents = enabled ? 'auto' : 'none';
      }
      updateShuffleRepeatBtns();
      const durLabel = (!settings().automixDuration || settings().automixDuration === 'auto') ? 'Auto (Best Mix)' : `${settings().automixDuration}s`;
      toast('AutoMix ' + (enabled ? `enabled (Apple Music ${durLabel})` : 'disabled'));
    });
  }

  if (settingAutomixDuration) {
    settingAutomixDuration.addEventListener('change', (e) => {
      const val = e.target.value;
      if (val === 'auto') {
        settings().automixDuration = 'auto';
        if (settingAutomixVal) settingAutomixVal.textContent = 'Auto';
        if (settingAutomixSlider) settingAutomixSlider.value = 6;
        if (settingAutomixHint) settingAutomixHint.textContent = 'Best Mix dynamically tunes transition duration between 4.0s and 8.5s based on track BPM and length';
      } else if (val !== 'custom') {
        const secs = Math.max(1, Math.min(15, parseInt(val, 10) || 6));
        settings().automixDuration = secs;
        settings().crossfadeDuration = secs;
        if (settingAutomixVal) settingAutomixVal.textContent = secs + 's';
        if (settingAutomixSlider) settingAutomixSlider.value = secs;
        if (settingAutomixHint) settingAutomixHint.textContent = `Transition length fixed at ${secs}s`;
      }
      mutate({ type: 'settings.set', patch: { automixDuration: settings().automixDuration, crossfadeDuration: settings().crossfadeDuration } });
      updateShuffleRepeatBtns();
    });
  }

  if (settingAutomixSlider && settingAutomixVal) {
    settingAutomixSlider.addEventListener('input', (e) => {
      const secs = Math.round(parseFloat(e.target.value));
      settingAutomixVal.textContent = secs + 's';
      settings().automixDuration = secs;
      settings().crossfadeDuration = secs;
      if (settingAutomixDuration) {
        settingAutomixDuration.value = [1, 3, 5, 6, 8, 10, 12, 15].includes(secs) ? String(secs) : 'custom';
      }
      if (settingAutomixHint) settingAutomixHint.textContent = `Transition length fixed at ${secs}s`;
      mutate({ type: 'settings.set', patch: { automixDuration: secs, crossfadeDuration: secs } });
      updateShuffleRepeatBtns();
    });
  }

  // Discord Rich Presence settings wiring
  if (typeof updateDiscordSettingsStatusUi === 'function') {
    updateDiscordSettingsStatusUi(S.presenceStatus);
    call('presence:get-status').then((st) => {
      if (st) {
        S.presenceStatus = st;
        updateDiscordSettingsStatusUi(st);
      }
    }).catch(() => {});
  }

  const discordToggle = $('#settingDiscordPresence');
  if (discordToggle) {
    discordToggle.addEventListener('change', async (e) => {
      const enabled = !!e.target.checked;
      settings().discordPresence = enabled;
      await mutate({ type: 'settings.set', patch: { discordPresence: enabled } });
      syncPresence();
      toast('Discord Rich Presence ' + (enabled ? 'enabled' : 'disabled'));
    });
  }

  const discordAppInput = $('#settingDiscordAppId');
  const saveDiscordAppBtn = $('#saveDiscordAppIdBtn');
  if (discordAppInput && saveDiscordAppBtn) {
    const saveAppId = async () => {
      const cleaned = String(discordAppInput.value || '').replace(/\s+/g, '');
      if (cleaned !== '' && !/^\d{17,22}$/.test(cleaned)) {
        toast('Discord Application ID must be 17–22 digits');
        return;
      }
      discordAppInput.value = cleaned;
      settings().discordAppId = cleaned;
      await mutate({ type: 'settings.set', patch: { discordAppId: cleaned } });
      const st = await call('presence:refresh').catch(() => null);
      if (st) {
        S.presenceStatus = st;
        updateDiscordSettingsStatusUi(st);
      }
      syncPresence();
      toast(cleaned ? 'Saved Discord Application ID' : 'Cleared Discord Application ID');
    };
    saveDiscordAppBtn.addEventListener('click', saveAppId);
    discordAppInput.addEventListener('keydown', (e) => {
      if (e.key === 'Enter') saveAppId();
    });
  }

  const refreshDiscordBtn = $('#refreshDiscordBtn');
  if (refreshDiscordBtn) {
    refreshDiscordBtn.addEventListener('click', async () => {
      refreshDiscordBtn.disabled = true;
      refreshDiscordBtn.textContent = 'Connecting…';
      try {
        const st = await call('presence:refresh');
        if (st) {
          S.presenceStatus = st;
          updateDiscordSettingsStatusUi(st);
        }
        syncPresence();
      } catch (err) {
        toast('Discord refresh failed: ' + (err.message || err));
      } finally {
        refreshDiscordBtn.disabled = false;
        refreshDiscordBtn.textContent = 'Reconnect';
      }
    });
  }

  const openDiscordPortalBtn = $('#openDiscordPortalBtn');
  if (openDiscordPortalBtn) {
    openDiscordPortalBtn.addEventListener('click', () => {
      call('app:open-external', { url: 'https://discord.com/developers/applications' }).catch((err) => {
        toast('Could not open browser: ' + (err.message || err));
      });
    });
  }

  const bindDiscordBool = (id, key, label) => {
    const el = $('#' + id);
    if (!el) return;
    el.addEventListener('change', async (e) => {
      settings()[key] = !!e.target.checked;
      await mutate({ type: 'settings.set', patch: { [key]: settings()[key] } });
      syncPresence();
      toast(label + (settings()[key] ? ' enabled' : ' disabled'));
    });
  };
  bindDiscordBool('settingDiscordTimestamps', 'discordShowTimestamps', 'Discord progress timer');
  bindDiscordBool('settingDiscordPaused', 'discordShowWhenPaused', 'Discord paused status');
  bindDiscordBool('settingDiscordButtons', 'discordShowButtons', 'Discord action buttons');
}

function updateDiscordSettingsStatusUi(status) {
  const badge = $('#discordStatusBadge');
  const textEl = $('#discordStatusText');
  if (!badge && !textEl) return;
  const st = status || { state: 'off', user: null, message: null };
  const state = st.state || 'off';
  const labels = {
    'connected': st.user ? `Connected as ${st.user}` : 'Connected to Discord',
    'connecting': 'Connecting to Discord…',
    'needs-id': 'Setup Needed',
    'no-discord': 'Discord Not Running',
    'rejected': 'Invalid App ID',
    'off': 'Disabled'
  };
  if (badge) {
    badge.dataset.state = state;
    badge.textContent = labels[state] || 'Disconnected';
  }
  if (textEl) {
    textEl.textContent = st.message || (
      state === 'connected'
        ? 'Sharing your active song, album art, and playback progress on Discord'
        : 'Show your currently playing song, artist, album artwork, and progress timer on your Discord profile'
    );
  }
}

function syncTaskbarTray() {
  const t = curTrack();
  call('player:status', {
    playing: S.playing && !audio.paused,
    title: t ? t.title : '',
    artist: t ? t.artist : ''
  }).catch(() => {});
}



// =========================================================================
// MY MUSIC LIQUID GLASS V2 — DESKTOP SHELL, HOME, VIEWS & HUD SYNC
// =========================================================================
let tabDynRenderer = null;
let _lastHudSyncAt = 0;

const DESKTOP_CURATED_SEED_TRACKS = [
  {
    id: '4NRXx6U8ABQ',
    title: 'Blinding Lights',
    artist: 'The Weeknd',
    album: 'After Hours',
    duration: 200,
    thumb: 'https://i.ytimg.com/vi/4NRXx6U8ABQ/maxresdefault.jpg',
    tagline: 'LATE NIGHT VIBES • AUTOMIX'
  },
  {
    id: 'TUVcZfQe-Kw',
    title: 'Levitating',
    artist: 'Dua Lipa',
    album: 'Future Nostalgia',
    duration: 203,
    thumb: 'https://i.ytimg.com/vi/TUVcZfQe-Kw/maxresdefault.jpg',
    tagline: 'ORCHID POP • LOSSLESS'
  },
  {
    id: 'GCdwKhTtNNw',
    title: 'Sweater Weather',
    artist: 'The Neighbourhood',
    album: 'I Love You.',
    duration: 240,
    thumb: 'https://i.ytimg.com/vi/GCdwKhTtNNw/maxresdefault.jpg',
    tagline: 'MIDNIGHT DRIVE • SYNCED LYRICS'
  },
  {
    id: 'xpVfcZ0ZcFM',
    title: "God's Plan",
    artist: 'Drake',
    album: 'Scorpion',
    duration: 199,
    thumb: 'https://i.ytimg.com/vi/xpVfcZ0ZcFM/maxresdefault.jpg',
    tagline: 'STUDIO BASS • 8D READY'
  }
];

function applyThemeMode(mode, opts = { save: true }) {
  const next = mode === 'light' ? 'light' : 'dark';
  S.themeMode = next;
  const isLight = next === 'light' && !isLegacyMode();
  document.body.classList.toggle('theme-light', isLight);
  document.body.classList.toggle('theme-dark', !isLight);
  const btn = $('#btnThemeToggle');
  if (btn) {
    btn.innerHTML = `${isLight ? icon('moon') : icon('sun')}<span>${isLight ? 'Light' : 'Dark'}</span>`;
  }
  if (opts && opts.save !== false && settings()) {
    settings().themeMode = next;
    mutate({ type: 'settings.set', patch: { themeMode: next } }).catch(() => {});
  }
  const curHue = settings()?.accentHue !== 'auto' && settings()?.accentHue != null
    ? settings().accentHue
    : (vizS.targetHue || ACC_DEFAULT_HUE);
  setHue(curHue);
}

function toggleThemeMode() {
  applyThemeMode(S.themeMode === 'light' ? 'dark' : 'light', { save: true });
}

async function refreshOfflineSummary() {
  try {
    const res = await call('download:summary');
    if (res && Array.isArray(res.items)) {
      S.offlineSummary = res;
      if (S.user && res.items.length && S.store && settings()) {
        const existingIds = new Set((settings().cloudSavedTracks || []).map(x => x && x.id));
        const missing = res.items.filter(x => x && x.id && !existingIds.has(x.id));
        if (missing.length) {
          const mergedSaved = [
            ...missing.map(t => ({ id: t.id, title: t.title, artist: t.artist || '', album: t.album || '', duration: t.duration || 0, thumb: t.thumb || '', savedAt: Date.now() })),
            ...(settings().cloudSavedTracks || [])
          ].slice(0, 250);
          settings().cloudSavedTracks = mergedSaved;
          mutate({ type: 'settings.set', patch: { cloudSavedTracks: mergedSaved } }).catch(() => {});
        }
      }
      return res;
    }
  } catch {}
  try {
    const list = await call('download:list');
    const items = Array.isArray(list) ? list : [];
    const totalBytes = items.reduce((a, b) => a + (Number(b.sizeBytes) || 0), 0);
    S.offlineSummary = { items, totalBytes, dir: 'Music/My Music' };
  } catch {}
  return S.offlineSummary;
}

function isTrackOffline(t) {
  if (!t) return false;
  if (t.isOffline || t.localPath) return true;
  return (S.offlineSummary?.items || []).some(d => d.id === t.id || (t.path && d.path === t.path));
}

function setContentFilter(nextFilter) {
  const f = nextFilter === 'offline' ? 'offline' : 'music';
  S.contentFilter = f;
  if (settings()) {
    settings().contentFilter = f;
    mutate({ type: 'settings.set', patch: { contentFilter: f } }).catch(() => {});
  }
  $$('#contentFilterToggle .sf-seg-btn').forEach(btn => {
    btn.classList.toggle('active', btn.dataset.filter === f);
  });
  S.homeCarouselIdx = 0;
  refreshOfflineSummary().then(() => {
    if (S.view === 'home' || S.view === 'new' || S.view === 'library') render();
  });
}

async function downloadTrackAction(track) {
  if (!track || !track.id) return;
  if (isTrackOffline(track)) {
    toast('Already saved in Music/My Music');
    return;
  }
  toast(`Downloading "${track.title}" to Music/My Music…`);
  try {
    await call('download:start', { track });
    await refreshOfflineSummary();
    toast(`Saved "${track.title}" to Music/My Music`);
    if (S.view === 'home' || S.view === 'library') rerenderKeepScroll();
  } catch (err) {
    toast('Download failed: ' + ((err && err.message) || err));
  }
}

function getLocalDayKey() {
  const d = new Date();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${d.getFullYear()}-${m}-${day}`;
}

function getDailyRotationIndex(len, dayKey) {
  if (!len || len <= 1) return 0;
  let hash = 0;
  for (let i = 0; i < dayKey.length; i++) {
    hash = ((hash * 31) + dayKey.charCodeAt(i)) >>> 0;
  }
  return hash % len;
}

function getFilteredHomeTracks() {
  const offlineItems = (S.offlineSummary && S.offlineSummary.items) ? S.offlineSummary.items : [];
  if (S.contentFilter === 'offline') {
    return offlineItems.map(t => ({ ...t, isOffline: true, tagline: 'OFFLINE HI-FI · MUSIC/MY MUSIC' }));
  }
  const dayKey = getLocalDayKey();
  S.homeDailyDateKey = dayKey;
  const stats = (S.store && S.store.playStats) || {};
  const topArtists = Object.entries(stats.artists || {}).sort((a, b) => (b[1].plays || 0) - (a[1].plays || 0));
  const topTracksEntries = Object.entries(stats.tracks || {}).sort((a, b) => (b[1].plays || 0) - (a[1].plays || 0));
  const topArtistName = topArtists[0] ? topArtists[0][0] : '';
  const activityTag = topArtistName
    ? `DAILY MIX · INSPIRED BY ${topArtistName.toUpperCase()}`
    : ((S.store?.recent?.length || S.store?.favorites?.length) ? 'YOUR DAILY ROTATION · PERSONALIZED' : 'DAILY FEATURED MIX · AUTOMIX');

  const seen = new Set();
  const pool = [];
  const pushUnique = (t, tag) => {
    if (!t || !t.id || seen.has(t.id)) return;
    seen.add(t.id);
    pool.push({ ...t, isOffline: isTrackOffline(t), tagline: tag || t.tagline || activityTag });
  };

  for (const [, st] of topTracksEntries.slice(0, 6)) {
    pushUnique({ id: st.id, title: st.title, artist: st.artist, thumb: st.thumb, duration: st.duration, artistId: st.artistId }, activityTag);
  }
  for (const t of (S.store?.favorites || []).slice(0, 6)) pushUnique(t, 'LIKED DAILY MIX · FAVORITES');
  for (const t of (S.store?.recent || []).slice(0, 6)) pushUnique(t, activityTag);
  for (const t of (S.homeOnlinePool || [])) pushUnique(t, activityTag);
  for (const t of DESKTOP_CURATED_SEED_TRACKS) pushUnique(t, activityTag);

  if (pool.length > 2) {
    const rot = getDailyRotationIndex(Math.min(pool.length, 6), dayKey);
    return [...pool.slice(rot), ...pool.slice(0, rot)];
  }
  return pool;
}

function buildHeroShowcaseItems(opts = {}) {
  const isOffline = S.contentFilter === 'offline';
  const activeId = curTrack()?.id || '';
  if (isOffline) {
    const offlineTracks = getFilteredHomeTracks();
    const filtered = (activeId && offlineTracks.length > 1)
      ? offlineTracks.filter(t => t.id !== activeId)
      : offlineTracks;
    return filtered.slice(0, 8);
  }

  const dayKey = getLocalDayKey();
  const moodKey = String(S.homeActiveMoodLabel || 'All').toLowerCase();
  const bundleSig = (S.homeBundle?.shelves || [])
    .map(s => (s.playlists?.[0]?.id || '') + ':' + (s.albums?.[0]?.id || ''))
    .filter(x => x !== ':')
    .join(',');
  const ctxKey = `${dayKey}:music:${moodKey}:${bundleSig}`;
  if (!opts.forceRefresh && S.homeHeroCtxKey === ctxKey && Array.isArray(S.homeCarouselList) && S.homeCarouselList.length) {
    const kept = S.homeCarouselList.filter(item => item && item.id && item.id !== activeId);
    if (kept.length >= 2) return kept;
  }
  if (S.homeHeroCtxKey !== ctxKey) {
    S.homeCarouselIdx = 0;
    S._manualCarouselPicked = false;
  }

  const hiddenSet = new Set(settings()?.homeHiddenIds || []);
  const seen = new Set();
  const collectionPicks = [];
  const trackPicks = [];

  for (const sh of (S.homeBundle?.shelves || [])) {
    const shStrap = sh.strapline ? String(sh.strapline).toUpperCase() : '';
    for (const pl of (sh.playlists || []).slice(0, 2)) {
      if (!pl || !pl.id || hiddenSet.has(pl.id) || seen.has(pl.id)) continue;
      seen.add(pl.id);
      collectionPicks.push({
        id: pl.id,
        kind: 'playlist',
        type: 'playlist',
        title: pl.title,
        artist: pl.owner || sh.title || 'YouTube Music Mix',
        album: sh.title || '',
        thumb: pl.thumb || '',
        tagline: shStrap ? `YOUTUBE MUSIC · ${shStrap}` : `YOUTUBE MUSIC · ${String(sh.title || 'FEATURED MIX').toUpperCase()}`
      });
    }
    for (const al of (sh.albums || []).slice(0, 2)) {
      if (!al || !al.id || hiddenSet.has(al.id) || seen.has(al.id)) continue;
      seen.add(al.id);
      collectionPicks.push({
        id: al.id,
        kind: 'album',
        type: 'album',
        title: al.title,
        artist: al.artist || 'New Release',
        album: al.year ? `${al.year} Album` : 'Album',
        thumb: al.thumb || '',
        tagline: shStrap ? `YOUTUBE MUSIC · ${shStrap}` : `YOUTUBE MUSIC · ${String(sh.title || 'NEW RELEASE').toUpperCase()}`
      });
    }
    if (collectionPicks.length >= 5) break;
  }

  for (const t of getFilteredHomeTracks()) {
    if (!t || !t.id || t.id === activeId || hiddenSet.has(t.id) || seen.has(t.id)) continue;
    seen.add(t.id);
    trackPicks.push({
      ...t,
      kind: t.type === 'video' ? 'video' : 'song',
      tagline: t.tagline || 'YOUTUBE MUSIC · QUICK PICK'
    });
    if (trackPicks.length >= 8) break;
  }

  const out = [];
  const maxLen = Math.max(collectionPicks.length, trackPicks.length);
  for (let i = 0; i < maxLen && out.length < 8; i++) {
    if (i < collectionPicks.length) out.push(collectionPicks[i]);
    if (out.length < 8 && i < trackPicks.length) out.push(trackPicks[i]);
  }
  S.homeHeroCtxKey = ctxKey;
  return out;
}

function syncHomeWithActiveTrack() {
  // Hero Banner stays completely independent of Now Playing; never hijack or show NOW PLAYING there.
  if (isLegacyMode() || S.view !== 'home') return;
}

function pauseHomeCarouselAutoScroll(ms = 12000) {
  S.homeCarouselPausedUntil = Date.now() + ms;
}

function startHomeCarouselAutoScroll() {
  if (S.homeCarouselTimer) {
    clearInterval(S.homeCarouselTimer);
    S.homeCarouselTimer = null;
  }
  S.homeCarouselTimer = setInterval(() => {
    if (S.view !== 'home' || isLegacyMode() || document.hidden) return;
    if (Date.now() < (S.homeCarouselPausedUntil || 0)) return;
    const today = getLocalDayKey();
    if (S.homeDailyDateKey && S.homeDailyDateKey !== today) {
      S.homeDailyDateKey = today;
      renderLiquidHome();
      return;
    }
    const list = S.homeCarouselList || [];
    if (list.length <= 1) return;
    S.homeCarouselIdx = (S.homeCarouselIdx + 1) % list.length;
    updateHomeHeroAndCarouselDom();
    const cur = list[S.homeCarouselIdx];
    if (cur && !curTrack()) applyAccent(cur.thumb);
  }, 5500);
}

function stepHomeCarousel(delta) {
  const list = S.homeCarouselList || [];
  if (!list.length) return;
  pauseHomeCarouselAutoScroll();
  S._manualCarouselPicked = true;
  S.homeCarouselIdx = (S.homeCarouselIdx + delta + list.length) % list.length;
  const t = list[S.homeCarouselIdx];
  updateHomeHeroAndCarouselDom();
  if (t && !curTrack()) applyAccent(t.thumb);
}

function setHomeCarouselIndex(idx) {
  const list = S.homeCarouselList || [];
  if (!list.length) return;
  pauseHomeCarouselAutoScroll();
  S._manualCarouselPicked = true;
  S.homeCarouselIdx = Math.max(0, Math.min(list.length - 1, idx));
  const t = list[S.homeCarouselIdx];
  updateHomeHeroAndCarouselDom();
  if (t && !curTrack()) applyAccent(t.thumb);
}

function updateHomeHeroAndCarouselDom() {
  const list = S.homeCarouselList || [];
  if (!list.length) return;
  const idx = Math.max(0, Math.min(list.length - 1, S.homeCarouselIdx));
  const cur = list[idx];

  const hero = $('#homeHeroBanner');
  if (hero && cur) {
    const isCollection = cur.kind === 'playlist' || cur.kind === 'album';
    const bg = hero.querySelector('.piestream-hero-bg');
    if (bg && cur.thumb) bg.src = upgradeThumbUrl(cur.thumb, true);
    const tag = hero.querySelector('.piestream-hero-tagline');
    if (tag) tag.textContent = cur.tagline || (S.contentFilter === 'offline' ? 'OFFLINE HI-FI · MUSIC/MY MUSIC' : 'YOUTUBE MUSIC · FEATURED');
    const title = hero.querySelector('.piestream-hero-title');
    if (title) title.textContent = cur.title || 'My Music';
    const sub = hero.querySelector('.piestream-hero-sub');
    if (sub) sub.textContent = [cur.artist, cur.album, !isCollection && cur.duration ? fmtDur(cur.duration) : ''].filter(Boolean).join(' · ') || 'Stream or download lossless audio';
    const playBtn = hero.querySelector('.hero-play-pill');
    if (playBtn) {
      const label = cur.kind === 'playlist' ? 'PLAY MIX' : (cur.kind === 'album' ? 'PLAY ALBUM' : 'PLAY NOW');
      playBtn.innerHTML = `${icon('play')} <span>${label}</span>`;
    }
    const openBtn = hero.querySelector('[data-action="hero-open"]');
    if (openBtn) openBtn.classList.toggle('hidden', !isCollection);
    const favBtn = hero.querySelector('[data-action="hero-fav"]');
    if (favBtn) {
      favBtn.classList.toggle('hidden', isCollection);
      const liked = !isCollection && isFav(cur);
      favBtn.classList.toggle('liked', liked);
      favBtn.innerHTML = icon('heart', liked ? 'filled' : '');
    }
    const dlBtn = hero.querySelector('[data-action="hero-download"]');
    if (dlBtn) {
      dlBtn.classList.toggle('hidden', isCollection);
      const dl = !isCollection && isTrackOffline(cur);
      dlBtn.classList.toggle('downloaded', dl);
      dlBtn.innerHTML = icon(dl ? 'check' : 'download');
    }
  }

  const dots = $('#homeCarouselDots');
  if (dots) {
    dots.innerHTML = list.map((_, i) =>
      `<button type="button" class="peek-dot ${i === idx ? 'active' : ''}" data-action="carousel-dot" data-idx="${i}" aria-label="Featured pick ${i + 1}"></button>`
    ).join('');
  }
}

function renderYouMayAlsoLikeRow(t, listKey, i) {
  const liked = isFav(t);
  const offline = isTrackOffline(t);
  const playing = curTrack()?.id === t.id;
  const imgUrl = t.thumb ? upgradeThumbUrl(t.thumb, true) : '';
  return `<div class="yml-row ${playing ? 'playing' : ''}" data-list="${esc(listKey)}" data-idx="${i}" data-tid="${esc(t.id)}">
    ${imgUrl ? `<img class="yml-art" src="${esc(imgUrl)}" alt="" loading="lazy" decoding="async">` : `<div class="yml-art" style="display:grid;place-items:center;background:var(--bg3)">${icon('music')}</div>`}
    <div class="yml-meta">
      <div class="yml-name">${esc(t.title)}</div>
      <div class="yml-sub">${esc(t.artist || 'Unknown Artist')}${t.duration ? ' · ' + fmtDur(t.duration) : ''}</div>
    </div>
    <div class="yml-badges">
      <span class="yml-pill">LOSSLESS</span>
      <span class="yml-pill">LYRICS</span>
      <span class="yml-pill">AUTOMIX</span>
      ${offline ? '<span class="yml-pill is-offline">OFFLINE</span>' : ''}
    </div>
    <div class="yml-actions">
      <button type="button" class="yml-icon-btn rheart ${liked ? 'liked' : ''}" data-action="row-fav" title="Like">${icon('heart', liked ? 'filled' : '')}</button>
      <button type="button" class="yml-icon-btn ${offline ? 'is-dl-done' : ''}" data-action="row-download" title="${offline ? 'Saved in Music/My Music' : 'Download offline'}">${icon(offline ? 'check' : 'download')}</button>
    </div>
  </div>`;
}

function renderLiquidHome() {
  resetHomeInfiniteState();
  if (S.contentFilter !== 'offline' && !S.homeBundle) {
    const cached = readHomeCache();
    if (cached && cached.shelves?.length) S.homeBundle = cached;
  }
  const carouselTracks = buildHeroShowcaseItems();
  S.homeCarouselList = carouselTracks;
  if (S.homeCarouselIdx >= carouselTracks.length) S.homeCarouselIdx = 0;
  const activeHero = carouselTracks[S.homeCarouselIdx] || null;

  let html = '';
  if (!carouselTracks.length && S.contentFilter === 'offline') {
    html = `
      <div class="piestream-hero" id="homeHeroBanner">
        <div class="piestream-hero-scrim"></div>
        <div class="piestream-hero-content">
          <div class="piestream-hero-tagline">OFFLINE LIBRARY · MUSIC/MY MUSIC</div>
          <h1 class="piestream-hero-title">No offline songs yet</h1>
          <div class="piestream-hero-sub">Switch to Music to download songs or place audio files inside your Music/My Music folder.</div>
          <div class="piestream-hero-actions">
            <button type="button" class="hero-play-pill" data-action="set-content-filter" data-filter="music">${icon('music')} <span>Browse Music</span></button>
            <button type="button" class="ghostbtn" data-action="dl-open-folder" style="color:#fff;border-color:rgba(255,255,255,0.25);">${icon('folder')} Open Music/My Music</button>
          </div>
        </div>
      </div>
      <div class="yml-header"><h2 class="yml-title">You may also like</h2><span class="yml-lossless-tag">LOSSLESS</span></div>
      <div class="am-card" style="text-align:center;color:var(--muted);">No offline audio files found in Music/My Music.</div>`;
    set(html);
    return;
  }

  const isCollection = activeHero && (activeHero.kind === 'playlist' || activeHero.kind === 'album');
  const heroImg = activeHero?.thumb ? upgradeThumbUrl(activeHero.thumb, true) : '';
  const heroLiked = (!isCollection && activeHero) ? isFav(activeHero) : false;
  const heroDl = (!isCollection && activeHero) ? isTrackOffline(activeHero) : false;
  const heroPlayLabel = activeHero?.kind === 'playlist' ? 'PLAY MIX' : (activeHero?.kind === 'album' ? 'PLAY ALBUM' : 'PLAY NOW');

  html += `
    <section id="homeHeroBanner" class="piestream-hero">
      ${heroImg ? `<img class="piestream-hero-bg" src="${esc(heroImg)}" alt="">` : ''}
      <div class="piestream-hero-scrim"></div>
      <div class="piestream-hero-content">
        <div class="piestream-hero-top-meta">
          <div class="piestream-hero-tagline">${esc(activeHero?.tagline || (S.contentFilter === 'offline' ? 'OFFLINE HI-FI · MUSIC/MY MUSIC' : 'YOUTUBE MUSIC · FEATURED'))}</div>
          <button type="button" class="ghostbtn home-refresh-btn" data-action="home-refresh" title="Refresh daily suggestions" style="padding:5px 12px;font-size:11.5px;color:#fff;border-color:rgba(255,255,255,0.24);">${icon('sync')} Refresh Picks</button>
        </div>
        <h1 class="piestream-hero-title">${esc(activeHero?.title || 'My Music')}</h1>
        <div class="piestream-hero-sub">${esc([activeHero?.artist, activeHero?.album, !isCollection && activeHero?.duration ? fmtDur(activeHero.duration) : ''].filter(Boolean).join(' · '))}</div>
        <div class="piestream-hero-actions">
          <button type="button" class="hero-play-pill" data-action="hero-play">
            ${icon('play')} <span>${heroPlayLabel}</span>
          </button>
          <button type="button" class="hero-sec-btn ${isCollection ? '' : 'hidden'}" data-action="hero-open" title="View tracks">${icon('chevronRight')}</button>
          <button type="button" class="hero-sec-btn ${heroLiked ? 'liked' : ''} ${isCollection ? 'hidden' : ''}" data-action="hero-fav" title="Like">${icon('heart', heroLiked ? 'filled' : '')}</button>
          <button type="button" class="hero-sec-btn ${heroDl ? 'downloaded' : ''} ${isCollection ? 'hidden' : ''}" data-action="hero-download" title="${heroDl ? 'Saved Offline' : 'Download Offline'}">${icon(heroDl ? 'check' : 'download')}</button>
          ${carouselTracks.length > 1 ? `
            <div class="piestream-hero-nav">
              <button type="button" class="hero-sec-btn hero-nav-btn" data-action="carousel-prev" title="Previous pick" aria-label="Previous pick">${icon('chevronLeft')}</button>
              <div id="homeCarouselDots" class="peek-dots hero-inline-dots"></div>
              <button type="button" class="hero-sec-btn hero-nav-btn" data-action="carousel-next" title="Next pick" aria-label="Next pick">${icon('chevronRight')}</button>
            </div>
          ` : ''}
        </div>
      </div>
    </section>

    ${S.contentFilter !== 'offline' ? buildHomeMoodChipsHtml() : `<div class="home-mood-bar-wrap"><div class="home-mood-bar"><span class="home-mood-chip active">All Offline · Music/My Music</span></div><button type="button" class="ghostbtn home-customize-btn" data-action="open-home-customize" title="Reorder or hide Home shelves">${icon('grid')}<span>Home your way</span></button></div>`}

    <div id="homeShelvesContainer" class="home-shelves-stack">
      <div id="homeSpeedDial"></div>
      <div id="homeQuickPicks"></div>
      <div id="homeFeed"></div>
      <div id="homeMoodTiles"></div>
      <section class="yml-section"></section>
    </div>`;

  if (S.contentFilter !== 'offline') {
    html += `
      <div id="homeInfiniteSentinel" class="home-infinite-sentinel">
        <div id="homeInfiniteLoader" class="home-infinite-loader hidden">
          <div class="home-spinner"></div><span>Loading more songs &amp; mixes…</span>
        </div>
      </div>`;
  }

  set(html);
  updateHomeHeroAndCarouselDom();
  bindHomeCarouselSwipe();
  if (activeHero && !curTrack()) applyAccent(activeHero.thumb);
  startHomeCarouselAutoScroll();

  if (S.contentFilter === 'offline') {
    renderHomeShelvesIntoDom();
  } else {
    if (!S.homeBundle) {
      const cached = readHomeCache();
      if (cached && cached.shelves?.length) S.homeBundle = cached;
    }
    renderHomeShelvesIntoDom();
    loadRichHomeFeed({ showSkeleton: !S.homeBundle });
    setupHomeInfiniteScroll();
  }
}

function bindHomeCarouselSwipe() {
  const hero = $('#homeHeroBanner');
  if (!hero || hero._swipeBound) return;
  hero._swipeBound = true;
  let startX = null;
  hero.addEventListener('mouseenter', () => pauseHomeCarouselAutoScroll(15000));
  hero.addEventListener('pointerdown', (e) => {
    pauseHomeCarouselAutoScroll(15000);
    if (e.target.closest('button')) return;
    startX = e.clientX;
  });
  hero.addEventListener('pointerup', (e) => {
    if (startX === null) return;
    const dx = e.clientX - startX;
    startX = null;
    if (Math.abs(dx) >= 42) {
      stepHomeCarousel(dx < 0 ? 1 : -1);
    }
  });
}

async function loadLiquidHomeOnlineSuggestions() {
  const tok = S.homeTok;
  try {
    const { seeds, artists } = getTasteSeeds();
    const shelves = await call('ytm:home-suggestions', { seeds, artists, mood: 'all', page: 0 }).catch(() => []);
    if (tok !== S.homeTok || S.view !== 'home' || S.contentFilter === 'offline') return;
    const pool = [];
    for (const sh of (shelves || [])) {
      for (const s of (sh.songs || [])) pool.push(s);
    }
    if (pool.length) {
      S.homeOnlinePool = pool;
      if (!S._manualCarouselPicked) {
        const nextHero = buildHeroShowcaseItems({ forceRefresh: true });
        S.homeCarouselList = nextHero;
        const ymlTracks = getFilteredHomeTracks();
        S.lists['home-yml'] = ymlTracks;
        const ymlEl = $('.yml-list');
        if (ymlEl) ymlEl.innerHTML = ymlTracks.slice(0, 12).map((t, i) => renderYouMayAlsoLikeRow(t, 'home-yml', i)).join('');
        updateHomeHeroAndCarouselDom();
      }
    }
  } catch {}
}

// ---------- New Tab View (Unlimited Scroll Discovery) ----------
function resetNewInfiniteState(mood) {
  if (S.newInfinite && S.newInfinite.observer) {
    try { S.newInfinite.observer.disconnect(); } catch {}
  }
  S.newInfinite = {
    mood: mood || (S.homeInfinite && S.homeInfinite.mood) || 'all',
    page: 0,
    loadingMore: false,
    ytmExhausted: false,
    shelfIdx: 0,
    seenIds: new Set(),
    seenTitles: new Set(),
    observer: null
  };
}

async function loadMoreNewView() {
  if (S.view !== 'new' || S.contentFilter === 'offline' || !S.newInfinite || S.newInfinite.loadingMore) return;
  const state = S.newInfinite;
  const tok = S.viewTok;
  state.loadingMore = true;
  const loader = $('#newInfiniteLoader');
  if (loader) loader.classList.remove('hidden');

  try {
    let appendedHtml = '';
    if (!state.ytmExhausted && state.mood === 'all') {
      try {
        const res = await call('ytm:home-more');
        if (tok !== S.viewTok || S.view !== 'new') return;
        const shelves = (res && res.shelves) || [];
        if (!res || !res.hasMore || !shelves.length) state.ytmExhausted = true;
        for (const sh of shelves) {
          appendedHtml += renderShelfHtml(sh, state.shelfIdx++, state.seenIds, state.seenTitles);
        }
      } catch {
        state.ytmExhausted = true;
      }
    }

    if (!appendedHtml) {
      const { seeds, artists } = getTasteSeeds();
      const shelves = await call('ytm:home-suggestions', {
        seeds,
        artists,
        mood: state.mood,
        page: state.page + 1
      }).catch(() => []);
      if (tok !== S.viewTok || S.view !== 'new') return;
      for (const sh of (shelves || [])) {
        appendedHtml += renderShelfHtml(sh, state.shelfIdx++, state.seenIds, state.seenTitles);
      }
    }

    state.page++;
    const feed = $('#newFeed');
    if (feed && appendedHtml) {
      feed.insertAdjacentHTML('beforeend', appendedHtml);
    }
  } finally {
    state.loadingMore = false;
    if (loader) loader.classList.add('hidden');
  }
}

function setupNewInfiniteScroll() {
  const sentinel = $('#newInfiniteSentinel');
  if (!sentinel || !S.newInfinite) return;
  if ('IntersectionObserver' in window) {
    const obs = new IntersectionObserver((entries) => {
      if (entries.some(e => e.isIntersecting) && S.view === 'new') {
        loadMoreNewView();
      }
    }, { root: content, rootMargin: '420px 0px' });
    obs.observe(sentinel);
    S.newInfinite.observer = obs;
  }
  if (!content._newScrollBound) {
    content._newScrollBound = true;
    content.addEventListener('scroll', () => {
      if (S.view !== 'new' || !S.newInfinite || S.newInfinite.loadingMore) return;
      if (content.scrollTop + content.clientHeight >= content.scrollHeight - 480) {
        loadMoreNewView();
      }
    }, { passive: true });
  }
}

async function renderNewView(tok) {
  if (S.contentFilter === 'offline') {
    await refreshOfflineSummary();
    const items = S.offlineSummary.items || [];
    S.lists['new-offline'] = items;
    set(`
      <div class="home-top-head"><h1 class="page-title">New (Offline)</h1></div>
      ${items.length ? rowsBlock(items, 'new-offline', { isDownloads: true }) : '<div class="am-card">No offline tracks saved in Music/My Music yet.</div>'}`);
    return;
  }
  const curMood = (S.homeInfinite && S.homeInfinite.mood) || 'all';
  resetNewInfiniteState(curMood);
  const state = S.newInfinite;
  set(`
    <div class="home-top-head">
      <h1 class="page-title">New &amp; Discover</h1>
      <button class="ghostbtn" data-action="home-refresh">${icon('sync')} Refresh</button>
    </div>
    <div class="home-mood-bar">
      ${HOME_MOODS.map(m => `<button class="home-mood-chip ${curMood === m.id ? 'active' : ''}" data-action="home-mood" data-mood="${m.id}">${m.label}</button>`).join('')}
    </div>
    <div id="newFeed"><div class="home-skeleton">${[0,1,2].map(() => '<div class="skel-row"></div>').join('')}</div></div>
    <div id="newInfiniteSentinel" class="home-infinite-sentinel">
      <div id="newInfiniteLoader" class="home-infinite-loader hidden">
        <div class="home-spinner"></div><span>Discovering more new songs…</span>
      </div>
    </div>`);
  try {
    const { seeds, artists } = getTasteSeeds();
    const [homeShelves, suggShelves] = await Promise.all([
      curMood === 'all' ? call('ytm:home').catch(() => []) : Promise.resolve([]),
      call('ytm:home-suggestions', { seeds, artists, mood: curMood, page: 0 }).catch(() => [])
    ]);
    if (tok !== S.viewTok || S.view !== 'new') return;
    const feed = $('#newFeed');
    if (feed) {
      let html = '';
      for (const sh of [...(homeShelves || []), ...(suggShelves || [])]) {
        html += renderShelfHtml(sh, state.shelfIdx++, state.seenIds, state.seenTitles);
      }
      feed.innerHTML = html || '<div class="am-card">No new shelves loaded yet.</div>';
    }
    setupNewInfiniteScroll();
    loadMoreNewView();
  } catch (err) {
    if (tok !== S.viewTok) return;
    const feed = $('#newFeed');
    if (feed) feed.innerHTML = `<div class="err-box">Could not load discovery feed: ${esc(err.message)}</div>`;
  }
}

// ---------- Dedicated Lyrics Tab View + Music Strip + Romanization + Translation + Theater Mode ----------
function toggleRomanizationMode() {
  S.showRomanization = !S.showRomanization;
  if (settings()) {
    settings().lyricsRomanization = S.showRomanization;
    mutate({ type: 'settings.set', patch: { lyricsRomanization: S.showRomanization } }).catch(() => {});
  }
  if (S.view === 'lyrics') renderLyricsTabStage(curTrack());
  if (S.fsOpen && S.fsTab === 'lyrics') renderFsLyrics(curTrack());
  syncHudOverlay(true);
}

function toggleTheaterMode(force) {
  const next = typeof force === 'boolean' ? force : !S.theaterMode;
  S.theaterMode = next;
  document.body.classList.toggle('theater-mode', next);
  $('#theaterExitPill')?.classList.toggle('hidden', !next);
  $('#tabTheaterBtn')?.classList.toggle('active', next);
}

function renderLyricsTabMusicHeader(t) {
  const strip = $('#tabLyricsMusicStrip');
  if (!strip) return;
  const fallbackPool = (S.homeCarouselList && S.homeCarouselList.length)
    ? S.homeCarouselList
    : getFilteredHomeTracks().slice(0, 6);
  S.lists['lyrics-picks'] = fallbackPool;

  if (!t) {
    strip.innerHTML = `
      <div class="tab-lyrics-music-empty">
        <div style="display:flex;align-items:center;gap:10px;">
          <div class="tab-lyrics-art-placeholder">${icon('music')}</div>
          <div>
            <div style="font-weight:800;font-size:14px;">Ready to play music &amp; synced lyrics</div>
            <div style="font-size:12px;color:var(--muted);">Pick a song below to start music immediately on the Lyrics Stage</div>
          </div>
        </div>
        <div class="tab-lyrics-pick-chips">
          ${fallbackPool.slice(0, 4).map((trk, i) => `
            <button type="button" class="stl-pill-btn tab-ly-pick-btn" data-action="lyrics-pick-play" data-idx="${i}">
              ${icon('play')} <span>${esc(trk.title)}</span>
            </button>
          `).join('')}
        </div>
      </div>`;
    return;
  }

  const art = t.thumb ? upgradeThumbUrl(t.thumb, true) : '';
  const liked = isFav(t);
  strip.innerHTML = `
    <div class="tab-lyrics-music-row">
      <div class="tab-lyrics-track-left">
        ${art ? `<img class="tab-lyrics-art" src="${esc(art)}" alt="">` : `<div class="tab-lyrics-art-placeholder">${icon('music')}</div>`}
        <div style="min-width:0;">
          <div class="tab-lyrics-track-title">${esc(t.title)}</div>
          <div class="tab-lyrics-track-sub">${esc(t.artist || 'Unknown Artist')}${t.album ? ' · ' + esc(t.album) : ''}</div>
        </div>
      </div>
      <div class="tab-lyrics-track-ctrls">
        <button type="button" class="iconbtn" data-action="lyrics-tab-prev" title="Previous">${icon('prev')}</button>
        <button type="button" class="hero-play-pill tab-lyrics-play-btn" data-action="lyrics-tab-play">
          ${icon(S.playing ? 'pause' : 'play')} <span>${S.playing ? 'Pause' : 'Play'}</span>
        </button>
        <button type="button" class="iconbtn" data-action="lyrics-tab-next" title="Next">${icon('next')}</button>
        <button type="button" class="iconbtn ${liked ? 'liked' : ''}" data-action="lyrics-tab-fav" title="Like">${icon('heart', liked ? 'filled' : '')}</button>
      </div>
    </div>`;
}

function renderLyricsTabView() {
  const t = curTrack();
  const curStyle = getDisplayLyricsStyleValue(settings()?.lyricsStyle || 'stl-spatial-roulette');
  const curOff = (t && S.store?.lyricsOffsets?.[t.id]) || 0;
  set(`
    <div class="tab-lyrics-wrap">
      <div id="tabLyricsMusicStrip" class="tab-lyrics-music-strip"></div>
      <div class="tab-lyrics-toolbar">
        <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
          <select id="tabLyricPresetSel" class="fs-select" title="Lyrics Preset">
            ${buildLyricsStyleOptionsHtml(curStyle)}
          </select>
          <span id="tabScriptBadge" class="stl-telemetry-pill stl-script-pill">Latin (English)</span>
        </div>
        <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
          <button id="tabLyRomanBtn" type="button" class="stl-pill-btn ${S.showRomanization ? 'active' : ''}" data-action="tab-ly-roman">Romanize</button>
          <button id="tabLyTransBtn" type="button" class="stl-pill-btn ${S.showTranslated ? 'active' : ''}" data-action="tab-ly-trans">${icon('translate')} English</button>
          <label class="stl-pill-btn" style="display:inline-flex;align-items:center;gap:6px;">
            <span>Sync</span>
            <input id="tabSyncSlider" type="range" min="-2000" max="2000" step="50" value="${curOff}" style="width:92px;">
            <span id="tabSyncReadout">${curOff}ms</span>
          </label>
          <button id="tabTheaterBtn" type="button" class="stl-pill-btn ${S.theaterMode ? 'active' : ''}" data-action="toggle-theater">${icon('theater')} Theater</button>
        </div>
      </div>
      <div id="tabDynStageRoot" class="tab-lyrics-stage-box stl-stage-shell" data-view="app" data-env="ambient">
        <div id="tabDynStage" class="stl-stage" data-layout="random-spawn" data-backdrop="none" data-glow="soft" data-outline="false" data-font="sans" data-colormode="accent">
          <div id="tabDynPrev" class="stl-prev-ghost hidden"></div>
          <div id="tabDynCountdown" class="stl-countdown hidden"><div class="stl-countdown-dots"><span class="stl-countdown-dot"></span><span class="stl-countdown-dot"></span><span class="stl-countdown-dot"></span></div></div>
          <div id="tabDynPlain" class="stl-plain-scroll hidden"></div>
          <div id="tabDynEmpty" class="stl-empty">Play a song above to view synced lyrics</div>
        </div>
        <div id="tabDynNext" class="stl-next-preview hidden"></div>
      </div>
    </div>`);

  renderLyricsTabMusicHeader(t);

  $('#tabLyricPresetSel')?.addEventListener('change', (e) => {
    setLyricsStyle(e.target.value);
    renderLyricsTabStage(curTrack());
  });
  $('#tabSyncSlider')?.addEventListener('input', (e) => {
    const tr = curTrack();
    const val = parseInt(e.target.value, 10) || 0;
    $('#tabSyncReadout').textContent = val + 'ms';
    if (tr) {
      if (!S.store.lyricsOffsets) S.store.lyricsOffsets = {};
      S.store.lyricsOffsets[tr.id] = val;
      mutate({ type: 'lyricsOffset.set', id: tr.id, offset: val }).catch(() => {});
    }
  });

  if (typeof DynamicLyricsEngine !== 'undefined') {
    tabDynRenderer = new DynamicLyricsEngine.DynamicLyricsEngineV5({
      rootEl: $('#tabDynStageRoot'),
      stageEl: $('#tabDynStage'),
      prevGhostEl: $('#tabDynPrev'),
      countdownEl: $('#tabDynCountdown'),
      countdownLabelEl: null,
      nextPreviewEl: $('#tabDynNext'),
      emptyEl: $('#tabDynEmpty'),
      plainEl: $('#tabDynPlain'),
      resolveAutoAccent: () => S.activeAccentHex || '#a855f7',
      onTelemetry: (p) => {
        const badge = $('#tabScriptBadge');
        if (badge && p && p.scriptText) badge.textContent = p.scriptText;
      }
    });
  }
  if (t && (!S.lyrics || S.lyricsId !== t.id)) loadLyrics(t);
  else renderLyricsTabStage(t);
  checkLyricsLoop();
}

function renderLyricsTabStage(t) {
  if (S.view === 'lyrics') renderLyricsTabMusicHeader(t);
  if (!tabDynRenderer || S.view !== 'lyrics') return;
  const curStyle = getEffectiveLyricsStyle(t);
  const cfg = getDynamicConfigForStyle(curStyle);
  tabDynRenderer.applyConfig({ ...cfg, outline: false }, false);
  tabDynRenderer.setSublineOptions({
    showRomanization: !!S.showRomanization,
    showTranslation: !!S.showTranslated,
    translatedLines: (t && S.translatedLyrics.get(t.id)?.synced) ? S.translatedLyrics.get(t.id).synced.map(x => x.text) : null,
    romanizerFn: typeof window !== 'undefined' ? window.romanizeText : null
  });
  $('#tabLyRomanBtn')?.classList.toggle('active', !!S.showRomanization);
  $('#tabLyTransBtn')?.classList.toggle('active', !!S.showTranslated);
  const dur = (curAudio && Number.isFinite(curAudio.duration) && curAudio.duration > 0) ? curAudio.duration : (t?.duration || 0);
  tabDynRenderer.setLyricsData(S.lyrics, dur, t ? (S.lyrics === null ? 'Loading lyrics…' : 'No lyrics found for this track') : 'Pick a song above to view synced lyrics');
  tabDynRenderer.update(curAudio ? curAudio.currentTime : 0);
}

// ---------- Mstudio View (Unified 8D Spatial, 10-Band EQ & AutoMix Studio) ----------
function renderAutoMixTabView() {
  const activeTab = S.mstudioTab || settings().mstudioTab || settings().eqModalTab || 'dj';
  set(`
    <div class="am-view mstudio-page">
      <div class="home-top-head">
        <div>
          <h1 class="page-title" style="margin:0;">Mstudio</h1>
          <div style="font-size:12.5px;color:var(--muted);margin-top:2px;">8D Spatial Orbit · 10-Band Studio EQ · Sub-Bass · AutoMix Dual-Deck Console</div>
        </div>
        <button id="mstudioResetBtn" type="button" class="ghostbtn">${icon('sync')} Reset Active Tab</button>
      </div>
      <div id="mstudioConsoleRoot">
        ${buildStudioConsoleHtml(activeTab, { isPage: true })}
      </div>
    </div>`);

  const rootEl = $('#mstudioConsoleRoot');
  if (rootEl) {
    const controller = bindStudioConsole(rootEl, { isPage: true, initialTab: activeTab });
    $('#mstudioResetBtn')?.addEventListener('click', () => controller.resetActiveTab());
  }
}

function drawAutoMixCanvasPreview(progress = 0) {
  const canvas = $('#automixWaveformCanvas');
  if (!canvas || typeof MyMusicUiViews === 'undefined') return;
  const outTrack = curTrack() || S.homeCarouselList[0] || DESKTOP_CURATED_SEED_TRACKS[0];
  const nextIdx = S.order[S.oi + 1];
  const inTrack = (nextIdx != null ? S.queue[nextIdx] : null) || S.homeCarouselList[1] || DESKTOP_CURATED_SEED_TRACKS[1];
  MyMusicUiViews.drawAutoMixWaveforms(canvas, {
    outTrack,
    inTrack,
    accent: S.activeAccentHex || '#a855f7',
    accent2: '#38bdf8',
    isLight: S.themeMode === 'light',
    progress
  });
}

function runAutoMixTestTransition() {
  const statusEl = $('#amTestStatus');
  if (S.order[S.oi + 1] != null && S.playing && !automixS.mixing) {
    if (statusEl) statusEl.textContent = 'Running live dual-deck transition…';
    startAutoMix(S.oi + 1, { quick: false });
    return;
  }
  const start = performance.now();
  const durMs = 1600;
  function frame(now) {
    const p = Math.min(1, (now - start) / durMs);
    drawAutoMixCanvasPreview(p);
    if (statusEl) statusEl.textContent = p < 0.5 ? `Blending outgoing (${Math.round(p * 100)}%)` : `Swapped at 50% midpoint (${Math.round(p * 100)}%)`;
    if (p < 1 && S.view === 'automix') requestAnimationFrame(frame);
    else if (statusEl) statusEl.textContent = 'Transition preview complete · Ready';
  }
  requestAnimationFrame(frame);
}

// ---------- Dedicated Library & Offline View ----------
async function renderLibraryTabView(tok) {
  await refreshOfflineSummary();
  if (tok !== S.viewTok || S.view !== 'library') return;
  const offlineItems = S.offlineSummary.items || [];
  const totalBytes = S.offlineSummary.totalBytes || 0;
  const sizeStr = typeof MyMusicUiViews !== 'undefined' ? MyMusicUiViews.formatBytes(totalBytes) : `${totalBytes} B`;
  const activeTab = S.libraryTab || 'offline';
  const layout = S.libraryLayout || 'list';

  let list = offlineItems;
  let listKey = 'lib-offline';
  if (activeTab === 'liked') { list = S.store.favorites || []; listKey = 'lib-liked'; }
  else if (activeTab === 'recent') { list = S.store.recent || []; listKey = 'lib-recent'; }
  S.lists[listKey] = list;

  set(`
    <div class="lib-view">
      <div class="home-top-head">
        <h1 class="page-title">Library</h1>
        <div style="display:flex;gap:8px;align-items:center;flex-wrap:wrap;">
          <button type="button" class="ghostbtn" data-nav="stats">${icon('stats')} Listening Stats</button>
          <button type="button" class="ghostbtn ${layout === 'grid' ? 'active' : ''}" data-action="lib-layout" data-layout="grid">${icon('grid')}</button>
          <button type="button" class="ghostbtn ${layout === 'list' ? 'active' : ''}" data-action="lib-layout" data-layout="list">${icon('list')}</button>
          <button type="button" class="dl-folder-btn" data-action="dl-open-folder">${icon('folder')} Music/My Music</button>
        </div>
      </div>
      <div class="lib-storage-bar">
        <div>
          <div style="font-weight:800;font-size:15px;">Offline Storage · Music/My Music</div>
          <div style="font-size:12.5px;color:var(--muted);">${offlineItems.length} saved track${offlineItems.length === 1 ? '' : 's'} · <b>${esc(sizeStr)}</b> total used</div>
        </div>
        <div style="display:flex;gap:6px;flex-wrap:wrap;">
          <button type="button" class="stl-pill-btn ${activeTab === 'offline' ? 'active' : ''}" data-action="lib-tab" data-tab="offline">Offline (${offlineItems.length})</button>
          <button type="button" class="stl-pill-btn ${activeTab === 'liked' ? 'active' : ''}" data-action="lib-tab" data-tab="liked">Liked / Saved (${(S.store.favorites || []).length})</button>
          <button type="button" class="stl-pill-btn ${activeTab === 'recent' ? 'active' : ''}" data-action="lib-tab" data-tab="recent">Recent (${(S.store.recent || []).length})</button>
        </div>
      </div>
      ${!list.length
        ? '<div class="am-card" style="text-align:center;color:var(--muted);">No tracks in this section yet.</div>'
        : (layout === 'grid'
            ? rowsBlock(list, listKey, { isDownloads: activeTab === 'offline' })
            : `<div class="yml-list">${list.map((t, i) => renderYouMayAlsoLikeRow(t, listKey, i)).join('')}</div>`)}
    </div>`);
}

// ---------- Ctrl+K / Cmd+K Quick Search Command Palette ----------
function openQuickSearchModal() {
  const modal = $('#quickSearchModal');
  if (!modal) return;
  S.quickSearchOpen = true;
  modal.classList.remove('hidden');
  modal.innerHTML = `
    <div class="qs-card" role="dialog" aria-label="Quick Search">
      <div class="qs-head">
        ${icon('search')}
        <input id="qsInput" class="qs-input" type="text" placeholder="Search online songs, Music/My Music offline tracks, or playlists…" value="${esc(S.quickSearchQuery || '')}">
        <button type="button" class="iconbtn" data-action="close-quick-search">${icon('close')}</button>
      </div>
      <div id="qsResults" class="qs-body"></div>
    </div>`;
  modal.onclick = (e) => {
    if (e.target === modal) closeQuickSearchModal();
  };
  const inp = $('#qsInput');
  renderQuickSearchBody(inp.value);
  let timer = null;
  inp.addEventListener('input', () => {
    S.quickSearchQuery = inp.value;
    renderQuickSearchBody(inp.value);
    clearTimeout(timer);
    const q = inp.value.trim();
    if (q.length >= 2 && S.contentFilter !== 'offline') {
      timer = setTimeout(async () => {
        try {
          const res = await call('ytm:search', { query: q, filter: 'songs' });
          if (S.quickSearchQuery.trim() === q && S.quickSearchOpen) {
            S.quickSearchRemote = (res && res.songs) ? res.songs.slice(0, 6) : [];
            renderQuickSearchBody(q);
          }
        } catch {}
      }, 220);
    } else {
      S.quickSearchRemote = [];
    }
  });
  inp.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') {
      e.preventDefault();
      closeQuickSearchModal();
    } else if (e.key === 'Enter' && inp.value.trim()) {
      e.preventDefault();
      const q = inp.value.trim();
      closeQuickSearchModal();
      doSearch(q);
    }
  });
  setTimeout(() => inp.focus(), 20);
}

function closeQuickSearchModal() {
  S.quickSearchOpen = false;
  const modal = $('#quickSearchModal');
  if (modal) {
    modal.classList.add('hidden');
    modal.innerHTML = '';
  }
}

function renderQuickSearchBody(query) {
  const body = $('#qsResults');
  if (!body) return;
  const q = String(query || '').trim().toLowerCase();
  const offlineMatches = (S.offlineSummary?.items || []).filter(t =>
    !q || (t.title || '').toLowerCase().includes(q) || (t.artist || '').toLowerCase().includes(q)
  ).slice(0, 5);
  const plMatches = (S.store?.playlists || []).filter(p =>
    !q || (p.name || '').toLowerCase().includes(q)
  ).slice(0, 4);
  const remoteMatches = q.length >= 2 ? (S.quickSearchRemote || []) : [];

  S.lists['qs-offline'] = offlineMatches;
  S.lists['qs-remote'] = remoteMatches;

  let html = '';
  if (offlineMatches.length) {
    html += `<div><div class="qs-group-title">Offline · Music/My Music</div>${offlineMatches.map((t, i) => `
      <button type="button" class="qs-item" data-qs-play="qs-offline" data-idx="${i}">
        ${t.thumb ? `<img src="${esc(t.thumb)}" alt="">` : `<div style="width:38px;height:38px;border-radius:9px;display:grid;place-items:center;background:var(--bg3)">${icon('music')}</div>`}
        <div style="min-width:0;flex:1;"><div style="font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(t.title)}</div><div style="font-size:12px;color:var(--muted);">${esc(t.artist || '')} · Offline</div></div>
      </button>`).join('')}</div>`;
  }
  if (plMatches.length) {
    html += `<div><div class="qs-group-title">Playlists</div>${plMatches.map(p => `
      <button type="button" class="qs-item" data-qs-pl="${esc(p.id)}">
        <div style="width:38px;height:38px;border-radius:9px;display:grid;place-items:center;background:var(--bg3)">${icon('queue')}</div>
        <div style="min-width:0;flex:1;"><div style="font-weight:700;">${esc(p.name)}</div><div style="font-size:12px;color:var(--muted);">${(p.tracks || []).length} songs</div></div>
      </button>`).join('')}</div>`;
  }
  if (remoteMatches.length) {
    html += `<div><div class="qs-group-title">Live Stream Results</div>${remoteMatches.map((t, i) => `
      <button type="button" class="qs-item" data-qs-play="qs-remote" data-idx="${i}">
        ${t.thumb ? `<img src="${esc(t.thumb)}" alt="">` : ''}
        <div style="min-width:0;flex:1;"><div style="font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(t.title)}</div><div style="font-size:12px;color:var(--muted);">${esc(t.artist || '')}</div></div>
      </button>`).join('')}</div>`;
  }
  if (!html) {
    html = '<div style="padding:18px;text-align:center;color:var(--muted);">Type to filter offline tracks, playlists, or live YouTube Music streams.</div>';
  }
  body.innerHTML = html;
  body.querySelectorAll('[data-qs-play]').forEach(btn => {
    btn.addEventListener('click', () => {
      const list = S.lists[btn.dataset.qsPlay] || [];
      const idx = parseInt(btn.dataset.idx, 10) || 0;
      closeQuickSearchModal();
      if (list[idx]) playContext(list, idx);
    });
  });
  body.querySelectorAll('[data-qs-pl]').forEach(btn => {
    btn.addEventListener('click', () => {
      closeQuickSearchModal();
      go('localpl', { id: btn.dataset.qsPl });
    });
  });
}

// ---------- Floating Game HUD Overlay IPC Sync ----------
async function toggleHudOverlay() {
  try {
    const res = await call('hud:toggle');
    S.hudOpen = !!(res && res.open);
    $('#btnHudToggle')?.classList.toggle('active', S.hudOpen);
    if (S.hudOpen) { syncHudOverlay(true); setTimeout(() => syncHudOverlay(true), 260); }
    toast(S.hudOpen ? 'Floating Game HUD Overlay active (click-through)' : 'Game HUD Overlay closed');
  } catch (e) {
    toast('HUD error: ' + ((e && e.message) || e));
  }
}

function syncHudOverlay(force = false) {
  if (!S.hudOpen) return;
  const now = performance.now();
  if (!force && (now - _lastHudSyncAt) < 220) return;
  _lastHudSyncAt = now;
  const t = curTrack();
  const curStyle = getEffectiveLyricsStyle(t);
  const cfg = getDynamicConfigForStyle(curStyle);
  const deck = curAudio || audio;
  call('hud:sync', {
    track: t ? { id: t.id, title: t.title, artist: t.artist, thumb: t.thumb, duration: t.duration } : null,
    playing: !!(S.playing && deck && !deck.paused),
    currentTime: (deck && Number.isFinite(deck.currentTime)) ? deck.currentTime : 0,
    duration: (deck && Number.isFinite(deck.duration) && deck.duration > 0) ? deck.duration : (t?.duration || 0),
    lyrics: S.lyrics || null,
    lyricOffsetMs: (t && S.store?.lyricsOffsets?.[t.id]) || 0,
    accentHex: S.activeAccentHex || '#a855f7',
    accentContrast: S.activeAccentContrast || '#ffffff',
    themeMode: S.themeMode || 'dark',
    dynamicConfig: { ...cfg, outline: false, backdropMode: 'hud' },
    showRomanization: !!S.showRomanization,
    showTranslation: !!S.showTranslated,
    translatedLines: (t && S.translatedLyrics.get(t.id)?.synced) ? S.translatedLyrics.get(t.id).synced.map(x => x.text) : null
  }).catch(() => {});
}
