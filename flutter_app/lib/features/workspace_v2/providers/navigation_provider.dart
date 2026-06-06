import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'permissions_provider.dart';
import '../utils/rbac_helper.dart';

class NavItemData {
  final IconData icon;
  final String label;
  final String route;

  const NavItemData({
    required this.icon,
    required this.label,
    required this.route,
  });
}

final filteredNavItemsProvider = Provider<List<NavItemData>>((ref) {
  final perms = ref.watch(workspacePermissionsProvider);
  final items = <_NavEntry>[
    _NavEntry(PhosphorIcons.houseLine(), 'Dashboard', '/', true),
    _NavEntry(PhosphorIcons.arrowsLeftRight(), 'Transactions', '/transactions',
        RbacHelper.canViewTransactions(perms)),
    _NavEntry(PhosphorIcons.calendarCheck(), 'Scheduled', '/scheduled',
        RbacHelper.canViewScheduled(perms)),
    _NavEntry(PhosphorIcons.target(), 'Goals', '/goals',
        RbacHelper.canViewGoals(perms)),
    _NavEntry(PhosphorIcons.handCoins(), 'Loans & EMI', '/loans',
        RbacHelper.canViewLoans(perms)),
    _NavEntry(PhosphorIcons.chartPieSlice(), 'Reports', '/reports',
        RbacHelper.canViewReports(perms)),
    _NavEntry(PhosphorIcons.clockCounterClockwise(), 'Activity History',
        '/activity-logs', RbacHelper.canViewActivityLogs(perms)),
    _NavEntry(PhosphorIcons.sparkle(), 'AI Coach', '/ai-coach', true),
    _NavEntry(PhosphorIcons.creditCard(), 'Plans & Billing', '/premium', true),
    _NavEntry(PhosphorIcons.gear(), 'Settings', '/settings', true),
  ];

  return items
      .where((e) => e.visible)
      .map((e) => NavItemData(
            icon: e.icon,
            label: e.label,
            route: e.route,
          ))
      .toList();
});

class _NavEntry {
  final IconData icon;
  final String label;
  final String route;
  final bool visible;
  const _NavEntry(this.icon, this.label, this.route, this.visible);
}
