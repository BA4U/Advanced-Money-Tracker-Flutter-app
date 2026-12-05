#!/usr/bin/env python3
"""
Play Store Automated Uploader for Advanced Money Tracker
Directly interacts with the Google Play Developer API (Android Publisher v3).
Eliminates web console drag-and-drop and avoids Ruby dependency issues.

Usage:
    python scripts/publish_play_store.py --track internal
    python scripts/publish_play_store.py --track production --rollout 0.2
"""

import argparse
import os
import sys

def check_requirements():
    try:
        from googleapiclient.discovery import build
        from google.oauth2 import service_account
    except ImportError:
        print("[!] Missing required Python libraries. Install them via:")
        print("    pip install google-api-python-client google-auth")
        sys.exit(1)

def upload_bundle(json_key_path, package_name, aab_path, track, user_fraction=None):
    from googleapiclient.discovery import build
    from google.oauth2 import service_account
    from googleapiclient.http import MediaFileUpload

    if not os.path.exists(json_key_path):
        print(f"[ERROR] Service Account key not found at: {json_key_path}")
        print("Please place your Google Play API Service Account JSON at this location.")
        sys.exit(1)

    if not os.path.exists(aab_path):
        print(f"[ERROR] AAB file not found at: {aab_path}")
        print("Please run 'flutter build appbundle --release' first.")
        sys.exit(1)

    print(f"[*] Authenticating with service account: {json_key_path}")
    credentials = service_account.Credentials.from_service_account_file(
        json_key_path,
        scopes=['https://www.googleapis.com/auth/androidpublisher']
    )
    service = build('androidpublisher', 'v3', credentials=credentials)

    print(f"[*] Creating new edit transaction for {package_name}...")
    edits = service.edits()
    edit_request = edits.insert(body={}, packageName=package_name)
    result = edit_request.execute()
    edit_id = result['id']
    print(f"[*] Edit ID created: {edit_id}")

    try:
        print(f"[*] Uploading App Bundle: {aab_path} (this may take 1-3 minutes)...")
        media = MediaFileUpload(aab_path, mimetype='application/octet-stream', resumable=True)
        bundle_upload_request = edits.bundles().upload(
            packageName=package_name,
            editId=edit_id,
            media_body=media
        )
        bundle_result = bundle_upload_request.execute()
        version_code = bundle_result['versionCode']
        print(f"[✓] Bundle uploaded successfully! VersionCode: {version_code}")

        # Configure track release
        release_body = {
            'versionCodes': [version_code],
            'status': 'completed'
        }

        if user_fraction and track == 'production' and float(user_fraction) < 1.0:
            release_body['status'] = 'inProgress'
            release_body['userFraction'] = float(user_fraction)

        # Attach changelog if available
        changelog_path = "flutter_app/android/fastlane/metadata/android/en-US/changelogs/default.txt"
        if os.path.exists(changelog_path):
            with open(changelog_path, 'r', encoding='utf-8') as f:
                changelog_text = f.read().strip()
            release_body['releaseNotes'] = [{
                'language': 'en-US',
                'text': changelog_text
            }]

        print(f"[*] Assigning bundle to track: '{track}'...")
        edits.tracks().update(
            packageName=package_name,
            editId=edit_id,
            track=track,
            body={'releases': [release_body]}
        ).execute()

        print("[*] Committing edit to Google Play Console...")
        commit_request = edits.commit(packageName=package_name, editId=edit_id)
        commit_request.execute()
        print(f"[🎉] SUCCESS! Version {version_code} is now submitted to Google Play ({track} track).")

    except Exception as e:
        print(f"[ERROR] Failed during upload/commit: {e}")
        try:
            edits.delete(packageName=package_name, editId=edit_id).execute()
            print("[*] Cleaned up uncommitted edit transaction.")
        except Exception:
            pass
        sys.exit(1)

def main():
    parser = argparse.ArgumentParser(description="Upload AAB to Google Play Console")
    parser.add_argument("--key", default="flutter_app/android/fastlane/api.json", help="Path to Service Account JSON key")
    parser.add_argument("--pkg", default="com.advancedmoneytracker.advanced_money_tracker", help="Android package name")
    parser.add_argument("--aab", default="flutter_app/build/app/outputs/bundle/release/app-release.aab", help="Path to app-release.aab")
    parser.add_argument("--track", default="internal", choices=["internal", "alpha", "beta", "production"], help="Release track")
    parser.add_argument("--rollout", default=None, help="Staged rollout fraction (e.g. 0.2 for 20%)")

    args = parser.parse_args()
    check_requirements()
    upload_bundle(args.key, args.pkg, args.aab, args.track, args.rollout)

if __name__ == "__main__":
    main()
