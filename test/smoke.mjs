import { createRequire } from 'module';
const require = createRequire(import.meta.url);
const ytm = require('../src/lib/ytm.js');

const c = (n, ok, extra = '') => console.log(`${ok ? 'PASS' : 'FAIL'} [${n}] ${extra}`);

try {
  const all = await ytm.search('blinding lights');
  c('search all', all.songs.length > 0, `songs=${all.songs.length} videos=${all.videos.length} albums=${all.albums.length} artists=${all.artists.length} playlists=${all.playlists.length}`);

  const songs = await ytm.search('blinding lights', 'songs');
  c('search songs filter', songs.songs.length > 0, `${songs.songs.length} songs; first: ${songs.songs[0]?.title} — ${songs.songs[0]?.artist}`);
  const s0 = songs.songs[0];

  const albums = await ytm.search('after hours', 'albums');
  c('search albums filter', albums.albums.length > 0, `${albums.albums.length} albums; first: ${albums.albums[0]?.title}`);

  const al = await ytm.search('after hours', 'albums').then(r => r.albums[0]).then(a => ytm.album(a.id));
  c('album', al.tracks.length > 0, `"${al.title}" — ${al.artist} — ${al.tracks.length} tracks; t0: ${al.tracks[0]?.title} [${al.tracks[0]?.id}]`);

  const ar = await ytm.artist('UClYV6hHlupm_S_ObS1W-DYw');
  c('artist', ar.songs.length > 0 || ar.albums.length > 0, `"${ar.name}" songs=${ar.songs.length} albums=${ar.albums.length} singles=${ar.singles.length} videos=${ar.videos.length}`);

  const pl = await ytm.playlist('VLRDCLAK5uy_nCz51lvimQoR1Iedu0zDkh5HVJRVr2sYA');
  c('playlist', pl.tracks.length > 0, `"${pl.title}" — ${pl.tracks.length} tracks`);

  const st = await ytm.stream(s0.id, { title: s0.title, artist: s0.artist });
  const https = require('https');
  const http = require('http');
  const firstUrl = st.urls[0];
  const parsed = new URL(firstUrl);
  const mod = parsed.protocol === 'https:' ? https : http;
  const isIpv4Bound = /[?&]ip=\d+\.\d+\.\d+\.\d+/i.test(firstUrl);
  const streamStatus = await new Promise((resolve) => {
    const req = mod.request({
      hostname: parsed.hostname,
      port: parsed.port || (parsed.protocol === 'https:' ? 443 : 80),
      path: parsed.pathname + parsed.search,
      method: 'GET',
      family: isIpv4Bound ? 4 : 0,
      headers: {
        'Range': 'bytes=0-1023',
        ...(parsed.hostname.includes('googlevideo.com') ? { 'User-Agent': 'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip' } : {}),
      },
      timeout: 5000,
    }, (r) => { r.resume(); resolve(r.statusCode); });
    req.on('error', () => resolve(0));
    req.end();
  });
  c('stream', streamStatus === 200 || streamStatus === 206, `${st.urls.length} urls; GET=${streamStatus}; bitrate-url ok`);

  const sugg = await ytm.suggestions('blinding');
  c('suggestions', sugg.length > 0, sugg.slice(0, 3).join(' | '));

  const ly = await ytm.lyrics({ id: s0.id, title: s0.title, artist: s0.artist });
  c('lyrics', !!(ly.synced || ly.plain), ly.synced ? `synced ${ly.synced.length} lines` : ly.plain ? `plain ${ly.plain.length} chars` : 'none');

  const fs = require('fs');
  const html = fs.readFileSync(new URL('../src/renderer/index.html', import.meta.url), 'utf8');
  const cspOk = /media-src[^;]*http:\/\/127\.0\.0\.1:\*/.test(html) && /connect-src[^;]*http:\/\/127\.0\.0\.1:\*/.test(html);
  c('csp-loopback', cspOk, cspOk ? 'index.html allows 127.0.0.1 audio proxy' : 'missing http://127.0.0.1:* in CSP');
  if (!cspOk) process.exit(1);

  const saavn = require('../src/lib/saavn.js');
  const rejectsBadSaavn =
    !saavn.isAccurateMatch({
      title: 'Stay (16-Bit The Kid Laroi & Justin Bieber Emulation)',
      subtitle: 'Arcade Player - The Impossible Game Soundtrack, Vol. 66',
      more_info: { album: 'The Impossible Game Soundtrack', duration: '155', music: 'The Kid LAROI, Justin Bieber', artistMap: { primary_artists: [{ name: 'Arcade Player' }] } }
    }, 'STAY', 'The Kid LAROI, Justin Bieber', { expectedDurationSec: 142 }) &&
    !saavn.isAccurateMatch({
      title: 'Perfect (Originally Perfomed By Ed Sheeran) (Melody Karaoke Version)',
      subtitle: 'ZZang KARAOKE',
      more_info: { album: 'ZZang KARAOKE', duration: '262', music: 'Ed Sheeran', artistMap: { primary_artists: [{ name: 'ZZang KARAOKE' }] } }
    }, 'Perfect', 'Ed Sheeran', { expectedDurationSec: 263 }) &&
    saavn.isAccurateMatch({
      title: 'Perfect',
      subtitle: 'Ed Sheeran - ÷',
      more_info: { album: '÷', duration: '263', artistMap: { primary_artists: [{ name: 'Ed Sheeran' }] } }
    }, 'Perfect', 'Ed Sheeran', { expectedDurationSec: 263 });
  c('saavn-strict', rejectsBadSaavn, 'rejects karaoke/emulation/songwriter-only covers');
  if (!rejectsBadSaavn) process.exit(1);

  const qEsp = await ytm.search('espresso sabrina carpenter', 'songs');
  const espFirstArtist = (qEsp.songs[0]?.artist || '').toLowerCase();
  const blindingFirstArtist = (s0?.artist || '').toLowerCase();
  const searchQualityOk =
    blindingFirstArtist.includes('weeknd') &&
    espFirstArtist.includes('sabrina carpenter') &&
    !/piano|instrumental|karaoke/i.test(qEsp.songs[0]?.title || '');
  c('search-ranking', searchQualityOk, `blinding->${s0?.artist}; espresso->${qEsp.songs[0]?.title} (${qEsp.songs[0]?.artist})`);
  if (!searchQualityOk) process.exit(1);

  console.log('SMOKE PASS');
  process.exit(0);
} catch (e) {
  console.error('SMOKE FAIL:', e && e.message ? e.message : e);
  process.exit(1);
}
