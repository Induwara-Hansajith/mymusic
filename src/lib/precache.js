const fs = require('fs');
const path = require('path');
const os = require('os');
const http = require('http');
const https = require('https');

const VALID_PREFERENCES = new Set(['auto', 'low', 'medium', 'high']);
const VALID_TIERS = new Set(['low', 'medium', 'high']);
const TIER_RANK = { low: 0, medium: 1, high: 2 };
const MIN_VALID_BYTES = 4096;
const DEFAULT_MAX_BYTES = 300 * 1024 * 1024;
const LOW_BANDWIDTH_MAX_BYTES = 120 * 1024 * 1024;

function normalizeQualityPreference(value) {
  const clean = String(value || '').trim().toLowerCase();
  return VALID_PREFERENCES.has(clean) ? clean : 'auto';
}

function normalizeTier(value) {
  const clean = String(value || '').trim().toLowerCase();
  return VALID_TIERS.has(clean) ? clean : 'medium';
}

function normalizePreCacheCount(value) {
  const n = Number(value);
  if (!Number.isFinite(n)) return 5;
  if (n <= 0) return 0;
  if (n >= 8) return 10;
  return 5;
}

/**
 * Computes the adaptive quality tier ('low' | 'medium' | 'high') from
 * throughput EMA, browser NetworkInformation hints, and recent stalls.
 */
function computeAdaptiveTier({
  online = true,
  saveData = false,
  effectiveType = '',
  downlinkMbps = null,
  measuredThroughputKbps = null,
  recentStalls = 0,
  currentTier = 'high',
} = {}) {
  const safeCurrent = VALID_TIERS.has(currentTier) ? currentTier : 'high';
  if (!online) return safeCurrent;
  if (saveData || recentStalls >= 2) return 'low';

  const netType = String(effectiveType || '').toLowerCase();
  const browserKbps = (typeof downlinkMbps === 'number' && downlinkMbps > 0)
    ? downlinkMbps * 1000
    : null;

  let effectiveKbps = null;
  if (typeof measuredThroughputKbps === 'number' && measuredThroughputKbps > 0) {
    effectiveKbps = (browserKbps != null && browserKbps < measuredThroughputKbps)
      ? browserKbps * 0.35 + measuredThroughputKbps * 0.65
      : measuredThroughputKbps;
  } else if (browserKbps != null) {
    effectiveKbps = browserKbps;
  }

  let candidate;
  if (netType === 'slow-2g' || netType === '2g') {
    candidate = 'low';
  } else if (effectiveKbps != null) {
    const lowDrop = safeCurrent === 'low' ? 500 : 380;
    const highDrop = safeCurrent === 'high' ? 1200 : 1550;
    if (effectiveKbps < lowDrop) candidate = 'low';
    else if (effectiveKbps < highDrop) candidate = 'medium';
    else candidate = 'high';
  } else if (netType === '3g') {
    candidate = 'medium';
  } else {
    candidate = 'high';
  }

  if (recentStalls === 1) {
    if (candidate === 'high') return 'medium';
    if (candidate === 'medium' && safeCurrent !== 'high') return 'low';
  }
  return candidate;
}

function selectUpcomingTracks(queue, order, currentOrderPos, count, downloadedIds = new Set()) {
  const limit = normalizePreCacheCount(count);
  if (limit <= 0 || !Array.isArray(queue) || !Array.isArray(order) || currentOrderPos < 0) {
    return [];
  }
  const picked = [];
  const seen = new Set();
  const curIdx = order[currentOrderPos];
  if (curIdx != null && queue[curIdx] && queue[curIdx].id) {
    seen.add(queue[curIdx].id);
  }
  for (let p = currentOrderPos + 1; p < order.length && picked.length < limit; p++) {
    const track = queue[order[p]];
    if (!track || !track.id || track.localPath) continue;
    if (downloadedIds.has(track.id)) continue;
    if (seen.has(track.id)) continue;
    seen.add(track.id);
    picked.push(track);
  }
  return picked;
}

class PreCacheStore {
  constructor(cacheDir = path.join(os.tmpdir(), 'mymusic-precache')) {
    this.cacheDir = cacheDir;
    this.indexPath = path.join(cacheDir, 'index.json');
    this.entries = new Map();
    this.inFlight = new Map();
    this.initialized = false;
  }

  ensureInit() {
    if (this.initialized) return;
    this.initialized = true;
    fs.mkdirSync(this.cacheDir, { recursive: true });
    if (fs.existsSync(this.indexPath)) {
      try {
        const list = JSON.parse(fs.readFileSync(this.indexPath, 'utf8'));
        if (Array.isArray(list)) {
          for (const item of list) {
            if (!item || !item.key || !item.trackId || !item.fileName || !item.bytes) continue;
            const filePath = path.join(this.cacheDir, item.fileName);
            try {
              const st = fs.statSync(filePath);
              if (st.isFile() && st.size >= MIN_VALID_BYTES) {
                this.entries.set(item.key, {
                  key: item.key,
                  trackId: item.trackId,
                  quality: normalizeTier(item.quality),
                  fileName: item.fileName,
                  bytes: st.size,
                  contentType: item.contentType || 'audio/mp4',
                  lastAccessMs: Number(item.lastAccessMs) || Date.now(),
                });
              }
            } catch {}
          }
        }
      } catch {
        this.entries.clear();
      }
    }
    try {
      for (const name of fs.readdirSync(this.cacheDir)) {
        if (name.endsWith('.part') || name.endsWith('.tmp')) {
          try { fs.unlinkSync(path.join(this.cacheDir, name)); } catch {}
        }
      }
    } catch {}
  }

  saveIndex() {
    this.ensureInit();
    const tmpPath = this.indexPath + '.tmp';
    const data = JSON.stringify(Array.from(this.entries.values()));
    fs.writeFileSync(tmpPath, data, 'utf8');
    fs.renameSync(tmpPath, this.indexPath);
  }

  static cacheKey(trackId, tier) {
    return `${trackId}::${normalizeTier(tier)}`;
  }

  getCachedEntry(trackId, desiredTier = 'medium', { allowAny = false } = {}) {
    this.ensureInit();
    const cleanDesired = normalizeTier(desiredTier);
    const exactKey = PreCacheStore.cacheKey(trackId, cleanDesired);
    const exact = this.entries.get(exactKey);
    if (exact) {
      const fp = path.join(this.cacheDir, exact.fileName);
      if (fs.existsSync(fp)) {
        exact.lastAccessMs = Date.now();
        return { ...exact, filePath: fp };
      }
      this.entries.delete(exactKey);
    }

    const candidates = Array.from(this.entries.values())
      .filter((e) => e.trackId === trackId)
      .sort((a, b) => (TIER_RANK[b.quality] ?? 0) - (TIER_RANK[a.quality] ?? 0));

    for (const item of candidates) {
      if (!allowAny && (TIER_RANK[item.quality] ?? 0) < (TIER_RANK[cleanDesired] ?? 1)) {
        continue;
      }
      const fp = path.join(this.cacheDir, item.fileName);
      if (fs.existsSync(fp)) {
        item.lastAccessMs = Date.now();
        return { ...item, filePath: fp };
      }
      this.entries.delete(item.key);
    }
    return null;
  }

  getStats(quality = 'auto') {
    this.ensureInit();
    let totalBytes = 0;
    const trackIds = new Set();
    for (const e of this.entries.values()) {
      totalBytes += e.bytes;
      trackIds.add(e.trackId);
    }
    return {
      count: trackIds.size,
      fileCount: this.entries.size,
      bytes: totalBytes,
      maxBytes: quality === 'low' ? LOW_BANDWIDTH_MAX_BYTES : DEFAULT_MAX_BYTES,
    };
  }

  evictToLimit(maxBytes, { protectedTrackId = null, keepKey = null } = {}) {
    let total = 0;
    for (const e of this.entries.values()) total += e.bytes;
    if (total <= maxBytes) return;

    const ordered = Array.from(this.entries.values())
      .sort((a, b) => a.lastAccessMs - b.lastAccessMs);
    for (const entry of ordered) {
      if (total <= maxBytes) break;
      if (entry.key === keepKey) continue;
      if (protectedTrackId && entry.trackId === protectedTrackId) continue;
      this.entries.delete(entry.key);
      total -= entry.bytes;
      try { fs.unlinkSync(path.join(this.cacheDir, entry.fileName)); } catch {}
    }
  }

  evictTrack(trackId) {
    this.ensureInit();
    if (!trackId) return 0;
    let removed = 0;
    for (const [k, entry] of Array.from(this.entries.entries())) {
      if (entry.trackId === trackId) {
        this.entries.delete(k);
        try { fs.unlinkSync(path.join(this.cacheDir, entry.fileName)); } catch {}
        removed++;
      }
    }
    if (removed > 0) this.saveIndex();
    return removed;
  }

  putBuffer(trackId, tier, buffer, { contentType = 'audio/mp4', maxBytes = DEFAULT_MAX_BYTES, protectedTrackId = null } = {}) {
    this.ensureInit();
    if (!trackId || !Buffer.isBuffer(buffer) || buffer.length < MIN_VALID_BYTES) return null;
    const cleanTier = normalizeTier(tier);
    const key = PreCacheStore.cacheKey(trackId, cleanTier);
    const safeId = String(trackId).replace(/[^a-zA-Z0-9_-]/g, '_');
    const fileName = `${safeId}_${cleanTier}.audio`;
    const partPath = path.join(this.cacheDir, `${fileName}.${Date.now()}.part`);
    const finalPath = path.join(this.cacheDir, fileName);
    fs.writeFileSync(partPath, buffer);
    fs.renameSync(partPath, finalPath);
    this.entries.set(key, {
      key,
      trackId,
      quality: cleanTier,
      fileName,
      bytes: buffer.length,
      contentType,
      lastAccessMs: Date.now(),
    });
    this.evictToLimit(maxBytes, { protectedTrackId, keepKey: key });
    this.saveIndex();
    return { ...this.entries.get(key), filePath: finalPath };
  }

  async downloadUrl(trackId, tier, targetUrl, { headers = {}, maxBytes, onTransferSample } = {}) {
    this.ensureInit();
    const cleanTier = normalizeTier(tier);
    const key = PreCacheStore.cacheKey(trackId, cleanTier);
    const existing = this.getCachedEntry(trackId, cleanTier, { allowAny: false });
    if (existing) return existing;
    if (this.inFlight.has(key)) return this.inFlight.get(key);

    const task = (async () => {
      const safeId = String(trackId).replace(/[^a-zA-Z0-9_-]/g, '_');
      const fileName = `${safeId}_${cleanTier}.audio`;
      const partPath = path.join(this.cacheDir, `${fileName}.${Date.now()}.part`);
      const finalPath = path.join(this.cacheDir, fileName);

      const startedAt = Date.now();
      let downloaded = 0;

      let ws = null;
      try {
        const CHUNK_SIZE = 512 * 1024;
        const doRequest = (urlStr, extraHeaders = {}, redirectsLeft = 3) =>
          new Promise((resolve, reject) => {
            const parsed = new URL(urlStr);
            const lib = parsed.protocol === 'https:' ? https : http;
            const req = lib.get(parsed, {
              family: /[?&]ip=\d+\.\d+\.\d+\.\d+/i.test(urlStr) ? 4 : 0,
              headers: {
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
                ...headers,
                ...extraHeaders,
              },
              timeout: 18000,
            }, (res) => {
              if ([301, 302, 303, 307, 308].includes(res.statusCode) && res.headers.location && redirectsLeft > 0) {
                res.resume();
                resolve(doRequest(new URL(res.headers.location, urlStr).toString(), extraHeaders, redirectsLeft - 1));
                return;
              }
              resolve(res);
            });
            req.on('timeout', () => req.destroy(new Error('Pre-cache download timeout')));
            req.on('error', reject);
          });

        const pipeResponse = (res) =>
          new Promise((resolve) => {
            let chunkBytes = 0;
            let failed = false;
            const settle = (ok) => {
              resolve({ ok: ok && !failed && res.complete !== false, chunkBytes });
            };
            res.on('data', (chunk) => {
              if (!ws || ws.destroyed || ws.writableEnded) return;
              downloaded += chunk.length;
              chunkBytes += chunk.length;
              if (!ws.write(chunk)) {
                res.pause();
                ws.once('drain', () => {
                  if (!res.destroyed) res.resume();
                });
              }
            });
            res.on('aborted', () => { failed = true; settle(false); });
            res.on('error', () => { failed = true; settle(false); });
            res.on('close', () => settle(res.complete === true));
            res.on('end', () => settle(res.complete !== false));
          });

        let expectedTotal = 0;
        let usedBounded = false;
        let firstRes = await doRequest(targetUrl);
        if (firstRes.statusCode === 403) {
          firstRes.resume();
          firstRes = await doRequest(targetUrl, { Range: `bytes=0-${CHUNK_SIZE - 1}` });
          usedBounded = firstRes.statusCode === 206;
        }
        if (firstRes.statusCode < 200 || firstRes.statusCode >= 300) {
          firstRes.resume();
          throw new Error(`HTTP ${firstRes.statusCode}`);
        }

        const ct = String(firstRes.headers['content-type'] || 'audio/mp4').split(';')[0];
        const crFirst = String(firstRes.headers['content-range'] || '');
        const crMatchFirst = crFirst.match(/bytes\s+\d+-\d+\/(\d+)/i);
        if (crMatchFirst) {
          expectedTotal = parseInt(crMatchFirst[1], 10) || 0;
        } else {
          const clFirst = parseInt(String(firstRes.headers['content-length'] || '0'), 10);
          if (clFirst > 0) expectedTotal = clFirst;
        }

        ws = fs.createWriteStream(partPath);
        let wsErr = null;
        ws.on('error', (err) => { wsErr = err; });
        const firstTransfer = await pipeResponse(firstRes);
        let fullyCompleted = firstTransfer.ok && (expectedTotal <= 0 || downloaded >= expectedTotal);

        // Retry/resume via Range slices when chunked 403 or premature upstream TCP drops occur
        let attempts = 0;
        while (!fullyCompleted && attempts < 16) {
          attempts++;
          if (expectedTotal > 0 && downloaded >= expectedTotal) {
            fullyCompleted = true;
            break;
          }
          const rangeHeader = usedBounded
            ? `bytes=${downloaded}-${expectedTotal > 0 ? Math.min(expectedTotal - 1, downloaded + CHUNK_SIZE - 1) : downloaded + CHUNK_SIZE - 1}`
            : `bytes=${downloaded}-${expectedTotal > 0 ? expectedTotal - 1 : ''}`;
          let sliceRes;
          try {
            sliceRes = await doRequest(targetUrl, { Range: rangeHeader });
            if (sliceRes.statusCode === 403 && !usedBounded) {
              sliceRes.resume();
              usedBounded = true;
              sliceRes = await doRequest(targetUrl, {
                Range: `bytes=${downloaded}-${expectedTotal > 0 ? Math.min(expectedTotal - 1, downloaded + CHUNK_SIZE - 1) : downloaded + CHUNK_SIZE - 1}`,
              });
            }
          } catch {
            await new Promise((r) => setTimeout(r, 200));
            continue;
          }
          if (sliceRes.statusCode !== 206 && sliceRes.statusCode !== 200) {
            sliceRes.resume();
            throw new Error(`HTTP ${sliceRes.statusCode}`);
          }
          // Ignore redundant 200 full-restart if server doesn't support Range cleanly
          if (sliceRes.statusCode === 200 && downloaded > 0) {
            sliceRes.resume();
            throw new Error('Server refused Range resume after partial transfer');
          }
          if (expectedTotal <= 0) {
            const cr = String(sliceRes.headers['content-range'] || '');
            const m = cr.match(/bytes\s+\d+-\d+\/(\d+)/i);
            if (m) expectedTotal = parseInt(m[1], 10) || 0;
          }
          const prev = downloaded;
          const stepRes = await pipeResponse(sliceRes);
          if (downloaded <= prev) break;
          if (expectedTotal > 0) {
            fullyCompleted = downloaded >= expectedTotal;
          } else if (!usedBounded && stepRes.ok) {
            fullyCompleted = true;
          }
        }

        await new Promise((resolve, reject) => {
          if (wsErr) return reject(wsErr);
          if (ws.closed || ws.destroyed) return resolve();
          ws.once('finish', resolve);
          ws.once('error', reject);
          ws.end();
        });
        if (wsErr) throw wsErr;

        if (!fullyCompleted || downloaded < MIN_VALID_BYTES || (expectedTotal > 0 && downloaded < expectedTotal)) {
          try { fs.unlinkSync(partPath); } catch {}
          return null;
        }
        const result = { contentType: ct, bytes: downloaded };

        if (!result || result.bytes < MIN_VALID_BYTES) {
          try { fs.unlinkSync(partPath); } catch {}
          return null;
        }
        const elapsedMs = Date.now() - startedAt;
        if (typeof onTransferSample === 'function' && downloaded >= 32768 && elapsedMs >= 80) {
          const parsedTarget = new URL(targetUrl);
          if (parsedTarget.hostname !== '127.0.0.1' && parsedTarget.hostname !== 'localhost') {
            onTransferSample(downloaded, elapsedMs);
          }
        }
        fs.renameSync(partPath, finalPath);
        this.entries.set(key, {
          key,
          trackId,
          quality: cleanTier,
          fileName,
          bytes: result.bytes,
          contentType: result.contentType,
          lastAccessMs: Date.now(),
        });
        const limit = maxBytes || (cleanTier === 'low' ? LOW_BANDWIDTH_MAX_BYTES : DEFAULT_MAX_BYTES);
        this.evictToLimit(limit, { keepKey: key });
        this.saveIndex();
        return { ...this.entries.get(key), filePath: finalPath };
      } catch {
        if (ws && !ws.closed) {
          await new Promise((resolve) => {
            const done = () => resolve();
            ws.once('close', done);
            ws.once('error', done);
            try { ws.end(); } catch { try { ws.destroy(); } catch {} done(); }
            setTimeout(() => { try { ws.destroy(); } catch {} resolve(); }, 500);
          });
        }
        try { fs.unlinkSync(partPath); } catch {}
        return null;
      } finally {
        this.inFlight.delete(key);
      }
    })();

    this.inFlight.set(key, task);
    return task;
  }

  clear() {
    this.ensureInit();
    this.entries.clear();
    try {
      for (const name of fs.readdirSync(this.cacheDir)) {
        try { fs.unlinkSync(path.join(this.cacheDir, name)); } catch {}
      }
    } catch {}
  }
}

module.exports = {
  PreCacheStore,
  normalizeQualityPreference,
  normalizeTier,
  normalizePreCacheCount,
  computeAdaptiveTier,
  selectUpcomingTracks,
  DEFAULT_MAX_BYTES,
  LOW_BANDWIDTH_MAX_BYTES,
};
