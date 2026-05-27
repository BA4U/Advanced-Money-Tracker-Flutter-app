import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/services/auth_service.dart';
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
import '../../features/premium/widgets/glowing_premium_button.dart';

class AppScaffold extends ConsumerStatefulWidget {
  final Widget child;
  const AppScaffold({super.key, required this.child});

  @override
  ConsumerState<AppScaffold> createState() => _AppScaffoldState();
}

class _AppScaffoldState extends ConsumerState<AppScaffold> {
  @override
  void initState() {
    super.initState();
    _initUser();
  }

  void _initUser() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final user = ref.read(currentUserProvider);
      if (user != null) {
        // Auto-heals and patches any missing tier fields for old/new users
        await ref.read(firestoreServiceProvider).syncUserProfile(user);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width <= 768;
// ... (rest of build remains same)
    final location = GoRouterState.of(context).uri.toString();

    return Scaffold(
      drawer: isMobile ? const Drawer(child: _Sidebar(isDrawer: true)) : null,
      body: SafeArea(
        child: Row(
          children: [
            if (!isMobile) const _Sidebar(),
            Expanded(
              child: Column(
                children: [
                  const _TopBar(),
                  Expanded(child: widget.child),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: isMobile ? _BottomNav(location: location) : null,
    );
  }
}

class _BottomNav extends ConsumerWidget {
  final String location;
  const _BottomNav({required this.location});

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
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: const Border(top: BorderSide(color: AppColors.border, width: 0.5)),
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
          return BottomNavigationBarItem(
            icon: isAdd 
              ? Container(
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
            label: isAdd ? '' : item.label,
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

    return Container(
      width: isDrawer ? null : 240,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: isDrawer ? null : const Border(right: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.border, width: 0.5)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 40, height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.primaryColor,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(color: AppColors.primaryColor.withOpacity(0.3), blurRadius: 12, offset: const Offset(0, 4)),
                        ],
                      ),
                      child: Icon(PhosphorIcons.coin(), color: Colors.white, size: 24),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text('Money Tracker',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textMain)),
                    ),
                  ],
                ),
                if (user != null) ...[
                  const SizedBox(height: 20),
                  const WorkspaceSwitcher(),
                ],
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
              children: [
                ...navItems.map((item) {
                  final route = item.route;
                  final isActive = location == route || (route != null && route != '/' && location.startsWith(route));
                  return _NavItem(
                    icon: item.icon,
                    label: item.label,
                    isActive: isActive,
                    onTap: () {
                      if (isDrawer) Navigator.pop(context);
                      if (route != null) context.go(route);
                    },
                  );
                }),
                const SizedBox(height: 12),
                const GlowingPremiumButton(),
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
                Text('v${AppConstants.appVersion}', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                const SizedBox(height: 16),
                InkWell(
                  onTap: () async => await ref.read(authServiceProvider).signOut(),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(PhosphorIcons.signOut(), size: 18, color: AppColors.danger),
                        const SizedBox(width: 8),
                        const Text('Log Out', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold, fontSize: 14)),
                      ],
                    ),
                  ),
                ),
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
    final title = _getTitle(route);
    final isMobile = MediaQuery.of(context).size.width <= 768;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.bgDeep,
        border: const Border(bottom: BorderSide(color: AppColors.border, width: 0.5)),
      ),
      child: Row(
        children: [
          if (isMobile)
            _TopBarAction(icon: PhosphorIcons.list(), onTap: () => Scaffold.of(context).openDrawer())
          else
            const SizedBox(width: 8),
          const SizedBox(width: 12),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textMain), overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 12),
          _NotificationBell(),
          const SizedBox(width: 12),
          const _UserAvatar(),
        ],
      ),
    );
  }

  String _getTitle(String route) {
    if (route == '/') return 'Dashboard';
    final name = route.split('/').last.replaceAll('-', ' ').split('?').first;
    if (name.isEmpty) return 'Dashboard';
    return name[0].toUpperCase() + name.substring(1);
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
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border.withOpacity(0.5)),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(PhosphorIcons.bell(), color: AppColors.textMuted, size: 20),
              if (unreadCount > 0)
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: AppColors.danger,
                      shape: BoxShape.circle,
                    ),
                    constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                    child: Text(
                      unreadCount > 99 ? '99+' : '$unreadCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                      ),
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
            Positioned(
              right: 16,
              top: kToolbarHeight + 8,
              child: CompositedTransformFollower(
                link: _layerLink,
                targetAnchor: Alignment.topRight,
                followerAnchor: Alignment.topRight,
                child: const NotificationPanel(),
              ),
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
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border.withOpacity(0.5)),
        ),
        child: Icon(icon, color: AppColors.textMuted, size: 20),
      ),
    );
  }
}

class _UserAvatar extends ConsumerWidget {
  const _UserAvatar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    return InkWell(
      onTap: () => context.go('/settings'),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: 36, height: 36,
        decoration: BoxDecoration(
          color: AppColors.primaryColor.withOpacity(0.1),
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.primaryColor.withOpacity(0.3), width: 2),
        ),
        child: Center(
          child: Text(
            (user?.displayName ?? user?.email ?? 'U').substring(0, 1).toUpperCase(),
            style: const TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.w900, fontSize: 14),
          ),
        ),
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
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: isActive ? AppColors.primaryColor.withOpacity(0.1) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: isActive ? BoxDecoration(
              border: const Border(left: BorderSide(color: AppColors.primaryColor, width: 3)),
              borderRadius: BorderRadius.circular(12),
            ) : null,
            child: Row(
              children: [
                Icon(icon, size: 22, color: isActive ? AppColors.primaryColor : AppColors.textMuted),
                const SizedBox(width: 14),
                Text(label,
                    style: TextStyle(
                      fontSize: 15,
                      color: isActive ? AppColors.textMain : AppColors.textMuted,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                    )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


