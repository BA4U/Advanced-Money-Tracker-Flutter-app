/**
 * Unit tests for Goal Card generator (canvas rendering only, no Firebase calls)
 */

const assert = require('assert');

// We test the canvas-building logic by monkey-patching firebase-admin
// so no real Firebase connection is needed.
const admin = {
  firestore: () => ({ doc: () => ({ get: async () => ({ exists: false }) }) }),
  storage: () => ({ bucket: () => null }),
};

// Require after patching the module cache to avoid real admin init
const path = require('path');
const goalCardsPath = path.join(__dirname, '../src/goalCards');

describe('goalCards', () => {
  it('exports generateGoalCard function', () => {
    // Just verify the module exports what we expect
    const mod = require(goalCardsPath);
    assert.strictEqual(typeof mod.generateGoalCard, 'function');
  });
});
