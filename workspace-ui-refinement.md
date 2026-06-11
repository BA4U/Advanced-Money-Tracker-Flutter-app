# Workspace UI & Navigation Improvements

## Goal
Enhance Workspace management UI with icon selection, improved interactivity, and more secure deletion. Update global navigation by replacing the profile icon with Activity History.

## Tasks
- [ ] **[WORKSPACE MODEL]** Add `icon` field to `Workspace` model in `lib/features/workspace/models/workspace.dart` → Verify: File compiles.
- [ ] **[WORKSPACE PROVIDER]** Update `createWorkspace` in `lib/features/workspace/providers/workspace_provider.dart` to accept and store an `icon` string → Verify: Method signature updated.
- [ ] **[SETTINGS SCREEN - UI]** Refactor `_buildWorkspaceCard` in `settings_screen.dart` with inactive styling, tap-to-switch, and long-press-to-delete → Verify: UI looks cleaner, buttons smaller.
- [ ] **[SETTINGS SCREEN - DIALOG]** Update `_showCreateWorkspaceDialog` in `settings_screen.dart` to include an icon picker → Verify: Modal shows icon options.
- [ ] **[APP SCAFFOLD]** Replace `_UserAvatar` with an `Activity History` button in `lib/core/widgets/app_scaffold.dart` → Verify: Icon changed to clock/history.
- [ ] **[VERIFICATION]** Reinstall and run app on physical device → Verify: All UI changes are visible and functional.

## Done When
- Workspaces can be created with custom icons.
- Inactive workspaces appear "paused" and can be switched to by tapping.
- Delete option is hidden behind a long-press.
- Top bar shows Activity History instead of a profile icon.
