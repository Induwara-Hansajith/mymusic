import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { splitSemverParts, isNewerVersion, pickLinuxReleaseFromList } = require('../src/lib/semver.js');

test('isNewerVersion compares stable and beta pre-release SemVer tags accurately', () => {
  assert.equal(isNewerVersion('1.4.0-beta.1', '1.3.4'), true);
  assert.equal(isNewerVersion('1.4.0-beta.2', '1.4.0-beta.1'), true);
  assert.equal(isNewerVersion('1.4.0-beta.10', '1.4.0-beta.2'), true);
  assert.equal(isNewerVersion('1.4.0', '1.4.0-beta.2'), true);

  assert.equal(isNewerVersion('1.4.0-beta.1', '1.4.0'), false);
  assert.equal(isNewerVersion('1.4.0-beta.1', '1.4.0-beta.1'), false);
  assert.equal(isNewerVersion('1.4.0-beta.1', '1.4.0-beta.2'), false);
  assert.equal(isNewerVersion('1.3.4', '1.4.0-beta.1'), false);

  assert.deepEqual(splitSemverParts('v1.4.0-beta.1+140'), {
    core: [1, 4, 0],
    pre: ['beta', 1],
  });
});

test('pickLinuxReleaseFromList isolates beta pre-releases to beta users', () => {
  const releases = [
    {
      tag_name: 'v1.4.0-beta.1',
      draft: false,
      prerelease: true,
      assets: [
        {
          name: 'My.Music.1.4.0-beta.1.tar.gz',
          browser_download_url: 'https://example.invalid/My.Music.1.4.0-beta.1.tar.gz',
        },
      ],
    },
    {
      tag_name: 'v1.3.4',
      draft: false,
      prerelease: false,
      assets: [
        {
          name: 'My.Music.1.3.4.tar.gz',
          browser_download_url: 'https://example.invalid/My.Music.1.3.4.tar.gz',
        },
      ],
    },
  ];

  const stablePick = pickLinuxReleaseFromList(releases, '1.3.4');
  assert.equal(stablePick?.version, '1.3.4');

  const betaPick = pickLinuxReleaseFromList(releases, '1.4.0-beta.1');
  assert.equal(betaPick?.version, '1.4.0-beta.1');
});
