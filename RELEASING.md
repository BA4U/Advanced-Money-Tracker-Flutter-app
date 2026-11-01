# Releasing — version rules and checklist

Rules for bumping the version, logging it, and getting a build onto Google Play
from any machine. Follow this every time so the history in
[`CHANGELOG.md`](CHANGELOG.md) stays trustworthy.

## Current state

| | |
| --- | --- |
| Live on Google Play | `3.2.7` (build 16) |
| Next release | `3.3.0+17` |
| Version source of truth | `flutter_app/pubspec.yaml` → `version:` |

> **Before cutting 3.3.0:** `main` and `chore/functions-node24` have diverged.
> `main` has the fresh-start / auto-categorization features; the branch has the
> Node 24 functions migration plus the sign-out and null-safety fixes. Merge the
> branch into `main` (or cherry-pick the fixes) **before** bumping the version,
> then re-check that `flutter analyze` and `flutter build appbundle` still pass.
> Do not resolve this by copying whole files across — `settings_screen.dart` and
> `functions/index.js` differ on both sides.

## The version string

```yaml
# flutter_app/pubspec.yaml
version: 3.3.0+17
#        ^^^^^ ^^
#        |     └── build number → Android versionCode  (Play Store)
#        └──────── version name → Android versionName (what users see)
```

Flutter passes these straight to Gradle. `app/build.gradle` reads them as
`flutter.versionName` / `flutter.versionCode` — never hardcode a version there.

## The one rule that cannot be broken

**The build number must always go up. It can never be reused.**

Play Console permanently rejects an upload whose `versionCode` has already been
accepted. This has already bitten this project once — build 8 was uploaded, then
`3.1.8+9` had to be cut purely to get past the rejection.

- Bump the build number on **every** upload, even if nothing else changed.
- If an upload fails and you rebuild, you do **not** need a new number — only a
  *successful* upload consumes it.
- If you are unsure whether a number was consumed, open Play Console → Release →
  App bundle explorer and check. When in doubt, add 1.

The version name is cosmetic by comparison: Play only enforces the build number.

## Which number to bump

| Change | Example | Bump |
| --- | --- | --- |
| Bug fix, no new behaviour | sign-out timeout fix | `PATCH` → `3.2.8` |
| New user-facing feature | new report chart | `MINOR` → `3.3.0` |
| Data-model change, redesign, breaking migration | auth rewrite | `MAJOR` → `4.0.0` |

Reset the lower numbers when a higher one moves (`3.2.8` → `3.3.0`, not
`3.3.8`). The build number never resets.

### Historical note

Releases before `3.0.0` are inconsistent — `2.6.0` and `2.5.27` were tagged
without a build number, and the build number restarted at `+1` for `3.0.0`.
That is why the old entries look irregular. Do not copy that pattern.

## Release checklist

Do these in order, in a single commit where possible.

1. **Bump the version** in `flutter_app/pubspec.yaml` (`version: X.Y.Z+NN`).
2. **Add a `CHANGELOG.md` entry** at the top, under the version heading:
   version, build number, date, then `Added` / `Changed` / `Fixed` / `Security`
   / `Removed` sections. Describe what a user would notice, not which files
   changed.
3. **Update `HANDOFF.md`** — what is live now, what is next.
4. **Verify it builds and the tests pass:**
   ```bash
   cd flutter_app
   flutter analyze
   flutter test
   ```
   Analyzer *errors* must be zero. Warnings are pre-existing debt.
5. **Build the signed bundle:**
   ```bash
   flutter build appbundle --release
   ```
   The keystore and passwords are already in the repo — see
   [`flutter_app/android/SIGNING.md`](flutter_app/android/SIGNING.md). No setup
   needed.
6. **Commit** with the version in the message, e.g.
   `chore(release): 3.3.0+17 — sign-out hardening, functions cost guard`.
7. **Tag it:**
   ```bash
   git tag -a "v3.3.0+17" -m "3.3.0+17"
   git push origin main --tags
   ```
8. **Upload** `flutter_app/build/app/outputs/bundle/release/app-release.aab` to
   Play Console → Testing → Internal testing first, then promote to production.
9. **After Play accepts it**, change `**Live on Google Play:**` at the top of
   `CHANGELOG.md` to the new version and commit that.

## Rules about the log itself

- **Never edit an entry that has shipped.** If you got something wrong, add a
  correction in the next release's entry. The log is a record, not a draft.
- **One version, one entry.** No "misc fixes" bucket spanning three releases.
- **Date the entry when you cut it**, not when you started the work.
- An entry is added *before* the upload, so the repo always describes the build
  you are about to ship.

## Where the signing key lives

`flutter_app/android/app/upload-keystore.jks` and
`flutter_app/android/key.properties` are committed on purpose, so any device
with repo access can build a signed bundle with zero setup.

This means **the repository must stay private**. If it ever becomes public, do
an upload-key reset in Play Console (Settings → App integrity → App signing).
Google holds the real app-signing key under Play App Signing, so the live
listing survives — only uploading needs the reset.

## Publishing from a machine that is not this one

The keystore is platform-neutral, so a Mac needs no conversion step.

```bash
git pull origin main
cd flutter_app
flutter pub get
flutter build appbundle --release
```

Requirements on that machine: Flutter SDK, Android SDK, and a JDK (bundled with
Android Studio is fine). Then upload the `.aab` to Play Console — you also need
an account on the Play Console with release permission for
`com.advancedmoneytracker.advanced_money_tracker`.
