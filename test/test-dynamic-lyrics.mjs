import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import DynamicLyricsEngine from '../src/renderer/dynamic-lyrics-engine.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '..');

test('DynamicLyricsEngine v5: exports 12 v5 presets, 8 legacy presets, and 9 layouts', () => {
  assert.equal(DynamicLyricsEngine.V5_PRESETS.length, 12);
  assert.equal(DynamicLyricsEngine.LEGACY_PRESETS.length, 8);
  assert.equal(DynamicLyricsEngine.ALL_PRESETS.length, 20);
  assert.equal(DynamicLyricsEngine.ALL_LAYOUTS.length, 9);
  assert.ok(DynamicLyricsEngine.isDynamicStudioStyle('dynamic-stage'));
  assert.ok(DynamicLyricsEngine.isDynamicStudioStyle('stl-spatial-roulette'));
  assert.ok(DynamicLyricsEngine.isDynamicStudioStyle('stl-sky-ring'));
  assert.ok(DynamicLyricsEngine.isDynamicStudioStyle('stl-minecraft-hud'));
  assert.ok(!DynamicLyricsEngine.isDynamicStudioStyle('apple-music'));
});

test('DynamicLyricsEngine v5: Indic ligature & extended grapheme cluster tokenizer preserves Sinhala, Tamil, Hindi conjuncts', () => {
  assert.equal(DynamicLyricsEngine.detectScriptInfo('රෑ අහසේ තරු').id, 'sinhala');
  assert.equal(DynamicLyricsEngine.detectScriptInfo('வானம் எங்கும் மேகம்').id, 'tamil');
  assert.equal(DynamicLyricsEngine.detectScriptInfo('रात की खामोशी में').id, 'hindi');
  assert.equal(DynamicLyricsEngine.detectScriptInfo('රෑ අහසේ × Neon Beat').id, 'mixed');
  assert.equal(DynamicLyricsEngine.detectScriptInfo('Midnight Horizon').id, 'latin');

  // Sinhala conjunct: ක් + ර stays fused as ක්‍ර
  const siClusters = DynamicLyricsEngine.segmentScriptClusters('ක්‍රමයෙන්', 'sinhala');
  assert.equal(siClusters[0], 'ක්‍ර');
  assert.ok(!siClusters.includes('ක්'));

  // Tamil conjunct: க் + ஷ stays fused as க்ஷ
  const taClusters = DynamicLyricsEngine.segmentScriptClusters('க்ஷணப்', 'tamil');
  assert.equal(taClusters[0], 'க்ஷ');

  // Hindi conjunct: क् + ष + ि stays fused as क्षि
  const hiClusters = DynamicLyricsEngine.segmentScriptClusters('क्षितिज', 'hindi');
  assert.equal(hiClusters[0], 'क्षि');
});

test('DynamicLyricsEngine v5: STL5 look code roundtrip, STL2 backward compatibility & TS export', () => {
  const preset = DynamicLyricsEngine.getPresetByStyleId('stl-silk-vinyl');
  assert.ok(preset);
  const code = DynamicLyricsEngine.generateLookCode(preset.config);
  assert.ok(code.startsWith('STL5:'));

  const parsed = DynamicLyricsEngine.parseLookCode(code);
  assert.ok(parsed);
  assert.equal(parsed.layout, 'center');
  assert.equal(parsed.entranceOverride, 'silk-glide');
  assert.equal(parsed.stageEnv, 'vinyl');
  assert.equal(parsed.lyricBackdrop, 'glass');
  assert.equal(parsed.accentColor, '#fbbf24');

  // Auto accent resolves cleanly in STL5 output
  const autoCode = DynamicLyricsEngine.generateLookCode({ ...preset.config, accentColor: 'auto' }, '#12abef');
  const parsedAuto = DynamicLyricsEngine.parseLookCode(autoCode);
  assert.equal(parsedAuto.accentColor, '#12abef');

  // STL2 payload still parses cleanly
  const stl2 = 'STL2:' + Buffer.from(JSON.stringify({ layout: 'stack', entrance: 'pop', motion: 'pulse' }), 'utf8').toString('base64');
  const parsedStl2 = DynamicLyricsEngine.parseLookCode(stl2);
  assert.ok(parsedStl2);
  assert.equal(parsedStl2.layout, 'stack');
  assert.equal(parsedStl2.entranceOverride, 'pop');

  // TypeScript export includes Indic tokenizer & preset v5
  const tsOut = DynamicLyricsEngine.exportTypeScriptPreset(preset.config);
  assert.ok(tsOut.includes('segmentScriptClusters'));
  assert.ok(tsOut.includes('myMusicLyricPresetV5'));

  // Reject malformed codes
  assert.equal(DynamicLyricsEngine.parseLookCode('STL1:bad'), null);
  assert.equal(DynamicLyricsEngine.parseLookCode('STL5:%%%not-base64'), null);
});

test('DynamicLyricsEngine v5: normalizeSyncedLines computes gap-aware segments for instrumental countdowns', () => {
  const synced = [
    { t: 3.2, text: 'First line' },
    { t: 10.5, text: 'After bridge' },
    { t: 14.0, text: 'Closing line' }
  ];
  const segments = DynamicLyricsEngine.normalizeSyncedLines({ synced }, 30);
  assert.equal(segments.length, 3);
  assert.equal(segments[0].startTime, 3.2);
  assert.ok(Math.abs(segments[0].endTime - 6.8) < 1e-6);
  assert.equal(segments[1].startTime, 10.5);
  assert.equal(segments[1].endTime, 14.0);
  assert.equal(segments[2].startTime, 14.0);
  assert.equal(segments[2].endTime, 20.0);
});

test('DynamicLyricsEngine v5: stage renderer renders Indic clusters, .motion-wrap, sky-ring & spawn bursts', () => {
  function makeEl(tag) {
    const classes = new Set();
    const attrs = new Map();
    const styleProps = new Map();
    const children = [];
    const el = {
      tagName: tag.toUpperCase(),
      children,
      dataset: {},
      textContent: '',
      lang: '',
      parentNode: null,
      classList: {
        add: (...names) => names.forEach(n => classes.add(n)),
        remove: (...names) => names.forEach(n => classes.delete(n)),
        toggle: (n, force) => (force === undefined ? (classes.has(n) ? (classes.delete(n), false) : (classes.add(n), true)) : (force ? (classes.add(n), true) : (classes.delete(n), false))),
        contains: (n) => classes.has(n)
      },
      get className() { return [...classes].join(' '); },
      set className(val) {
        classes.clear();
        String(val || '').split(/\s+/).filter(Boolean).forEach(n => classes.add(n));
      },
      style: {
        setProperty: (k, v) => styleProps.set(k, v),
        getPropertyValue: (k) => styleProps.get(k) || '',
        opacity: ''
      },
      setAttribute: (k, v) => attrs.set(k, String(v)),
      appendChild: (child) => {
        if (child && typeof child === 'object') {
          child.parentNode = el;
          children.push(child);
        }
        return child;
      },
      remove: () => {
        if (el.parentNode) {
          const idx = el.parentNode.children.indexOf(el);
          if (idx >= 0) el.parentNode.children.splice(idx, 1);
          el.parentNode = null;
        }
      },
      addEventListener: () => {},
      querySelector: (sel) => el.querySelectorAll(sel)[0] || null,
      querySelectorAll: (sel) => {
        const parts = sel.split('.').filter(Boolean);
        const matches = [];
        const walk = (node) => {
          for (const ch of node.children || []) {
            if (ch && ch.classList && parts.every(p => ch.classList.contains(p))) {
              matches.push(ch);
            }
            if (ch && ch.children) walk(ch);
          }
        };
        walk(el);
        return matches;
      }
    };
    return el;
  }

  const prevDoc = globalThis.document;
  globalThis.document = {
    createElement: (tag) => makeEl(tag),
    createTextNode: (txt) => ({ nodeType: 3, textContent: txt })
  };

  try {
    const rootEl = makeEl('div');
    const stageEl = makeEl('div');
    const prevGhostEl = makeEl('div');
    const countdownEl = makeEl('div');
    const countdownLabelEl = makeEl('span');
    const nextPreviewEl = makeEl('div');
    const emptyEl = makeEl('div');
    const plainEl = makeEl('div');

    let latestTelemetry = null;
    let burstCount = 0;

    const renderer = new DynamicLyricsEngine.DynamicLyricsEngineV5({
      rootEl,
      stageEl,
      prevGhostEl,
      countdownEl,
      countdownLabelEl,
      nextPreviewEl,
      emptyEl,
      plainEl,
      resolveAutoAccent: () => '#38bdf8',
      onTelemetry: (info) => { latestTelemetry = info; },
      onSpawnBurst: () => { burstCount++; }
    });

    renderer.applyConfig(DynamicLyricsEngine.getPresetByStyleId('stl-sky-ring').config, false);
    assert.equal(stageEl.dataset.layout, 'sky-ring');
    assert.equal(rootEl.dataset.env, 'cyber');

    renderer.setLyricsData({
      synced: [
        { t: 4.0, text: 'ක්‍රමයෙන් ළං වී' },
        { t: 8.0, text: 'Neon midnight glow' }
      ]
    }, 20);

    // At t = 1.0s (gap >= 2.3s): countdown visible
    renderer.update(1.0);
    assert.equal(renderer.activeIndex, -1);
    assert.ok(!countdownEl.classList.contains('hidden'));
    assert.match(countdownLabelEl.textContent, /Instrumental/);

    // At t = 6.0s (line 0 active, Sinhala): Indic metadata & .motion-wrap & burst emitted
    renderer.update(6.0);
    assert.equal(renderer.activeIndex, 0);
    assert.ok(countdownEl.classList.contains('hidden'));
    assert.equal(Math.round(latestTelemetry.pct), 50);
    assert.equal(burstCount, 1);
    assert.equal(latestTelemetry.scriptInfo.id, 'sinhala');

    const activeLine = stageEl.querySelector('.stl-line.is-active');
    assert.ok(activeLine);
    assert.equal(activeLine.lang, 'si');
    assert.equal(activeLine.dataset.indic, 'true');
    assert.ok(activeLine.querySelector('.motion-wrap'));
    const charSpans = activeLine.querySelectorAll('.stl-char');
    assert.equal(charSpans[0].textContent, 'ක්‍ර');

    // Reroll switches to random-spawn cleanly
    renderer.applyConfig({ ...renderer.config, layout: 'random-spawn', clusterMode: 'word' }, false);
    renderer.rerollCurrent();
    const rerolledLine = stageEl.querySelector('.stl-line.is-active');
    assert.ok(rerolledLine.classList.contains('is-word-cluster'));
    assert.equal(burstCount, 2);

    renderer.clear('Loading lyrics…');
    assert.equal(renderer.activeIndex, -1);
    assert.equal(renderer.lines.length, 0);
    assert.equal(emptyEl.textContent, 'Loading lyrics…');
  } finally {
    globalThis.document = prevDoc;
  }
});

test('App wiring: Studio v5 Multilingual UI, CSS, and script integration exist cleanly', () => {
  const html = fs.readFileSync(path.join(rootDir, 'src', 'renderer', 'index.html'), 'utf8');
  const appJs = fs.readFileSync(path.join(rootDir, 'src', 'renderer', 'app.js'), 'utf8');
  const css = fs.readFileSync(path.join(rootDir, 'src', 'renderer', 'styles.css'), 'utf8');

  assert.ok(html.includes('<script src="dynamic-lyrics-engine.js"></script>'));
  assert.ok(appJs.includes('id="fs-dynamic-stage"'));
  assert.ok(appJs.includes('id="fs-studio-drawer"'));
  assert.ok(appJs.includes('id="fs-lyrics-studio-btn"'));
  assert.ok(appJs.includes('id="fs-stl-script-badge"'));
  assert.ok(appJs.includes('id="stl-slider-spawn-spread"'));
  assert.ok(appJs.includes('id="stl-ctrl-env"'));
  assert.ok(appJs.includes('id="stl-ctrl-lyric-backdrop"'));
  assert.ok(css.includes('.fs-dynamic-stage'));
  assert.ok(css.includes('.fs-studio-drawer'));
  assert.ok(css.includes('.motion-wrap'));
  assert.ok(css.includes('[data-layout="sky-ring"]'));
});
