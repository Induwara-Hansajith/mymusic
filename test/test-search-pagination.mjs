import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const ytm = require('../src/lib/ytm.js');

test('ytm.finalize does not cap results at 30 or 40', () => {
  const manySongs = Array.from({ length: 85 }, (_, i) => ({
    id: `vid_${String(i).padStart(7, '0')}`,
    title: `Song ${i}`,
    artist: 'Artist Name',
    duration: 200,
    thumb: '',
    type: 'song'
  }));
  const manyAlbums = Array.from({ length: 65 }, (_, i) => ({
    id: `MPRE_${i}`,
    title: `Album ${i}`,
    artist: 'Artist Name',
    thumb: '',
    type: 'album'
  }));

  const out = ytm.finalize({
    songs: manySongs,
    videos: [],
    albums: manyAlbums,
    artists: [],
    playlists: []
  }, 'song');

  assert.equal(out.songs.length, 85);
  assert.equal(out.albums.length, 65);
});

test('ytm.parseSearchResponse parses MusicShelfContinuation objects as well as arrays', () => {
  const makeRow = (id, title) => ({
    type: 'MusicResponsiveListItem',
    id,
    title,
    artists: [{ name: 'The Weeknd', channel_id: 'UC123' }],
    item_type: 'song',
    duration: { seconds: 210 }
  });

  const contPayload = {
    contents: {
      type: 'musicShelfContinuation',
      continuation: 'token123',
      contents: [
        makeRow('aaaaaaaaaaa', 'Track One'),
        makeRow('bbbbbbbbbbb', 'Track Two'),
        makeRow('ccccccccccc', 'Track Three')
      ]
    }
  };

  const parsed = ytm.parseSearchResponse(contPayload);
  assert.equal(parsed.songs.length, 3);
  assert.equal(parsed.songs[0].id, 'aaaaaaaaaaa');
  assert.equal(parsed.songs[2].title, 'Track Three');
});
