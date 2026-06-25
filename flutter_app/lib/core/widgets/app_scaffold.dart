import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/colors.dart';
import '../../core/services/auth_service.dart';
import '../../core/utils/error_handler.dart';
import '../../core/constants/app_constants.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../features/transactions/widgets/transaction_modal.dart';
import '../../features/workspace/providers/workspace_provider.dart';
import '../../features/workspace/widgets/workspace_switcher.dart';
import '../../features/workspace_v2/providers/navigation_provider.dart';
import '../../features/workspace_v2/providers/notification_provider.dart';
import '../../features/workspace_v2/providers/permissions_provider.dart';
import '../../features/workspace_v2/utils/rbac_helper.dart';
import '../../features/workspace_v2/widgets/notification_panel.dart';
import '../../core/services/firestore_service.dart';
import '../../core/services/connectivity_service.dart';
import '../../features/premium/widgets/glowing_premium_button.dart';
import '../utils/l10n_ext.dart';
import '../providers/onboarding_provider.dart';
import 'onboarding/onboarding_coordinator.dart';
import 'onboarding/spotlight_helper.dart';

/// Maps a route to its localized navigation label.
String navLabelFor(BuildContext context, String? route, String fallback) {
  final l10n = context.l10n;
  switch (route) {
    case '/': return l10n.navDashboard;
    case '/transactions': return l10n.navTransactions;
    case '/scheduled': return l10n.navScheduled;
    case '/goals': return l10n.navGoals;
    case '/loans': return l10n.navLoans;
    case '/reports': return l10n.navReports;
    case '/activity-logs': return l10n.navActivity;
    case '/ai-coach': return l10n.navAICoach;
    case '/settings': return l10n.navSettings;
    case '/notifications': return l10n.notifications;
    default: return fallback;
  }
}

class AppScaffold extends ConsumerStatefulWidget {
  final Widget child;
  const AppScaffold({super.key, required this.child});

  @override
  ConsumerState<AppScaffold> createState() => _AppScaffoldState();
}

class _AppScaffoldState extends ConsumerState<AppScaffold> {
  final _addButtonKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    // Watch the global user sync status
    final syncStatus = ref.watch(userSyncProvider);
    final user = ref.watch(currentUserProvider);
    final isOffline = ref.watch(isOfflineProvider).valueOrNull ?? false;
    final onboarding = ref.watch(onboardingProvider);

    // If logged in but sync not finished, show the professional loading screen.
    // This prevents "Permission Denied" errors from providers.
    if (user != null && syncStatus.valueOrNull != true) {
      return _buildSyncingScreen(syncStatus.error);
    }

    final size = MediaQuery.of(context).size;
    final isMobile = size.width <= 768;
    final isDesktop = size.width > 1200;
    final location = GoRouterState.of(context).uri.toString();

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      drawer: isMobile ? const Drawer(child: _Sidebar(isDrawer: true)) : null,
      body: SafeArea(
        child: Stack(
          children: [
            Row(
              children: [
                if (!isMobile) const _Sidebar(),
                Expanded(
                  child: Column(
                    children: [
                      const _TopBar(),
                      Expanded(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: isDesktop ? 1200 : (isMobile ? double.infinity : 900),
                            ),
                            child: widget.child,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const OnboardingCoordinator(),
            if (onboarding.isActive && onboarding.step == OnboardingStep.manualAdd)
              SpotlightOverlay(
                targetKey: _addButtonKey,
                title: 'Add a Manual Expense',
                description: 'Tap the + button below to add a manual expense. Pick a category, enter the amount, and add a note.',
                stepIndicator: 'Step 3 of 5',
                onSkip: () => ref.read(onboardingProvider.notifier).advanceStep(),
              ),
          ],
        ),
      ),
      bottomNavigationBar: isMobile ? _BottomNav(location: location, addButtonKey: _addButtonKey) : null,
    );
  }

  Widget _buildSyncingScreen(Object? error) {
    final hasError = error != null;
    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (hasError) ...[
                Icon(PhosphorIcons.warningCircle(PhosphorIconsStyle.fill), color: AppColors.danger, size: 60),
                const SizedBox(height: 24),
                const Text(
                  'Sync Failed',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  ErrorHandler.userFriendlyError(error),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => ref.invalidate(userSyncProvider),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.surface,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Try Again'),
                ),
                TextButton(
                  onPressed: () => ref.read(authServiceProvider).signOut(),
                  child: const Text('Log Out', style: TextStyle(color: AppColors.danger)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNav extends ConsumerWidget {
  final String location;
  final GlobalKey addButtonKey;
  const _BottomNav({required this.location, required this.addButtonKey});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(workspacePermissionsProvider);
    final navItems = [
      _NavItemData(PhosphorIcons.house(), 'Home', '/'),
      _NavItemData(PhosphorIcons.arrowsLeftRight(), 'Txns', '/transactions'),
      _NavItemData(PhosphorIcons.plusCircle(), 'Add', '/transactions'),
      _NavItemData(PhosphorIcons.target(), 'Goals', '/goals'),
      _NavItemData(PhosphorIcons.list(), 'More', null),
    ];

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border, width: 0.5)),
      ),
      child: BottomNavigationBar(
        currentIndex: _getCurrentIndex(location),
        onTap: (index) {
          final item = navItems[index];
          if (item.label == 'Add') {
            if (RbacHelper.canCreateTransactions(perms)) {
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (context) => const TransactionModal(),
              );
            } else {
              RbacHelper.showNoPermissionSnackbar(context);
            }
          } else if (item.route == null) {
            Scaffold.of(context).openDrawer();
          } else {
            context.go(item.route!);
          }
        },
        type: BottomNavigationBarType.fixed,
        backgroundColor: AppColors.surface,
        selectedItemColor: AppColors.primaryColor,
        unselectedItemColor: AppColors.textMuted,
        selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 10),
        unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 10),
        items: navItems.map((item) {
          final isAdd = item.label == 'Add';
          final displayLabel = switch (item.label) {
            'Home' => context.l10n.home,
            'Txns' => context.l10n.navTransactions,
            'Goals' => context.l10n.navGoals,
            'More' => context.l10n.more,
            _ => item.label,
          };
          return BottomNavigationBarItem(
            icon: isAdd 
              ? Container(
                  key: addButtonKey,
                  width: 44, height: 44,
                  decoration: const BoxDecoration(
                    color: AppColors.primaryColor, 
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(color: AppColors.primaryColor, blurRadius: 12, spreadRadius: -4),
                    ],
                  ),
                  child: Icon(item.icon, size: 24, color: Colors.white),
                )
              : Icon(item.icon, size: 24),
            label: isAdd ? '' : displayLabel,
          );
        }).toList(),
      ),
    );
  }

  int _getCurrentIndex(String location) {
    if (location == '/') return 0;
    if (location.startsWith('/transactions')) return 1;
    if (location.startsWith('/goals')) return 3;
    return 0;
  }
}

class _Sidebar extends ConsumerWidget {
  final bool isDrawer;
  const _Sidebar({this.isDrawer = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).uri.toString();
    final navItems = ref.watch(filteredNavItemsProvider);
    final user = ref.watch(currentUserProvider);
    final screenWidth = MediaQuery.of(context).size.width;

    return Container(
      width: isDrawer ? null : 288,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: isDrawer ? null : const Border(right: BorderSide(color: AppColors.border, width: 0.5)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 44, 16, 24),
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Image.asset(
                  'assets/images/logo_horizontal.png',
                  height: 37,
                  width: isDrawer ? screenWidth * 0.38 : 170,
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) => Row(
                    children: [
                      Icon(PhosphorIcons.coin(), color: AppColors.primaryColor, size: 36),
                      const SizedBox(width: 10),
                      const Text('Money Tracker',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textMain, letterSpacing: -0.5)),
                    ],
                  ),
                ),
                if (user != null) ...[
                  const SizedBox(height: 24),
                  const WorkspaceSwitcher(),
                ],
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                ...navItems.map((item) {
                  final route = item.route;
                  final isActive = location == route || (route != '/' && location.startsWith(route));
                  return _NavItem(
                    icon: item.icon,
                    label: navLabelFor(context, route, item.label),
                    isActive: isActive,
                    onTap: () {
                      if (isDrawer) Navigator.pop(context);
                      if (route != null) context.go(route);
                    },
                  );
                }),
                const SizedBox(height: 24),
                const GlowingPremiumButton(),
                const SizedBox(height: 40),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.border, width: 0.5)),
            ),
            child: Column(
              children: [
                InkWell(
                  onTap: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        backgroundColor: AppColors.surface,
                        title: Text(context.l10n.logOutConfirmTitle, style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textMain)),
                        content: Text(context.l10n.logOutConfirmBody,
                          style: const TextStyle(color: AppColors.textMuted)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.l10n.cancel)),
                          TextButton(
                            onPressed: () => Navigator.pop(context, true),
                            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                            child: Text(context.l10n.logOut, style: const TextStyle(fontWeight: FontWeight.bold))
                          ),
                        ],
                      ),
                    );

                    if (confirmed == true) {
                      await ref.read(authServiceProvider).signOut();
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(PhosphorIcons.signOut(), size: 16, color: AppColors.danger),
                        const SizedBox(width: 8),
                        Text(context.l10n.logOut, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold, fontSize: 13)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text('v${AppConstants.appVersion}', style: const TextStyle(color: AppColors.textMuted, fontSize: 9)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final route = GoRouterState.of(context).uri.toString();
    final title = _getTitle(context, route);
    final size = MediaQuery.of(context).size;
    final isMobile = size.width <= 768;

    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
        color: AppColors.bgDeep,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 0.5)),
      ),
      child: Row(
        children: [
          if (isMobile) ...[
            _TopBarAction(icon: PhosphorIcons.list(), onTap: () => Scaffold.of(context).openDrawer()),
            const SizedBox(width: 16),
          ],
          Expanded(child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textMain))),
          const SizedBox(width: 16),
          _OfflineIndicator(),
          const SizedBox(width: 16),
          const _NotificationBell(),
          const SizedBox(width: 16),
          const _ActivityButton(),
        ],
      ),
    );
  }

  String _getTitle(BuildContext context, String route) {
    final base = '/${route.split('/').where((s) => s.isNotEmpty).map((s) => s.split('?').first).join('/')}';
    final name = route.split('/').last.replaceAll('-', ' ').split('?').first;
    final fallback = name.isEmpty ? 'Dashboard' : name[0].toUpperCase() + name.substring(1);
    return navLabelFor(context, base == '//' ? '/' : base, fallback);
  }
}

class _OfflineIndicator extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOffline = ref.watch(isOfflineProvider).valueOrNull ?? false;

    if (!isOffline) return const SizedBox.shrink();
    return Tooltip(
      message: 'Working Offline - Data will sync when connected',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.warning.withOpacity(0.1),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.warning.withOpacity(0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PhosphorIcons.cloudSlash(PhosphorIconsStyle.bold), color: AppColors.warning, size: 14),
            const SizedBox(width: 6),
            const Text(
              'OFFLINE',
              style: TextStyle(color: AppColors.warning, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationBell extends ConsumerStatefulWidget {
  const _NotificationBell();

  @override
  ConsumerState<_NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends ConsumerState<_NotificationBell> {
  final _layerLink = LayerLink();
  OverlayEntry? _overlayEntry;

  @override
  Widget build(BuildContext context) {
    final unreadCount = ref.watch(unreadNotificationCountProvider);

    return CompositedTransformTarget(
      link: _layerLink,
      child: InkWell(
        onTap: _togglePanel,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border.withOpacity(0.5)),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(PhosphorIcons.bell(), color: AppColors.textMuted, size: 22),
              if (unreadCount > 0)
                Positioned(
                  right: -6,
                  top: -6,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppColors.danger,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.bgDeep, width: 2),
                    ),
                    constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                    child: Text(
                      unreadCount > 99 ? '99+' : '$unreadCount',
                      style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _togglePanel() {
    if (_overlayEntry != null) {
      _overlayEntry!.remove();
      _overlayEntry = null;
    } else {
      _overlayEntry = _createOverlayEntry();
      Overlay.of(context).insert(_overlayEntry!);
    }
  }

  OverlayEntry _createOverlayEntry() {
    return OverlayEntry(
      builder: (context) => GestureDetector(
        onTap: () {
          _overlayEntry?.remove();
          _overlayEntry = null;
        },
        behavior: HitTestBehavior.translucent,
        child: Stack(
          children: [
            Positioned.fill(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                child: Container(color: Colors.black.withOpacity(0.2)),
              ),
            ),
            const Positioned(
              top: 80,
              right: 24,
              child: NotificationPanel(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _overlayEntry?.remove();
    super.dispose();
  }
}

class _TopBarAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _TopBarAction({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border.withOpacity(0.5)),
        ),
        child: Icon(icon, color: AppColors.textMuted, size: 22),
      ),
    );
  }
}

class _ActivityButton extends ConsumerWidget {
  const _ActivityButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InkWell(
      onTap: () => context.push('/activity-logs'),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border.withOpacity(0.5)),
        ),
        child: Icon(PhosphorIcons.clockCounterClockwise(), color: AppColors.textMuted, size: 22),
      ),
    );
  }
}

class _NavItemData {
  final IconData icon;
  final String label;
  final String? route;
  const _NavItemData(this.icon, this.label, this.route);
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  const _NavItem({required this.icon, required this.label, required this.isActive, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: isActive ? AppColors.primaryColor.withOpacity(0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          hoverColor: AppColors.primaryColor.withOpacity(0.06),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 3,
                  height: 18,
                  margin: const EdgeInsets.only(right: 11),
                  decoration: BoxDecoration(
                    color: isActive ? AppColors.primaryColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Icon(icon, size: 22, color: isActive ? AppColors.primaryColor : AppColors.textMuted),
                const SizedBox(width: 12),
                Text(label,
                    style: TextStyle(
                      fontSize: 15,
                      color: isActive ? AppColors.textMain : AppColors.textMuted,
                      fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                      letterSpacing: -0.1,
                    )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
