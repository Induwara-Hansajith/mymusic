// Modular UI Views & Color Contrast helpers for My Music Desktop Liquid Glass UI.
(function (root, factory) {
  if (typeof module === 'object' && module.exports) {
    module.exports = factory();
  } else {
    root.MyMusicUiViews = factory();
  }
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  const ORCHID_DEFAULT_HUE = 276;

  function clamp(v, min, max) {
    return Math.max(min, Math.min(max, v));
  }

  function hslToRgb(h, s, l) {
    const hue = ((Number(h) || 0) % 360 + 360) % 360;
    const sat = clamp(Number(s) || 0, 0, 100) / 100;
    const lig = clamp(Number(l) || 0, 0, 100) / 100;
    const a = sat * Math.min(lig, 1 - lig);
    const f = (n) => {
      const k = (n + hue / 30) % 12;
      const col = lig - a * Math.max(Math.min(k - 3, 9 - k, 1), -1);
      return Math.round(255 * col);
    };
    return [f(0), f(8), f(4)];
  }

  function rgbToHex(r, g, b) {
    return '#' + [r, g, b].map(v => clamp(Math.round(v), 0, 255).toString(16).padStart(2, '0')).join('');
  }

  function relativeLuminance(r, g, b) {
    const toLin = (c) => {
      const v = clamp(c, 0, 255) / 255;
      return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    };
    return 0.2126 * toLin(r) + 0.7152 * toLin(g) + 0.0722 * toLin(b);
  }

  /**
   * Computes high-contrast foreground text color ('#0b0d14' or '#ffffff')
   * for any button filled with the sampled song color.
   */
  function computeContrastInkForRgb(r, g, b) {
    const lum = relativeLuminance(r, g, b);
    const lumDark = relativeLuminance(11, 13, 20);
    const contrastWhite = 1.05 / (lum + 0.05);
    const contrastDark = (lum + 0.05) / (lumDark + 0.05);
    return contrastDark >= contrastWhite ? '#0b0d14' : '#ffffff';
  }

  function computeContrastInkFromHsl(h, s = 78, l = 62) {
    const [r, g, b] = hslToRgb(h, s, l);
    return computeContrastInkForRgb(r, g, b);
  }

  function formatBytes(bytes) {
    const n = Number(bytes) || 0;
    if (n < 1024) return `${n} B`;
    if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB`;
    if (n < 1024 * 1024 * 1024) return `${(n / (1024 * 1024)).toFixed(1)} MB`;
    return `${(n / (1024 * 1024 * 1024)).toFixed(2)} GB`;
  }

  function computeBpmEstimate(track) {
    const id = String((track && (track.id || track.title)) || 'mymusic');
    let hash = 0;
    for (let i = 0; i < id.length; i++) {
      hash = ((hash << 5) - hash) + id.charCodeAt(i);
      hash |= 0;
    }
    return 94 + Math.abs(hash % 36);
  }

  function drawAutoMixWaveforms(canvas, opts = {}) {
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    const rect = canvas.getBoundingClientRect();
    const w = Math.max(320, Math.round(rect.width || canvas.clientWidth || 640));
    const h = Math.max(120, Math.round(rect.height || canvas.clientHeight || 168));
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    canvas.width = w * dpr;
    canvas.height = h * dpr;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);

    const accent = opts.accent || '#a855f7';
    const accent2 = opts.accent2 || '#38bdf8';
    const isLight = !!opts.isLight;
    const progress = clamp(Number(opts.progress) || 0, 0, 1);
    const outSeed = String((opts.outTrack && opts.outTrack.id) || 'out');
    const inSeed = String((opts.inTrack && opts.inTrack.id) || 'in');

    const bars = 68;
    const gap = 3;
    const barW = Math.max(2, (w - gap * (bars - 1)) / bars);

    const pseudoAmp = (seed, idx) => {
      let acc = 17;
      for (let i = 0; i < seed.length; i++) acc += seed.charCodeAt(i) * (i + 3);
      return 0.25 + 0.72 * Math.abs(Math.sin((idx + 1) * 0.42 + acc * 0.13) * Math.cos(idx * 0.19));
    };

    // Grid & midpoint line
    ctx.strokeStyle = isLight ? 'rgba(15, 23, 42, 0.10)' : 'rgba(255, 255, 255, 0.10)';
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(0, h * 0.5);
    ctx.lineTo(w, h * 0.5);
    ctx.stroke();

    // Outgoing & incoming overlapping waveforms
    for (let i = 0; i < bars; i++) {
      const t = i / (bars - 1);
      const x = i * (barW + gap);
      const outFade = Math.pow(Math.cos(t * Math.PI * 0.5), 0.95);
      const inFade = Math.pow(Math.sin(t * Math.PI * 0.5), 0.85);

      const outH = Math.max(4, pseudoAmp(outSeed, i) * (h * 0.38) * (0.28 + 0.72 * outFade));
      const inH = Math.max(4, pseudoAmp(inSeed, i) * (h * 0.38) * (0.28 + 0.72 * inFade));

      ctx.fillStyle = accent;
      ctx.globalAlpha = 0.28 + 0.65 * outFade;
      ctx.beginPath();
      if (ctx.roundRect) ctx.roundRect(x, h * 0.5 - outH, barW, outH, 2);
      else ctx.rect(x, h * 0.5 - outH, barW, outH);
      ctx.fill();

      ctx.fillStyle = accent2;
      ctx.globalAlpha = 0.28 + 0.65 * inFade;
      ctx.beginPath();
      if (ctx.roundRect) ctx.roundRect(x, h * 0.5 + 2, barW, inH, 2);
      else ctx.rect(x, h * 0.5 + 2, barW, inH);
      ctx.fill();
    }

    ctx.globalAlpha = 1;
    // Equal-power crossfade curves
    ctx.lineWidth = 2;
    ctx.strokeStyle = accent;
    ctx.beginPath();
    for (let i = 0; i <= 40; i++) {
      const t = i / 40;
      const y = h - 14 - Math.pow(Math.cos(t * Math.PI * 0.5), 0.95) * (h - 28);
      if (i === 0) ctx.moveTo(t * w, y);
      else ctx.lineTo(t * w, y);
    }
    ctx.stroke();

    ctx.strokeStyle = accent2;
    ctx.beginPath();
    for (let i = 0; i <= 40; i++) {
      const t = i / 40;
      const y = h - 14 - Math.pow(Math.sin(t * Math.PI * 0.5), 0.85) * (h - 28);
      if (i === 0) ctx.moveTo(t * w, y);
      else ctx.lineTo(t * w, y);
    }
    ctx.stroke();

    // Midpoint 50% marker
    const midX = w * 0.5;
    ctx.setLineDash([4, 4]);
    ctx.strokeStyle = isLight ? 'rgba(15, 23, 42, 0.45)' : 'rgba(255, 255, 255, 0.50)';
    ctx.beginPath();
    ctx.moveTo(midX, 8);
    ctx.lineTo(midX, h - 8);
    ctx.stroke();
    ctx.setLineDash([]);

    ctx.fillStyle = isLight ? 'rgba(15, 23, 42, 0.72)' : 'rgba(255, 255, 255, 0.82)';
    ctx.font = '700 10px system-ui, sans-serif';
    ctx.fillText('MIDPOINT SWAP (50%)', midX + 6, 18);

    // Live transition playhead
    if (progress > 0) {
      const px = progress * w;
      ctx.strokeStyle = '#ffffff';
      ctx.lineWidth = 2.5;
      ctx.beginPath();
      ctx.moveTo(px, 0);
      ctx.lineTo(px, h);
      ctx.stroke();
    }
  }

  return {
    ORCHID_DEFAULT_HUE,
    hslToRgb,
    rgbToHex,
    relativeLuminance,
    computeContrastInkForRgb,
    computeContrastInkFromHsl,
    formatBytes,
    computeBpmEstimate,
    drawAutoMixWaveforms
  };
});
