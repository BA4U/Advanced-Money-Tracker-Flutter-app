# Android release signing

The release signing material lives in the repo in plain text so that any device
with access to this repository can build a signed release bundle with no extra
setup:

| File | Purpose |
| --- | --- |
| `android/key.properties` | Store password, key password, alias |
| `android/app/upload-keystore.jks` | The upload keystore (actually PKCS12 format) |

`app/build.gradle` reads `key.properties` and signs the release build with the
keystore it points at.

## Build a signed bundle

```bash
cd flutter_app
flutter build appbundle --release
```

Output: `build/app/outputs/bundle/release/app-release.aab` — upload that to
Play Console.

## This repository must stay private

Because the keystore is committed, anyone who can read this repo can sign a
build as this app. Keep the repo private and be careful who you add as a
collaborator. If the repo is ever made public, rotate the upload key (below)
immediately.

## Do not regenerate the keystore

The app is live on Google Play. A new keystore cannot update the existing
listing.

If the keystore is ever lost or compromised, the recovery path is an
**upload key reset** in Play Console (Settings → App integrity → App signing).
Google holds the real app-signing key under Play App Signing, so the live
listing itself is not lost — only the ability to upload, which the reset fixes.
