# Mobile Update Prompt (for the other Mac/device)

Copy/paste this whole block to the agent on your other device. That device must have this GitHub repo cloned (it does NOT need this Windows disk).

---

Repo: `BA4U/Advanced-Money-Tracker-Flutter-app`
Branch: `chore/functions-node24`

Do this first:
1. `git pull origin chore/functions-node24`
2. Read `HANDOFF.md` and `CLAUDE.md` (follow ground rules: do not touch verified-working areas silently; explain before editing sensitive areas).

## What is already done + deployed (server-side)
- Security hardening commit `42cbabd` ("security: move the Gemini key server-side and stop tracking signing material") is on this branch.
- DEPLOYED to Firebase project `advanced-money-tracker` (us-central1):
  - Functions: `aiGenerate` (new), `aiGenerateStream` (new), `getFinancialAdvice` (updated), `parseTransaction` (updated), `scanReceipt` (updated).
  - Firestore rules deployed: `system_config/ai_keys` is NOT readable by clients (other system_config docs remain readable).
  - Web app (Vite frontend) deployed to https://advanced-money-tracker.web.app and confirmed to use `aiGenerate` (no key in browser / no `system_config/ai_keys` read).
- Gemini API key is stored ONLY as Firebase Secret Manager secret `GEMINI_API_KEY` (server-side). The old leaked Gemini key was revoked.
- Model note (intentional): parser/insight now use `gemini-2.5-flash-lite` because `gemini-1.5-flash` is retired/404; coach/chat stays `gemini-2.5-flash`. This was verified with a real API call + function deploy; keep fallbacks intact.

## Why a mobile app update is required
- Old installed mobile builds (already on users' phones) used the old key / old Firestore `system_config/ai_keys` path. The old key was revoked and `ai_keys` is now blocked by rules, so **AI features on those old builds will fail until users update the app**.
- Non-AI features are unaffected.
- The new mobile build from this branch calls the new server functions and will work.

## Your job (mobile release)
1. Confirm you are on latest `chore/functions-node24` containing `42cbabd`.
2. Confirm app version/build number before release (pubspec currently `3.3.0+17`; HANDOFF notes 3.2.7+16 as next — verify against Play Console and bump versionCode/name as needed so it uploads cleanly).
3. Build a signed Android release AAB (`flutter build appbundle --release`).

## Signing (IMPORTANT)
- `flutter_app/android/key.properties` and the upload keystore `.jks` are intentionally NOT in git (gitignored) and must NEVER be committed.
- The upload keystore was previously exposed in git history (history purge pending). Because Play App Signing is enabled, the real app signing key is held by Google; but the **upload key must be rotated**.
- Before uploading the new AAB, check Play Console: App integrity > App signing > "Request upload key reset" (upload new certificate). Coordinate which upload keystore is the active one. Do not put keystore/password in git/chat.
- On this Mac, use the local upload keystore + `key.properties` stored privately (copy by secure channel, not git).

## Verify before upload
- On a real device/signed build: sign in, open AI Coach and confirm a chat reply streams/returns; confirm daily AI insight loads; confirm transaction parse/receipt scan works.
- Confirm non-AI flows still work (no regressions).

## Do NOT do
- Do not commit keystore, key.properties, .env secrets, or any API key.
- Do not touch RevenueCat-migration-in-progress code.
- Do not touch verified-working areas listed in CLAUDE.md without asking.
- Do not make the repo public until git history purge is completed.

## After upload
- Report build versionCode/name uploaded and real-device AI smoke test result.
