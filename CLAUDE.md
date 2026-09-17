# Advanced Money Tracker — Project Notes for AI Assistants

This file exists because features that were working have been broken more than
once by AI-assisted changes made elsewhere (in this tool or another one)
without the user being told exactly what changed. Read this before touching
any of the files listed below.

**See also `HANDOFF.md`** — the one-page state of the project: what's live on
the Play Store, what's in the next release, how to build and sign it, and what
work is open or deliberately deferred. Read it first for orientation; read this
file before editing anything.

## Ground rule

Before modifying a file/feature listed under "Verified working" below:
1. Explain to the user in plain language what you're about to change and why.
2. Get an explicit yes before editing.
3. After the change, verify it (flutter analyze at minimum; flutter build when
   possible) and say clearly whether it's been deployed/needs a new app build,
   or is only committed to git so far.

Do not silently "clean up," "optimize," or "also fix" anything in these areas
as a side effect of unrelated work. If you notice something questionable here
while working elsewhere, flag it — don't touch it.

## Verified working (as of 2026-07-12) — confirm before modifying

- **Auth**: signup/login (email + Google), terms-checkbox flow —
  `flutter_app/lib/features/auth/screens/signup_screen.dart`,
  `login_screen.dart`
- **Workspaces**: switching workspaces, leaving a workspace, an owner/admin
  removing a member, inviting members (gated correctly by role) —
  `flutter_app/lib/features/workspace/providers/workspace_provider.dart`,
  `flutter_app/lib/features/workspace/widgets/workspace_switcher.dart`,
  `flutter_app/lib/features/workspace_v2/widgets/invite_modal_v2.dart`,
  `firestore.rules` (workspaces match block)
- **Permissions**: `workspacePermissionsProvider` and `RbacHelper` — role
  gating across Goals/Loans/Reports/Transactions/Settings —
  `flutter_app/lib/features/workspace_v2/providers/permissions_provider.dart`,
  `flutter_app/lib/features/workspace_v2/utils/rbac_helper.dart`
- **New-user onboarding race**: a brand-new signup reliably gets full owner
  access with no manual refresh needed —
  `flutter_app/lib/features/workspace/providers/workspace_provider.dart`
  (`_loadWorkspaces` retry logic),
  `flutter_app/lib/features/workspace_v2/providers/permissions_provider.dart`
  (loading-window fallback)
- **AI features**: AI Coach chat (confirmed working on `gemini-2.5-flash`),
  the dashboard's daily AI tip (`getDailyInsight`, uses `gemini-1.5-flash` via
  `parserModel` for its JSON output — do not switch this back to `coachModel`
  or bump it to a 2.5-family model without testing on a real account first,
  this exact combination broke silently before), AI quota refund on failure —
  `flutter_app/lib/core/services/gemini_service.dart`,
  `flutter_app/lib/features/dashboard/widgets/ai_insight_card.dart`
- **Settings**: Profile/Preferences dirty-state Save buttons, unsaved-changes
  guard on leaving Settings, App Lock (PIN, default off) —
  `flutter_app/lib/features/settings/screens/settings_screen.dart`,
  `flutter_app/lib/core/services/app_lock_service.dart`,
  `flutter_app/lib/core/widgets/lock_screen.dart`
- **Transactions**: Add/Edit modal (fixed footer buttons, consistent sizing),
  the search field in the filter row —
  `flutter_app/lib/features/transactions/widgets/transaction_modal.dart`,
  `flutter_app/lib/features/transactions/screens/transactions_screen.dart`
- **Goals**: merged summary card (Target/Saved/Left/Progress in one card) —
  `flutter_app/lib/features/goals/screens/goals_screen.dart`

## Known in-progress — do not "fix" without asking first

- **Razorpay → RevenueCat migration** (Android/iOS payments). In progress as
  of 2026-07-12, currently sitting **uncommitted** in the working directory:
  Firebase packages bumped to major new versions, `razorpay_flutter` replaced
  by `purchases_flutter`/`purchases_ui_flutter`, new
  `flutter_app/lib/core/services/revenuecat_service.dart`, native Android
  changes, `functions/index.js`/`functions/package.json` changes. Reason for
  the migration: Google Play policy requires this for the app's payment
  model. **Blocked on an external Google Play Console payment-profile setup
  step** the user is waiting on — this is not something code can fix. The
  `main.dart` RevenueCat init currently uses a **test** API key
  (`test_dxxAFGPFLJvqPZjojYlhEPFpIjJ`) — do not treat that as a bug to "fix"
  by guessing a real key; ask the user for the production key when this is
  ready to ship.
- The app **does not currently build** (`flutter build web`/mobile) in this
  state — `fl_chart 0.71.0` (pulled in by the dependency bump) requires a
  newer Flutter SDK than what's installed (have 3.24.0). This is a real,
  separate bug from the Play Console blocker and safe to fix (upgrading the
  local Flutter SDK, or pinning `fl_chart` back) — but confirm with the user
  before changing dependency versions, since this migration is mid-flight and
  they may be testing something specific.

## Process rule for future changes

Commit and push a working, verified state after each fix — don't let
unrelated multi-file changes sit uncommitted for an extended period. The
Razorpay→RevenueCat migration above is the cautionary example: ~15 files
changed with no commit, which is exactly how "another AI broke something and
nobody could tell what changed" keeps happening. A committed checkpoint is
the only protection that survives regardless of which tool touches the code
next.
