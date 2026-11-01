# Android signing material (encrypted)

This folder holds the **encrypted** Android release signing material for
`com.advancedmoneytracker.advanced_money_tracker`.

The plaintext keystore and passwords are **never** committed. Only the
AES-256 encrypted blobs live here, so this repository can be cloned on any
machine and the app can still be signed and published.

| File | What it is |
| --- | --- |
| `upload-keystore.jks.enc` | The release upload keystore, AES-256-CBC / PBKDF2-SHA256 / 300,000 iterations |
| `key.properties.enc` | The Gradle signing config (store/key passwords + alias) |
| `restore.ps1` | Restores both files on Windows |
| `restore.sh` | Restores both files on macOS / Linux |

The keystore is a **PKCS12** container (DER, starts `30 82`) that carries a `.jks`
extension. Gradle and `keytool` both read it fine — the extension is only a
label. If you ever re-export it, keep the same filename, because
`key.properties` points at it by name.

## Why encrypted and not plain

The upload keystore is the one artefact that **cannot be regenerated**. Once it
is in git history in plaintext it is there forever, and anyone who ever gets
read access to this repo — a collaborator, a leaked token, a CI runner, or the
repo accidentally being made public — can sign a malicious build that Android
accepts as your app. Git history cannot be un-shared. So the blob is committed,
the key to it is not.

## Restoring on a new machine

You need the passphrase. It is stored in the team password manager — it is
**not** in this repo and must never be committed.

**Windows**

```powershell
pwsh ./android-signing/restore.ps1
```

**macOS / Linux**

```bash
./android-signing/restore.sh
```

Both scripts prompt for the passphrase without echoing it, then write:

- `flutter_app/android/app/upload-keystore.jks`
- `flutter_app/android/key.properties`

Both target paths are already covered by `.gitignore`, so restoring them will
not dirty the working tree.

To overwrite files that already exist:

```powershell
pwsh ./android-signing/restore.ps1 -Force
```

```bash
./android-signing/restore.sh --force
```

### Requirements

- `openssl` — bundled with Git for Windows (`C:\Program Files\Git\usr\bin\openssl.exe`),
  preinstalled on macOS, `apt install openssl` on Debian/Ubuntu.
- PowerShell 7 (`pwsh`) on Windows.

## Re-encrypting (rotating the passphrase)

From the repo root, with the plaintext files in place:

```powershell
$env:KS_PASS = 'the-new-passphrase'
& 'C:\Program Files\Git\usr\bin\openssl.exe' enc -aes-256-cbc -pbkdf2 -iter 300000 -md sha256 -salt `
    -in flutter_app/android/app/upload-keystore.jks -out android-signing/upload-keystore.jks.enc -pass env:KS_PASS
& 'C:\Program Files\Git\usr\bin\openssl.exe' enc -aes-256-cbc -pbkdf2 -iter 300000 -md sha256 -salt `
    -in flutter_app/android/key.properties -out android-signing/key.properties.enc -pass env:KS_PASS
Remove-Item Env:\KS_PASS
```

Then update the password manager entry and commit the new blobs.

## Do not regenerate this keystore

The app is **live on Google Play**. A new keystore cannot update the existing
listing. If the keystore is ever lost, the only recovery path is an upload-key
reset request in Play Console (Play App Signing holds the real app signing key,
so the listing itself survives). Preserve the blob in this folder.

## iOS is different — nothing to share here

iOS has no keystore. To publish from another Mac you do **not** need any file
from this repo. Instead:

1. In App Store Connect → Users and Access, invite the Apple ID that the second
   Mac signs in with, with the **App Manager** or **Admin** role.
2. On that Mac, open `flutter_app/ios/Runner.xcworkspace`, select the `Runner`
   target → Signing & Capabilities, and tick **Automatically manage signing**.
3. Pick the same team. Xcode creates its own certificate and provisioning
   profile for that machine.

Only manual signing needs a shared `.p12` + `.mobileprovision`, and that path is
more fragile because Apple caps how many distribution certificates a team may
hold. Prefer automatic signing.
