/**
 * Proves the users/{uid} create rule against the Firestore emulator, for both
 * the rules file as it stands and the proposed replacement.
 *
 * The point of this file: a client whose user-doc create is denied ends up in
 * Firebase Auth with no user doc and no workspace, and the app has no way to
 * tell you. That is what happened between 2026-07-05 and 3.2.6. So the rule
 * gets tested, not eyeballed.
 *
 * Run: npm test   (from this directory)
 */
import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc } from 'firebase/firestore';

const UID = 'user_alice';

// Exactly what every shipped client up to and including 3.2.6 wrote.
const shippedClientDoc = {
  uid: UID,
  email: 'alice@example.com',
  displayName: 'Alice',
  tier: 'free',
  aiDailyLimit: 5,
  currency: 'INR',
};

// What the fixed client (3.2.7+) writes.
const fixedClientDoc = { ...shippedClientDoc, aiUsageCount: 0 };

// What the live web build (frontend/, last deployed 2026-07-03) writes: no
// tier, no quota fields at all.
const liveWebDoc = {
  uid: UID,
  email: 'alice@example.com',
  displayName: 'Alice',
  currency: 'INR',
  language: 'en',
  createdAt: 1,
};

const cases = [
  ['live web build (no tier at all)', (db) => setDoc(doc(db, 'users', UID), liveWebDoc)],
  ['shipped client (no aiUsageCount)', (db) => setDoc(doc(db, 'users', UID), shippedClientDoc)],
  ['fixed client (aiUsageCount: 0)', (db) => setDoc(doc(db, 'users', UID), fixedClientDoc)],
  ['tier escalation on create', (db) => setDoc(doc(db, 'users', UID), { ...fixedClientDoc, tier: 'pro' })],
  ['quota grant on create', (db) => setDoc(doc(db, 'users', UID), { ...fixedClientDoc, aiUsageCount: 0, aiDailyLimit: 999 })],
  ['pre-used quota on create', (db) => setDoc(doc(db, 'users', UID), { ...fixedClientDoc, aiUsageCount: -5 })],
];

async function run(label, rulesPath) {
  const env = await initializeTestEnvironment({
    projectId: 'demo-amt',
    firestore: { rules: readFileSync(rulesPath, 'utf8'), host: '127.0.0.1', port: 8089 },
  });

  const results = {};
  for (const [name, op] of cases) {
    await env.clearFirestore();
    const db = env.authenticatedContext(UID).firestore();
    try {
      await op(db);
      results[name] = 'ALLOWED';
    } catch {
      results[name] = 'denied';
    }
  }

  // Escalation after the doc exists must stay denied under both rule sets.
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', UID), fixedClientDoc);
  });
  const db = env.authenticatedContext(UID).firestore();
  await assertFails(updateDoc(doc(db, 'users', UID), { tier: 'pro' }));
  await assertFails(updateDoc(doc(db, 'users', UID), { aiUsageCount: 0, aiDailyLimit: 999 }));
  await assertSucceeds(updateDoc(doc(db, 'users', UID), { currency: 'USD' }));
  results['tier escalation after create'] = 'denied';
  results['quota grant after create'] = 'denied';
  results['ordinary profile edit'] = 'ALLOWED';

  await env.cleanup();
  console.log(`\n--- ${label} (${rulesPath}) ---`);
  for (const [name, verdict] of Object.entries(results)) {
    console.log(`  ${verdict.padEnd(8)} ${name}`);
  }
  return results;
}

const current = await run('CURRENT (deployed) RULES', './firestore.rules.current');
const proposed = await run('PROPOSED RULES', '../firestore.rules');

const failures = [];
const expect = (set, name, want, which) => {
  if (set[name] !== want) failures.push(`${which}: "${name}" was ${set[name]}, expected ${want}`);
};

// The bug: today's rules reject the shape every shipped client sends.
expect(current, 'shipped client (no aiUsageCount)', 'denied', 'current');
// The fix: that shape is accepted, without opening anything else.
expect(proposed, 'shipped client (no aiUsageCount)', 'ALLOWED', 'proposed');
expect(proposed, 'fixed client (aiUsageCount: 0)', 'ALLOWED', 'proposed');
expect(proposed, 'tier escalation on create', 'denied', 'proposed');
expect(proposed, 'quota grant on create', 'denied', 'proposed');
expect(proposed, 'pre-used quota on create', 'denied', 'proposed');
expect(proposed, 'ordinary profile edit', 'ALLOWED', 'proposed');

if (failures.length) {
  console.error('\nFAILED:\n' + failures.map((f) => '  ' + f).join('\n'));
  process.exit(1);
}
console.log('\nAll expectations met.');
