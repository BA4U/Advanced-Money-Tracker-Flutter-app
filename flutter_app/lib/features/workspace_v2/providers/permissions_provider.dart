import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../workspace/models/workspace.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../../core/services/auth_service.dart';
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
  if (workspace == null || user == null) return RolePresets.viewer;

  final member = workspace.members[user.uid];
  if (member == null) return RolePresets.viewer;

  final base = RolePresets.forRole(member.role);

  // If the member has stored custom permissions, overlay them on the preset.
  // Stored permissions use the old WorkspacePermissions model; we convert.
  if (member.permissions != null) {
    final custom = _migrateV1Permissions(member.permissions!);
    return base.merge(custom);
  }

  return base;
});

/// The [WorkspaceLimits] for the current user's subscription plan.
/// Defaults to [WorkspaceLimits.free] for Phase A; premium hook is ready.
final workspaceLimitsProvider = Provider<WorkspaceLimits>((ref) {
  return WorkspaceLimits.free;
});

/// Number of members in the currently active workspace.
final currentWorkspaceMemberCountProvider = Provider<int>((ref) {
  final workspace = ref.watch(currentWorkspaceProvider);
  if (workspace == null) return 0;
  return workspace.members.length;
});

/// Whether the current user can invite more members (checks plan limits).
final canInviteMoreProvider = Provider<bool>((ref) {
  final limits = ref.watch(workspaceLimitsProvider);
  final count = ref.watch(currentWorkspaceMemberCountProvider);
  final perms = ref.watch(workspacePermissionsProvider);
  return perms.inviteMembers && limits.canInviteMore(count);
});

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
    budgets: FeatureAccess(
      view: v1.budgets,
      create: v1.budgets,
      edit: v1.budgets,
      delete: false,
    ),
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
