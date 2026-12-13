/**
 * Shared Autoplay, Diversity & Queue Ordering Helpers for My Music
 * Works as both a Node CommonJS module (ytm.js, tests) and a browser script (app.js).
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) {
    module.exports = api;
  }
  if (root) {
    root.AutoplayHelper = api;
  }
})(typeof window !== 'undefined' ? window : globalThis, function () {
  'use strict';

  const TITLE_MODIFIERS_RE = /\b(?:feat|ft|featuring|official|lyrics?|lyric video|audio|video|music video|visualizer|hd|4k|remix|slowed|reverb|sped up|nightcore|cover|live|acoustic|version|edit|radio edit|unplugged|8d|lofi|lo-fi|karaoke|instrumental)\b/gi;
  const GENERIC_ARTISTS = new Set(['', 'unknown', 'unknown artist', 'various artists', 'va', 'topic']);

  function normalizeTitleKey(title) {
    if (!title || typeof title !== 'string') return '';
    let s = title.toLowerCase();
    // Strip trailing channel/subtitle pipes like "Song | Cover by ..."
    s = s.replace(/\s*\|.*$/, '');
    // Strip parenthesized / bracketed release tags
    s = s.replace(/\([^)]*\)|\[[^\]]*\]/g, ' ');
    // Strip trailing hyphenated version tags (" - Remix", " - Live", etc.)
    s = s.replace(/\s+-\s+(?:remix|live|acoustic|slowed.*|reverb.*|sped up.*|cover.*|instrumental.*|karaoke.*|radio edit.*|version.*)$/i, ' ');
    s = s.replace(TITLE_MODIFIERS_RE, ' ');
    s = s.replace(/[^\p{L}\p{M}\p{N}\s]/gu, ' ');
    return s.replace(/\s+/g, ' ').trim();
  }

  function extractArtistKeys(artist) {
    const keys = new Set();
    if (!artist || typeof artist !== 'string') return keys;
    const cleaned = artist.replace(/\s*-\s*topic$/i, '').trim();
    if (!cleaned) return keys;
    const lowerFull = cleaned.toLowerCase().replace(/\s+/g, ' ');
    if (!GENERIC_ARTISTS.has(lowerFull)) {
      keys.add(lowerFull);
    }
    const parts = cleaned
      .split(/\s*(?:,|;|•|·|\bfeat\.?\b|\bft\.?\b|\bfeaturing\b|\bwith\b|\s+x\s+|\s+&\s+)\s*/i)
      .map((p) => p.trim().toLowerCase().replace(/\s+/g, ' '))
      .filter((p) => p.length >= 2 && !GENERIC_ARTISTS.has(p));
    for (const p of parts) {
      keys.add(p);
    }
    return keys;
  }

  function primaryArtistKey(artist) {
    const keys = extractArtistKeys(artist);
    for (const k of keys) return k;
    return '';
  }

  function sharesArtist(trackA, trackB) {
    if (!trackA || !trackB) return false;
    if (trackA.artistId && trackB.artistId && trackA.artistId === trackB.artistId) {
      return true;
    }
    const keysA = extractArtistKeys(typeof trackA === 'string' ? trackA : trackA.artist);
    const keysB = extractArtistKeys(typeof trackB === 'string' ? trackB : trackB.artist);
    if (!keysA.size || !keysB.size) return false;
    for (const k of keysA) {
      if (keysB.has(k)) return true;
    }
    return false;
  }

  function shuffleArray(items, rng = Math.random) {
    const arr = items.slice();
    for (let i = arr.length - 1; i > 0; i--) {
      const j = Math.floor(rng() * (i + 1));
      [arr[i], arr[j]] = [arr[j], arr[i]];
    }
    return arr;
  }

  function findNonCollidingSlot(result, item, prevTrack, getTrack, rng) {
    const validSlots = [];
    for (let k = 0; k <= result.length; k++) {
      const left = k === 0 ? prevTrack : getTrack(result[k - 1]);
      const right = k < result.length ? getTrack(result[k]) : null;
      if (!sharesArtist(left, item) && !sharesArtist(right, item)) {
        validSlots.push(k);
      }
    }
    if (!validSlots.length) return -1;
    return validSlots[Math.floor(rng() * validSlots.length)];
  }

  /**
   * Randomizes a track (or wrapper) list and ensures consecutive tracks never
   * share an artist whenever an alternative artist is available.
   */
  function diversifyItems(items, options = {}) {
    if (!Array.isArray(items) || items.length === 0) return [];
    const {
      prevTrack = null,
      recentArtists = [],
      rng = Math.random,
      getTrack = (x) => x
    } = options;

    const pool = shuffleArray(items, rng);
    const result = [];
    const artistCount = new Map();
    const lastSeenStep = new Map();

    // Seed recency penalties from recent history so recently played artists appear later
    if (Array.isArray(recentArtists)) {
      const len = recentArtists.length;
      for (let i = 0; i < len; i++) {
        for (const k of extractArtistKeys(recentArtists[i])) {
          lastSeenStep.set(k, i - len - 1);
          artistCount.set(k, (artistCount.get(k) || 0) + 1);
        }
      }
    }
    if (prevTrack) {
      for (const k of extractArtistKeys(prevTrack.artist)) {
        lastSeenStep.set(k, -1);
        artistCount.set(k, (artistCount.get(k) || 0) + 1);
      }
    }

    let step = 0;
    while (pool.length > 0) {
      const lastPlaced = result.length > 0 ? getTrack(result[result.length - 1]) : prevTrack;

      const nonCollidingIndices = [];
      for (let i = 0; i < pool.length; i++) {
        const tr = getTrack(pool[i]);
        if (!sharesArtist(lastPlaced, tr)) {
          nonCollidingIndices.push(i);
        }
      }

      if (nonCollidingIndices.length > 0) {
        // Score non-colliding candidates to prefer unseen / less-frequent artists
        // while still keeping randomized picks among comparable candidates.
        let bestScore = Infinity;
        const scored = nonCollidingIndices.map((idx) => {
          const tr = getTrack(pool[idx]);
          const keys = extractArtistKeys(tr && tr.artist);
          let count = 0;
          let seen = -999;
          for (const k of keys) {
            count = Math.max(count, artistCount.get(k) || 0);
            seen = Math.max(seen, lastSeenStep.has(k) ? lastSeenStep.get(k) : -999);
          }
          // Balance artist frequency and cooldown; add small random jitter for variety
          const score = count * 10 + (seen > -999 ? Math.max(0, 6 - (step - seen)) : 0);
          if (score < bestScore) bestScore = score;
          return { idx, score };
        });

        // Allow any candidate within +1 of bestScore so artist order isn't rigid
        const topChoices = scored.filter((s) => s.score <= bestScore + 1);
        const chosen = topChoices[Math.floor(rng() * topChoices.length)];
        const [picked] = pool.splice(chosen.idx, 1);
        result.push(picked);

        const pTrack = getTrack(picked);
        for (const k of extractArtistKeys(pTrack && pTrack.artist)) {
          artistCount.set(k, (artistCount.get(k) || 0) + 1);
          lastSeenStep.set(k, step);
        }
        step++;
      } else {
        // All remaining items share an artist with lastPlaced; try inserting into an earlier non-colliding slot
        const nextItem = pool.shift();
        const nextTrack = getTrack(nextItem);
        const slot = findNonCollidingSlot(result, nextTrack, prevTrack, getTrack, rng);
        if (slot >= 0) {
          result.splice(slot, 0, nextItem);
        } else {
          result.push(nextItem);
        }
        for (const k of extractArtistKeys(nextTrack && nextTrack.artist)) {
          artistCount.set(k, (artistCount.get(k) || 0) + 1);
          lastSeenStep.set(k, step);
        }
        step++;
      }
    }

    return result;
  }

  function diversifyTracks(tracks, options = {}) {
    return diversifyItems(tracks, { ...options, getTrack: (t) => t });
  }

  /**
   * Filters out duplicates, same-song variants, excluded IDs, and over-long mixes,
   * then randomizes and spaces out artists.
   */
  function filterAndDiversify(candidates, options = {}) {
    if (!Array.isArray(candidates) || !candidates.length) return [];
    const {
      seedTrack = null,
      existingIds = new Set(),
      existingTitleKeys = new Set(),
      prevTrack = null,
      recentArtists = [],
      limit = 25,
      maxDurationSec = 900,
      rng = Math.random
    } = options;

    const idSet = existingIds instanceof Set ? new Set(existingIds) : new Set(existingIds || []);
    if (seedTrack && seedTrack.id) idSet.add(seedTrack.id);

    const titleSet = existingTitleKeys instanceof Set
      ? new Set(existingTitleKeys)
      : new Set(existingTitleKeys || []);
    const seedTitleKey = seedTrack && seedTrack.title ? normalizeTitleKey(seedTrack.title) : '';
    if (seedTitleKey) titleSet.add(seedTitleKey);

    const seenTitleArtist = new Set();
    const seenTitle = new Set(titleSet);
    const normalPool = [];
    const longPool = [];

    for (const t of candidates) {
      if (!t || !t.id || !t.title) continue;
      if (idSet.has(t.id)) continue;

      const tKey = normalizeTitleKey(t.title);
      if (tKey && seenTitle.has(tKey)) continue;

      const artistKey = primaryArtistKey(t.artist);
      const pairKey = `${tKey || t.title.toLowerCase()}::${artistKey}`;
      if (seenTitleArtist.has(pairKey)) continue;

      idSet.add(t.id);
      if (tKey) seenTitle.add(tKey);
      seenTitleArtist.add(pairKey);

      if (t.duration && t.duration > maxDurationSec) {
        longPool.push(t);
      } else {
        normalPool.push(t);
      }
    }

    const basePool = normalPool.length >= 5 ? normalPool : normalPool.concat(longPool);
    const diversified = diversifyTracks(basePool, {
      prevTrack: prevTrack || seedTrack,
      recentArtists,
      rng
    });
    return diversified.slice(0, limit);
  }

  /**
   * Preserves played items (0..oi) and any pinned Play Next items immediately
   * after oi, then shuffles+diversifies (or restores natural order for) the rest.
   */
  function buildUpcomingOrder(options = {}) {
    const {
      queue = [],
      order = [],
      oi = -1,
      shuffle = false,
      isPinnedFn = (t) => !!(t && t._playNext),
      rng = Math.random
    } = options;

    const head = oi >= 0 ? order.slice(0, oi + 1) : [];
    const tail = oi >= 0 ? order.slice(oi + 1) : order.slice();

    const pinned = [];
    const unpinned = [];
    for (const qIdx of tail) {
      const track = queue[qIdx];
      if (!track) continue;
      if (isPinnedFn(track, qIdx)) {
        pinned.push(qIdx);
      } else {
        unpinned.push(qIdx);
      }
    }

    let orderedUnpinned;
    if (shuffle) {
      const anchorIdx = pinned.length
        ? pinned[pinned.length - 1]
        : (head.length ? head[head.length - 1] : -1);
      const anchorTrack = anchorIdx >= 0 ? queue[anchorIdx] : null;
      const wrapped = unpinned.map((idx) => ({ idx, track: queue[idx] }));
      orderedUnpinned = diversifyItems(wrapped, {
        prevTrack: anchorTrack,
        rng,
        getTrack: (w) => w.track
      }).map((w) => w.idx);
    } else {
      orderedUnpinned = unpinned.slice().sort((a, b) => a - b);
    }

    return head.concat(pinned, orderedUnpinned);
  }

  return {
    normalizeTitleKey,
    extractArtistKeys,
    primaryArtistKey,
    sharesArtist,
    diversifyItems,
    diversifyTracks,
    filterAndDiversify,
    buildUpcomingOrder
  };
});
