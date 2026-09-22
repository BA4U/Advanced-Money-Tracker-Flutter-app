# Firestore rules tests

Runs `firestore.rules` against the Firestore emulator and asserts what a client
may and may not write.

A denied Firestore write is invisible from inside the app — the SDK throws, the
caller usually swallows it, and the user simply ends up with missing data. That
is exactly how the `users/{uid}` create rule rejected every shipped client
between 2026-07-05 and 3.2.6 without anyone noticing: accounts appeared in
Firebase Auth with no user doc and no workspace. So rule changes are proved
here rather than eyeballed.

## Run

```bash
cd firestore-tests
$env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"   # PowerShell
npx firebase emulators:exec --only firestore --project demo-amt "node rules.test.js"
```

The emulator needs Java 21+. This machine has no standalone JDK; Android
Studio's bundled JBR (25.x) is the one to use.

## What it checks

Each case runs twice — once against `firestore.rules.current` (a copy of the
committed rules) and once against the working `../firestore.rules` — so a diff
in behaviour is visible rather than inferred:

| Case | Expected |
| --- | --- |
| create as a shipped client sends it (no `aiUsageCount`) | denied by the old rule, allowed by the new one |
| create with `aiUsageCount: 0` | allowed by both |
| create claiming `tier: 'pro'` | denied |
| create granting `aiDailyLimit: 999` | denied |
| create with a negative `aiUsageCount` | denied |
| raising `tier` after the doc exists | denied |
| raising `aiDailyLimit` after the doc exists | denied |
| ordinary profile edit (`currency`) | allowed |

The script exits non-zero if any expectation fails.

## Refreshing the baseline

`firestore.rules.current` is a snapshot of the committed rules, used as the
"before" side. After the change ships, refresh it so the comparison stays
meaningful:

```bash
git show HEAD:firestore.rules > firestore-tests/firestore.rules.current
```
