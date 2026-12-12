'use strict';

function splitSemverParts(ver) {
  const clean = String(ver || '').trim().replace(/^[^\d]*/, '').split('+')[0];
  const dashIdx = clean.indexOf('-');
  const coreStr = dashIdx >= 0 ? clean.slice(0, dashIdx) : clean;
  const preStr = dashIdx >= 0 ? clean.slice(dashIdx + 1) : '';
  const core = coreStr.split('.').map(n => parseInt(n, 10) || 0);
  const pre = preStr
    ? preStr.split('.').map(part => (/^\d+$/.test(part) ? parseInt(part, 10) : part))
    : [];
  return { core, pre };
}

function isNewerVersion(remote, local) {
  const r = splitSemverParts(remote);
  const l = splitSemverParts(local);
  for (let i = 0; i < Math.max(r.core.length, l.core.length); i++) {
    const rv = r.core[i] || 0;
    const lv = l.core[i] || 0;
    if (rv > lv) return true;
    if (rv < lv) return false;
  }
  if (r.pre.length === 0 && l.pre.length > 0) return true;
  if (r.pre.length > 0 && l.pre.length === 0) return false;
  for (let i = 0; i < Math.max(r.pre.length, l.pre.length); i++) {
    if (i >= r.pre.length) return false;
    if (i >= l.pre.length) return true;
    const ra = r.pre[i];
    const la = l.pre[i];
    if (typeof ra === 'number' && typeof la === 'number') {
      if (ra > la) return true;
      if (ra < la) return false;
    } else if (typeof ra === 'number') {
      return false;
    } else if (typeof la === 'number') {
      return true;
    } else {
      const cmp = String(ra).localeCompare(String(la));
      if (cmp > 0) return true;
      if (cmp < 0) return false;
    }
  }
  return false;
}

function pickLinuxReleaseFromList(releases, currentVersion) {
  const allowPrerelease = /-/.test(String(currentVersion || ''));
  for (const r of (Array.isArray(releases) ? releases : [])) {
    if (!r || r.draft) continue;
    if (r.prerelease && !allowPrerelease) continue;
    const tarAsset = (r.assets || []).find(a => /My\.Music\..*\.tar\.gz$/i.test(a.name));
    if (tarAsset) {
      const match = tarAsset.name.match(/My\.Music\.([0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.]+)?)\.tar\.gz/i);
      const version = match ? match[1] : (r.tag_name || '').replace(/^[^\d]*/, '');
      return { version, downloadUrl: tarAsset.browser_download_url };
    }
  }
  return null;
}

module.exports = { splitSemverParts, isNewerVersion, pickLinuxReleaseFromList };
