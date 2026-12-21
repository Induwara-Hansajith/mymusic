import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const ytm = require('../src/lib/ytm.js');
const precache = require('../src/lib/precache.js');

describe('Playback survival, stream URL expiry, and stale cache eviction', () => {
  it('flags YouTube stream URLs expiring within the safety window while sparing fresh or unexpiring URLs', () => {
    const nowMs = 1_750_000_000_000;
    const nowSec = Math.floor(nowMs / 1000);

    // Already expired and within 10-minute default buffer -> expiring soon
    assert.equal(
      ytm.isStreamUrlExpiringSoon(`https://rr1---sn-test.googlevideo.com/videoplayback?expire=${nowSec - 30}`, undefined, nowMs),
      true
    );
    assert.equal(
      ytm.isStreamUrlExpiringSoon(`https://rr1---sn-test.googlevideo.com/videoplayback?expire=${nowSec + 300}`, undefined, nowMs),
      true
    );

    // Exactly at boundary (now + margin)
    assert.equal(
      ytm.isStreamUrlExpiringSoon(`https://rr1---sn-test.googlevideo.com/videoplayback?expire=${nowSec + 600}`, undefined, nowMs),
      true
    );

    // Safely beyond margin (45 minutes left) -> fresh
    assert.equal(
      ytm.isStreamUrlExpiringSoon(`https://rr1---sn-test.googlevideo.com/videoplayback?expire=${nowSec + 2700}`, undefined, nowMs),
      false
    );

    // Custom smaller margin
    assert.equal(
      ytm.isStreamUrlExpiringSoon(`https://rr1---sn-test.googlevideo.com/videoplayback?expire=${nowSec + 120}`, 60_000, nowMs),
      false
    );

    // Non-expiring / missing / malformed URLs should not falsely trigger expiry
    assert.equal(ytm.isStreamUrlExpiringSoon('https://aac.saavncdn.com/077/demo_320.mp4', undefined, nowMs), false);
    assert.equal(ytm.isStreamUrlExpiringSoon('https://example.com/audio?expire=bad', undefined, nowMs), false);
    assert.equal(ytm.isStreamUrlExpiringSoon('', undefined, nowMs), false);
  });

  it('exposes invalidateStream safely for missing and malformed track IDs', () => {
    assert.equal(typeof ytm.invalidateStream, 'function');
    assert.doesNotThrow(() => {
      ytm.invalidateStream('');
      ytm.invalidateStream(null);
      ytm.invalidateStream('dQw4w9WgXcQ');
    });
  });

  it('evicts all cached tiers for a broken track without disturbing healthy cached tracks', async () => {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'mymusic_evict_'));
    const store = new precache.PreCacheStore(tmpDir);
    const bodyA = Buffer.alloc(8192, 65);
    const bodyB = Buffer.alloc(8192, 66);

    const server = http.createServer((req, res) => {
      const payload = req.url === '/trackA' ? bodyA : bodyB;
      res.writeHead(200, {
        'Content-Type': 'audio/mp4',
        'Content-Length': String(payload.length),
      });
      res.end(payload);
    });

    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    const port = server.address().port;

    try {
      const aLow = await store.downloadUrl('trackA', 'low', `http://127.0.0.1:${port}/trackA`, { maxBytes: 1024 * 1024 });
      const aHigh = await store.downloadUrl('trackA', 'high', `http://127.0.0.1:${port}/trackA`, { maxBytes: 1024 * 1024 });
      const bHigh = await store.downloadUrl('trackB', 'high', `http://127.0.0.1:${port}/trackB`, { maxBytes: 1024 * 1024 });

      assert.ok(aLow && aHigh && bHigh);
      assert.ok(fs.existsSync(aLow.filePath));
      assert.ok(fs.existsSync(aHigh.filePath));
      assert.ok(fs.existsSync(bHigh.filePath));

      const removed = store.evictTrack('trackA');
      assert.equal(removed, 2);
      assert.equal(store.getCachedEntry('trackA', 'low', { allowAny: true }), null);
      assert.equal(store.getCachedEntry('trackA', 'high', { allowAny: true }), null);
      assert.equal(fs.existsSync(aLow.filePath), false);
      assert.equal(fs.existsSync(aHigh.filePath), false);

      // Healthy track remains available on disk and in index
      const bCheck = store.getCachedEntry('trackB', 'high', { allowAny: false });
      assert.ok(bCheck);
      assert.equal(fs.existsSync(bCheck.filePath), true);

      // Evicting an absent or empty track ID is a safe no-op
      assert.equal(store.evictTrack('missingTrack'), 0);
      assert.equal(store.evictTrack(''), 0);
    } finally {
      store.clear();
      await new Promise((resolve) => server.close(resolve));
      fs.rmSync(tmpDir, { recursive: true, force: true });
    }
  });

  it('orders JioSaavn streams ahead of YouTube and demotes 1 MB-limited YouTube URLs', () => {
    const ordered = ytm.mergeStreamCandidates({
      ytUrls: ['yt-limited', 'yt-full', 'saavn-320'],
      ytFullRangeUrls: ['yt-full'],
      saavnUrls: ['saavn-320', 'saavn-96'],
    });
    assert.deepEqual(ordered, ['saavn-320', 'saavn-96', 'yt-full', 'yt-limited']);

    const ytOnly = ytm.mergeStreamCandidates({
      ytUrls: ['yt-limited'],
      ytFullRangeUrls: [],
      saavnUrls: [],
    });
    assert.deepEqual(ytOnly, ['yt-limited']);
  });

  it('preserves playback timestamp across fallback URL switches and mid-track recovery', () => {
    const appPath = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')), '../src/renderer/app.js');
    const src = fs.readFileSync(appPath, 'utf8');
    assert.match(src, /function startUrl\(i, resumeSec = 0\)/);
    assert.match(src, /startUrl\(S\.curUrlIdx \+ 1, resumeSec > 1\.5 \? resumeSec : 0\)/);
    assert.match(src, /el\.addEventListener\('loadedmetadata', onMeta\)/);
    assert.match(src, /el\.addEventListener\('canplay', onCanPlay\)/);
    assert.match(src, /Never let a silent seek failure or 0:00 reset overwrite _lastGoodTime/);
    assert.match(src, /clearRecoverySeekState/);
    assert.match(src, /startUrl\(0, resumeSec\)/);
  });

  it('selects past-cutoff byte ranges above 1 MB and skips tiny or non-YouTube URLs', () => {
    assert.equal(
      ytm.pastCutoffRangeHeader('https://rr1---sn-test.googlevideo.com/videoplayback?clen=5380030'),
      'bytes=2097152-2098175'
    );
    assert.equal(
      ytm.pastCutoffRangeHeader('https://rr1---sn-test.googlevideo.com/videoplayback?clen=1666892'),
      'bytes=1500000-1501023'
    );
    assert.equal(
      ytm.pastCutoffRangeHeader('https://rr1---sn-test.googlevideo.com/videoplayback?itag=140'),
      'bytes=1500000-1501023'
    );
    assert.equal(
      ytm.pastCutoffRangeHeader('https://rr1---sn-test.googlevideo.com/videoplayback?clen=1200000'),
      'bytes=1198976-1199999'
    );
    assert.equal(
      ytm.pastCutoffRangeHeader('https://rr1---sn-test.googlevideo.com/videoplayback?clen=629000'),
      null
    );
    assert.equal(
      ytm.pastCutoffRangeHeader('https://aac.saavncdn.com/077/demo_320.mp4'),
      null
    );
  });

  it('follows 302 redirects when probing stream URLs', async () => {
    const server = http.createServer((req, res) => {
      if (req.url === '/redir-ok') {
        res.writeHead(302, { Location: '/target-ok' });
        res.end();
        return;
      }
      if (req.url === '/redir-403') {
        res.writeHead(302, { Location: '/target-403' });
        res.end();
        return;
      }
      if (req.url === '/target-ok') {
        res.writeHead(206, { 'Content-Range': 'bytes 0-1023/4096', 'Content-Length': '1024' });
        res.end(Buffer.alloc(1024));
        return;
      }
      res.writeHead(403);
      res.end();
    });

    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    const port = server.address().port;
    try {
      assert.equal(await ytm.probeRangeStatus(`http://127.0.0.1:${port}/redir-ok`, 'bytes=0-1023', 3000), true);
      assert.equal(await ytm.probeRangeStatus(`http://127.0.0.1:${port}/redir-403`, 'bytes=0-1023', 3000), false);
    } finally {
      await new Promise((resolve) => server.close(resolve));
    }
  });

  it('rejects googlevideo URLs that pass 1 MB but return 403 at 1.5 MB / 2 MB', async () => {
    const seenRanges = [];
    const server = http.createServer((req, res) => {
      const range = req.headers.range || '';
      seenRanges.push(range);
      if (range === 'bytes=0-1023' || range === 'bytes=1048576-1049599') {
        res.writeHead(206, { 'Content-Range': 'bytes 0-1023/4261524', 'Content-Length': '1024' });
        res.end(Buffer.alloc(1024));
        return;
      }
      res.writeHead(403);
      res.end();
    });

    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    const port = server.address().port;
    try {
      // Simulate googlevideo URL parsing via pastCutoffRangeHeader check + range probe directly
      const range2m = ytm.pastCutoffRangeHeader('https://rr1---sn-test.googlevideo.com/videoplayback?clen=4261524');
      assert.equal(range2m, 'bytes=2097152-2098175');
      assert.equal(await ytm.probeRangeStatus(`http://127.0.0.1:${port}/videoplayback`, 'bytes=1048576-1049599', 3000), true);
      assert.equal(await ytm.probeRangeStatus(`http://127.0.0.1:${port}/videoplayback`, range2m, 3000), false);
      assert.ok(seenRanges.includes('bytes=2097152-2098175'));
    } finally {
      await new Promise((resolve) => server.close(resolve));
    }
  });

  it('guards desktop proxy resume retries against splicing non-206 or mismatched bytes', () => {
    const mainPath = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')), '../src/main.js');
    const src = fs.readFileSync(mainPath, 'utf8');
    assert.match(src, /const validResumeStatus = code === 206 \|\| \(code === 200 && rangeStart === 0/);
    assert.match(src, /const offsetMismatch = code === 206 && crMatch && reqRangeMatch/);
    assert.match(src, /if \(!validResumeStatus \|\| offsetMismatch\)/);
    assert.match(src, /cleanupResListeners\(\)/);
  });

  it('does not pin IPv6 googlevideo URLs to IPv4 in background pre-cache', () => {
    const precachePath = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')), '../src/lib/precache.js');
    const src = fs.readFileSync(precachePath, 'utf8');
    assert.ok(
      src.includes('family: /[?&]ip=\\d+\\.\\d+\\.\\d+\\.\\d+/i.test(urlStr) ? 4 : 0'),
      'precache.js must only pin family: 4 for IPv4-bound URLs'
    );
  });
});
