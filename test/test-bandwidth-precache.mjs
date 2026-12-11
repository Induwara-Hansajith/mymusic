import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const precache = require('../src/lib/precache.js');
const saavn = require('../src/lib/saavn.js');
const ytm = require('../src/lib/ytm.js');

describe('Adaptive bandwidth quality and Next-5 / Next-10 pre-cache', () => {
  it('computes adaptive quality tiers cleanly from throughput, browser hints, and stalls', () => {
    assert.equal(
      precache.computeAdaptiveTier({ online: true, downlinkMbps: 12, measuredThroughputKbps: 4000 }),
      'high'
    );
    assert.equal(
      precache.computeAdaptiveTier({ online: true, measuredThroughputKbps: 800 }),
      'medium'
    );
    assert.equal(
      precache.computeAdaptiveTier({ online: true, measuredThroughputKbps: 250 }),
      'low'
    );
    assert.equal(
      precache.computeAdaptiveTier({ online: true, saveData: true, measuredThroughputKbps: 5000 }),
      'low'
    );
    assert.equal(
      precache.computeAdaptiveTier({ online: true, measuredThroughputKbps: 4000, recentStalls: 2 }),
      'low'
    );
    assert.equal(precache.normalizeQualityPreference('weird'), 'auto');
    assert.equal(precache.normalizePreCacheCount(undefined), 5);
    assert.equal(precache.normalizePreCacheCount(10), 10);
    assert.equal(precache.normalizePreCacheCount(0), 0);
  });

  it('orders Saavn bitrates and yt-dlp strategies by requested quality tier', () => {
    const raw = 'https://aac.saavncdn.com/077/demo_96.mp4';
    const low = saavn.selectBitrateVariants(raw, true, 'low');
    assert.equal(low[0], 'https://aac.saavncdn.com/077/demo_96.mp4');
    assert.ok(low.includes('https://aac.saavncdn.com/077/demo_48.mp4'));
    assert.ok(!low.some((u) => u.includes('_320.')));

    const med = saavn.selectBitrateVariants(raw, true, 'medium');
    assert.equal(med[0], 'https://aac.saavncdn.com/077/demo_160.mp4');

    const high = saavn.selectBitrateVariants(raw, true, 'high');
    assert.equal(high[0], 'https://aac.saavncdn.com/077/demo_320.mp4');

    const ytLow = ytm.getYtdlpStrategies('low');
    assert.match(ytLow[0][1], /abr<=96/);
    const ytMed = ytm.getYtdlpStrategies('medium');
    assert.match(ytMed[0][1], /abr<=160/);
    const ytHigh = ytm.getYtdlpStrategies('high');
    assert.ok(ytHigh[0][1].startsWith('18/'));
  });

  it('selects next 5 or 10 upcoming unique tracks and skips local/downloaded items', () => {
    const queue = Array.from({ length: 16 }, (_, i) => ({
      id: `track_${i}`,
      title: `Track ${i}`,
      artist: 'Artist',
      localPath: i === 2 ? 'C:\\Music\\track_2.mp3' : null,
    }));
    const order = queue.map((_, i) => i);

    const next5 = precache.selectUpcomingTracks(queue, order, 0, 5, new Set(['track_4']));
    assert.deepEqual(next5.map((t) => t.id), ['track_1', 'track_3', 'track_5', 'track_6', 'track_7']);

    const next10 = precache.selectUpcomingTracks(queue, order, 0, 10, new Set(['track_4']));
    assert.equal(next10.length, 10);
    assert.equal(next10[0].id, 'track_1');
    assert.equal(next10[9].id, 'track_12');
  });

  it('downloads normal and 403-ranged streams to disk atomically and evicts LRU entries cleanly', async () => {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'mymusic_node_precache_'));
    const store = new precache.PreCacheStore(tmpDir);
    const payload = Buffer.alloc(12000, 66);

    const server = http.createServer((req, res) => {
      if (req.url === '/ranged') {
        const range = req.headers.range;
        if (!range) {
          res.writeHead(403);
          res.end();
          return;
        }
        const m = range.match(/bytes=(\d+)-(\d*)/);
        const start = Number(m[1]);
        const end = Math.min(payload.length - 1, m[2] ? Number(m[2]) : payload.length - 1);
        res.writeHead(206, {
          'Content-Type': 'audio/mp4',
          'Content-Range': `bytes ${start}-${end}/${payload.length}`,
          'Content-Length': String(end - start + 1),
        });
        res.end(payload.subarray(start, end + 1));
        return;
      }
      res.writeHead(200, { 'Content-Type': 'audio/mp4', 'Content-Length': String(payload.length) });
      res.end(payload);
    });

    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    const port = server.address().port;

    try {
      const a = await store.downloadUrl('songA', 'low', `http://127.0.0.1:${port}/direct`, { maxBytes: 16000 });
      assert.ok(a && a.bytes === 12000);

      const b = await store.downloadUrl('songB', 'low', `http://127.0.0.1:${port}/ranged`, { maxBytes: 16000 });
      assert.ok(b && b.bytes === 12000);
      assert.deepEqual(fs.readFileSync(b.filePath), payload);

      // songA should be evicted to respect maxBytes = 16000
      assert.equal(store.getCachedEntry('songA', 'low'), null);
      assert.ok(store.getCachedEntry('songB', 'low'));
      assert.equal(store.getCachedEntry('songB', 'high', { allowAny: false }), null);
      assert.ok(store.getCachedEntry('songB', 'high', { allowAny: true }));
    } finally {
      store.clear();
      await new Promise((resolve) => server.close(resolve));
      fs.rmSync(tmpDir, { recursive: true, force: true });
    }
  });

  it('rejects or completes truncated streams instead of saving half-downloaded tracks', async () => {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'mymusic_node_trunc_'));
    const store = new precache.PreCacheStore(tmpDir);
    const partial = Buffer.alloc(6144, 67);

    const server = http.createServer((req, res) => {
      if (req.url === '/always-trunc') {
        res.writeHead(200, { 'Content-Type': 'audio/mp4', 'Content-Length': '16384' });
        res.write(partial, () => req.socket.destroy());
        return;
      }
      // First open request drops mid-stream; subsequent Range resumes complete cleanly
      const full = Buffer.alloc(16384, 68);
      const range = req.headers.range;
      if (!range) {
        res.writeHead(200, { 'Content-Type': 'audio/mp4', 'Content-Length': String(full.length) });
        res.write(full.subarray(0, 6144), () => req.socket.destroy());
        return;
      }
      const m = range.match(/bytes=(\d+)-(\d*)/);
      const start = Number(m[1]);
      const end = Math.min(full.length - 1, m[2] ? Number(m[2]) : full.length - 1);
      res.writeHead(206, {
        'Content-Type': 'audio/mp4',
        'Content-Range': `bytes ${start}-${end}/${full.length}`,
        'Content-Length': String(end - start + 1),
      });
      res.end(full.subarray(start, end + 1));
    });

    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    const port = server.address().port;

    try {
      const bad = await store.downloadUrl('truncSong', 'low', `http://127.0.0.1:${port}/always-trunc`);
      assert.equal(bad, null, 'Must never save truncated partial download as cached');
      assert.equal(store.getCachedEntry('truncSong', 'low'), null);

      const resumed = await store.downloadUrl('resumeSong', 'low', `http://127.0.0.1:${port}/resume`);
      assert.ok(resumed && resumed.bytes === 16384, 'Must resume dropped download via Range and verify full size');
      assert.equal(fs.readFileSync(resumed.filePath).length, 16384);
    } finally {
      store.clear();
      await new Promise((resolve) => server.close(resolve));
      fs.rmSync(tmpDir, { recursive: true, force: true });
    }
  });
});
