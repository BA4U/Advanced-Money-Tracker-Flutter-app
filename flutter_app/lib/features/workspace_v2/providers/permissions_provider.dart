import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../workspace/models/workspace.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../../core/services/auth_service.dart';
import '../../premium/providers/premium_provider.dart';
import '../models/permissions.dart';

/// The role string of the current user in the active workspace.
/// Returns null if no user is signed in or no workspace is active.
final currentUserRoleProvider = Provider<String?>((ref) {
  final workspace = ref.watch(currentWorkspaceProvider);
  final user = ref.watch(currentUserProvider);
  if (workspace == null || user == null) return null;
  final member = workspace.members[user.uid];
  return member?.role;
});

/// The derived [WorkspacePermissionsV2] for the current user based on their
/// role in the active workspace.
///
/// Returns [RolePresets.viewer] when no workspace/user is available so that
/// consuming widgets always have a safe fallback.
final workspacePermissionsProvider = Provider<WorkspacePermissionsV2>((ref) {
  final workspace = ref.watch(currentWorkspaceProvider);
  final user = ref.watch(currentUserProvider);
  if (user == null) return RolePresets.viewer;

  if (workspace == null) {
    // No active workspace resolved YET — most commonly right after signup,
    // while the personal workspace is still being created/fetched. Falling
    // back to viewer here locked brand-new users out of every action until
    // something (e.g. Settings' refresh) forced a reload. A signed-in user
    // is always the owner of their own (about-to-exist) personal workspace,
    // so assume that while genuinely still loading rather than the most
    // restrictive role. Once loading finishes and there's still no
    // workspace, fall back to viewer as before.
    if (ref.watch(workspaceProvider).loading) return RolePresets.owner;
    return RolePresets.viewer;
  }

  // MASTER KEY: If the user is the owner, grant Owner permissions immediately.
  // This prevents lockouts if the members map is inconsistent.
  if (workspace.ownerId == user.uid) return RolePresets.owner;

  final member = workspace.members[user.uid];
  if (member == null) return RolePresets.viewer;

  final base = RolePresets.forRole(member.role);

  // If the member has stored custom permissions, overlay them on the preset.
  if (member.permissions != null) {
    final v2 = _tryParseAsV2(member.permissions);
    if (v2 != null) return base.merge(v2);
    return base.merge(_migrateV1Permissions(member.permissions!));
  }

  return base;
});

/// The [WorkspaceLimits] for the current user's subscription plan.
final workspaceLimitsProvider = Provider<WorkspaceLimits>((ref) {
  final tier = ref.watch(userSubscriptionProvider);
  return WorkspaceLimits.fromPlan(tier?.id ?? 'free');
});

/// Number of members in the currently active workspace.
final currentWorkspaceMemberCountProvider = Provider<int>((ref) {
  final workspace = ref.watch(currentWorkspaceProvider);
  if (workspace == null) return 0;
  return workspace.members.length;
});

/// Whether the current user can invite more members (checks plan limits).
/// Owners and admins always have invite rights regardless of stored custom permissions —
/// stored permissions may be stale (e.g. old viewer perms before a role promotion).
final canInviteMoreProvider = Provider<bool>((ref) {
  try {
    final limits = ref.watch(workspaceLimitsProvider);
    final workspace = ref.watch(currentWorkspaceProvider);
    final user = ref.watch(currentUserProvider);

    if (workspace == null || user == null) return false;

    final memberCount = workspace.members.length;
    if (!limits.canInviteMore(memberCount)) return false;

    // Owner always has invite rights
    if (workspace.ownerId == user.uid) return true;

    // Admin role always has invite rights
    final member = workspace.members[user.uid];
    if (member?.role == 'admin') return true;

    // For editor/viewer, check stored permissions
    final perms = ref.watch(workspacePermissionsProvider);
    return perms.inviteMembers;
  } catch (e) {
    debugPrint('Error in canInviteMoreProvider: $e');
    return false;
  }
});

// ---------------------------------------------------------------------------
// V2 detection: if rawData has nested Maps per feature, it's already V2 format
// ---------------------------------------------------------------------------

WorkspacePermissionsV2? _tryParseAsV2(WorkspacePermissions? perms) {
  final raw = perms?.rawData;
  if (raw == null || raw.isEmpty) return null;
  if (raw.values.first is Map) {
    return WorkspacePermissionsV2.fromMap(Map<String, dynamic>.from(raw));
  }
  return null;
}

// ---------------------------------------------------------------------------
// Migration: convert the original WorkspacePermissions into WorkspacePermissionsV2
// ---------------------------------------------------------------------------

WorkspacePermissionsV2 _migrateV1Permissions(WorkspacePermissions v1) {
  return WorkspacePermissionsV2(
    transactions: FeatureAccess(
      view: v1.transactions,
      create: v1.transactions,
      edit: v1.transactions,
      delete: false,
      historyDays: _historyDaysForFeature(v1.transactions, v1.transactions),
    ),
    goals: FeatureAccess(
      view: v1.goals,
      create: v1.goals,
      edit: v1.goals,
      delete: false,
    ),
    budgets: const FeatureAccess(view: false, create: false, edit: false, delete: false),
    loans: FeatureAccess(
      view: v1.loans,
      create: v1.loans,
      edit: v1.loans,
      delete: false,
    ),
    scheduled: const FeatureAccess(),
    reports: const FeatureAccess(view: true, create: false, edit: false, delete: false),
    activityLogs: const FeatureAccess(view: true, create: false, edit: false, delete: false),
    viewAmounts: true,
    exportData: false,
    inviteMembers: v1.transactions,
    manageMembers: false,
  );
}

int? _historyDaysForFeature(bool view, bool write) {
  if (!view) return 0;
  if (!write) return 30;
  return null;
}
