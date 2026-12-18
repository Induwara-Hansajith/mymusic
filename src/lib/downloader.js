const { spawn } = require('child_process');
const path = require('path');
const fs = require('fs');
const os = require('os');
const crypto = require('crypto');
const { shell, app } = require('electron');

const AUDIO_EXTS = new Set(['.mp3', '.m4a', '.flac', '.wav', '.ogg', '.opus', '.aac', '.webm']);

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

function getFfmpegPath() {
  if (process.platform === 'win32') {
    const candidates = [
      path.join(process.env.LOCALAPPDATA || '', 'zstream', 'ffmpeg', 'ffmpeg.exe'),
      path.join(os.homedir(), 'AppData', 'Local', 'zstream', 'ffmpeg', 'ffmpeg.exe')
    ];
    for (const c of candidates) {
      if (c && fs.existsSync(c)) return c;
    }
    return null;
  }
  const unixCandidates = ['/usr/bin/ffmpeg', '/usr/local/bin/ffmpeg', '/opt/homebrew/bin/ffmpeg'];
  for (const c of unixCandidates) {
    if (fs.existsSync(c)) return c;
  }
  return 'ffmpeg';
}

function getDownloadDir() {
  let baseDir;
  try {
    baseDir = app ? app.getPath('music') : path.join(os.homedir(), 'Music');
  } catch {
    baseDir = path.join(os.homedir(), 'Music');
  }
  const dir = path.join(baseDir, 'My Music');
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}

const downloadsFile = () => {
  let dir;
  try {
    dir = app ? app.getPath('userData') : path.join(os.homedir(), '.mymusic');
  } catch {
    dir = path.join(os.homedir(), '.mymusic');
  }
  fs.mkdirSync(dir, { recursive: true });
  return path.join(dir, 'mymusic-downloads.json');
};

let downloadsCache = null;

function loadDownloads() {
  if (downloadsCache) return downloadsCache;
  try {
    downloadsCache = JSON.parse(fs.readFileSync(downloadsFile(), 'utf8'));
  } catch {
    downloadsCache = [];
  }
  return downloadsCache;
}

function saveDownloads() {
  try {
    const tmp = downloadsFile() + '.tmp';
    fs.writeFileSync(tmp, JSON.stringify(loadDownloads(), null, 2));
    fs.renameSync(tmp, downloadsFile());
  } catch (e) {
    console.error('[downloader] save failed:', e.message);
  }
}

function parseLocalFilename(filename) {
  const base = path.basename(filename, path.extname(filename));
  const parts = base.split(' - ');
  if (parts.length >= 2) {
    return {
      title: parts[0].trim() || base,
      artist: parts.slice(1).join(' - ').trim() || 'Local File',
    };
  }
  return { title: base || 'Local Audio', artist: 'Local File' };
}

function scanOfflineSummary() {
  const dir = getDownloadDir();
  const saved = loadDownloads();
  const byPath = new Map();
  for (const rec of saved) {
    if (rec && rec.path && fs.existsSync(rec.path)) {
      byPath.set(path.resolve(rec.path), rec);
    }
  }

  let files = [];
  try {
    files = fs.readdirSync(dir, { withFileTypes: true });
  } catch {}

  const items = [];
  let totalBytes = 0;
  const seenPaths = new Set();

  for (const entry of files) {
    if (!entry.isFile()) continue;
    const ext = path.extname(entry.name).toLowerCase();
    if (!AUDIO_EXTS.has(ext)) continue;
    const fullPath = path.resolve(path.join(dir, entry.name));
    let sizeBytes = 0;
    let mtimeMs = Date.now();
    try {
      const st = fs.statSync(fullPath);
      sizeBytes = st.size || 0;
      mtimeMs = st.mtimeMs || Date.now();
    } catch {}
    totalBytes += sizeBytes;
    seenPaths.add(fullPath);

    const existing = byPath.get(fullPath);
    if (existing) {
      items.push({ ...existing, path: fullPath, localPath: fullPath, sizeBytes, isOffline: true });
    } else {
      const meta = parseLocalFilename(entry.name);
      const localId = 'local_' + crypto.createHash('sha1').update(fullPath).digest('hex').slice(0, 11);
      items.push({
        id: localId,
        title: meta.title,
        artist: meta.artist,
        album: 'Music/My Music',
        thumb: '',
        duration: 0,
        path: fullPath,
        localPath: fullPath,
        sizeBytes,
        downloadedAt: Math.round(mtimeMs),
        isOffline: true,
        isLocalFile: true,
      });
    }
  }

  for (const [resolvedPath, rec] of byPath.entries()) {
    if (seenPaths.has(resolvedPath)) continue;
    let sizeBytes = 0;
    try { sizeBytes = fs.statSync(resolvedPath).size || 0; } catch {}
    totalBytes += sizeBytes;
    items.push({ ...rec, path: resolvedPath, localPath: resolvedPath, sizeBytes, isOffline: true });
  }

  items.sort((a, b) => (b.downloadedAt || 0) - (a.downloadedAt || 0));
  return { items, totalBytes, dir };
}

async function list() {
  return scanOfflineSummary().items;
}

async function summary() {
  return scanOfflineSummary();
}

function sanitize(name) {
  return String(name || '').replace(/[\\/:*?"<>|]/g, '_').slice(0, 100);
}

function downloadTrack(track) {
  return new Promise((resolve, reject) => {
    if (!track || !track.id) return reject(new Error('Invalid track'));
    if (!/^[A-Za-z0-9_-]{11}$/.test(track.id)) return reject(new Error('Invalid track ID format'));
    const dir = getDownloadDir();
    const safeTitle = sanitize(track.title || 'Unknown');
    const safeArtist = sanitize(track.artist || 'Unknown');
    const outTemplate = path.join(dir, `${safeTitle} - ${safeArtist}.%(ext)s`);

    const ffmpeg = getFfmpegPath();
    const runAttempt = (useIpv4) => new Promise((resAttempt, rejAttempt) => {
      const args = [
        ...(useIpv4 ? ['-4'] : []),
        '--no-warnings',
        '--no-playlist',
        '--extractor-args', 'youtube:player_client=visionos,android_vr'
      ];

      if (ffmpeg) {
        args.push('--ffmpeg-location', ffmpeg, '-x', '--audio-format', 'mp3', '--audio-quality', '0', '--embed-thumbnail', '--add-metadata');
      } else {
        args.push('-f', 'bestaudio[ext=m4a]/bestaudio');
      }

      args.push('-o', outTemplate, `https://www.youtube.com/watch?v=${track.id}`);

      const p = spawn(getYtDlpPath(), args, { windowsHide: true });
      let stderr = '';
      const to = setTimeout(() => {
        try { p.kill(); } catch {}
        rejAttempt(new Error('Download timed out after 90 seconds'));
      }, 90000);

      p.stderr.on('data', d => { stderr += d; });
      p.on('error', err => {
        clearTimeout(to);
        rejAttempt(err);
      });
      p.on('close', code => {
        clearTimeout(to);
        if (code === 0) resAttempt();
        else {
          const errLine = stderr.trim().split(/\r?\n/).pop() || 'Download process exited with error';
          rejAttempt(new Error(errLine.slice(-160)));
        }
      });
    });

    runAttempt(true)
      .catch(() => runAttempt(false))
      .then(() => {
        const ext = ffmpeg ? 'mp3' : 'm4a';
        let actualPath = path.join(dir, `${safeTitle} - ${safeArtist}.${ext}`);
        if (!fs.existsSync(actualPath)) {
          try {
            const files = fs.readdirSync(dir);
            const found = files.find(f => f.startsWith(safeTitle));
            if (found) actualPath = path.join(dir, found);
          } catch {}
        }
        let sizeBytes = 0;
        try { sizeBytes = fs.statSync(actualPath).size || 0; } catch {}
        const record = {
          id: track.id,
          title: track.title,
          artist: track.artist,
          album: track.album || '',
          thumb: track.thumb || '',
          duration: track.duration || 0,
          path: actualPath,
          sizeBytes,
          downloadedAt: Date.now()
        };
        const list = loadDownloads();
        const idx = list.findIndex(d => d.id === track.id);
        if (idx >= 0) list[idx] = record;
        else list.unshift(record);
        saveDownloads();
        resolve(record);
      })
      .catch(reject);
  });
}

function reveal(filePath) {
  const dir = getDownloadDir();
  if (filePath) {
    const resolved = path.resolve(filePath);
    if (resolved.startsWith(dir + path.sep) || resolved === dir) {
      shell.showItemInFolder(resolved);
      return true;
    }
  }
  shell.openPath(dir);
  return true;
}

module.exports = { list, summary, scanOfflineSummary, downloadTrack, reveal, getDownloadDir };
