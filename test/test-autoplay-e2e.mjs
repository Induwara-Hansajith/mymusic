// End-to-end Electron CDP verification for Autoplay continuation, artist diversity, Search radio, and Play Next preservation.
import { spawn } from 'child_process';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const appRoot = path.resolve(__dirname, '..');
const PORT = 9244;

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
  const tmpUserData = fs.mkdtempSync(path.join(os.tmpdir(), 'mymusic-ap-'));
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

    for (let i = 0; i < 40; i++) {
      const ready = await client.eval(`!!(window.AutoplayHelper && document.getElementById('searchInput') && typeof playFromSearch === 'function')`).catch(() => false);
      if (ready) break;
      await sleep(300);
    }

    // Mute output for automated test
    await client.eval(`setVolume(0); settings().radio = true; settings().repeat = 'off';`);

    // 1. Search for a single artist and click a song -> should start 1-song seed + populate diverse multi-artist radio
    const searchRes = await client.eval(`
      (async () => {
        const inp = document.getElementById('searchInput');
        inp.value = 'Kasun Kalhara';
        await doSearch('Kasun Kalhara');
        for (let i = 0; i < 30; i++) {
          await new Promise(r => setTimeout(r, 400));
          const card = document.querySelector('#searchGrid .tcard');
          if (card) {
            card.click();
            break;
          }
        }
        // Wait for Autoplay radio to populate S.order
        for (let i = 0; i < 35; i++) {
          await new Promise(r => setTimeout(r, 400));
          if (S.order.length > 5 && !radioLoading) break;
        }
        const tracks = S.order.map(idx => S.queue[idx]);
        let consecutiveSame = 0;
        for (let i = 1; i < tracks.length; i++) {
          if (AutoplayHelper.sharesArtist(tracks[i - 1], tracks[i])) consecutiveSame++;
        }
        return {
          queueLen: tracks.length,
          firstArtist: tracks[0]?.artist || '',
          secondArtist: tracks[1]?.artist || '',
          consecutiveSame,
          distinctArtists: new Set(tracks.map(t => AutoplayHelper.primaryArtistKey(t.artist)).filter(Boolean)).size
        };
      })()
    `);
    console.log('[Autoplay E2E] Search + Radio:', searchRes);
    assert.ok(searchRes.queueLen >= 6, `Expected >= 6 queued radio tracks, got ${searchRes.queueLen}`);
    assert.ok(searchRes.distinctArtists >= 3, `Expected >= 3 distinct artists, got ${searchRes.distinctArtists}`);
    assert.equal(searchRes.consecutiveSame, 0, 'Autoplay must never schedule same artist consecutively');

    // 2. Test Play Next preservation under Shuffle
    const playNextRes = await client.eval(`
      (async () => {
        const cur = curTrack();
        const pinnedCandidate = {
          id: 'pin_same_art_1',
          title: 'Pinned Same Artist Song',
          artist: cur.artist,
          duration: 180,
          thumb: ''
        };
        S.menuTrack = pinnedCandidate;
        await menuAction('play-next');
        setShuffle(true);
        const upcoming = S.order.slice(S.oi + 1).map(idx => S.queue[idx]);
        let tailConsecutiveSame = 0;
        for (let i = 2; i < upcoming.length; i++) {
          if (AutoplayHelper.sharesArtist(upcoming[i - 1], upcoming[i])) tailConsecutiveSame++;
        }
        return {
          nextUpId: upcoming[0]?.id,
          nextUpPinned: !!upcoming[0]?._playNext,
          tailConsecutiveSame,
          upcomingLen: upcoming.length
        };
      })()
    `);
    console.log('[Autoplay E2E] Play Next + Shuffle:', playNextRes);
    assert.equal(playNextRes.nextUpId, 'pin_same_art_1');
    assert.equal(playNextRes.nextUpPinned, true);
    assert.equal(playNextRes.tailConsecutiveSame, 0);

    // 3. Test end-of-playlist continuation (last track finishes -> autoplay extends queue instead of stopping)
    const playlistEndRes = await client.eval(`
      (async () => {
        setShuffle(false);
        const pl = [
          { id: '4NRXx6U8ABQ', title: 'Blinding Lights', artist: 'The Weeknd', duration: 200, thumb: '' },
          { id: '34Na4j8AVgA', title: 'Starboy', artist: 'The Weeknd', duration: 230, thumb: '' }
        ];
        S.queue = pl.map(t => ({ ...t }));
        S.order = [0, 1];
        S.oi = 1; // At the very end of the playlist
        S.curTrack = S.queue[1];
        radioFailStreak = 0;
        radioFailCooldownUntil = 0;
        radioLastSeedKey = '';
        await next(true); // Simulate track finishing at end of playlist
        const newLen = S.order.length;
        const nextTr = S.queue[S.order[S.oi]];
        const upcoming = S.order.slice(S.oi).map(i => S.queue[i]);
        let consecutiveSame = 0;
        for (let i = 1; i < upcoming.length; i++) {
          if (AutoplayHelper.sharesArtist(upcoming[i - 1], upcoming[i])) consecutiveSame++;
        }
        return {
          newLen,
          oi: S.oi,
          nextTrackId: nextTr?.id,
          nextTrackArtist: nextTr?.artist,
          consecutiveSame
        };
      })()
    `);
    console.log('[Autoplay E2E] End of playlist continuation:', playlistEndRes);
    assert.ok(playlistEndRes.newLen > 5, `Expected playlist to extend past 2 tracks, got ${playlistEndRes.newLen}`);
    assert.equal(playlistEndRes.oi, 2);
    assert.ok(playlistEndRes.nextTrackId && playlistEndRes.nextTrackId !== '34Na4j8AVgA');
    assert.equal(playlistEndRes.consecutiveSame, 0);

    console.log('PASS [test-autoplay-e2e] All live Electron Autoplay & Play Next checks passed!');
    client.close();
  } finally {
    cleanup();
  }
}

run().catch((err) => {
  console.error('[AUTOPLAY E2E FAIL]', err);
  process.exit(1);
});
