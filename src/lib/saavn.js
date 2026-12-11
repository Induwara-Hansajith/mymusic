// JioSaavn fallback audio + HD artwork resolver for desktop playback resilience.
// Includes pure-JS DES-ECB decryption so Node/OpenSSL 3 never throws ERR_OSSL_EVP_UNSUPPORTED.

const SAAVN_BASE = 'https://www.jiosaavn.com/api.php';
const SAAVN_KEY = Buffer.from('38346591', 'utf8');
const HEADERS = {
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
  'Accept': 'application/json',
  'Accept-Language': 'en-US,en;q=0.9',
};

// Standard FIPS 46-3 DES tables
const IP = [58,50,42,34,26,18,10,2,60,52,44,36,28,20,12,4,62,54,46,38,30,22,14,6,64,56,48,40,32,24,16,8,
  57,49,41,33,25,17,9,1,59,51,43,35,27,19,11,3,61,53,45,37,29,21,13,5,63,55,47,39,31,23,15,7];
const FP = [40,8,48,16,56,24,64,32,39,7,47,15,55,23,63,31,38,6,46,14,54,22,62,30,37,5,45,13,53,21,61,29,
  36,4,44,12,52,20,60,28,35,3,43,11,51,19,59,27,34,2,42,10,50,18,58,26,33,1,41,9,49,17,57,25];
const E = [32,1,2,3,4,5,4,5,6,7,8,9,8,9,10,11,12,13,12,13,14,15,16,17,
  16,17,18,19,20,21,20,21,22,23,24,25,24,25,26,27,28,29,28,29,30,31,32,1];
const P = [16,7,20,21,29,12,28,17,1,15,23,26,5,18,31,10,2,8,24,14,32,27,3,9,19,13,30,6,22,11,4,25];
const PC1 = [57,49,41,33,25,17,9,1,58,50,42,34,26,18,10,2,59,51,43,35,27,19,11,3,60,52,44,36,
  63,55,47,39,31,23,15,7,62,54,46,38,30,22,14,6,61,53,45,37,29,21,13,5,28,20,12,4];
const PC2 = [14,17,11,24,1,5,3,28,15,6,21,10,23,19,12,4,26,8,16,7,27,20,13,2,
  41,52,31,37,47,55,30,40,51,45,33,48,44,49,39,56,34,53,46,42,50,36,29,32];
const SHIFTS = [1,1,2,2,2,2,2,2,1,2,2,2,2,2,2,1];
const SBOX = [
  [[14,4,13,1,2,15,11,8,3,10,6,12,5,9,0,7],[0,15,7,4,14,2,13,1,10,6,12,11,9,5,3,8],[4,1,14,8,13,6,2,11,15,12,9,7,3,10,5,0],[15,12,8,2,4,9,1,7,5,11,3,14,10,0,6,13]],
  [[15,1,8,14,6,11,3,4,9,7,2,13,12,0,5,10],[3,13,4,7,15,2,8,14,12,0,1,10,6,9,11,5],[0,14,7,11,10,4,13,1,5,8,12,6,9,3,2,15],[13,8,10,1,3,15,4,2,11,6,7,12,0,5,14,9]],
  [[10,0,9,14,6,3,15,5,1,13,12,7,11,4,2,8],[13,7,0,9,3,4,6,10,2,8,5,14,12,11,15,1],[13,6,4,9,8,15,3,0,11,1,2,12,5,10,14,7],[1,10,13,0,6,9,8,7,4,15,14,3,11,5,2,12]],
  [[7,13,14,3,0,6,9,10,1,2,8,5,11,12,4,15],[13,8,11,5,6,15,0,3,4,7,2,12,1,10,14,9],[10,6,9,0,12,11,7,13,15,1,3,14,5,2,8,4],[3,15,0,6,10,1,13,8,9,4,5,11,12,7,2,14]],
  [[2,12,4,1,7,10,11,6,8,5,3,15,13,0,14,9],[14,11,2,12,4,7,13,1,5,0,15,10,3,9,8,6],[4,2,1,11,10,13,7,8,15,9,12,5,6,3,0,14],[11,8,12,7,1,14,2,13,6,15,0,9,10,4,5,3]],
  [[12,1,10,15,9,2,6,8,0,13,3,4,14,7,5,11],[10,15,4,2,7,12,9,5,6,1,13,14,0,11,3,8],[9,14,15,5,2,8,12,3,7,0,4,10,1,13,11,6],[4,3,2,12,9,5,15,10,11,14,1,7,6,0,8,13]],
  [[4,11,2,14,15,0,8,13,3,12,9,7,5,10,6,1],[13,0,11,7,4,9,1,10,14,3,5,12,2,15,8,6],[1,4,11,13,12,3,7,14,10,15,6,8,0,5,9,2],[6,11,13,8,1,4,10,7,9,5,0,15,14,2,3,12]],
  [[13,2,8,4,6,15,11,1,10,9,3,14,5,0,12,7],[1,15,13,8,10,3,7,4,12,5,6,11,0,14,9,2],[7,11,4,1,9,12,14,2,0,6,10,13,15,3,5,8],[2,1,14,7,4,10,8,13,15,12,9,0,3,5,6,11]],
];

function getBit(buf, pos1) {
  const b = pos1 - 1;
  return (buf[b >> 3] >> (7 - (b & 7))) & 1;
}

function permuteBits(srcBits, table) {
  return table.map(pos => srcBits[pos - 1]);
}

function generateSubkeys(keyBuf) {
  const keyBits = [];
  for (let i = 1; i <= 64; i++) keyBits.push(getBit(keyBuf, i));
  let cd = permuteBits(keyBits, PC1);
  let C = cd.slice(0, 28);
  let D = cd.slice(28, 56);
  const subkeys = [];
  for (let round = 0; round < 16; round++) {
    const sh = SHIFTS[round];
    C = C.slice(sh).concat(C.slice(0, sh));
    D = D.slice(sh).concat(D.slice(0, sh));
    subkeys.push(permuteBits(C.concat(D), PC2));
  }
  return subkeys;
}

const SAAVN_SUBKEYS = generateSubkeys(SAAVN_KEY);

function feistel(rBits, subkey) {
  const exp = permuteBits(rBits, E);
  const out = [];
  for (let box = 0; box < 8; box++) {
    const off = box * 6;
    const b0 = exp[off] ^ subkey[off];
    const b1 = exp[off + 1] ^ subkey[off + 1];
    const b2 = exp[off + 2] ^ subkey[off + 2];
    const b3 = exp[off + 3] ^ subkey[off + 3];
    const b4 = exp[off + 4] ^ subkey[off + 4];
    const b5 = exp[off + 5] ^ subkey[off + 5];
    const row = (b0 << 1) | b5;
    const col = (b1 << 3) | (b2 << 2) | (b3 << 1) | b4;
    const val = SBOX[box][row][col];
    out.push((val >> 3) & 1, (val >> 2) & 1, (val >> 1) & 1, val & 1);
  }
  return permuteBits(out, P);
}

function decryptDesEcb(encryptedBase64) {
  if (!encryptedBase64 || typeof encryptedBase64 !== 'string') return '';
  try {
    const raw = Buffer.from(encryptedBase64.trim(), 'base64');
    if (!raw.length || raw.length % 8 !== 0) return '';
    const out = Buffer.alloc(raw.length);
    for (let offset = 0; offset < raw.length; offset += 8) {
      const blk = raw.subarray(offset, offset + 8);
      const bits = [];
      for (let i = 1; i <= 64; i++) bits.push(getBit(blk, i));
      const ip = permuteBits(bits, IP);
      let L = ip.slice(0, 32);
      let R = ip.slice(32, 64);
      for (let round = 15; round >= 0; round--) {
        const f = feistel(R, SAAVN_SUBKEYS[round]);
        const nextL = R;
        const nextR = L.map((v, i) => v ^ f[i]);
        L = nextL;
        R = nextR;
      }
      const fp = permuteBits(R.concat(L), FP);
      for (let byteIdx = 0; byteIdx < 8; byteIdx++) {
        let b = 0;
        for (let bit = 0; bit < 8; bit++) b = (b << 1) | fp[byteIdx * 8 + bit];
        out[offset + byteIdx] = b;
      }
    }
    const pad = out[out.length - 1];
    if (pad < 1 || pad > 8) return '';
    for (let i = out.length - pad; i < out.length; i++) {
      if (out[i] !== pad) return '';
    }
    return out.subarray(0, out.length - pad).toString('utf8').trim();
  } catch {
    return '';
  }
}

function unescapeHtml(s) {
  return String(s || '')
    .replace(/&quot;/g, '"')
    .replace(/&amp;/g, '&')
    .replace(/&#039;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>');
}

function cleanQuery(s) {
  return unescapeHtml(s)
    .replace(/\([^)]*\)|\[[^\]]*\]/g, ' ')
    .replace(/\b(?:feat\.?|ft\.?|official(?:\s+(?:audio|video|music\s+video|lyric(?:s)?\s+video|visualizer))?)\b.*/gi, '')
    .replace(/\s+/g, ' ')
    .trim();
}

const ARTIST_STOP_WORDS = new Set([
  'the', 'and', 'for', 'with', 'from', 'feat', 'ft', 'you', 'are', 'was',
  'various', 'artists', 'artist', 'official', 'music', 'topic', 'vevo'
]);

function tokens(s, stripStopWords = false) {
  return new Set(
    unescapeHtml(s)
      .toLowerCase()
      .replace(/[^a-z0-9\s]/g, ' ')
      .split(/\s+/)
      .filter(w => w.length >= 2 && (!stripStopWords || !ARTIST_STOP_WORDS.has(w)))
  );
}

const UNWANTED_MOD_RE = /\b(?:nightcore|slowed|reverb|sped\s*up|instrumental|karaoke|bgm|ringtone|8d\s*audio|8d|lofi|lo-fi|unplugged|reprise|emulation|lullaby|originally\s+performed|originally\s+perfomed|guide\s*melody|off\s*vocal|8[-\s]?bit|16[-\s]?bit|piano|violin|flute|saxophone|cello|music\s*box|orchestra|orchestral|techno|hypertechno|hardtekk|mashup|tribute|parody|cover)\b/i;
const UNWANTED_VERSION_RE = /\b(?:piano|violin|guitar|acoustic|instrumental|karaoke|lullaby|melody|8-?bit|16-?bit|emulation|lofi|lo-fi|techno|orchestral|tribute|cover|club|trap|remix|slowed|reverb)\s+version\b/i;
const UNWANTED_ARTIST_RE = /\b(?:karaoke|instrumental|8-?bit|arcade\s+player|piano\s+guys|atlantic\s+(?:notes|lights)|key\s+by\s+key|capybara\s+piano|lullaby|zzang|lofi|nightcore|tribute)\b/i;

function isAccurateMatch(item, targetTitle, targetArtist, opts = {}) {
  const expectedDurationSec = typeof opts === 'number'
    ? opts
    : Number((opts && opts.expectedDurationSec) || 0);
  const more = (item && item.more_info) || {};
  const candTitle = unescapeHtml(item && item.title);
  const candAlbum = unescapeHtml(more.album || '');

  const wantNormTitle = String(targetTitle || '');
  if (!UNWANTED_MOD_RE.test(wantNormTitle) && (UNWANTED_MOD_RE.test(candTitle) || UNWANTED_VERSION_RE.test(candTitle))) {
    return false;
  }
  if (!UNWANTED_MOD_RE.test(wantNormTitle) && /\b(?:instrumental|karaoke|bgm|ringtone|emulation|8-?bit|16-?bit|tribute|cover)\b/i.test(candAlbum)) {
    return false;
  }

  const wantTitle = tokens(cleanQuery(targetTitle));
  const gotTitle = tokens(cleanQuery(candTitle));
  if (!wantTitle.size || !gotTitle.size) return false;
  let overlap = 0;
  for (const w of wantTitle) if (gotTitle.has(w)) overlap++;
  if (overlap === 0) return false;
  const minOverlap = wantTitle.size <= 2
    ? wantTitle.size
    : Math.max(2, Math.ceil(wantTitle.size * 0.75));
  if (overlap < minOverlap) return false;

  // Guard against unrelated short or long title collisions like "Shape" vs "Shape of My Heart"
  if (gotTitle.size > wantTitle.size + 3) return false;

  // Verify performing primary artists/singers (NEVER songwriter credits in more.music!)
  const paList = ((more.artistMap && more.artistMap.primary_artists) || [])
    .map(a => a && a.name)
    .filter(Boolean);
  const singerList = ((more.artistMap && more.artistMap.singers) || [])
    .map(a => a && a.name)
    .filter(Boolean);
  const rawPerformers = paList.length
    ? paList.join(' ')
    : (singerList.length ? singerList.join(' ') : String(item.subtitle || '').split(/\s+-\s+/)[0]);

  if (!UNWANTED_ARTIST_RE.test(targetArtist || '') && UNWANTED_ARTIST_RE.test(rawPerformers)) {
    return false;
  }

  const cleanTargetArtist = String(targetArtist || '').trim();
  if (cleanTargetArtist && !/^unknown(?:\s+artist)?$/i.test(cleanTargetArtist)) {
    const candArtists = tokens(cleanQuery(rawPerformers), true);
    const wantArtists = tokens(cleanQuery(cleanTargetArtist), true);
    if (wantArtists.size) {
      if (!candArtists.size) return false;
      let aMatch = false;
      for (const a of wantArtists) if (candArtists.has(a)) { aMatch = true; break; }
      if (!aMatch) return false;
    }
  }

  if (expectedDurationSec > 20) {
    const candDur = Number(more.duration || (item && item.duration) || 0);
    if (candDur > 20) {
      const tolerance = Math.max(22, expectedDurationSec * 0.25);
      if (Math.abs(candDur - expectedDurationSec) > tolerance) return false;
    }
  }

  return true;
}

function selectBitrateVariants(raw, supports320, quality = 'high') {
  if (!raw || !raw.startsWith('http')) return [];
  const rewrite = (target) => raw.replace(/_(48|96|160|320)\.(mp4|aac|mp3)/i, `_${target}.$2`);
  const cleanQuality = String(quality || 'high').trim().toLowerCase();
  const out = [];
  const pushUnique = (u) => { if (u && !out.includes(u)) out.push(u); };

  if (cleanQuality === 'low') {
    pushUnique(rewrite(96));
    pushUnique(rewrite(48));
    pushUnique(raw);
    return out;
  }
  if (cleanQuality === 'medium') {
    pushUnique(rewrite(160));
    pushUnique(rewrite(96));
    pushUnique(raw);
    if (supports320) pushUnique(rewrite(320));
    return out;
  }

  if (supports320) {
    const u320 = raw.replace(/_(48|96|160)\.(mp4|aac|mp3)/i, '_320.$2');
    if (u320 !== raw) pushUnique(u320);
  }
  pushUnique(raw);
  return out;
}

function candidateUrls(encUrl, supports320, quality = 'high') {
  const raw = decryptDesEcb(encUrl);
  return selectBitrateVariants(raw, supports320, quality);
}

async function resolveStream(title, artist, opts = {}) {
  const ct = cleanQuery(title);
  const ca = cleanQuery(artist);
  if (!ct) return [];
  const q = ca && !/^unknown(?:\s+artist)?$/i.test(ca) ? `${ct} ${ca}` : ct;
  const quality = String(opts.quality || 'high').trim().toLowerCase();
  const ctrl = new AbortController();
  const to = setTimeout(() => ctrl.abort(), 3500);
  try {
    const uri = `${SAAVN_BASE}?__call=search.getResults&_format=json&_marker=0&api_version=4&ctx=web6dot0&q=${encodeURIComponent(q)}&p=1&n=8`;
    const res = await fetch(uri, { headers: HEADERS, signal: ctrl.signal });
    if (!res.ok) return [];
    const data = await res.json();
    const results = (data && Array.isArray(data.results)) ? data.results : [];
    for (const item of results) {
      if (!isAccurateMatch(item, title, artist, opts)) continue;
      const more = item.more_info || {};
      const urls = candidateUrls(
        more.encrypted_media_url,
        more['320kbps'] === 'true' || more['320kbps'] === true,
        quality
      );
      if (urls.length) return urls;
    }
  } catch {} finally {
    clearTimeout(to);
  }
  return [];
}

module.exports = { decryptDesEcb, selectBitrateVariants, candidateUrls, resolveStream, isAccurateMatch, cleanQuery };
