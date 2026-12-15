# Android release signing

**Signing material is never committed to this repository.**

It used to be — deliberately, so any machine with repo access could build a
signed release AAB with no setup. That put a real credential in git history:
anyone who could read the repo could sign a build as this app. That policy is
reversed. `android/key.properties`, `*.jks` and `*.keystore` are all in
`.gitignore` (see the "Release signing material must NEVER be committed" block).

The app is live on Google Play under **Play App Signing**, so Google holds the
real app-signing key. The keystore on your machine is only the **upload key** —
it authenticates *uploads*, it does not sign the APK users receive. Losing or
rotating it does not affect the published listing.

## What `app/build.gradle` expects

| File | Purpose |
| --- | --- |
| `android/key.properties` | store password, key password, alias |
| the file it points at via `storeFile` | the upload keystore (PKCS12) |

`app/build.gradle` reads `key.properties`; if it is absent the release build
falls back to the debug signing config rather than failing the build.

## First-time setup on a new machine

1. Obtain the upload keystore from whoever holds it (never from git).
2. Put it at `flutter_app/android/app/upload-keystore.jks` (or any path) — it is
   git-ignored either way.
3. Create `flutter_app/android/key.properties`:

   ```properties
   storePassword=<store password>
   keyPassword=<key password>
   keyAlias=upload
   storeFile=upload-keystore.jks
   ```

4. Build:

   ```bash
   cd flutter_app
   flutter build appbundle --release
   ```

   Output: `build/app/outputs/bundle/release/app-release.aab`.

## Rotating the upload key

Do this if the keystore or its passwords were ever exposed (e.g. the repo was
briefly public, or the file was committed at any point).

1. **Generate a new upload key** (deprecated-but-working `keytool`):

   ```bash
   keytool -genkeypair -v \
     -keystore upload-keystore.jks \
     -alias upload \
     -keyalg RSA -keysize 2048 -validity 10000 \
     -storetype PKCS12
   ```

2. **Request the upload key reset in Play Console** →
   *Test and release* → *App integrity* → *App signing* →
   *Request upload key reset*. Google reviews this (usually under 2 days).

3. **After Google approves**, rebuild with the new keystore and upload. Uploads
   signed with the old key are rejected from that point.

Notes:
- Do **not** upload a build signed with the old key once the reset is pending.
- The `applicationId` (`com.advancedmoneytracker.advanced_money_tracker`) must
  not change — a different applicationId is a different listing.
- Keep the new keystore and passwords out of git. A backup in a password
  manager is fine; a backup in this repo is not.

## Never again

- If a build tool asks you to commit the keystore so "CI just works", use a CI
  secret instead.
- If `.gitignore` ever contains a `!` line re-including a `.jks`,
  `key.properties` or `*.keystore`, that is a regression — remove it.
