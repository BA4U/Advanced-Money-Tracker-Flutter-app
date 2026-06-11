# Web Optimization & Vercel Readiness Plan

## Goal
Optimize the Flutter Web UI for larger screens with professional layouts while maintaining mobile integrity, and ensure the project is ready for Vercel deployment.

## Tasks
- [x] **Vercel Build Prep:** Create `vercel.json` and a setup guide for building the web app efficiently. → Verify: `vercel.json` exists in root.
- [x] **Navigation Refinement:** Update `AppScaffold` to have a more professional side-rail on large screens and better top-bar spacing. → Verify: Navigation looks centered and spacious on desktop.
- [x] **Responsive Dashboard:** Modify `DashboardScreen` to use a 2 or 3-column grid for summary cards on wide screens instead of a long vertical list. → Verify: Dashboard utilizes horizontal space on 1080p+ monitors.
- [x] **Content Constraints:** Wrap main content areas (Transactions, Settings, Goals) in a `Center` with a `ConstrainedBox` (max-width 1200px) to prevent "stretched" UI. → Verify: UI doesn't look weird on ultra-wide monitors.
- [x] **Transaction Grid:** Update the transaction list to show more details or use a table-like view on web. → Verify: Transaction screen feels like a desktop app.

## Done When
- [ ] Web app UI utilizes horizontal space effectively on desktop.
- [ ] Google Sign-in works on the Vercel domain (after user adds to Firebase).
- [ ] No changes affect Android/iOS layouts (verified by code guards).
