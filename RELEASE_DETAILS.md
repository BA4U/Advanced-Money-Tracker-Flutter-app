# 🔐 Advanced Money Tracker - App Signing & Release Details

**IMPORTANT:** Keep this document safe! If you lose the keystore file or these passwords, you will NOT be able to update your app on the Google Play Store.

---

## 1. Keystore Details (The "Key" to your App)
These details were used to generate your digital signature.

*   **Keystore File Name:** `upload-keystore.jks`
*   **File Location:** `flutter_app/android/app/upload-keystore.jks`
*   **Key Alias:** `upload`
*   **Store Password:** `REDACTED_KEYSTORE_PASSWORD`
*   **Key Password:** `REDACTED_KEYSTORE_PASSWORD`
*   **Validity:** 10,000 days (approx. 27 years)

---

## 2. Configuration Files
The following file was created to allow Flutter to automatically sign your app during the build process.

*   **Properties File:** `flutter_app/android/key.properties`
*   **Content:**
    ```properties
    storePassword=REDACTED_KEYSTORE_PASSWORD
    keyPassword=REDACTED_KEYSTORE_PASSWORD
    keyAlias=upload
    storeFile=upload-keystore.jks
    ```

---

## 3. Package Information
*   **App Name:** Money Tracker
*   **Package Name (Application ID):** `com.advancedmoneytracker.advanced_money_tracker`
*   **Target Android Version:** API 35 (Android 15)

---

## 4. How to Build for Play Store
Whenever you want to create a new version for the store, run these commands in the terminal:

1.  **Clean the project:**
    `flutter clean`
2.  **Get dependencies:**
    `flutter pub get`
3.  **Generate icons (if changed):**
    `flutter pub run flutter_launcher_icons`
4.  **Create the Build:**
    `flutter build appbundle`

**Your final file will be located at:**
`flutter_app/build/app/outputs/bundle/release/app-release.aab`

---

## ⚠️ CRITICAL WARNINGS
1.  **DO NOT DELETE** the `upload-keystore.jks` file. Back it up to a secure cloud drive (like Google Drive or OneDrive) and a physical USB stick.
2.  **DO NOT CHANGE** the package name now that the signing key is linked.
3.  **INCREMENT VERSION:** Every time you upload to the Play Store, you must increase the version in `pubspec.yaml` (e.g., change `3.0.0+1` to `3.0.0+2`).
