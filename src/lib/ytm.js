// YouTube Music service (main process).
// Search/browse/lyrics via youtubei.js (v18 InnerTube client, same as YT Music web).
// Audio stream URLs resolved with bundled or system yt-dlp and cached for ~5 hours.

const { spawn } = require('child_process');
const path = require('path');
const fs = require('fs');
const http = require('http');
const https = require('https');
const saavn = require('./saavn');
const autoplay = require('./autoplay');

function getYtDlpPath() {
  const exeName = process.platform === 'win32' ? 'yt-dlp.exe' : 'yt-dlp';
  try {
    const electron = require('electron');
    if (electron && electron.app && electron.app.isPackaged) {
      const packagedPath = path.join(process.resourcesPath, 'bin', exeName);
      if (fs.existsSync(packagedPath)) {
        if (process.platform !== 'win32') {
          try { fs.chmodSync(packagedPath, 0o755); } catch {}
        }
        return packagedPath;
      }
    }
  } catch {}

  const devPath = path.join(__dirname, '..', '..', 'bin', exeName);
  if (fs.existsSync(devPath)) {
    if (process.platform !== 'win32') {
      try { fs.chmodSync(devPath, 0o755); } catch {}
    }
    return devPath;
  }

  if (process.platform !== 'win32') {
    const systemPaths = ['/usr/bin/yt-dlp', '/usr/local/bin/yt-dlp', '/opt/homebrew/bin/yt-dlp'];
    for (const p of systemPaths) {
      if (fs.existsSync(p)) return p;
    }
  }
  return exeName;
}

let ytm = null;
let ytClient = null;
let initPromise = null;
const streamCache = new Map(); // videoId -> { urls, expires }
const lyricsCache = new Map(); // key -> lyrics result
const searchCache = new Map(); // key -> { result, expires }
const searchSessions = new Map(); // key -> { session, seenIds, filter, query, expires }
const suggestionsCache = new Map(); // query -> { result, expires }
const albumCache = new Map();       // album id -> { result, expires }
const artistCache = new Map();      // artist id -> { result, expires }

// YouTube video ids are exactly 11 chars of [A-Za-z0-9_-]; anything else must
// be rejected before it reaches yt-dlp as a spawn argument.
const VIDEO_ID = /^[A-Za-z0-9_-]{11}$/;

// Evict expired stream entries, then cap size (Map keeps insertion order, so
// the oldest entries go first).
function pruneCache(map, max) {
  for (const [k, v] of map) {
    if (v && typeof v.expires === 'number' && v.expires <= Date.now()) map.delete(k);
  }
  while (map.size > max) map.delete(map.keys().next().value);
}

function ensureInit() {
  if (!initPromise) {
    initPromise = (async () => {
      const { Innertube } = require('youtubei.js');
      const yt = await Innertube.create();
      ytClient = yt;
      ytm = yt.music;
    })().catch(e => { initPromise = null; throw e; });
  }
  return initPromise;
}

// ---------- generic text helpers ----------

const T = (t) => !t ? '' : typeof t === 'string' ? t : t.text || (t.runs || []).map(r => r.text).join('');

function runsOf(t) { return (t && Array.isArray(t.runs)) ? t.runs : []; }

function payloadOf(t) {
  const r = runsOf(t).find(r => r.endpoint && r.endpoint.payload);
  return (r && r.endpoint && r.endpoint.payload) || (t && t.endpoint && t.endpoint.payload) || null;
}

function upgradeThumbUrl(url, highRes = true) {
  if (!url || typeof url !== 'string') return '';
  // 1. Google User Content & GGPHT (YouTube Music album art, artist portraits, playlists)
  if (/googleusercontent\.com|ggpht\.com/i.test(url)) {
    if (/=w\d+-h\d+/i.test(url)) {
      return url.replace(/=w\d+-h\d+[^?]*/i, highRes ? '=w1024-h1024-l90-rj' : '=w720-h720-l90-rj');
    }
    if (/=s\d+/i.test(url)) {
      return url.replace(/=s\d+[^?]*/i, highRes ? '=s1024-l90-rj' : '=s720-l90-rj');
    }
    return url;
  }
  // 2. JioSaavn CDN artwork (upgrade 50x50 / 150x150 to 500x500)
  if (/saavncdn\.com/i.test(url)) {
    return url.replace(/(?:50x50|150x150|250x250)/g, '500x500').replace(/^http:\/\//i, 'https://');
  }
  // 3. YouTube video thumbnails (upgrade low-res defaults to crisp HD maxresdefault / sddefault)
  if (/ytimg\.com|youtube\.com\/vi/i.test(url)) {
    const clean = url.split('?')[0];
    return clean.replace(
      /\/(?:default|mqdefault|hqdefault|sddefault)\.jpg$/i,
      highRes ? '/maxresdefault.jpg' : '/sddefault.jpg'
    );
  }
  return url;
}

function lastThumb(thumb) {
  if (!thumb) return '';
  if (typeof thumb === 'string') return upgradeThumbUrl(thumb);
  if (thumb.url && typeof thumb.url === 'string') return upgradeThumbUrl(thumb.url);
  const arr = thumb && thumb.contents ? thumb.contents : (Array.isArray(thumb) ? thumb : []);
  if (!arr.length) return '';
  const last = arr[arr.length - 1];
  return upgradeThumbUrl((last && last.url) || '');
}

function bestThumb(thumb) {
  if (!thumb) return '';
  if (typeof thumb === 'string') return upgradeThumbUrl(thumb);
  if (thumb.url && typeof thumb.url === 'string') return upgradeThumbUrl(thumb.url);
  const arr = thumb && thumb.contents ? thumb.contents : (Array.isArray(thumb) ? thumb : []);
  if (!arr.length) return '';
  let best = arr[arr.length - 1];
  let bestW = (best && Number(best.width)) || 0;
  for (const item of arr) {
    if (!item || !item.url) continue;
    const w = Number(item.width) || 0;
    if (w >= bestW) {
      best = item;
      bestW = w;
    }
  }
  return upgradeThumbUrl((best && best.url) || '');
}

const KIND_RE = /^(?:song|video|album|ep|single|playlist|artist|featured on|profile|podcast|episode|top result)$/i;
const METRIC_RE = /^\d+(?:[.,]\d+)?\s*[KMB]?\s*(?:plays|views|subscribers|songs|videos)$/i;
const TIME_RE = /^(?:\d+:)?\d{1,2}:\d{2}$/;

function durToSec(d) {
  if (typeof d === 'number' && isFinite(d)) return d;
  if (typeof d !== 'string' || !d.trim()) return 0;
  const parts = d.split(':').map(n => parseInt(n, 10));
  if (parts.some(isNaN)) return 0;
  return parts.reduce((a, b) => a * 60 + b, 0);
}

function durOfRun(run) {
  const d = run && run.duration;
  if (typeof d === 'number' && isFinite(d)) return d;
  if (d && typeof d === 'object' && d.seconds != null) return d.seconds;
  const text = typeof d === 'string' ? d : (d && d.text) || '';
  return durToSec(String(text));
}

// Column text like "Album • The Weeknd • 2020" -> ["The Weeknd", "2020"]
function metaParts(row) {
  const texts = [
    ...(row.subtitle ? [T(row.subtitle)] : []),
    ...((row.flex_columns || []).slice(1).map(c => T(c.title)))
  ];
  return texts
    .flatMap(t => String(t).split(' • '))
    .map(s => (s || '').trim())
    .filter(s => s && !KIND_RE.test(s) && !METRIC_RE.test(s) && !TIME_RE.test(s) && !/^\d{4}$/.test(s));
}

// ---------- normalizers (v18 parsed rows expose .id/.title/.artists/.album/.duration) ----------

function trackFromRow(row) {
  const p0 = payloadOf(row.flex_columns && row.flex_columns[0] && row.flex_columns[0].title) || (row.endpoint && row.endpoint.payload) || {};
  const vt = ((p0.watchEndpointMusicSupportedConfigs || {}).watchEndpointMusicConfig || {}).musicVideoType || '';
  const isVideo = (row.item_type || '').toLowerCase() === 'video' || vt === 'MUSIC_VIDEO_TYPE_OMV' || vt === 'MUSIC_VIDEO_TYPE_UGV';

  const artists = row.artists || row.authors || (row.author ? [row.author] : []);
  const album = row.album;
  const title = row.title || T(row.flex_columns && row.flex_columns[0] && row.flex_columns[0].title) || 'Unknown title';
  const id = row.id || p0.videoId || null;

  const thumb = lastThumb(row.thumbnail) || (id && /^[A-Za-z0-9_-]{11}$/.test(id) ? `https://i.ytimg.com/vi/${id}/maxresdefault.jpg` : '');
  return {
    id,
    title,
    artist: (artists.length ? artists.map(a => a.name).filter(Boolean).join(', ') : '') || metaParts(row)[0] || 'Unknown',
    artistId: (artists[0] && (artists[0].channel_id || (artists[0].endpoint && artists[0].endpoint.payload && artists[0].endpoint.payload.browseId))) || null,
    album: (album && (album.name || T(album))) || '',
    albumId: (album && (album.id || (album.endpoint && album.endpoint.payload && album.endpoint.payload.browseId))) || null,
    duration: durOfRun(row) || 0,
    thumb,
    type: isVideo ? 'video' : 'song'
  };
}

function albumFromRow(row) {
  const p0 = (row.endpoint && row.endpoint.payload) || {};
  const authorName = (row.author && row.author.name) || (row.artists && row.artists[0] && row.artists[0].name) || metaParts(row)[0] || '';
  const authorId = (row.author && (row.author.channel_id || (row.author.endpoint && row.author.endpoint.payload && row.author.endpoint.payload.browseId))) || (row.artists && row.artists[0] && row.artists[0].channel_id) || null;
  const title = row.title || T(row.flex_columns && row.flex_columns[0] && row.flex_columns[0].title) || 'Unknown album';
  const id = row.id || p0.browseId || null;
  return {
    id,
    title,
    artist: authorName,
    artistId: authorId,
    thumb: lastThumb(row.thumbnail),
    year: (typeof row.year === 'object' ? T(row.year) : row.year) || '',
    type: 'album'
  };
}

function artistFromRow(row) {
  const p0 = (row.endpoint && row.endpoint.payload) || {};
  const name = row.name || row.title || T(row.flex_columns && row.flex_columns[0] && row.flex_columns[0].title) || (row.author && row.author.name) || 'Unknown artist';
  const id = row.id || p0.browseId || null;
  return {
    id,
    name,
    thumb: lastThumb(row.thumbnail),
    type: 'artist'
  };
}

function playlistFromRow(row) {
  const p0 = (row.endpoint && row.endpoint.payload) || {};
  const owner = (row.author && row.author.name) || metaParts(row).pop() || '';
  const title = row.title || T(row.flex_columns && row.flex_columns[0] && row.flex_columns[0].title) || 'Unknown playlist';
  const id = row.id || p0.browseId || null;
  return {
    id,
    title,
    owner,
    thumb: lastThumb(row.thumbnail),
    type: 'playlist'
  };
}

function classifyRow(row, out) {
  if (!row) return false;
  const p0 = payloadOf(row.flex_columns && row.flex_columns[0] && row.flex_columns[0].title) || (row.endpoint && row.endpoint.payload) || {};
  const id = row.id || p0.videoId || p0.browseId || null;
  if (!id) return false;

  const itemType = (row.item_type || '').toLowerCase();
  if (itemType === 'song' || itemType === 'video') { out[itemType === 'song' ? 'songs' : 'videos'].push(trackFromRow(row)); return true; }
  if (itemType === 'album' || itemType === 'single' || itemType === 'single-ep' || itemType === 'ep') { out.albums.push(albumFromRow(row)); return true; }
  if (itemType === 'artist') { out.artists.push(artistFromRow(row)); return true; }
  if (itemType === 'playlist') { out.playlists.push(playlistFromRow(row)); return true; }

  // no item_type: infer by id shape
  if (/^MPRE/.test(id)) { out.albums.push(albumFromRow(row)); return true; }
  if (/^UC/.test(id)) { out.artists.push(artistFromRow(row)); return true; }
  if (/^(VL|PL)/.test(id)) { out.playlists.push(playlistFromRow(row)); return true; }
  if (/^[A-Za-z0-9_-]{11}$/.test(id)) {
    const t = trackFromRow(row);
    if (t.id) { out[t.type === 'video' ? 'videos' : 'songs'].push(t); return true; }
  }
  return false;
}

// MusicCardShelf = "Top result" card (endpoints ARE present on cards).
function classifyCardShelf(card, out) {
  const p0 = payloadOf(card.title) || (card.on_tap && card.on_tap.payload) || {};
  const pageType = ((p0.browseEndpointContextSupportedConfigs || {}).browseEndpointContextMusicConfig || {}).pageType || '';
  const thumb = lastThumb(card.thumbnail);
  const title = T(card.title) || 'Unknown';
  const subs = runsOf(card.subtitle).map(r => r.text).map(s => (s || '').trim())
    .filter(s => s && s !== '•' && !KIND_RE.test(s) && !METRIC_RE.test(s) && !TIME_RE.test(s) && !/^\d{4}$/.test(s));

  if (p0.videoId) {
    const vt = ((p0.watchEndpointMusicSupportedConfigs || {}).watchEndpointMusicConfig || {}).musicVideoType || '';
    const isVideo = vt === 'MUSIC_VIDEO_TYPE_OMV' || vt === 'MUSIC_VIDEO_TYPE_UGV';
    const track = {
      id: p0.videoId, title, artist: subs[0] || 'Unknown', artistId: null, album: '', albumId: null,
      duration: durToSec((runsOf(card.subtitle).map(r => r.text).find(t => TIME_RE.test((t || '').trim()))) || ''),
      thumb, type: isVideo ? 'video' : 'song'
    };
    out.songs.push(track);
    if (isVideo) out.videos.push(track);
  } else if (/^MPRE/.test(p0.browseId || '') || pageType.indexOf('ALBUM') >= 0) {
    out.albums.push({ id: p0.browseId, title, artist: subs[0] || '', artistId: null, thumb, year: '', type: 'album' });
  } else if (pageType === 'MUSIC_PAGE_TYPE_ARTIST' || /^UC/.test(p0.browseId || '')) {
    out.artists.push({ id: p0.browseId, name: title, thumb, type: 'artist' });
  } else if (pageType.indexOf('PLAYLIST') >= 0 || /^(VL|PL)/.test(p0.browseId || '')) {
    out.playlists.push({ id: p0.browseId, title, owner: subs[0] || '', thumb, type: 'playlist' });
  }

  // Also classify any additional tracks/items in the top card's shelf
  for (const item of (card.contents || [])) {
    classifyRow(item, out);
  }
}

function thumbArrayOf(thumb) {
  if (!thumb) return [];
  if (Array.isArray(thumb)) return thumb;
  if (Array.isArray(thumb.contents)) return thumb.contents;
  if (Array.isArray(thumb.thumbnails)) return thumb.thumbnails;
  return [];
}

function isWideThumb(thumb) {
  const arr = thumbArrayOf(thumb);
  return arr.some(t => t && Number(t.width) > 0 && Number(t.height) > 0 && (Number(t.width) / Number(t.height)) >= 1.35);
}

// MusicTwoRowItem = carousel cards (home feed, artist shelves).
function twoRowItem(item) {
  const p0 = payloadOf(item.title) || (item.endpoint && item.endpoint.payload) || {};
  const pageType = ((p0.browseEndpointContextSupportedConfigs || {}).browseEndpointContextMusicConfig || {}).pageType || '';
  const thumb = bestThumb(item.thumbnail) || lastThumb(item.thumbnail);
  const wideThumb = isWideThumb(item.thumbnail);
  const title = typeof item.title === 'string' ? item.title : T(item.title);
  const rawSub = [
    ...(item.subtitle ? [T(item.subtitle)] : []),
    ...((item.flex_columns || []).slice(1).map(c => T(c.title)))
  ].filter(Boolean).join(' • ');
  const subs = rawSub.split(' • ')
    .map(s => (s || '').trim())
    .filter(s => s && !KIND_RE.test(s) && !METRIC_RE.test(s) && !TIME_RE.test(s) && !/^\d{4}$/.test(s));

  const id = item.id || p0.browseId || p0.videoId || null;
  if (!id) return null;

  if (/^MPRE/.test(id) || pageType.indexOf('ALBUM') >= 0) {
    const artistObj = (item.artists && item.artists[0]) || null;
    const artistId = (artistObj && (artistObj.channel_id || (artistObj.endpoint && artistObj.endpoint.payload && artistObj.endpoint.payload.browseId))) || null;
    return {
      id, title, artist: subs[0] || (artistObj && artistObj.name) || '', artistId,
      thumb, year: item.year ? String(item.year) : '', subtitle: rawSub || subs[0] || 'Album',
      type: 'album', cardShape: 'square'
    };
  }
  if (/^UC/.test(id) || pageType === 'MUSIC_PAGE_TYPE_ARTIST') {
    return {
      id, name: title, title, thumb, subscribers: item.subscribers || rawSub || '',
      subtitle: item.subscribers || rawSub || 'Artist', type: 'artist', cardShape: 'round'
    };
  }
  if (/^(VL|PL)/.test(id) || pageType.indexOf('PLAYLIST') >= 0) {
    return {
      id, title, owner: subs[subs.length - 1] || '', thumb,
      subtitle: rawSub || subs[0] || 'Playlist',
      type: 'playlist', cardShape: wideThumb ? 'wide' : 'square'
    };
  }
  if (p0.videoId || VIDEO_ID.test(id)) {
    const vid = p0.videoId || id;
    const vt = ((p0.watchEndpointMusicSupportedConfigs || {}).watchEndpointMusicConfig || {}).musicVideoType || '';
    const isVideo = item.item_type === 'video' || vt === 'MUSIC_VIDEO_TYPE_OMV' || vt === 'MUSIC_VIDEO_TYPE_UGV' || (wideThumb && vt !== 'MUSIC_VIDEO_TYPE_ATV');
    const artistObj = item.author || (item.artists && item.artists[0]) || null;
    const artistId = (artistObj && (artistObj.channel_id || (artistObj.endpoint && artistObj.endpoint.payload && artistObj.endpoint.payload.browseId))) || null;
    return {
      id: vid,
      title,
      artist: subs[0] || (artistObj && artistObj.name) || 'Unknown',
      artistId,
      thumb: thumb || `https://i.ytimg.com/vi/${vid}/maxresdefault.jpg`,
      duration: durOfRun(item) || 0,
      subtitle: rawSub || subs[0] || '',
      views: item.views && item.views !== 'N/A' ? item.views : '',
      type: isVideo ? 'video' : 'song',
      cardShape: isVideo ? 'wide' : 'square'
    };
  }
  return null;
}

function multiRowItem(node) {
  if (!node) return null;
  const p0 = (node.on_tap && node.on_tap.payload) ||
    (node.overlay && node.overlay.content && node.overlay.content.endpoint && node.overlay.content.endpoint.payload) || {};
  const id = p0.videoId || p0.browseId || null;
  if (!id) return null;
  const title = T(node.title) || T(node.second_title) || 'Unknown';
  const rawSub = T(node.subtitle) || '';
  const parts = rawSub.split(' • ').map(s => s.trim()).filter(s => s && !KIND_RE.test(s) && !METRIC_RE.test(s) && !TIME_RE.test(s));
  const durPart = rawSub.split(' • ').find(x => TIME_RE.test(String(x || '').trim())) || '';
  const thumb = bestThumb(node.thumbnail) || lastThumb(node.thumbnail) || (VIDEO_ID.test(id) ? `https://i.ytimg.com/vi/${id}/maxresdefault.jpg` : '');
  if (p0.videoId || VIDEO_ID.test(id)) {
    const vid = p0.videoId || id;
    const vt = ((p0.watchEndpointMusicSupportedConfigs || {}).watchEndpointMusicConfig || {}).musicVideoType || '';
    const isVideo = vt === 'MUSIC_VIDEO_TYPE_OMV' || vt === 'MUSIC_VIDEO_TYPE_UGV';
    return {
      id: vid, title, artist: parts[0] || 'Unknown', artistId: null,
      album: parts[1] || '', albumId: null, duration: durToSec(durPart) || 0,
      thumb, type: isVideo ? 'video' : 'song', cardShape: isVideo ? 'wide' : 'square'
    };
  }
  if (/^MPRE/.test(id)) return { id, title, artist: parts[0] || '', thumb, type: 'album', cardShape: 'square' };
  if (/^UC/.test(id)) return { id, name: title, title, thumb, type: 'artist', cardShape: 'round' };
  if (/^(VL|PL)/.test(id)) return { id, title, owner: parts[0] || '', thumb, type: 'playlist', cardShape: 'square' };
  return null;
}

function parseShelfItems(contents) {
  const out = { ...emptyResult(), moodTiles: [], items: [], hasListRows: false };
  for (const node of contents || []) {
    if (!node) continue;
    if (node.type === 'MusicResponsiveListItem') {
      out.hasListRows = true;
      const beforeS = out.songs.length;
      const beforeV = out.videos.length;
      const beforeAl = out.albums.length;
      const beforeAr = out.artists.length;
      const beforePl = out.playlists.length;
      classifyRow(node, out);
      if (out.songs.length > beforeS) out.items.push(out.songs[out.songs.length - 1]);
      else if (out.videos.length > beforeV) out.items.push(out.videos[out.videos.length - 1]);
      else if (out.albums.length > beforeAl) out.items.push({ ...out.albums[out.albums.length - 1], cardShape: 'square' });
      else if (out.artists.length > beforeAr) out.items.push({ ...out.artists[out.artists.length - 1], cardShape: 'round' });
      else if (out.playlists.length > beforePl) out.items.push({ ...out.playlists[out.playlists.length - 1], cardShape: 'square' });
    } else if (node.type === 'MusicMultiRowListItem') {
      out.hasListRows = true;
      const it = multiRowItem(node);
      if (it && it.id) {
        out[it.type + 's'].push(it);
        out.items.push(it);
      }
    } else if (node.type === 'MusicTwoRowItem') {
      const it = twoRowItem(node);
      if (it && it.id) {
        out[it.type + 's'].push(it);
        out.items.push(it);
      }
    } else if (node.type === 'MusicNavigationButton') {
      const label = T(node.button_text) || String(node.button_text || '').trim();
      const ep = (node.endpoint && node.endpoint.payload) ? node.endpoint.payload : null;
      if (label) {
        out.moodTiles.push({
          id: 'mood:' + label.toLowerCase().replace(/[^a-z0-9]+/g, '-'),
          title: label,
          endpoint: ep || null
        });
      }
    }
  }
  return out;
}

const emptyResult = () => ({ songs: [], videos: [], albums: [], artists: [], playlists: [] });

function dedupe(arr) {
  const seen = new Set();
  return arr.filter(x => x && x.id && !seen.has(x.id) && seen.add(x.id));
}

const SEARCH_MOD_RE = /\b(?:slowed|reverb|nightcore|sped\s*up|instrumental|karaoke|bgm|piano|violin|flute|cover|8d|lofi|lo-fi|hardtekk|phonk|parody|lullaby|music\s*box|guide\s*melody|off\s*vocal|original\s*music|originally\s*performed|8-?bit|16-?bit|emulation)\b/i;
const SEARCH_LONG_MIX_RE = /\b(?:mix|jukebox|nonstop|non-stop|collection|playlist|mashup|medley|\d+\s*hours?)\b/i;
const SEARCH_KNOCKOFF_RE = /(?:\+\d+\s*key|-\d+\s*key|原曲歌手|zzang\s*karaoke|piano\s*guys|chilled\s*pig|yeah\s*bert|rock\s*a\s*bye|arcade\s*player|8d\s*labs|\b(?:quintet|quartet|ensemble|philharmonic|symphony|string\s+tribute)\b)/i;

function rankSearchTracks(list, query) {
  if (!Array.isArray(list) || list.length <= 1 || !query) return list;
  const q = String(query).trim().toLowerCase();
  const wantsMod = SEARCH_MOD_RE.test(q);
  const wantsMix = SEARCH_LONG_MIX_RE.test(q);
  const qTokens = q.replace(/[^a-z0-9\s]/g, ' ').split(/\s+/).filter(w => w.length >= 2);

  return list
    .map((t, idx) => {
      // Preserve YouTube Music relevance baseline while rewarding official title+artist fits
      let score = Math.max(0, 40 - idx) * 0.9;
      const tl = String(t.title || '').toLowerCase();
      const al = String(t.artist || '').toLowerCase();
      const combined = `${tl} ${al}`;
      const dur = Number(t.duration || 0);

      if (qTokens.length) {
        let combinedHits = 0;
        let extraArtistHits = 0;
        for (const tok of qTokens) {
          const inTitle = tl.includes(tok);
          const inArtist = al.includes(tok);
          if (inTitle || inArtist) combinedHits++;
          if (inArtist && !inTitle) extraArtistHits++;
        }
        score += (combinedHits / qTokens.length) * 14 + Math.min(2, extraArtistHits) * 8;
        if (tl.trim() === q) score += 10;
      }

      if (!wantsMod && (SEARCH_MOD_RE.test(combined) || SEARCH_KNOCKOFF_RE.test(combined))) score -= 42;
      if (!wantsMix && (dur > 900 || SEARCH_LONG_MIX_RE.test(tl))) score -= 28;
      if (t.type === 'song') score += 6;

      return { t, idx, score };
    })
    .sort((a, b) => (b.score - a.score) || (a.idx - b.idx))
    .map(x => x.t);
}

function finalize(out, query = '') {
  if (query) {
    if (Array.isArray(out.songs) && out.songs.length) out.songs = rankSearchTracks(dedupe(out.songs), query);
    if (Array.isArray(out.videos) && out.videos.length) out.videos = rankSearchTracks(dedupe(out.videos), query);
  }
  for (const k of ['songs', 'videos', 'albums', 'artists', 'playlists']) {
    out[k] = dedupe(out[k] || []);
  }
  return out;
}

function mergeSearchBuckets(target, parsed, filter) {
  if (!parsed) return;
  if (!filter) {
    for (const k of ['songs', 'videos', 'albums', 'artists', 'playlists']) {
      if (Array.isArray(parsed[k]) && parsed[k].length) target[k].push(...parsed[k]);
    }
    return;
  }
  if (filter === 'songs') {
    if (Array.isArray(parsed.songs) && parsed.songs.length) target.songs.push(...parsed.songs);
    if (Array.isArray(parsed.videos) && parsed.videos.length) target.songs.push(...parsed.videos);
  } else if (Array.isArray(parsed[filter]) && parsed[filter].length) {
    target[filter].push(...parsed[filter]);
  }
}

// Map frontend filter tabs to direct YouTube Music InnerTube search types
const FILTER_TYPE_MAP = {
  songs: 'song',
  videos: 'video',
  albums: 'album',
  artists: 'artist',
  playlists: 'playlist'
};

const SEARCH_CACHE_MAX = 100;
const SEARCH_CACHE_TTL = 10 * 60 * 1000; // 10 minutes

async function retryWithBackoff(fn, retries = 2, delayMs = 600) {
  let lastErr;
  for (let attempt = 0; attempt <= retries; attempt++) {
    try {
      return await fn();
    } catch (err) {
      lastErr = err;
      const msg = (err && err.message) || String(err);
      const isRateLimit = /429|rate\s*limit|too many requests|sign in to confirm|confirm your age/i.test(msg);
      if (!isRateLimit && attempt > 0) throw err;
      if (attempt < retries) {
        const wait = delayMs * Math.pow(2, attempt) + Math.random() * 200;
        console.warn(`[ytm] Rate limit or transient error on attempt ${attempt + 1}, retrying in ${Math.round(wait)}ms:`, msg);
        await new Promise(r => setTimeout(r, wait));
      }
    }
  }
  const msg = (lastErr && lastErr.message) || String(lastErr);
  if (/429|rate\s*limit|too many requests/i.test(msg)) {
    throw new Error('YouTube is temporarily rate-limiting requests. Please wait a moment and try again.');
  }
  throw lastErr;
}

// ---------- public API ----------

async function search(query, filter, opts = {}) {
  await ensureInit();
  const q = (query || '').trim();
  if (!q) return { ...finalize(emptyResult()), hasMore: false };

  const cacheKey = `${filter || 'all'}:${q.toLowerCase()}`;
  const cached = searchCache.get(cacheKey);
  if (cached && cached.expires > Date.now()) {
    return cached.result;
  }

  const initialPages = Math.max(1, Number(opts.initialPages) || 2);
  const directType = FILTER_TYPE_MAP[filter];
  const out = emptyResult();
  let contSource = null;

  // Direct InnerTube protobuf-filtered search
  if (directType) {
    try {
      const res = await retryWithBackoff(() => ytm.search(q, { type: directType }), 1, 500);
      const parsed = parseSearchResponse(res);
      mergeSearchBuckets(out, parsed, filter);
      contSource = res;
    } catch {
      // Direct filter error, fallback to base
    }
  }

  // Fallback to base search if direct query returned no items or no specific filter requested
  if (!filter || !out[filter] || out[filter].length === 0) {
    try {
      const base = await retryWithBackoff(() => ytm.search(q), 1, 500);
      const parsed = parseSearchResponse(base);
      mergeSearchBuckets(out, parsed, filter);
      contSource = base;
    } catch (err) {
      const msg = (err && err.message) || String(err);
      if (/rate-limit|too many requests/i.test(msg)) throw err;
    }
  }

  // Pull a second page immediately when available so initial search surpasses 30 results
  let pages = 1;
  while (pages < initialPages && contSource && contSource.has_continuation && typeof contSource.getContinuation === 'function') {
    try {
      const nextRes = await retryWithBackoff(() => contSource.getContinuation(), 1, 400);
      const parsed = parseSearchResponse(nextRes);
      mergeSearchBuckets(out, parsed, filter);
      contSource = nextRes;
      pages++;
    } catch {
      break;
    }
  }

  const result = finalize(out, q);
  const seenIds = new Set();
  for (const k of ['songs', 'videos', 'albums', 'artists', 'playlists']) {
    for (const item of result[k]) {
      if (item && item.id) seenIds.add(item.id);
    }
  }
  const hasMore = !!(contSource && contSource.has_continuation && typeof contSource.getContinuation === 'function');
  result.hasMore = hasMore;

  pruneCache(searchSessions, SEARCH_CACHE_MAX);
  searchSessions.set(cacheKey, {
    session: contSource,
    seenIds,
    filter: filter || 'all',
    query: q,
    expires: Date.now() + SEARCH_CACHE_TTL
  });

  pruneCache(searchCache, SEARCH_CACHE_MAX);
  searchCache.set(cacheKey, { result, expires: Date.now() + SEARCH_CACHE_TTL });
  return result;
}

async function searchMore(query, filter) {
  await ensureInit();
  const q = (query || '').trim();
  if (!q) return { ...emptyResult(), hasMore: false };

  const cacheKey = `${filter || 'all'}:${q.toLowerCase()}`;
  const entry = searchSessions.get(cacheKey);
  if (!entry || !entry.session || !entry.session.has_continuation || typeof entry.session.getContinuation !== 'function') {
    return { ...emptyResult(), hasMore: false };
  }

  const nextRes = await retryWithBackoff(() => entry.session.getContinuation(), 1, 400);
  const parsed = parseSearchResponse(nextRes);
  const delta = emptyResult();
  mergeSearchBuckets(delta, parsed, filter);

  for (const k of ['songs', 'videos', 'albums', 'artists', 'playlists']) {
    delta[k] = dedupe(delta[k]).filter(item => item && item.id && !entry.seenIds.has(item.id));
    for (const item of delta[k]) entry.seenIds.add(item.id);
  }
  if (delta.songs.length) delta.songs = rankSearchTracks(delta.songs, q);
  if (delta.videos.length) delta.videos = rankSearchTracks(delta.videos, q);

  entry.session = nextRes;
  entry.expires = Date.now() + SEARCH_CACHE_TTL;
  const hasMore = !!(nextRes && nextRes.has_continuation && typeof nextRes.getContinuation === 'function');

  const cached = searchCache.get(cacheKey);
  if (cached && cached.result) {
    for (const k of ['songs', 'videos', 'albums', 'artists', 'playlists']) {
      if (delta[k].length) cached.result[k] = [...(cached.result[k] || []), ...delta[k]];
    }
    cached.result.hasMore = hasMore;
    cached.expires = Date.now() + SEARCH_CACHE_TTL;
  }

  return { ...delta, hasMore };
}

function parseSearchResponse(res) {
  const out = emptyResult();

  function parseNodes(nodes) {
    for (const node of (nodes || [])) {
      if (!node) continue;
      if (node.type === 'MusicCardShelf') {
        classifyCardShelf(node, out);
      } else if (node.type === 'MusicResponsiveListItem') {
        classifyRow(node, out);
      } else if (node.type === 'MusicTwoRowItem') {
        const it = twoRowItem(node);
        if (it && it.id) out[it.type + 's'].push(it);
      } else if (node.contents && Array.isArray(node.contents)) {
        parseNodes(node.contents);
      } else if (node.items && Array.isArray(node.items)) {
        parseNodes(node.items);
      } else {
        classifyRow(node, out);
      }
    }
  }

  if (res && res.contents) {
    if (Array.isArray(res.contents)) parseNodes(res.contents);
    else if (Array.isArray(res.contents.contents)) parseNodes(res.contents.contents);
    else if (Array.isArray(res.contents.items)) parseNodes(res.contents.items);
    else parseNodes([res.contents]);
  }
  return out;
}

const SUGGESTIONS_CACHE_MAX = 100;
const SUGGESTIONS_CACHE_TTL = 5 * 60 * 1000; // 5 minutes
const ALBUM_CACHE_TTL = 30 * 60 * 1000;      // 30 minutes
const ARTIST_CACHE_TTL = 30 * 60 * 1000;     // 30 minutes

async function suggestions(query) {
  await ensureInit();
  const q = (query || '').trim();
  if (!q) return [];

  const cacheKey = q.toLowerCase();
  const cached = suggestionsCache.get(cacheKey);
  if (cached && cached.expires > Date.now()) return cached.result;

  const out = [];
  try {
    const s = await ytm.getSearchSuggestions(q);
    for (const sec of (s || [])) {
      for (const it of (sec.contents || [])) {
        const txt = it.suggestion && it.suggestion.text;
        if (txt) out.push(txt);
      }
    }
  } catch {}

  if (!out.length) {
    try {
      const url = `https://suggestqueries.google.com/complete/search?client=firefox&ds=yt&q=${encodeURIComponent(q)}`;
      const res = await fetch(url, { signal: AbortSignal.timeout(3500) });
      if (res.ok) {
        const arr = await res.json();
        if (Array.isArray(arr) && Array.isArray(arr[1])) {
          for (const item of arr[1]) {
            if (typeof item === 'string' && item.trim()) out.push(item.trim());
          }
        }
      }
    } catch {}
  }

  const result = out.slice(0, 8);
  if (result.length) {
    pruneCache(suggestionsCache, SUGGESTIONS_CACHE_MAX);
    suggestionsCache.set(cacheKey, { result, expires: Date.now() + SUGGESTIONS_CACHE_TTL });
  }
  return result;
}

let homeFeedSession = null;

function shelfSlug(title) {
  return String(title || 'for-you')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '') || 'for-you';
}

function parseHomeSections(sections) {
  const shelves = [];
  for (const sec of (sections || [])) {
    if (!sec) continue;
    if (sec.type === 'Grid' && Array.isArray(sec.items)) {
      const title = (sec.header && T(sec.header.title)) || 'Moods & genres';
      const items = parseShelfItems(sec.items);
      if (items.moodTiles.length) {
        shelves.push({
          id: 'shelf:' + shelfSlug(title),
          title,
          strapline: '',
          shelfKind: 'mood_tiles',
          moreEndpoint: null,
          numItemsPerColumn: null,
          ...items
        });
      }
      continue;
    }
    const hdr = sec.header || {};
    const title = T(hdr.title) || '';
    const strapline = T(hdr.strapline) || '';
    const moreEndpoint = (hdr.more_content && hdr.more_content.endpoint && hdr.more_content.endpoint.payload) || null;
    const items = parseShelfItems(sec.contents);
    const hasContent = items.songs.length || items.albums.length || items.artists.length || items.playlists.length || items.videos.length || items.moodTiles.length;
    if (!hasContent) continue;

    let shelfKind = 'carousel';
    if (items.moodTiles.length && !items.songs.length && !items.albums.length && !items.playlists.length) {
      shelfKind = 'mood_tiles';
    } else if (/quick\s*picks/i.test(title) || ((sec.num_items_per_column || 0) >= 3 && (items.songs.length + items.videos.length) >= 4) || (items.hasListRows && (items.songs.length + items.videos.length) >= 4 && !items.albums.length && !items.playlists.length && !items.artists.length)) {
      shelfKind = 'quick_picks';
    }

    shelves.push({
      id: 'shelf:' + shelfSlug(title || 'for-you'),
      title: title || 'For you',
      strapline,
      shelfKind,
      moreEndpoint,
      numItemsPerColumn: sec.num_items_per_column || null,
      ...items
    });
  }
  return shelves;
}

const MOOD_CHIP_ALIASES = {
  all: [],
  relax: ['Relax', 'Chill'],
  chill: ['Relax', 'Chill'],
  energize: ['Energize', 'Upbeat'],
  upbeat: ['Energize', 'Upbeat'],
  feelgood: ['Feel good', 'Feel Good'],
  focus: ['Focus'],
  workout: ['Workout'],
  party: ['Party'],
  commute: ['Commute'],
  sad: ['Sad'],
  romance: ['Romance'],
  sleep: ['Sleep'],
  latenight: ['Sad', 'Chill', 'Sleep'],
  throwbacks: ['Feel good', 'Party']
};

async function callBrowseEndpoint(payload) {
  await ensureInit();
  if (!payload || !payload.browseId) throw new Error('Missing browseId');
  const { default: NavigationEndpoint } = await import('youtubei.js/dist/src/parser/classes/NavigationEndpoint.js').catch(() => ({ default: null }));
  if (NavigationEndpoint && ytClient && ytClient.actions) {
    const ep = new NavigationEndpoint({ browseEndpoint: payload });
    return ep.call(ytClient.actions, { client: 'YTMUSIC', parse: true });
  }
  return ytClient.actions.execute('/browse', { ...payload, client: 'YTMUSIC', parse: true });
}

async function home() {
  await ensureInit();
  try {
    const h = await ytm.getHomeFeed();
    homeFeedSession = h;
    return parseHomeSections(h.sections).slice(0, 8);
  } catch {
    return [];
  }
}

async function exploreFeed() {
  await ensureInit();
  const out = { shelves: [], moodTiles: [] };
  try {
    const [expRes, chartsRes] = await Promise.allSettled([
      ytm.getExplore(),
      callBrowseEndpoint({ browseId: 'FEmusic_charts', params: 'sgYPRkVtdXNpY19leHBsb3Jl' })
    ]);
    if (expRes.status === 'fulfilled' && expRes.value) {
      const parsed = parseHomeSections(expRes.value.sections || []);
      for (const sh of parsed) {
        if (sh.shelfKind === 'mood_tiles' && sh.moodTiles && sh.moodTiles.length) {
          out.moodTiles.push(...sh.moodTiles);
        } else {
          out.shelves.push(sh);
        }
      }
    }
    if (chartsRes.status === 'fulfilled' && chartsRes.value) {
      const tab = chartsRes.value.contents?.item?.()?.tabs?.[0];
      const secs = tab?.content?.contents || [];
      const chartShelves = parseHomeSections(secs);
      for (const sh of chartShelves) {
        out.shelves.push(sh);
      }
    }
  } catch (e) {
    console.error('[ytm:exploreFeed] failed:', (e && e.message) || e);
  }
  return out;
}

async function browseEndpoint(payload = {}) {
  await ensureInit();
  const browseId = String(payload.browseId || '').trim();
  if (!browseId) return { title: 'Browse', shelves: [], tracks: [], albums: [], artists: [], playlists: [], videos: [], moodTiles: [] };

  try {
    if (/^(VL|PL)/.test(browseId)) {
      const pl = await playlist(browseId);
      return {
        title: pl.title,
        shelves: [{ id: 'shelf:playlist', title: pl.title, shelfKind: 'list', songs: pl.tracks || [], videos: [], albums: [], artists: [], playlists: [] }],
        tracks: pl.tracks || [],
        albums: [], artists: [], playlists: [], videos: [], moodTiles: []
      };
    }
    if (/^MPRE/.test(browseId)) {
      const al = await album(browseId);
      return {
        title: al ? al.title : 'Album',
        shelves: al ? [{ id: 'shelf:album', title: al.title, shelfKind: 'list', songs: al.tracks || [], videos: [], albums: [], artists: [], playlists: [] }] : [],
        tracks: al ? (al.tracks || []) : [],
        albums: [], artists: [], playlists: [], videos: [], moodTiles: []
      };
    }
    if (/^UC/.test(browseId)) {
      const ar = await artist(browseId);
      return {
        title: ar ? ar.name : 'Artist',
        shelves: ar ? [{ id: 'shelf:artist', title: ar.name, shelfKind: 'carousel', songs: ar.songs || [], albums: ar.albums || [], artists: [], playlists: ar.playlists || [], videos: ar.videos || [] }] : [],
        tracks: ar ? (ar.songs || []) : [],
        albums: ar ? (ar.albums || []) : [],
        artists: [],
        playlists: ar ? (ar.playlists || []) : [],
        videos: ar ? (ar.videos || []) : [],
        moodTiles: []
      };
    }
    const resp = await callBrowseEndpoint(payload);
    const tab = resp?.contents?.item?.()?.tabs?.[0];
    const secs = tab?.content?.contents || [];
    const shelves = parseHomeSections(secs);
    const tracks = [];
    const albums = [];
    const artists = [];
    const playlists = [];
    const videos = [];
    const moodTiles = [];
    for (const sh of shelves) {
      tracks.push(...(sh.songs || []));
      videos.push(...(sh.videos || []));
      albums.push(...(sh.albums || []));
      artists.push(...(sh.artists || []));
      playlists.push(...(sh.playlists || []));
      moodTiles.push(...(sh.moodTiles || []));
    }
    return {
      title: payload.title || (shelves[0] && shelves[0].title) || 'Discover',
      shelves,
      tracks: dedupe(tracks),
      albums: dedupe(albums),
      artists: dedupe(artists),
      playlists: dedupe(playlists),
      videos: dedupe(videos),
      moodTiles
    };
  } catch (e) {
    // Fallback gracefully to search by title when a YouTube Music browseId returns 404 on guest sessions
    if (payload.title) {
      const s = await search(payload.title, null, { initialPages: 1 }).catch(() => emptyResult());
      return {
        title: payload.title,
        shelves: [{
          id: 'shelf:fallback-' + shelfSlug(payload.title),
          title: payload.title,
          shelfKind: 'carousel',
          songs: s.songs || [],
          videos: s.videos || [],
          albums: s.albums || [],
          artists: s.artists || [],
          playlists: s.playlists || []
        }],
        tracks: [...(s.songs || []), ...(s.videos || [])],
        albums: s.albums || [],
        artists: s.artists || [],
        playlists: s.playlists || [],
        videos: s.videos || [],
        moodTiles: []
      };
    }
    throw e;
  }
}

async function homeRich({ mood = 'all', moodEndpoint = null, seeds = [], artists = [] } = {}) {
  await ensureInit();
  let activeFeed = null;
  let chips = [];
  let shelves = [];
  const cleanMood = String(mood || 'all').trim();

  try {
    const baseFeed = await ytm.getHomeFeed();
    const rawChips = (baseFeed.header && baseFeed.header.chips) ? baseFeed.header.chips : [];
    chips = rawChips.map(c => ({
      id: shelfSlug(c.text),
      label: c.text,
      selected: !!c.is_selected,
      endpoint: (c.endpoint && c.endpoint.payload) ? c.endpoint.payload : null
    }));

    if (cleanMood.toLowerCase() !== 'all') {
      const candidates = [cleanMood, ...(MOOD_CHIP_ALIASES[cleanMood.toLowerCase()] || [])];
      const filters = baseFeed.filters || [];
      const matched = filters.find(f => candidates.some(c => f.toLowerCase() === c.toLowerCase()));
      if (matched) {
        try {
          activeFeed = await baseFeed.applyFilter(matched);
        } catch {}
      }
      if (!activeFeed && moodEndpoint && moodEndpoint.browseId) {
        if (moodEndpoint.browseId === 'FEmusic_home') {
          const res = await callBrowseEndpoint(moodEndpoint);
          const tab = res?.contents?.item?.()?.tabs?.[0];
          const secs = tab?.content?.contents || [];
          shelves.push(...parseHomeSections(secs));
        } else {
          const cat = await browseEndpoint({ ...moodEndpoint, title: cleanMood });
          shelves.push(...(cat.shelves || []));
        }
      }
    } else {
      activeFeed = baseFeed;
    }

    if (activeFeed) {
      shelves.push(...parseHomeSections(activeFeed.sections));
      if (shelves.length < 5 && activeFeed.has_continuation && typeof activeFeed.getContinuation === 'function') {
        try {
          const cont = await activeFeed.getContinuation();
          activeFeed = cont;
          shelves.push(...parseHomeSections(cont.sections));
        } catch {}
      }
      homeFeedSession = activeFeed;
    }
  } catch (e) {
    console.error('[ytm:homeRich] home feed error:', (e && e.message) || e);
  }

  let exploreShelves = [];
  let moodTiles = [];
  if (cleanMood.toLowerCase() === 'all') {
    try {
      const exp = await exploreFeed();
      exploreShelves = exp.shelves || [];
      moodTiles = exp.moodTiles || [];
    } catch {}
  }

  // Ensure a Quick Picks shelf + mood-tailored suggestions when unauthenticated / sparse
  const hasQuickPicks = shelves.some(s => s.shelfKind === 'quick_picks' || ((s.songs?.length || 0) >= 6));
  if (!hasQuickPicks || (cleanMood.toLowerCase() !== 'all' && shelves.length < 2)) {
    const moodQueryKey = MOOD_DISCOVERY_QUERIES[cleanMood.toLowerCase()]
      ? cleanMood.toLowerCase()
      : (cleanMood.toLowerCase() === 'relax' ? 'chill' : (cleanMood.toLowerCase() === 'energize' ? 'upbeat' : 'all'));
    const suggShelves = await homeSuggestions({
      seeds,
      artists,
      mood: moodQueryKey,
      page: 0,
      rawMoodLabel: cleanMood
    }).catch(() => []);
    for (const sh of suggShelves) {
      const makeQuickPicks = sh.songs && sh.songs.length >= 4 && !shelves.some(x => x.shelfKind === 'quick_picks');
      const resolvedTitle = makeQuickPicks && cleanMood.toLowerCase() === 'all' ? 'Quick picks' : sh.title;
      shelves.push({
        id: 'shelf:' + shelfSlug(resolvedTitle),
        title: resolvedTitle,
        strapline: makeQuickPicks ? 'START RADIO FROM A SONG' : '',
        shelfKind: makeQuickPicks ? 'quick_picks' : 'carousel',
        moreEndpoint: null,
        ...sh,
        title: resolvedTitle
      });
    }
  }

  // Merge Explore carousels (e.g. New music videos 16:9 & Top artists circular) on main view
  if (cleanMood.toLowerCase() === 'all') {
    const seenTitleKeys = new Set(shelves.map(s => s.title.toLowerCase()));
    for (const sh of exploreShelves) {
      if (!seenTitleKeys.has(sh.title.toLowerCase())) {
        seenTitleKeys.add(sh.title.toLowerCase());
        shelves.push(sh);
      }
    }
  }

  return {
    shelves,
    chips,
    moodTiles,
    hasMore: !!(homeFeedSession && homeFeedSession.has_continuation)
  };
}

async function homeMore() {
  await ensureInit();
  try {
    if (!homeFeedSession) {
      homeFeedSession = await ytm.getHomeFeed();
      return { shelves: parseHomeSections(homeFeedSession.sections), hasMore: !!homeFeedSession.has_continuation };
    }
    if (!homeFeedSession.has_continuation || typeof homeFeedSession.getContinuation !== 'function') {
      return { shelves: [], hasMore: false };
    }
    const nextFeed = await homeFeedSession.getContinuation();
    homeFeedSession = nextFeed;
    return {
      shelves: parseHomeSections(nextFeed.sections),
      hasMore: !!(nextFeed && nextFeed.has_continuation)
    };
  } catch (e) {
    console.error('[ytm:homeMore] failed:', (e && e.message) || e);
    return { shelves: [], hasMore: false };
  }
}

const MOOD_DISCOVERY_QUERIES = {
  all: ['top hits 2026 music', 'trending pop hits', 'indie chill gems', 'electronic dance hits', 'late night r&b'],
  upbeat: ['upbeat pop dance hits', 'feel good party songs', 'high energy workout music', 'electro pop anthems'],
  chill: ['chill lofi beats', 'acoustic chill songs', 'ambient indie relaxing', 'sunday morning acoustic'],
  focus: ['deep focus instrumental', 'ambient study beats', 'cinematic instrumental', 'minimal electronic focus'],
  latenight: ['late night drive music', 'moody r&b slow jams', 'midnight synthwave', 'after hours chill'],
  throwbacks: ['2000s classic hits', '90s pop rock classics', 'greatest throwback anthems', 'retro 80s synth hits']
};

async function homeSuggestions({ seeds = [], artists = [], mood = 'all', page = 0, rawMoodLabel = '' } = {}) {
  await ensureInit();
  const shelves = [];
  const seenIds = new Set();
  const cleanMood = MOOD_DISCOVERY_QUERIES[mood] ? mood : 'all';

  try {
    // 1. Real YouTube Music related tracks for a rotating seed track
    if (Array.isArray(seeds) && seeds.length > 0 && (cleanMood === 'all' || page === 0)) {
      const seed = seeds[page % seeds.length];
      if (seed && seed.id && VIDEO_ID.test(seed.id)) {
        const rel = await radio(seed.id);
        const filtered = (rel || []).filter(t => t && t.id && !seenIds.has(t.id));
        filtered.forEach(t => seenIds.add(t.id));
        if (filtered.length) {
          shelves.push({
            title: seed.title ? `Similar to ${seed.title}` : 'Recommended For You',
            songs: filtered.slice(0, 12),
            albums: [], artists: [], playlists: [], videos: []
          });
        }
      }
    }

    // 2. Artist / Mood search discovery shelves
    const queries = [];
    if (cleanMood === 'all' && Array.isArray(artists) && artists.length > 0) {
      const artistName = artists[page % artists.length];
      if (artistName) {
        queries.push({ title: `More vibes like ${artistName}`, q: `${artistName} mix` });
      }
    }
    const customLabel = (rawMoodLabel && !['all', 'upbeat', 'chill', 'focus', 'latenight', 'throwbacks'].includes(rawMoodLabel.toLowerCase()))
      ? rawMoodLabel
      : '';
    const moodList = MOOD_DISCOVERY_QUERIES[cleanMood];
    const mq = customLabel ? `${customLabel} music hits` : moodList[page % moodList.length];
    if (mq) {
      const labelMap = {
        all: 'Discover Something New',
        upbeat: 'Upbeat & Energetic Picks',
        chill: 'Chill & Unwind Mix',
        focus: 'Deep Focus Sessions',
        latenight: 'Late Night Vibes',
        throwbacks: 'Timeless Throwbacks'
      };
      queries.push({ title: customLabel ? `${customLabel} Picks` : (labelMap[cleanMood] || 'Fresh Picks'), q: mq });
    }

    const resList = await Promise.all(queries.map(async ({ title, q }) => {
      try {
        const res = await search(q, 'songs');
        const songs = (res && res.songs ? res.songs : []).filter(t => t && t.id && !seenIds.has(t.id));
        songs.forEach(t => seenIds.add(t.id));
        if (!songs.length) return null;
        return { title, songs: songs.slice(0, 12), albums: [], artists: [], playlists: [], videos: [] };
      } catch {
        return null;
      }
    }));

    for (const sh of resList) {
      if (sh) shelves.push(sh);
    }
  } catch (e) {
    console.error('[ytm:homeSuggestions] failed:', (e && e.message) || e);
  }
  return shelves;
}

async function album(id) {
  if (!id) return null;
  const cached = albumCache.get(id);
  if (cached && cached.expires > Date.now()) return cached.result;
  await ensureInit();
  const a = await ytm.getAlbum(id);
  const header = a.header || {};
  const parts = T(header.subtitle).split(' • ').map(s => s.trim()).filter(s => s && !KIND_RE.test(s));
  const albumThumb = lastThumb(header.thumbnail);
  const albumTitle = T(header.title) || 'Album';
  const albumArtist = parts[0] || '';
  const result = {
    id,
    title: albumTitle,
    artist: albumArtist,
    artistId: null,
    year: (T(header.subtitle).match(/\d{4}/) || [''])[0],
    thumb: albumThumb,
    tracks: (a.contents || []).filter(r => r.type === 'MusicResponsiveListItem' && r.id).map((r, idx) => {
      const t = trackFromRow(r);
      t.albumIndex = idx;
      if (!t.thumb) t.thumb = albumThumb;
      if (!t.album) t.album = albumTitle;
      if (!t.albumId) t.albumId = id;
      if (!t.artist && albumArtist) t.artist = albumArtist;
      return t;
    })
  };
  pruneCache(albumCache, 50);
  albumCache.set(id, { result, expires: Date.now() + ALBUM_CACHE_TTL });
  return result;
}

async function playlist(id) {
  await ensureInit();
  const p = await ytm.getPlaylist(id);
  const header = p.header || {};
  const parts = T(header.subtitle).split(' • ').map(s => s.trim()).filter(s => s && !KIND_RE.test(s));
  const playlistThumb = lastThumb(header.thumbnail);
  return {
    id,
    title: T(header.title) || 'Playlist',
    owner: parts[parts.length - 1] || '',
    thumb: playlistThumb,
    tracks: (p.contents || []).filter(r => r.type === 'MusicResponsiveListItem' && r.id).map(r => {
      const t = trackFromRow(r);
      if (!t.thumb) t.thumb = playlistThumb;
      return t;
    })
  };
}

async function artist(id) {
  if (!id) return null;
  const cached = artistCache.get(id);
  if (cached && cached.expires > Date.now()) return cached.result;
  await ensureInit();
  const a = await ytm.getArtist(id);
  const header = a.header || {};
  const songs = [], albums = [], singles = [], videos = [], playlists = [];

  for (const sec of (a.sections || [])) {
    const shelfTitle = ((sec.header && T(sec.header.title)) || '').toLowerCase();
    const items = parseShelfItems(sec.contents);
    songs.push(...items.songs);
    videos.push(...items.videos);
    for (const al of items.albums) (shelfTitle.includes('single') ? singles : albums).push(al);
    playlists.push(...items.playlists);
  }

  const result = {
    id,
    name: T(header.title) || 'Artist',
    thumb: lastThumb(header.thumbnail),
    songs: dedupe(songs).slice(0, 10),
    albums: dedupe(albums).slice(0, 12),
    singles: dedupe(singles).slice(0, 12),
    videos: dedupe(videos).slice(0, 12),
    playlists: dedupe(playlists).slice(0, 6)
  };
  pruneCache(artistCache, 50);
  artistCache.set(id, { result, expires: Date.now() + ARTIST_CACHE_TTL });
  return result;
}

// ---------- stream resolution (yt-dlp IPv4 + JioSaavn fallback) ----------

const ANDROID_YT_UA = 'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip';

function isIpv4BoundUrl(rawUrl) {
  return /[?&]ip=\d+\.\d+\.\d+\.\d+/i.test(String(rawUrl || ''));
}

function uaForStreamUrl(rawUrl) {
  const s = String(rawUrl || '');
  if (/([?&]c=(?:VISIONOS|WEB|IOS|TVHTML5))/i.test(s)) {
    return 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';
  }
  return ANDROID_YT_UA;
}

function getStreamHeaders(rawUrl) {
  try {
    if (new URL(rawUrl).hostname.includes('googlevideo.com')) {
      return { 'User-Agent': uaForStreamUrl(rawUrl) };
    }
  } catch {}
  return {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
  };
}

function probeRangeStatus(rawUrl, rangeHeader, timeoutMs = 4000, redirectsLeft = 3) {
  return new Promise((resolve) => {
    let settled = false;
    const done = (ok) => {
      if (!settled) {
        settled = true;
        resolve(ok);
      }
    };
    try {
      const parsed = new URL(rawUrl);
      const mod = parsed.protocol === 'https:' ? https : http;
      const isYt = parsed.hostname.includes('googlevideo.com');
      const headers = {};
      if (rangeHeader) headers['Range'] = rangeHeader;
      if (isYt) headers['User-Agent'] = uaForStreamUrl(rawUrl);
      const req = mod.request({
        hostname: parsed.hostname,
        port: parsed.port || (parsed.protocol === 'https:' ? 443 : 80),
        path: parsed.pathname + parsed.search,
        method: 'GET',
        family: isIpv4BoundUrl(rawUrl) ? 4 : 0,
        headers,
        timeout: timeoutMs,
      }, (res) => {
        const code = res.statusCode || 0;
        if ([301, 302, 303, 307, 308].includes(code) && res.headers.location && redirectsLeft > 0) {
          res.resume();
          try {
            const nextUrl = new URL(res.headers.location, rawUrl).toString();
            probeRangeStatus(nextUrl, rangeHeader, timeoutMs, redirectsLeft - 1).then(done);
          } catch {
            done(false);
          }
          return;
        }
        if (code === 200 || code === 206) {
          req.destroy();
          done(true);
        } else {
          res.resume();
          done(false);
        }
      });
      req.on('error', () => done(false));
      req.on('timeout', () => { req.destroy(); done(false); });
      req.end();
    } catch {
      done(false);
    }
  });
}

function probeAudioUrl(rawUrl, timeoutMs = 4000, useRange = true) {
  return probeRangeStatus(rawUrl, useRange ? 'bytes=0-1023' : null, timeoutMs);
}

function pastCutoffRangeHeader(rawUrl) {
  try {
    const parsed = new URL(rawUrl);
    if (!parsed.hostname.includes('googlevideo.com')) return null;
    const clen = Number(parsed.searchParams.get('clen') || '0');
    if (clen > 2100000) return 'bytes=2097152-2098175';
    if (clen > 1502000 || clen <= 0) return 'bytes=1500000-1501023';
    if (clen > 1050000) return `bytes=${clen - 1024}-${clen - 1}`;
    return null;
  } catch {
    return 'bytes=1500000-1501023';
  }
}

function probePastInitialChunk(rawUrl, timeoutMs = 4000) {
  try {
    new URL(rawUrl);
  } catch {
    return Promise.resolve(false);
  }
  const range = pastCutoffRangeHeader(rawUrl);
  if (!range) return Promise.resolve(true);
  return probeRangeStatus(rawUrl, range, timeoutMs);
}

function mergeStreamCandidates({ ytUrls = [], ytFullRangeUrls = [], saavnUrls = [] } = {}) {
  const fullSet = new Set(ytFullRangeUrls);
  const ytHealthy = [];
  const ytLimited = [];
  for (const u of ytUrls) {
    if (!u) continue;
    if (fullSet.has(u)) ytHealthy.push(u);
    else ytLimited.push(u);
  }
  const out = [];
  const pushUnique = (u) => {
    if (u && !out.includes(u)) out.push(u);
  };
  // Prefer verified JioSaavn CDN streams (uncapped 320 kbps), then YouTube URLs
  // verified past the 1 MB anti-bot cutoff, then remaining YouTube fallbacks.
  for (const u of saavnUrls) pushUnique(u);
  for (const u of ytHealthy) pushUnique(u);
  for (const u of ytLimited) pushUnique(u);
  return out;
}

function spawnYtDlpOnce(videoId, extraArgs, fmt) {
  return new Promise((resolve, reject) => {
    const binPath = getYtDlpPath();
    const p = spawn(binPath, [
      ...extraArgs,
      '-g', '--no-warnings', '--no-playlist',
      '-f', fmt,
      `https://www.youtube.com/watch?v=${videoId}`
    ], { windowsHide: true });
    let out = '', err = '';
    const to = setTimeout(() => { try { p.kill(); } catch {} reject(new Error('yt-dlp timed out')); }, 16000);
    p.stdout.on('data', d => { out += d; });
    p.stderr.on('data', d => { err += d; });
    p.on('error', e => { clearTimeout(to); reject(e); });
    p.on('close', () => {
      clearTimeout(to);
      const lines = out.split(/\r?\n/).map(s => s.trim()).filter(s => s.startsWith('http'));
      if (lines.length) resolve(lines);
      else reject(new Error('yt-dlp: ' + (err.trim().split(/\r?\n/).pop() || 'no output').slice(-160)));
    });
  });
}

function getYtdlpStrategies(quality = 'high') {
  const clean = String(quality || 'high').trim().toLowerCase();
  if (clean === 'low') {
    const fmt = 'bestaudio[abr<=96][protocol^=http][ext=m4a]/bestaudio[abr<=96][protocol^=http]/bestaudio[abr<=112]/worstaudio[protocol^=http]/bestaudio/18';
    return [
      [['-4', '--extractor-args', 'youtube:player_client=visionos,android_vr'], fmt],
      [['-4', '--extractor-args', 'youtube:player_client=tv_simply,web_embedded'], fmt],
      [['--extractor-args', 'youtube:player_client=visionos,android'], fmt],
    ];
  }
  if (clean === 'medium') {
    const fmt = 'bestaudio[abr<=160][protocol^=http][ext=m4a]/bestaudio[abr<=160][protocol^=http]/bestaudio[protocol^=http][ext=m4a]/18/bestaudio/best';
    return [
      [['-4', '--extractor-args', 'youtube:player_client=visionos,android_vr'], fmt],
      [['-4', '--extractor-args', 'youtube:player_client=tv_simply,web_embedded'], fmt],
      [['--extractor-args', 'youtube:player_client=visionos,android'], fmt],
    ];
  }
  const fmt = '18/bestaudio[protocol^=http][ext=m4a]/bestaudio[protocol^=http]/bestaudio/best';
  return [
    [['-4', '--extractor-args', 'youtube:player_client=visionos,android_vr'], fmt],
    [['-4', '--extractor-args', 'youtube:player_client=tv_simply,web_embedded'], fmt],
    [['--extractor-args', 'youtube:player_client=visionos,android'], fmt],
  ];
}

async function verifyYtDlpCandidates(lines) {
  const fullRangeUrls = [];
  const cappedFallback = [];
  for (const u of (lines || []).slice(0, 3)) {
    const needsPastProbe = pastCutoffRangeHeader(u) !== null;
    const [initialOk, fullOk] = await Promise.all([
      probeAudioUrl(u, 4500, true),
      needsPastProbe ? probePastInitialChunk(u, 4000) : Promise.resolve(true),
    ]);
    if (needsPastProbe && fullOk) {
      fullRangeUrls.push(u);
    } else if (!needsPastProbe && initialOk) {
      fullRangeUrls.push(u);
    } else if (initialOk) {
      cappedFallback.push(u);
    }
  }
  return { fullRangeUrls, cappedFallback };
}

async function ytdlpUrl(videoId, quality = 'high') {
  // Prefer IPv4 (-4) first with active yt-dlp clients (visionos / android_vr / tv_simply),
  // then verify actual HTTP 200/206 reachability past YouTube's ~1 MB anti-bot cutoff.
  const strategies = getYtdlpStrategies(quality);
  let lastErr = new Error('yt-dlp failed');
  const cappedFallback = [];
  const pushUnique = (arr, u) => { if (u && !arr.includes(u)) arr.push(u); };

  for (const [args, fmt] of strategies) {
    try {
      const lines = await spawnYtDlpOnce(videoId, args, fmt);
      const checked = await verifyYtDlpCandidates(lines);
      if (checked.fullRangeUrls.length) {
        return { urls: checked.fullRangeUrls, fullRangeUrls: checked.fullRangeUrls };
      }
      for (const u of checked.cappedFallback) pushUnique(cappedFallback, u);
      if (checked.cappedFallback.length) {
        lastErr = new Error('Resolved URL capped past 1 MB');
      } else {
        lastErr = new Error('Resolved URL returned 403/unplayable');
      }
    } catch (e) {
      lastErr = e;
    }
  }

  // YouTube intermittently issues capped/403 tokens even on visionos; retry cleanly up to twice
  // before falling back to a short-lived capped URL.
  if (cappedFallback.length) {
    const retryFmt = strategies[0][1];
    for (let attempt = 0; attempt < 2; attempt++) {
      await new Promise((r) => setTimeout(r, 350));
      try {
        const lines = await spawnYtDlpOnce(videoId, ['--extractor-args', 'youtube:player_client=visionos'], retryFmt);
        const checked = await verifyYtDlpCandidates(lines);
        if (checked.fullRangeUrls.length) {
          return { urls: checked.fullRangeUrls, fullRangeUrls: checked.fullRangeUrls };
        }
        for (const u of checked.cappedFallback) pushUnique(cappedFallback, u);
      } catch (e) {
        lastErr = e;
      }
    }
    return { urls: cappedFallback, fullRangeUrls: [] };
  }
  throw lastErr;
}

function isStreamUrlExpiringSoon(rawUrl, marginMs = 10 * 60 * 1000, nowMs = Date.now()) {
  try {
    const expRaw = new URL(String(rawUrl || '')).searchParams.get('expire');
    if (!expRaw) return false;
    const expSec = Number(expRaw);
    if (!Number.isFinite(expSec) || expSec <= 0) return false;
    return (expSec * 1000) <= (nowMs + marginMs);
  } catch {
    return false;
  }
}

function invalidateStream(id) {
  if (!id) return;
  const prefix = `${id}:`;
  for (const key of streamCache.keys()) {
    if (key === id || key.startsWith(prefix)) {
      streamCache.delete(key);
    }
  }
}

async function stream(id, meta = {}) {
  if (!id || !VIDEO_ID.test(id)) throw new Error('invalid track id');

  const rawQuality = String((meta && meta.quality) || 'high').trim().toLowerCase();
  const cleanQuality = ['low', 'medium', 'high'].includes(rawQuality) ? rawQuality : 'high';
  const cacheKey = `${id}:${cleanQuality}`;

  if (meta && meta.forceRefresh) {
    invalidateStream(id);
  }

  const cached = streamCache.get(cacheKey);
  if (cached && cached.expires > Date.now() && cached.urls && cached.urls.length && cached.urls.every((u) => !isStreamUrlExpiringSoon(u))) {
    const firstUrl = cached.urls[0];
    const stillOk = pastCutoffRangeHeader(firstUrl) !== null
      ? await probePastInitialChunk(firstUrl, 2500)
      : await probeAudioUrl(firstUrl, 2500);
    if (stillOk) return { urls: cached.urls, quality: cleanQuality };
    streamCache.delete(cacheKey);
  }

  const expectedDurationSec = Number(meta && meta.duration) || 0;
  const saavnPromise = (meta && meta.title)
    ? saavn.resolveStream(meta.title, meta.artist || '', { expectedDurationSec, quality: cleanQuality }).catch(() => [])
    : Promise.resolve([]);

  let ytUrls = [];
  let ytFullRangeUrls = [];
  let ytErr = null;
  try {
    const ytRes = await ytdlpUrl(id, cleanQuality);
    ytUrls = ytRes.urls || [];
    ytFullRangeUrls = ytRes.fullRangeUrls || [];
  } catch (e) {
    ytErr = e;
  }

  const saavnCandidates = await saavnPromise;
  const verifiedSaavn = [];
  for (const u of saavnCandidates) {
    if (await probeAudioUrl(u, 3000)) verifiedSaavn.push(u);
  }

  const merged = mergeStreamCandidates({ ytUrls, ytFullRangeUrls, saavnUrls: verifiedSaavn });
  if (!merged.length) {
    throw ytErr || new Error('No playable stream resolved');
  }

  const cacheTtlMs = (!verifiedSaavn.length && !ytFullRangeUrls.length) ? 2 * 60 * 1000 : 4.5 * 3600 * 1000;
  streamCache.set(cacheKey, { urls: merged, expires: Date.now() + cacheTtlMs });
  pruneCache(streamCache, 60);
  return { urls: merged, quality: cleanQuality };
}

// ---------- lyrics ----------

function parseLRC(text) {
  const out = [];
  for (const line of String(text).split(/\r?\n/)) {
    const m = line.match(/^\s*\[(\d+):(\d+(?:\.\d+)?)\](.*)$/);
    if (m) out.push({ t: parseInt(m[1], 10) * 60 + parseFloat(m[2]), text: m[3].trim() });
    else if (line.trim() && !line.trim().startsWith('[')) out.push({ t: null, text: line.trim() });
  }
  return out.filter(l => l.text);
}

function cleanTitle(title) {
  return String(title)
    .replace(/\((?:feat|ft|official|lyric[s]?|audio|video|mv|remix|hd|4k)[^)]*\)/gi, '')
    .replace(/\[[^\]]*\]/g, '')
    .trim();
}

async function fetchLrclib(title, artist) {
  const url = `https://lrclib.net/api/search?q=${encodeURIComponent((title + ' ' + artist).trim())}`;
  const res = await fetch(url, { headers: { 'User-Agent': 'MyMusic/1.0 (desktop player)' } });
  if (!res.ok) throw new Error('lrclib ' + res.status);
  const list = await res.json();
  if (!Array.isArray(list) || !list.length) return null;
  const score = (x) => {
    let s = 0;
    if (artist && x.artistName && x.artistName.toLowerCase().includes(artist.toLowerCase())) s += 2;
    if (title && x.trackName && x.trackName.toLowerCase().includes(title.toLowerCase())) s += 2;
    if (x.syncedLyrics) s += 1;
    return s;
  };
  return list.slice().sort((a, b) => score(b) - score(a))[0];
}

async function lyrics(track) {
  await ensureInit();
  if (!track || !track.title) return { synced: null, plain: null };
  const cacheKey = track.id || track.title;
  if (lyricsCache.has(cacheKey)) return lyricsCache.get(cacheKey);

  const title = cleanTitle(track.title);
  const artist = (track.artist || '').split(/[,|]/)[0].trim();
  let result = { synced: null, plain: null };

  // 1) lrclib.net: synced (timed) lyrics preferred
  try {
    const best = await fetchLrclib(title, artist);
    if (best) {
      result = best.syncedLyrics
        ? { synced: parseLRC(best.syncedLyrics), plain: best.plainLyrics || null }
        : { synced: null, plain: best.plainLyrics || null };
    }
  } catch { /* fall through */ }

  // 2) YouTube Music's own lyrics endpoint (plain text)
  if (!result.synced && !result.plain && track.id) {
    try {
      const ly = await ytm.getLyrics(track.id);
      const text = T(ly && ly.description);
      if (text) result = { synced: null, plain: text };
    } catch { /* none */ }
  }

  lyricsCache.set(cacheKey, result);
  pruneCache(lyricsCache, 200);
  return result;
}

function romanize(text) {
  return romanizeText(text);
}

async function translate(text, targetLang = 'en') {
  if (!text || !String(text).trim()) return '';
  const str = String(text).slice(0, 50000);
  try {
    const url = `https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=${encodeURIComponent(targetLang)}&dt=t&q=${encodeURIComponent(str)}`;
    const res = await fetch(url);
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const data = await res.json();
    if (Array.isArray(data) && Array.isArray(data[0])) {
      return data[0].map(item => (item && item[0]) ? item[0] : '').join('');
    }
    return str;
  } catch (e) {
    console.error('[ytm:translate] failed:', (e && e.message) || e);
    return str;
  }
}

function trackFromUpNextItem(item) {
  if (!item) return null;
  const id = item.video_id || item.id || null;
  if (!id || !VIDEO_ID.test(id)) return null;
  const title = T(item.title) || 'Unknown title';
  const artists = Array.isArray(item.artists) ? item.artists : [];
  const artist = artists.map(a => a && (a.name || T(a))).filter(Boolean).join(', ') ||
    (typeof item.author === 'string' ? item.author : T(item.author)) ||
    'Unknown';
  const firstArtist = artists[0] || {};
  const artistId = firstArtist.channel_id ||
    (firstArtist.endpoint && firstArtist.endpoint.payload && firstArtist.endpoint.payload.browseId) ||
    null;
  const album = item.album;
  const albumName = (album && (album.name || T(album))) || '';
  const albumId = (album && (album.id || (album.endpoint && album.endpoint.payload && album.endpoint.payload.browseId))) || null;
  const thumb = bestThumb(item.thumbnail) || `https://i.ytimg.com/vi/${id}/maxresdefault.jpg`;
  return {
    id,
    title,
    artist,
    artistId,
    album: albumName,
    albumId,
    duration: durOfRun(item) || 0,
    thumb,
    type: 'song'
  };
}

async function fetchUpNextAndRelated(seedId) {
  const collected = [];
  if (!seedId || !VIDEO_ID.test(seedId)) return collected;

  const [upRes, relRes] = await Promise.allSettled([
    ytm.getUpNext(seedId, true),
    ytm.getRelated(seedId)
  ]);

  if (upRes.status === 'fulfilled' && upRes.value && Array.isArray(upRes.value.contents)) {
    for (const item of upRes.value.contents) {
      const t = trackFromUpNextItem(item);
      if (t && t.id !== seedId) collected.push(t);
    }
  }

  if (relRes.status === 'fulfilled' && relRes.value && Array.isArray(relRes.value.contents)) {
    for (const shelf of relRes.value.contents) {
      const shelfTitle = T(shelf && shelf.header && shelf.header.title).toLowerCase();
      if (shelfTitle.includes('other performance')) continue;
      for (const row of (shelf.contents || [])) {
        if (row && row.type === 'MusicResponsiveListItem') {
          const t = trackFromRow(row);
          if (t && t.id && t.id !== seedId) collected.push(t);
        }
      }
    }
  }

  return collected;
}

async function radio(id, opts = {}) {
  await ensureInit();
  const limit = Math.max(5, Math.min(40, Number(opts.limit) || 25));
  const seedTrack = {
    id: id || '',
    title: opts.title || '',
    artist: opts.artist || ''
  };
  const excludeList = Array.isArray(opts.excludeIds) ? opts.excludeIds.filter(Boolean) : [];
  const excludeIds = new Set(excludeList);
  if (id) excludeIds.add(id);
  const excludeTitleKeys = new Set(Array.isArray(opts.excludeTitleKeys) ? opts.excludeTitleKeys.filter(Boolean) : []);
  const recentArtists = Array.isArray(opts.recentArtists) ? opts.recentArtists : [];
  const rawPool = [];

  if (id && VIDEO_ID.test(id)) {
    try {
      rawPool.push(...(await fetchUpNextAndRelated(id)));
    } catch (e) {
      console.error('[ytm:radio] primary fetch failed:', (e && e.message) || e);
    }

    if (!seedTrack.title || !seedTrack.artist) {
      try {
        const info = await ytm.getInfo(id);
        if (!seedTrack.title) seedTrack.title = (info && info.basic_info && info.basic_info.title) || '';
        if (!seedTrack.artist) seedTrack.artist = (info && info.basic_info && info.basic_info.author) || '';
      } catch {}
    }
  }

  const runMix = (idsSet, titlesSet) => autoplay.filterAndDiversify(rawPool, {
    seedTrack,
    existingIds: idsSet,
    existingTitleKeys: titlesSet,
    prevTrack: seedTrack,
    recentArtists,
    limit
  });

  let mixed = runMix(excludeIds, excludeTitleKeys);
  const countDistinctArtists = (list) => new Set(
    list.map((t) => autoplay.primaryArtistKey(t.artist)).filter(Boolean)
  ).size;

  // Branch to secondary seeds (from queue/history or different-artist pool entries) if filtered pool is small or single-artist
  if (mixed.length < Math.min(limit, 10) || countDistinctArtists(mixed) < 3) {
    const altSeeds = [];
    const seenSeed = new Set([id]);
    if (Array.isArray(opts.seedIds)) {
      for (const sid of opts.seedIds) {
        if (sid && VIDEO_ID.test(sid) && !seenSeed.has(sid)) {
          seenSeed.add(sid);
          altSeeds.push(sid);
          if (altSeeds.length >= 2) break;
        }
      }
    }
    for (const cand of rawPool) {
      if (altSeeds.length >= 3) break;
      if (cand && cand.id && VIDEO_ID.test(cand.id) && !seenSeed.has(cand.id) && !autoplay.sharesArtist(cand, seedTrack)) {
        seenSeed.add(cand.id);
        altSeeds.push(cand.id);
      }
    }
    if (altSeeds.length) {
      const extraBatches = await Promise.allSettled(altSeeds.map((sid) => fetchUpNextAndRelated(sid)));
      for (const b of extraBatches) {
        if (b.status === 'fulfilled' && Array.isArray(b.value)) {
          rawPool.push(...b.value);
        }
      }
      mixed = runMix(excludeIds, excludeTitleKeys);
    }
  }

  // Broad multi-artist discovery search fallback when radio seeds yield too few diverse tracks
  if (mixed.length < Math.min(limit, 10) || countDistinctArtists(mixed) < 3) {
    const queries = [];
    const primaryArtist = autoplay.primaryArtistKey(seedTrack.artist);
    const allMoodQueries = [
      ...MOOD_DISCOVERY_QUERIES.all,
      ...MOOD_DISCOVERY_QUERIES.upbeat,
      ...MOOD_DISCOVERY_QUERIES.chill,
      ...MOOD_DISCOVERY_QUERIES.latenight
    ];
    const q1 = allMoodQueries[Math.floor(Math.random() * allMoodQueries.length)];
    queries.push(q1);
    if (primaryArtist && countDistinctArtists(mixed) < 2) {
      queries.push(`${primaryArtist} mix`);
    } else {
      const others = allMoodQueries.filter((q) => q !== q1);
      if (others.length) {
        queries.push(others[Math.floor(Math.random() * others.length)]);
      }
    }
    const searchBatches = await Promise.allSettled(queries.map((q) => search(q, 'songs', { initialPages: 1 })));
    for (const b of searchBatches) {
      if (b.status === 'fulfilled' && b.value && Array.isArray(b.value.songs)) {
        rawPool.push(...b.value.songs);
      }
    }
    mixed = runMix(excludeIds, excludeTitleKeys);
  }

  // Last-resort relaxation for marathon sessions where every candidate matched full session excludeIds
  if (!mixed.length && rawPool.length) {
    const shortExcludes = new Set(excludeList.slice(-15));
    if (id) shortExcludes.add(id);
    const shortTitles = new Set();
    const stKey = autoplay.normalizeTitleKey(seedTrack.title);
    if (stKey) shortTitles.add(stKey);
    mixed = runMix(shortExcludes, shortTitles);
  }

  return mixed.slice(0, limit);
}

const artistThumbCache = new Map();

async function artistThumb(name, artistId) {
  const normKey = (artistId || name || '').trim().toLowerCase();
  if (!normKey) return null;
  if (artistThumbCache.has(normKey)) return artistThumbCache.get(normKey);

  await ensureInit();

  let thumb = null;
  let resolvedId = artistId || null;

  // 1. Direct fetch if artistId looks like a valid browseId (UC...)
  if (resolvedId && /^UC/.test(resolvedId)) {
    try {
      const a = await artist(resolvedId);
      if (a && a.thumb) thumb = a.thumb;
    } catch {}
  }

  // 2. Search by exact artist name
  if (!thumb && name) {
    try {
      const s = await search(name, 'artists', { initialPages: 1 });
      const first = s.artists && s.artists[0];
      if (first && first.thumb) {
        thumb = first.thumb;
        if (!resolvedId && first.id) resolvedId = first.id;
      }
    } catch {}
  }

  // 3. Fallback: search primary artist name before comma, &, or feat
  if (!thumb && name && /[,&]|feat\.|ft\./i.test(name)) {
    const primary = name.split(/[,&]|feat\.|ft\./i)[0].trim();
    if (primary && primary !== name) {
      try {
        const s = await search(primary, 'artists', { initialPages: 1 });
        const first = s.artists && s.artists[0];
        if (first && first.thumb) {
          thumb = first.thumb;
          if (!resolvedId && first.id) resolvedId = first.id;
        }
      } catch {}
    }
  }

  if (thumb) {
    thumb = upgradeThumbUrl(thumb, true);
    const result = { thumb, id: resolvedId };
    artistThumbCache.set(normKey, result);
    if (name) artistThumbCache.set(name.trim().toLowerCase(), result);
    return result;
  }

  return null;
}

module.exports = { search, searchMore, parseSearchResponse, finalize, suggestions, home, homeMore, homeRich, exploreFeed, browseEndpoint, homeSuggestions, album, artist, playlist, stream, invalidateStream, isStreamUrlExpiringSoon, mergeStreamCandidates, pastCutoffRangeHeader, probePastInitialChunk, probeRangeStatus, lyrics, translate, romanize, radio, trackFromUpNextItem, artistThumb, getYtDlpPath, getYtdlpStrategies, getStreamHeaders };
