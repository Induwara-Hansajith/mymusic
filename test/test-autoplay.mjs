import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const autoplay = require('../src/lib/autoplay.js');

function mulberry32(seed) {
  let a = seed >>> 0;
  return () => {
    a |= 0;
    a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

test('AutoplayHelper.normalizeTitleKey strips version modifiers and preserves Unicode scripts', () => {
  assert.equal(autoplay.normalizeTitleKey('Blinding Lights'), 'blinding lights');
  assert.equal(autoplay.normalizeTitleKey('Blinding Lights (Slowed + Reverb)'), 'blinding lights');
  assert.equal(autoplay.normalizeTitleKey('Blinding Lights [Official Video]'), 'blinding lights');
  assert.equal(autoplay.normalizeTitleKey('Gigiri Geetha Rawe | Sinhala Reggae Cover'), 'gigiri geetha rawe');
  assert.equal(autoplay.normalizeTitleKey('සඳ කිනිති (Cover)'), 'සඳ කිනිති');
});

test('AutoplayHelper.sharesArtist detects primary and featured artist overlaps', () => {
  assert.equal(
    autoplay.sharesArtist(
      { artist: 'The Weeknd' },
      { artist: 'The Weeknd, Ariana Grande' }
    ),
    true
  );
  assert.equal(
    autoplay.sharesArtist(
      { artist: 'Kasun Kalhara' },
      { artist: 'Kasun Kalhara feat. Indika Upamali' }
    ),
    true
  );
  assert.equal(
    autoplay.sharesArtist(
      { artist: 'M83' },
      { artist: 'Daft Punk' }
    ),
    false
  );
  assert.equal(
    autoplay.sharesArtist(
      { artist: 'Unknown Artist' },
      { artist: 'Unknown' }
    ),
    false
  );
});

test('AutoplayHelper.diversifyTracks randomizes and prevents same-artist back-to-back runs', () => {
  const tracks = [
    { id: 'a1', title: 'Song A1', artist: 'Artist A' },
    { id: 'a2', title: 'Song A2', artist: 'Artist A' },
    { id: 'a3', title: 'Song A3', artist: 'Artist A, Guest X' },
    { id: 'a4', title: 'Song A4', artist: 'Artist A' },
    { id: 'b1', title: 'Song B1', artist: 'Artist B' },
    { id: 'c1', title: 'Song C1', artist: 'Artist C' },
    { id: 'd1', title: 'Song D1', artist: 'Artist D' },
    { id: 'e1', title: 'Song E1', artist: 'Artist E' }
  ];

  const out1 = autoplay.diversifyTracks(tracks, {
    prevTrack: { id: 'a0', title: 'Seed', artist: 'Artist A' },
    rng: mulberry32(101)
  });
  const out2 = autoplay.diversifyTracks(tracks, {
    prevTrack: { id: 'a0', title: 'Seed', artist: 'Artist A' },
    rng: mulberry32(999)
  });

  assert.equal(out1.length, tracks.length);
  assert.equal(autoplay.sharesArtist({ artist: 'Artist A' }, out1[0]), false, 'First track must differ from prevTrack artist');
  for (let i = 1; i < out1.length; i++) {
    assert.equal(
      autoplay.sharesArtist(out1[i - 1], out1[i]),
      false,
      `Found consecutive same artist at index ${i}: ${out1[i - 1].artist} -> ${out1[i].artist}`
    );
  }
  assert.notDeepEqual(
    out1.map(t => t.id),
    out2.map(t => t.id),
    'Different RNG seeds should produce varied randomized orders'
  );
});

test('AutoplayHelper.filterAndDiversify excludes existing IDs, same-song variants, and overlong mixes', () => {
  const seed = { id: 's0', title: 'Starboy', artist: 'The Weeknd', duration: 230 };
  const candidates = [
    { id: 's0', title: 'Starboy', artist: 'The Weeknd', duration: 230 },
    { id: 'dup1', title: 'Starboy (Slowed + Reverb)', artist: 'MixHub', duration: 220 },
    { id: 'old1', title: 'Already In Queue', artist: 'Artist Q', duration: 190 },
    { id: 'mix1', title: '2 Hour Mega Mix', artist: 'DJ Mix', duration: 5400 },
    { id: 't1', title: 'After Hours', artist: 'The Weeknd', duration: 210 },
    { id: 't2', title: 'Midnight City', artist: 'M83', duration: 240 },
    { id: 't3', title: 'Resonance', artist: 'HOME', duration: 215 },
    { id: 't4', title: 'Nightcall', artist: 'Kavinsky', duration: 258 },
    { id: 't5', title: 'Instant Crush', artist: 'Daft Punk', duration: 337 },
    { id: 't6', title: 'Blinding Lights', artist: 'The Weeknd', duration: 200 }
  ];

  const out = autoplay.filterAndDiversify(candidates, {
    seedTrack: seed,
    existingIds: new Set(['old1']),
    rng: mulberry32(42)
  });

  const ids = new Set(out.map(t => t.id));
  assert.equal(ids.has('s0'), false);
  assert.equal(ids.has('dup1'), false);
  assert.equal(ids.has('old1'), false);
  assert.equal(ids.has('mix1'), false);
  assert.deepEqual(ids, new Set(['t1', 't2', 't3', 't4', 't5', 't6']));
  assert.equal(autoplay.sharesArtist(seed, out[0]), false);
  for (let i = 1; i < out.length; i++) {
    assert.equal(autoplay.sharesArtist(out[i - 1], out[i]), false);
  }
});

test('AutoplayHelper.buildUpcomingOrder preserves Play Next tracks while diversifying unpinned tail', () => {
  const queue = [
    { id: 'q0', title: 'Cur Song', artist: 'Artist A' },
    { id: 'q1', title: 'Pinned Same Artist', artist: 'Artist A', _playNext: true },
    { id: 'q2', title: 'Tail A1', artist: 'Artist A' },
    { id: 'q3', title: 'Tail A2', artist: 'Artist A' },
    { id: 'q4', title: 'Tail B1', artist: 'Artist B' },
    { id: 'q5', title: 'Tail C1', artist: 'Artist C' },
    { id: 'q6', title: 'Tail D1', artist: 'Artist D' }
  ];
  const order = [0, 1, 2, 3, 4, 5, 6];

  const shuffledOrder = autoplay.buildUpcomingOrder({
    queue,
    order,
    oi: 0,
    shuffle: true,
    rng: mulberry32(77)
  });

  assert.equal(shuffledOrder[0], 0, 'Current track remains at index 0');
  assert.equal(shuffledOrder[1], 1, 'User Play Next track remains pinned at index 1 even with same artist');

  const tailTracks = shuffledOrder.slice(2).map(idx => queue[idx]);
  assert.equal(tailTracks.length, 5);
  assert.equal(autoplay.sharesArtist(queue[1], tailTracks[0]), false, 'First shuffled track after Play Next must not share its artist');
  for (let i = 1; i < tailTracks.length; i++) {
    assert.equal(autoplay.sharesArtist(tailTracks[i - 1], tailTracks[i]), false);
  }

  const unshuffledOrder = autoplay.buildUpcomingOrder({
    queue,
    order: shuffledOrder,
    oi: 0,
    shuffle: false
  });
  assert.deepEqual(unshuffledOrder, [0, 1, 2, 3, 4, 5, 6]);
});
