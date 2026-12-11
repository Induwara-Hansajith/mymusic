import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '..');

describe('Desktop startup loading splash screen', () => {
  const html = fs.readFileSync(path.join(rootDir, 'src', 'renderer', 'index.html'), 'utf8');
  const appJs = fs.readFileSync(path.join(rootDir, 'src', 'renderer', 'app.js'), 'utf8');

  it('paints #splash inline before renderer script loads with Hidara-inspired self-draw and sonar pings', () => {
    const splashIdx = html.indexOf('<div id="splash"');
    const scriptIdx = html.indexOf('<script src="app.js">');
    assert.ok(splashIdx > 0 && splashIdx < scriptIdx, '#splash markup must appear before app.js script');
    assert.match(html, /#splash\.done\s*\{/);
    assert.match(html, /@keyframes s-pop/);
    assert.match(html, /@keyframes s-draw/);
    assert.match(html, /@keyframes s-ping/);
    assert.match(html, /@keyframes s-letter/);
    assert.match(html, /prefers-reduced-motion:\s*reduce/);
    assert.ok(html.includes('pathLength="1"'), 'SVG paths should normalize dash lengths via pathLength="1"');
  });

  it('dismisses #splash cleanly from boot() including error recovery', () => {
    assert.match(appJs, /function dismissBootSplash\(/);
    assert.match(appJs, /1250 - minElapsed/);
    assert.match(appJs, /splash\.classList\.add\('done'\)/);
    assert.match(appJs, /splash\.remove\(\)/);
    assert.match(appJs, /catch \(err\)[\s\S]{0,160}dismissBootSplash\(\)/);
  });
});
