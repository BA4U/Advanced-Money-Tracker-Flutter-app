/**
 * Proves the 2026-11-12 security tightening of ../firestore.rules:
 * workspace leave/join, AI quota fields, users enumeration, notifications.
 * Every legitimate app flow must still be ALLOWED; every abuse must be denied.
 *
 * Run: npx firebase emulators:exec --only firestore --project demo-amt "node security.test.js"
 */
import { readFileSync } from 'node:fs';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import {
  doc, setDoc, updateDoc, addDoc, getDoc, getDocs, deleteDoc,
  collection, query, where, deleteField,
} from 'firebase/firestore';

const OWNER = 'u_owner', ADMIN = 'u_admin', EDITOR = 'u_editor', NEW = 'u_new', WS = 'ws1';
const member = (uid, role, extra = {}) => ({ userId: uid, email: `${uid}@x.com`, role, status: 'accepted', ...extra });

const env = await initializeTestEnvironment({
  projectId: 'demo-amt',
  firestore: { rules: readFileSync('../firestore.rules', 'utf8'), host: '127.0.0.1', port: 8089 },
});

async function seed() {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'workspaces', WS), {
      name: 'Team', ownerId: OWNER, totalBalance: 100,
      members: { [OWNER]: member(OWNER, 'owner'), [ADMIN]: member(ADMIN, 'admin'), [EDITOR]: member(EDITOR, 'editor') },
    });
    await setDoc(doc(db, 'workspace_invites', 'inv1'), {
      workspaceId: WS, email: 'u_new@x.com', role: 'viewer', status: 'pending', invitedBy: OWNER,
    });
    await setDoc(doc(db, 'workspace_invites', 'invLegacy'), {
      workspaceId: WS, email: 'u_new@x.com', status: 'pending', invitedBy: OWNER,
    });
    await setDoc(doc(db, 'users', EDITOR), {
      uid: EDITOR, email: 'u_editor@x.com', tier: 'free', aiDailyLimit: 5, aiUsageCount: 4, lastAiUsageDate: '2026-11-12',
    });
    await setDoc(doc(db, 'users', NEW), { uid: NEW, email: 'u_new@x.com', tier: 'free', aiDailyLimit: 5 });
  });
}

const as = (uid) => env.authenticatedContext(uid, { email: `${uid}@x.com` }).firestore();
const ws = (uid) => doc(as(uid), 'workspaces', WS);
const failures = [];
let n = 0;

async function check(name, want, op) {
  await seed();
  let got;
  try { await op(); got = 'ALLOWED'; } catch (e) { got = 'denied'; }
  n++;
  console.log(`  ${got === want ? 'ok  ' : 'FAIL'} ${got.padEnd(8)} ${name}`);
  if (got !== want) failures.push(`"${name}" was ${got}, expected ${want}`);
}

// ── Workspace: leave ────────────────────────────────────────────────────────
await check('member leaves (own entry only)', 'ALLOWED',
  () => updateDoc(ws(EDITOR), { [`members.${EDITOR}`]: deleteField() }));
await check('leave + steal ownership', 'denied',
  () => updateDoc(ws(EDITOR), { [`members.${EDITOR}`]: deleteField(), ownerId: EDITOR }));
await check('leave + remove another member', 'denied',
  () => updateDoc(ws(EDITOR), { [`members.${EDITOR}`]: deleteField(), [`members.${ADMIN}`]: deleteField() }));
await check('leave + change balance', 'denied',
  () => updateDoc(ws(EDITOR), { [`members.${EDITOR}`]: deleteField(), totalBalance: 999999 }));
await check('leave + promote another member', 'denied',
  () => updateDoc(ws(EDITOR), { [`members.${EDITOR}`]: deleteField(), [`members.${ADMIN}.role`]: 'viewer' }));

// ── Workspace: join via invite ──────────────────────────────────────────────
const joinEntry = (role, inviteId = 'inv1') => member(NEW, role, { inviteId });
await check('join with the role the invite grants', 'ALLOWED',
  () => setDoc(ws(NEW), { members: { [NEW]: joinEntry('viewer') } }, { merge: true }));
await check('join via legacy invite without role (defaults viewer)', 'ALLOWED',
  () => setDoc(ws(NEW), { members: { [NEW]: joinEntry('viewer', 'invLegacy') } }, { merge: true }));
await check('join with self-chosen admin role', 'denied',
  () => setDoc(ws(NEW), { members: { [NEW]: joinEntry('admin') } }, { merge: true }));
await check('join as owner', 'denied',
  () => setDoc(ws(NEW), { members: { [NEW]: joinEntry('owner') } }, { merge: true }));
await check('join + remove another member', 'denied',
  () => updateDoc(ws(NEW), { [`members.${NEW}`]: joinEntry('viewer'), [`members.${ADMIN}`]: deleteField() }));
await check('join with someone else\'s invite', 'denied',
  () => setDoc(doc(as('u_stranger'), 'workspaces', WS),
    { members: { u_stranger: member('u_stranger', 'viewer', { inviteId: 'inv1' }) } }, { merge: true }));
await check('stranger writes without invite', 'denied',
  () => updateDoc(doc(as('u_stranger'), 'workspaces', WS), { name: 'hacked' }));

// ── Workspace: flows that must keep working ─────────────────────────────────
await check('owner removes a member', 'ALLOWED',
  () => updateDoc(ws(OWNER), { [`members.${EDITOR}`]: deleteField() }));
await check('admin removes a member', 'ALLOWED',
  () => updateDoc(ws(ADMIN), { [`members.${EDITOR}`]: deleteField() }));
await check('admin changes a role', 'ALLOWED',
  () => updateDoc(ws(ADMIN), { [`members.${EDITOR}.role`]: 'viewer' }));
await check('editor updates running balance', 'ALLOWED',
  () => updateDoc(ws(EDITOR), { totalBalance: 150, lastTransactionAt: 1 }));
await check('editor renames workspace', 'denied',
  () => updateDoc(ws(EDITOR), { name: 'x' }));
await check('owner deletes workspace', 'ALLOWED', () => deleteDoc(ws(OWNER)));
await check('admin deletes workspace', 'denied', () => deleteDoc(ws(ADMIN)));

// ── Users: quota + enumeration ──────────────────────────────────────────────
const me = (uid) => doc(as(uid), 'users', uid);
await check('reset own AI usage counter', 'denied', () => updateDoc(me(EDITOR), { aiUsageCount: 0 }));
await check('rewind own AI usage date', 'denied', () => updateDoc(me(EDITOR), { lastAiUsageDate: '2020-01-01' }));
await check('ordinary profile edit', 'ALLOWED', () => updateDoc(me(EDITOR), { currency: 'USD' }));
await check('workspace pointer merge-set (every login)', 'ALLOWED',
  () => setDoc(me(EDITOR), { lastActiveWorkspace: WS }, { merge: true }));
await check('backfill missing aiUsageCount with 0', 'ALLOWED', () => updateDoc(me(NEW), { aiUsageCount: 0 }));
await check('backfill missing aiUsageCount with -500', 'denied', () => updateDoc(me(NEW), { aiUsageCount: -500 }));
await check('read one user doc by id (member avatars)', 'ALLOWED', () => getDoc(doc(as(OWNER), 'users', EDITOR)));
await check('query users by email (enumeration)', 'denied',
  () => getDocs(query(collection(as(OWNER), 'users'), where('email', '==', 'u_editor@x.com'))));
await check('list all users', 'denied', () => getDocs(collection(as(OWNER), 'users')));
await check('delete own user doc (account deletion)', 'ALLOWED', () => deleteDoc(me(EDITOR)));

// ── Notifications ───────────────────────────────────────────────────────────
const notif = (uid) => collection(as(uid), 'notifications');
await check('notification for self (budget alert)', 'ALLOWED',
  () => addDoc(notif(EDITOR), { userId: EDITOR, type: 'budget_alert', title: 't', message: 'm', read: false, createdAt: 1 }));
await check('arbitrary notification for another user', 'denied',
  () => addDoc(notif(EDITOR), { userId: OWNER, type: 'promo', title: 'Free money', message: 'click', read: false, createdAt: 1 }));
await check('fake workspace_invite push for another user', 'denied',
  () => addDoc(notif(EDITOR), { userId: OWNER, type: 'workspace_invite', title: 'x', message: 'm', route: '/x', read: false, createdAt: 1 }));
await check('invite-declined notice to inviter', 'ALLOWED',
  () => addDoc(notif(NEW), { userId: OWNER, type: 'invite_declined', title: 'Invitation Declined', message: 'New declined your invitation to "Team"', read: false, createdAt: 1 }));
await check('invite-declined with extra route field', 'denied',
  () => addDoc(notif(NEW), { userId: OWNER, type: 'invite_declined', title: 'Invitation Declined', message: 'm', route: '/evil', read: false, createdAt: 1 }));

await env.cleanup();
if (failures.length) {
  console.error(`\nFAILED (${failures.length}/${n}):\n` + failures.map((f) => '  ' + f).join('\n'));
  process.exit(1);
}
console.log(`\nAll ${n} expectations met.`);
