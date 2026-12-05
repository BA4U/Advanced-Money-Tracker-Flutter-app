# Release & Deployment Automation Playbook

> **Standard Operating Procedure (SOP)**  
> Eliminates manual Google Play Console uploads, build number rejections, and browser friction.

---

## 1. Architecture Overview

```
                                      ┌─────────────────────────────────────┐
                                      │           GitHub Actions            │
                                      │   (.github/workflows/deploy.yml)    │
                                      └──────────────────┬──────────────────┘
                                                         │
                                   ┌─────────────────────┴─────────────────────┐
                                   ▼                                           ▼
                       ┌───────────────────────┐                   ┌───────────────────────┐
                       │   Automatic (Git Tag) │                   │     Manual Dispatch   │
                       │   e.g. v3.3.0+17      │                   │     (Actions Tab)     │
                       └───────────┬───────────┘                   └───────────┬───────────┘
                                   │                                           │
                                   └─────────────────────┬─────────────────────┘
                                                         ▼
                                       ┌───────────────────────────────────┐
                                       │   Build Signed .aab with Gradle   │
                                       │   (Uses committed keystore)       │
                                       └─────────────────┬─────────────────┘
                                                         ▼
                                       ┌───────────────────────────────────┐
                                       │    Google Play Developer API      │
                                       │    (Uploads .aab + Changelogs)    │
                                       └─────────────────┬─────────────────┘
                                                         ▼
                                       ┌───────────────────────────────────┐
                                       │  Tracks: Internal / Production    │
                                       └───────────────────────────────────┘
```

---

## 2. Option A: GitHub Actions (Recommended Cloud Workflow)

### Triggering a Release
1. Update version in `flutter_app/pubspec.yaml` (e.g. `version: 3.3.0+17`).
2. Add your changelog to `flutter_app/android/fastlane/metadata/android/en-US/changelogs/default.txt`.
3. Commit and tag:
   ```bash
   git add .
   git commit -m "chore(release): 3.3.0+17"
   git tag v3.3.0+17
   git push origin main --tags
   ```
4. **Done!** GitHub Actions builds, tests, signs, and deploys the `.aab` directly to Google Play.

### One-Time Setup in GitHub:
* Go to your GitHub repository → **Settings** → **Secrets and variables** → **Actions** → **New repository secret**.
* **Name:** `PLAY_STORE_JSON_KEY`
* **Secret:** Contents of your Google Play API Service Account JSON key (`api.json`).

---

## 3. Option B: Local Python Uploader (Zero Ruby Required)

If you ever want to upload from your local machine terminal without opening a browser:

```bash
# 1. Build the release bundle
cd flutter_app
flutter build appbundle --release

# 2. Deploy to Google Play Internal Testing
python ../scripts/publish_play_store.py --track internal

# 3. Deploy to Production with 20% staged rollout
python ../scripts/publish_play_store.py --track production --rollout 0.2
```

---

## 4. Option C: Fastlane CLI

If Fastlane is installed on your machine (`brew install fastlane`):

```bash
cd flutter_app/android

# Deploy to internal testing
bundle exec fastlane android internal

# Deploy to production
bundle exec fastlane android production

# Sync only metadata and screenshots without building
bundle exec fastlane android metadata
```

---

## 5. Google Play Rules & Safeguards

1. **Version Code Must Always Increase:**  
   Google Play will permanently reject any build whose `versionCode` (the number after the `+` in `pubspec.yaml`) has been uploaded before.
2. **Managed Publishing Protocol:**  
   * If Managed Publishing is **ON**, releases that pass Google review wait in the queue until you click **"Publish changes"**.
   * If you want releases to reach users immediately upon approval, toggle Managed Publishing to **OFF** in **Publishing overview**.
