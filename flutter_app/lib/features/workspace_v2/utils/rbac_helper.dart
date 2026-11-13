import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/colors.dart';
import '../models/permissions.dart';
import '../../workspace/models/workspace.dart';

class RbacHelper {
  RbacHelper._();

  /// Human-readable role label for [ws] from [userId]'s point of view.
  /// "Personal" for a user's own workspace, otherwise the role capitalized.
  static String roleDisplayName(Workspace ws, String? userId) {
    if (ws.ownerId == userId) return 'Owner';
    final member = ws.members[userId];
    if (member == null) return 'Viewer';
    final r = member.role;
    return r.isEmpty ? 'Viewer' : r[0].toUpperCase() + r.substring(1);
  }

  /// Color associated with a role/personal label — used to tint workspace
  /// tiles so it's obvious at a glance what you can/can't do there:
  /// personal (blue, "this is just mine"), owner (gold, full control),
  /// admin (red, can manage members — treat with care), editor (green,
  /// can add/edit data), viewer (yellow/amber, look-but-don't-touch).
  static Color roleColor(String role) {
    switch (role.toLowerCase()) {
      case 'personal': return const Color(0xFF8B5CF6); // Violet — "this one is just mine"
      case 'owner': return AppColors.primaryColor;
      case 'admin': return AppColors.warning;
      case 'editor': return const Color(0xFF00ACC1); // Cyan/Teal
      case 'viewer': return AppColors.success; // Green
      default: return AppColors.textMuted;
    }
  }

  /// Convenience: role color for [ws] from [userId]'s point of view.
  /// Your own workspace gets its own colour, so it is distinguishable from
  /// shared workspaces you also own.
  static Color roleColorForWorkspace(Workspace ws, String? userId) =>
      (ws.ownerId == userId && ws.isPersonal)
          ? roleColor('personal')
          : roleColor(roleDisplayName(ws, userId));

  /// Icon paired with each role — color alone (especially red vs. green)
  /// isn't reliable for colorblind users, so every role indicator should
  /// show this icon alongside its color, not color on its own.
  static IconData roleIcon(String role) {
    switch (role.toLowerCase()) {
      case 'personal': return PhosphorIcons.house();
      case 'owner': return PhosphorIcons.crown();
      case 'admin': return PhosphorIcons.shieldStar();
      case 'editor': return PhosphorIcons.pencilLine();
      case 'viewer': return PhosphorIcons.eye();
      default: return PhosphorIcons.user();
    }
  }

  /// Convenience: role icon for [ws] from [userId]'s point of view.
  static IconData roleIconForWorkspace(Workspace ws, String? userId) =>
      roleIcon(roleDisplayName(ws, userId));

  static void showNoPermissionSnackbar(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('View-only access. You cannot edit in this workspace.'),
        backgroundColor: AppColors.primaryColor,
        duration: Duration(seconds: 2),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Transactions
  // ---------------------------------------------------------------------------

  static bool canViewTransactions(WorkspacePermissionsV2 p) => p.transactions.view;
  static bool canCreateTransactions(WorkspacePermissionsV2 p) => p.transactions.create;
  static bool canEditTransactions(WorkspacePermissionsV2 p) => p.transactions.edit;
  static bool canDeleteTransactions(WorkspacePermissionsV2 p) => p.transactions.delete;
  static int? transactionHistoryDays(WorkspacePermissionsV2 p) => p.transactions.historyDays;

  // ---------------------------------------------------------------------------
  // Goals
  // ---------------------------------------------------------------------------

  static bool canViewGoals(WorkspacePermissionsV2 p) => p.goals.view;
  static bool canCreateGoals(WorkspacePermissionsV2 p) => p.goals.create;
  static bool canEditGoals(WorkspacePermissionsV2 p) => p.goals.edit;
  static bool canDeleteGoals(WorkspacePermissionsV2 p) => p.goals.delete;

  // ---------------------------------------------------------------------------
  // Budgets
  // ---------------------------------------------------------------------------

  static bool canViewBudgets(WorkspacePermissionsV2 p) => p.budgets.view;
  static bool canEditBudgets(WorkspacePermissionsV2 p) => p.budgets.edit;

  // ---------------------------------------------------------------------------
  // Loans
  // ---------------------------------------------------------------------------

  static bool canViewLoans(WorkspacePermissionsV2 p) => p.loans.view;
  static bool canCreateLoans(WorkspacePermissionsV2 p) => p.loans.create;
  static bool canEditLoans(WorkspacePermissionsV2 p) => p.loans.edit;
  static bool canDeleteLoans(WorkspacePermissionsV2 p) => p.loans.delete;

  // ---------------------------------------------------------------------------
  // Scheduled / Recurring
  // ---------------------------------------------------------------------------

  static bool canViewScheduled(WorkspacePermissionsV2 p) => p.scheduled.view;
  static bool canCreateScheduled(WorkspacePermissionsV2 p) => p.scheduled.create;
  static bool canEditScheduled(WorkspacePermissionsV2 p) => p.scheduled.edit;
  static bool canDeleteScheduled(WorkspacePermissionsV2 p) => p.scheduled.delete;

  // ---------------------------------------------------------------------------
  // Reports
  // ---------------------------------------------------------------------------

  static bool canViewReports(WorkspacePermissionsV2 p) => p.reports.view;

  // ---------------------------------------------------------------------------
  // Activity Logs
  // ---------------------------------------------------------------------------

  static bool canViewActivityLogs(WorkspacePermissionsV2 p) => p.activityLogs.view;

  // ---------------------------------------------------------------------------
  // Cross-cutting
  // ---------------------------------------------------------------------------

  static bool canViewAmounts(WorkspacePermissionsV2 p) => p.viewAmounts;
  static bool canExportData(WorkspacePermissionsV2 p) => p.exportData;
  static bool canInviteMembers(WorkspacePermissionsV2 p) => p.inviteMembers;
  static bool canManageMembers(WorkspacePermissionsV2 p) => p.manageMembers;
  static bool canResetWorkspace(WorkspacePermissionsV2 p, Workspace? ws, String? userId) {
    if (ws != null && ws.ownerId == userId) return true;
    return p.manageMembers;
  }

  // ---------------------------------------------------------------------------
  // Composite helpers
  // ---------------------------------------------------------------------------

  static bool canWriteData(WorkspacePermissionsV2 p) =>
      p.transactions.canWrite ||
      p.goals.canWrite ||
      p.budgets.canWrite ||
      p.loans.canWrite ||
      p.scheduled.canWrite;

  static bool hasFeatureAccess(WorkspacePermissionsV2 p, String feature) {
    switch (feature) {
      case 'transactions':
        return p.transactions.view;
      case 'goals':
        return p.goals.view;
      case 'budgets':
        return p.budgets.view;
      case 'loans':
        return p.loans.view;
      case 'scheduled':
        return p.scheduled.view;
      case 'reports':
        return p.reports.view;
      case 'activityLogs':
        return p.activityLogs.view;
      default:
        return false;
    }
  }

  static List<String> accessibleFeatures(WorkspacePermissionsV2 p) {
    final features = <String>[];
    if (p.transactions.view) features.add('transactions');
    if (p.goals.view) features.add('goals');
    if (p.budgets.view) features.add('budgets');
    if (p.loans.view) features.add('loans');
    if (p.scheduled.view) features.add('scheduled');
    if (p.reports.view) features.add('reports');
    if (p.activityLogs.view) features.add('activityLogs');
    return features;
  }
}
