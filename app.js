(() => {
  'use strict';

  const REPO = 'Induwara-Hansajith/mymusic';
  const FALLBACK_VERSION = '1.2.0';
  const FALLBACK_TAG = 'v1.2.0';

  const FALLBACK_ASSETS = {
    winSetup: {
      name: 'My.Music.Setup.1.2.0.exe',
      size: 136028928,
      sha256: '55511fe1a59429c5f06e1893413136a2f4ac7bdbf4a3ef8f3b10ae6b93fc2818',
      url: 'https://github.com/Induwara-Hansajith/mymusic/releases/download/v1.2.0/My.Music.Setup.1.2.0.exe',
    },
    winPortable: {
      name: 'My.Music.Portable.1.2.0.exe',
      size: 135758560,
      sha256: 'ca2a8521184163a10fd0b80a718ffd9fdab8a0161f19c463a614387574a571cc',
      url: 'https://github.com/Induwara-Hansajith/mymusic/releases/download/v1.2.0/My.Music.Portable.1.2.0.exe',
    },
    androidApk: {
      name: 'My.Music.Mobile.1.2.0.full.apk',
      size: 67949318,
      sha256: '47a3f62fc4b4fae8d620d49126902380ee2d652f807b227d3f10600bae328580',
      url: 'https://github.com/Induwara-Hansajith/mymusic/releases/download/v1.2.0/My.Music.Mobile.1.2.0.full.apk',
    },
    linuxTar: {
      name: 'My.Music.1.2.0.tar.gz',
      size: 127557587,
      sha256: 'e5eb05f3093fbde45a2fc976ab1d82729077e4abe770edecd6b0f447055520c0',
      url: 'https://github.com/Induwara-Hansajith/mymusic/releases/download/v1.2.0/My.Music.1.2.0.tar.gz',
    },
  };

  let state = {
    version: FALLBACK_VERSION,
    tag: FALLBACK_TAG,
    assets: structuredClone(FALLBACK_ASSETS),
    selectedOs: detectPlatform(),
    vizMode: 'bars',
    hue: 264,
    activeHash: FALLBACK_ASSETS.winSetup.sha256,
  };

  function detectPlatform() {
    const ua = navigator.userAgent || '';
    if (/Android/i.test(ua)) return 'android';
    if (/Linux/i.test(ua) && !/Windows/i.test(ua)) return 'linux';
    return 'windows';
  }

  function formatMb(bytes) {
    if (!bytes || typeof bytes !== 'number') return '—';
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }

  function shortHash(hash) {
    if (!hash || hash.length < 16) return hash || 'Checksums file';
    return `${hash.slice(0, 8)}…${hash.slice(-8)}`;
  }

  function showToast(msg) {
    const el = document.getElementById('toast');
    if (!el) return;
    el.textContent = msg;
    el.classList.add('show');
    clearTimeout(showToast._timer);
    showToast._timer = setTimeout(() => el.classList.remove('show'), 2400);
  }

  async function copyText(text, label = 'Copied to clipboard') {
    if (!text) return;
    try {
      await navigator.clipboard.writeText(text);
      showToast(label);
    } catch {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      document.execCommand('copy');
      ta.remove();
      showToast(label);
    }
  }

  function renderHeroForOs(os) {
    state.selectedOs = os;
    document.querySelectorAll('.os-tab').forEach((btn) => {
      const on = btn.dataset.os === os;
      btn.classList.toggle('active', on);
      btn.setAttribute('aria-selected', on ? 'true' : 'false');
    });

    const primaryBtn = document.getElementById('heroPrimaryBtn');
    const primaryTitle = document.getElementById('heroPrimaryTitle');
    const primaryMeta = document.getElementById('heroPrimaryMeta');
    const secondaryBtn = document.getElementById('heroSecondaryBtn');
    const secondaryLabel = document.getElementById('heroSecondaryLabel');
    const linuxBar = document.getElementById('linuxHeroBar');
    const signLabel = document.getElementById('heroSignLabel');
    const hashShort = document.getElementById('heroHashShort');

    if (os === 'windows') {
      const a = state.assets.winSetup;
      const p = state.assets.winPortable;
      primaryBtn.href = a.url;
      primaryTitle.textContent = 'Download for Windows';
      primaryMeta.textContent = `${a.name} • ${formatMb(a.size)} • Recommended`;
      secondaryBtn.href = p.url;
      secondaryBtn.classList.remove('hidden');
      secondaryLabel.textContent = 'Portable .exe';
      linuxBar.classList.add('hidden');
      signLabel.textContent = 'Direct GitHub CDN • Authenticode Signed';
      state.activeHash = a.sha256;
    } else if (os === 'android') {
      const a = state.assets.androidApk;
      primaryBtn.href = a.url;
      primaryTitle.textContent = 'Download Android APK';
      primaryMeta.textContent = `${a.name} • ${formatMb(a.size)} • Android 7.0+`;
      secondaryBtn.href = '#safety';
      secondaryBtn.classList.remove('hidden');
      secondaryLabel.textContent = 'Install guide';
      linuxBar.classList.add('hidden');
      signLabel.textContent = 'Direct GitHub CDN • APK v2 Signed';
      state.activeHash = a.sha256;
    } else {
      const a = state.assets.linuxTar;
      primaryBtn.href = a.url;
      primaryTitle.textContent = 'Download for Linux';
      primaryMeta.textContent = `${a.name} • ${formatMb(a.size)} • x64 Tarball`;
      secondaryBtn.classList.add('hidden');
      linuxBar.classList.remove('hidden');
      signLabel.textContent = 'Direct GitHub CDN • One-Line Script Below';
      state.activeHash = a.sha256;
    }

    hashShort.textContent = shortHash(state.activeHash);
  }

  function syncCardsFromState() {
    document.getElementById('navVersion').textContent = `v${state.version}`;
    document.getElementById('headerCta').textContent = `Get v${state.version}`;
    document.getElementById('releaseBadgeText').textContent =
      `Unified Release v${state.version} • Windows, Android & Linux`;
    document.getElementById('footerReleaseLink').textContent = `Release v${state.version}`;
    document.getElementById('footerReleaseLink').href =
      `https://github.com/${REPO}/releases/tag/${state.tag}`;

    const mapping = {
      'My.Music.Setup.1.2.0.exe': state.assets.winSetup,
      'My.Music.Portable.1.2.0.exe': state.assets.winPortable,
      'My.Music.Mobile.1.2.0.full.apk': state.assets.androidApk,
      'My.Music.1.2.0.tar.gz': state.assets.linuxTar,
    };

    Object.entries(mapping).forEach(([key, asset]) => {
      const card = document.querySelector(`.dl-card[data-asset="${key}"]`);
      if (!card || !asset) return;
      const nameEl = card.querySelector('[data-field="name"]');
      const sizeEl = card.querySelector('[data-field="size"]');
      const urlEl = card.querySelector('[data-field="url"]');
      const copyBtn = card.querySelector('.full-copy');
      if (nameEl) nameEl.textContent = asset.name;
      if (sizeEl) sizeEl.textContent = formatMb(asset.size);
      if (urlEl) urlEl.href = asset.url;
      if (copyBtn && asset.sha256) copyBtn.dataset.hash = asset.sha256;
    });

    const psCmd = document.getElementById('psVerifyCmd');
    const shCmd = document.getElementById('shVerifyCmd');
    const winExpected = document.getElementById('expectedWinHash');
    const sumsLink = document.getElementById('sumsLink');
    if (psCmd) psCmd.textContent = `Get-FileHash "$HOME\\Downloads\\${state.assets.winSetup.name}" -Algorithm SHA256`;
    if (shCmd) shCmd.textContent = `sha256sum ~/Downloads/${state.assets.linuxTar.name}`;
    if (winExpected && state.assets.winSetup.sha256) winExpected.textContent = state.assets.winSetup.sha256;
    if (sumsLink) sumsLink.href = `https://github.com/${REPO}/releases/download/${state.tag}/SHA256SUMS.txt`;

    renderHeroForOs(state.selectedOs);
  }

  async function refreshLatestRelease() {
    try {
      const res = await fetch(`https://api.github.com/repos/${REPO}/releases/latest`, {
        headers: { Accept: 'application/vnd.github+json' },
      });
      if (!res.ok) return;
      const rel = await res.json();
      if (!rel || !Array.isArray(rel.assets)) return;

      const byType = (rx) => rel.assets.find((a) => rx.test(a.name || ''));
      const setup = byType(/^My\.Music\.Setup\..*\.exe$/i);
      const portable = byType(/^My\.Music\.Portable\..*\.exe$/i);
      const apk = byType(/^My\.Music\.Mobile\..*\.apk$/i);
      const tar = byType(/^My\.Music\..*\.tar\.gz$/i);
      const verMatch = (rel.tag_name || rel.name || '').match(/(\d+\.\d+\.\d+(?:\.\d+)?)/);

      if (verMatch) state.version = verMatch[1];
      if (rel.tag_name) state.tag = rel.tag_name;

      const parseHashesFromRelease = () => {
        const map = {};
        if (typeof rel.body === 'string') {
          const rx = /\|\s*`?([^`|\s]+)`?\s*\|[^|]*\|\s*`?([a-f0-9]{64})`?\s*\|/gi;
          let m;
          while ((m = rx.exec(rel.body)) !== null) {
            map[m[1].trim()] = m[2].toLowerCase();
          }
        }
        for (const a of rel.assets) {
          if (a && typeof a.digest === 'string' && /^sha256:[a-f0-9]{64}$/i.test(a.digest)) {
            map[a.name] = a.digest.slice(7).toLowerCase();
          }
        }
        return map;
      };

      const hashes = parseHashesFromRelease();
      const merge = (cur, asset) => {
        if (!asset) return cur;
        return {
          name: asset.name,
          size: asset.size,
          url: asset.browser_download_url,
          sha256: hashes[asset.name] || cur.sha256,
        };
      };

      state.assets.winSetup = merge(state.assets.winSetup, setup);
      state.assets.winPortable = merge(state.assets.winPortable, portable);
      state.assets.androidApk = merge(state.assets.androidApk, apk);
      state.assets.linuxTar = merge(state.assets.linuxTar, tar);

      syncCardsFromState();
    } catch {
      // Keep verified v1.2.0 fallback if rate-limited or offline
    }
  }

  function wireInteractions() {
    document.querySelectorAll('.os-tab').forEach((btn) => {
      btn.addEventListener('click', () => renderHeroForOs(btn.dataset.os));
    });

    document.getElementById('heroCopyHashBtn')?.addEventListener('click', () => {
      copyText(state.activeHash, 'SHA-256 checksum copied');
    });

    document.querySelectorAll('.copy-btn[data-copy-target]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const target = document.getElementById(btn.dataset.copyTarget);
        if (target) copyText(target.textContent.trim(), 'Command copied');
      });
    });

    document.querySelectorAll('.copy-btn[data-hash]').forEach((btn) => {
      btn.addEventListener('click', () => {
        copyText(btn.dataset.hash, 'SHA-256 checksum copied');
      });
    });

    document.querySelectorAll('.vtab').forEach((tab) => {
      tab.addEventListener('click', () => {
        const id = tab.dataset.guide;
        document.querySelectorAll('.vtab').forEach((t) => t.classList.toggle('active', t === tab));
        document.querySelectorAll('.guide-panel').forEach((p) => {
          p.classList.toggle('active', p.id === `guide-${id}`);
        });
      });
    });

    document.querySelectorAll('.demo-tcard').forEach((card) => {
      card.addEventListener('click', () => {
        document.querySelectorAll('.demo-tcard').forEach((c) => {
          c.classList.toggle('active', c === card);
          const eq = c.querySelector('.eq-bars');
          if (c === card && !eq) {
            const bars = document.createElement('span');
            bars.className = 'eq-bars';
            bars.setAttribute('aria-hidden', 'true');
            bars.innerHTML = '<i></i><i></i><i></i>';
            c.querySelector('.demo-art')?.appendChild(bars);
          } else if (c !== card && eq) {
            eq.remove();
          }
        });
        state.hue = Number(card.dataset.hue) || 264;
        document.getElementById('demoNowTitle').textContent = card.dataset.title || '';
        document.getElementById('demoNowArtist').textContent = card.dataset.artist || '';
        document.getElementById('demoLyricLine').textContent = `“${card.dataset.lyric || ''}”`;
      });
    });

    document.querySelectorAll('.viz-pill').forEach((pill) => {
      pill.addEventListener('click', () => {
        state.vizMode = pill.dataset.viz || 'bars';
        document.querySelectorAll('.viz-pill').forEach((p) => p.classList.toggle('active', p === pill));
      });
    });
  }

  function startVisualizers() {
    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    const heroCanvas = document.getElementById('heroSpectrum');
    const mockCanvas = document.getElementById('mockupCanvas');
    let t = 0;

    function drawHero() {
      if (!heroCanvas) return;
      const w = heroCanvas.width = heroCanvas.clientWidth || 1200;
      const h = heroCanvas.height = heroCanvas.clientHeight || 560;
      const ctx = heroCanvas.getContext('2d');
      ctx.clearRect(0, 0, w, h);

      ctx.beginPath();
      for (let x = 0; x <= w; x += 12) {
        const y = h * 0.72 + Math.sin(x * 0.008 + t * 1.4) * 26 + Math.cos(x * 0.017 - t) * 14;
        if (x === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
      }
      ctx.strokeStyle = 'rgba(139, 92, 246, 0.36)';
      ctx.lineWidth = 2;
      ctx.stroke();
    }

    function drawMockup() {
      if (!mockCanvas) return;
      const ctx = mockCanvas.getContext('2d');
      const w = mockCanvas.width;
      const h = mockCanvas.height;
      ctx.clearRect(0, 0, w, h);

      const hue = state.hue;
      if (state.vizMode === 'bars') {
        const count = 34;
        const bw = (w - 20) / count;
        for (let i = 0; i < count; i++) {
          const val = 0.25 + 0.65 * Math.abs(Math.sin(t * 2.4 + i * 0.36) * Math.cos(t * 1.1 - i * 0.14));
          const bh = val * (h - 16);
          ctx.fillStyle = `hsla(${hue + i * 1.8}, 88%, 68%, 0.85)`;
          ctx.fillRect(10 + i * bw, h - 6 - bh, Math.max(3, bw - 3), bh);
        }
      } else if (state.vizMode === 'wave') {
        for (let layer = 0; layer < 2; layer++) {
          ctx.beginPath();
          for (let x = 0; x <= w; x += 4) {
            const amp = layer === 0 ? 22 : 14;
            const y = h / 2 + Math.sin(x * 0.032 + t * (2.6 + layer)) * amp * Math.sin((x / w) * Math.PI);
            if (x === 0) ctx.moveTo(x, y);
            else ctx.lineTo(x, y);
          }
          ctx.strokeStyle = layer === 0 ? `hsla(${hue}, 90%, 70%, 0.9)` : 'rgba(34, 211, 238, 0.7)';
          ctx.lineWidth = 2.4;
          ctx.stroke();
        }
      } else {
        const cx = w / 2;
        const cy = h / 2;
        for (let r = 0; r < 3; r++) {
          const rad = 14 + r * 11 + Math.sin(t * 3 + r) * 3;
          ctx.beginPath();
          ctx.arc(cx, cy, rad, t + r, t + r + Math.PI * 1.45);
          ctx.strokeStyle = `hsla(${hue + r * 35}, 90%, 70%, 0.85)`;
          ctx.lineWidth = 2.5;
          ctx.stroke();
        }
      }
    }

    drawHero();
    drawMockup();
    if (reduced) return;

    function tick() {
      t += 0.028;
      drawHero();
      drawMockup();
      requestAnimationFrame(tick);
    }
    requestAnimationFrame(tick);
  }

  renderHeroForOs(state.selectedOs);
  wireInteractions();
  startVisualizers();
  refreshLatestRelease();
})();
