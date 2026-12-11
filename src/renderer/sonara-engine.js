/**
 * Backward-compatibility shim for tests/integrations importing sonara-engine.js.
 * Primary implementation lives in cosmic-engine.js (My Music Cosmic Engine).
 */
(function (root) {
  'use strict';
  if (typeof module === 'object' && module.exports) {
    module.exports = require('./cosmic-engine.js');
  } else if (root && root.CosmicEngine && !root.SonaraEngine) {
    root.SonaraEngine = root.CosmicEngine;
  }
})(typeof self !== 'undefined' ? self : this);
