import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/update_check_service.dart';
import '../../core/theme/colors.dart';
import '../../core/services/auth_service.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../features/transactions/widgets/transaction_modal.dart';
import '../../features/workspace/widgets/workspace_switcher.dart';
import '../../features/workspace_v2/providers/navigation_provider.dart';
import '../../features/workspace_v2/providers/notification_provider.dart';
import '../../features/workspace_v2/providers/permissions_provider.dart';
import '../../features/workspace_v2/utils/rbac_helper.dart';
import '../../features/workspace_v2/widgets/notification_panel.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/services/offline_sync_service.dart';
import '../../features/premium/widgets/glowing_premium_button.dart';
import '../../features/workspace/providers/workspace_provider.dart';
import '../../features/workspace/providers/member_profile_provider.dart';
import '../../features/sms_detection/providers/sms_detection_providers.dart';
import '../providers/tutorial_keys_provider.dart';
import '../utils/l10n_ext.dart';
import '../utils/haptics.dart';
import '../services/quick_actions_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/firestore_service.dart';
import 'guided_spotlight_overlay.dart';

/// Lets the currently-visible shell screen register a guard that runs
/// before any in-app tab/sidebar navigation leaves it, so unsaved edits
/// aren't silently lost. GoRouter's `context.go()` replaces the shell's
/// current page rather than popping it, so `PopScope` (which only guards
/// back-button/gesture pops) can't catch this on its own — screens that
/// need this should register a `Future<bool> Function()` here (returning
/// whether it's safe to proceed) in `initState` and clear it in `dispose`.
final unsavedChangesGuardProvider =
    StateProvider<Future<bool> Function()?>((ref) => null);

/// Route helper for the bottom nav / sidebar: checks any registered
/// [unsavedChangesGuardProvider] guard before navigating away.
Future<bool> canNavigateAwayFromCurrentScreen(WidgetRef ref) async {
  final guard = ref.read(unsavedChangesGuardProvider);
  if (guard == null) return true;
  return guard();
}

/// Maps a route to its localized navigation label.
String navLabelFor(BuildContext context, String? route, String fallback) {
  final l10n = context.l10n;
  switch (route) {
    case '/':
      return l10n.navDashboard;
    case '/transactions':
      return l10n.navTransactions;
    case '/scheduled':
      return l10n.navScheduled;
    case '/goals':
      return l10n.navGoals;
    case '/loans':
      return l10n.navLoans;
    case '/reports':
      return l10n.navReports;
    case '/activity-logs':
      return l10n.navActivity;
    case '/ai-coach':
      return l10n.navAICoach;
    case '/settings':
      return l10n.navSettings;
    case '/notifications':
      return l10n.notifications;
    // Without an entry here the shell falls back to de-slugging the URL,
    // which rendered "/sms-detections" as "Sms detections" — wrong casing,
    // and a second title competing with the screen's own app bar.
    case '/sms-detections':
      return 'SMS Detection';
    default:
      return fallback;
  }
}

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      QuickActionsService.instance.checkPendingAction();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      final user = ref.read(currentUserProvider);
      if (user == null) return;
      if (await GuidedSpotlightOverlay.hasCompleted(user.uid)) return;

      // Not recorded for this account on this device. Decide from the
      // account's own profile, falling back to the old device-wide flag only
      // for accounts that existed before the flag became per-account.
      final legacy = await GuidedSpotlightOverlay.legacyCompleted();
      final created = user.metadata.creationTime;
      final isNewAccount = created != null &&
          DateTime.now().difference(created).inHours < 24;
      try {
        final doc = await ref
            .read(firestoreServiceProvider)
            .userDoc(user.uid)
            .get()
            .timeout(const Duration(seconds: 2));
        if (doc.exists && (doc.data()?['hasCompletedWalkthrough'] == true)) {
          await GuidedSpotlightOverlay.rememberCompleted(user.uid);
          return;
        }
      } catch (_) {}

      // An older account that finished the tour under the device-wide flag
      // (its Firestore marker may never have synced): do not replay it. A
      // brand-new account always gets the tour, whatever a previous account
      // on this phone did.
      if (legacy && !isNewAccount) {
        await GuidedSpotlightOverlay.rememberCompleted(user.uid);
        return;
      }

      if (mounted) {
        ref.read(showWalkthroughProvider.notifier).state = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Mandatory-update prompt: fires once when the check resolves to a
    // required update (system_config/app_version.updateRequired: true), as
    // opposed to _UpdateBanner's dismissible nudge for optional updates.
    ref.listen(appUpdateStatusProvider, (previous, next) {
      final status = next.valueOrNull;
      if (status != null && status.updateRequired) {
        _showMandatoryUpdateDialog(status);
      }
    });

    // Warm the member-profile cache as soon as the active workspace (or its
    // member list) is known — before the user opens the switcher sheet or
    // Settings > Workspace. By the time they tap in, every member's photo
    // fetch is already in flight (or done), so avatars render instantly
    // instead of popping in one by one. ref.read is idempotent here — once a
    // uid's provider has been created, re-reading it just returns the cached
    // instance rather than refetching, so this is safe on every rebuild.
    final activeMemberIds = ref.watch(workspaceProvider
        .select((s) => s.activeWorkspace?.members.keys.toList()));
    for (final uid in activeMemberIds ?? const <String>[]) {
      ref.read(memberProfileProvider(uid));
    }

    final size = MediaQuery.of(context).size;
    final isMobile = size.width <= 768;
    final isDesktop = size.width > 1200;
    final location = GoRouterState.of(context).uri.toString();
    final showWalkthrough = ref.watch(showWalkthroughProvider);

    return PopScope(
      canPop: !showWalkthrough,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && showWalkthrough) {
          ref.read(showWalkthroughProvider.notifier).state = false;
          GuidedSpotlightOverlay.markCompleted(ref);
        }
      },
      child: Stack(
        children: [
          Scaffold(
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
                          const _OfflineBanner(),
                          const _UpdateBanner(),
                          Expanded(
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: isDesktop
                                      ? 1200
                                      : (isMobile ? double.infinity : 900),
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
              ],
            ),
          ),
          bottomNavigationBar: isMobile
              ? _BottomNav(
                  location: location,
                  addButtonKey: ref.watch(tutorialKeysProvider).addButtonKey,
                  goalsKey: ref.watch(tutorialKeysProvider).goalsTabKey,
                )
              : null,
        ),
        if (showWalkthrough && (location == '/' || location.isEmpty))
          GuidedSpotlightOverlay(
            onCompleted: () {
              ref.read(showWalkthroughProvider.notifier).state = false;
            },
          ),
      ],
    ),
    );
  }

  void _showMandatoryUpdateDialog(AppUpdateStatus status) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Update Required'),
          content: Text(status.updateMessage),
          actions: [
            ElevatedButton(
              onPressed: () => launchUrl(Uri.parse(playStoreUrl),
                  mode: LaunchMode.externalApplication),
              child: const Text('Update Now'),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomNav extends ConsumerWidget {
  final String location;
  final GlobalKey addButtonKey;
  final GlobalKey goalsKey;
  const _BottomNav({
    required this.location,
    required this.addButtonKey,
    required this.goalsKey,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(workspacePermissionsProvider);
    final navItems = [
      _NavItemData(PhosphorIcons.house(), 'Home', '/'),
      _NavItemData(PhosphorIcons.arrowsLeftRight(), 'Txns', '/transactions'),
      _NavItemData(PhosphorIcons.plusCircle(), 'Add', '/transactions'),
      _NavItemData(PhosphorIcons.target(), 'Goals', '/goals'),
      _NavItemData(PhosphorIcons.gear(), 'Settings', '/settings'),
    ];

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border, width: 0.5)),
      ),
      child: BottomNavigationBar(
        currentIndex: _getCurrentIndex(location),
        onTap: (index) async {
          Haptics.light();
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
            if (!await canNavigateAwayFromCurrentScreen(ref)) return;
            if (context.mounted) context.go(item.route!);
          }
        },
        type: BottomNavigationBarType.fixed,
        backgroundColor: AppColors.surface,
        selectedItemColor: AppColors.primaryColor,
        unselectedItemColor: AppColors.textMuted,
        selectedLabelStyle:
            const TextStyle(fontWeight: FontWeight.w700, fontSize: 10),
        unselectedLabelStyle:
            const TextStyle(fontWeight: FontWeight.w500, fontSize: 10),
        items: navItems.map((item) {
          final isAdd = item.label == 'Add';
          final isGoals = item.label == 'Goals';
          final displayLabel = switch (item.label) {
            'Home' => context.l10n.home,
            'Txns' => context.l10n.navTransactions,
            'Goals' => context.l10n.navGoals,
            'Settings' => context.l10n.settings,
            _ => item.label,
          };
          final canAdd = RbacHelper.canCreateTransactions(perms);
          return BottomNavigationBarItem(
            icon: isAdd
                ? Container(
                    key: addButtonKey,
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: canAdd
                          ? AppColors.primaryColor
                          : AppColors.bgElevated,
                      shape: BoxShape.circle,
                      border:
                          canAdd ? null : Border.all(color: AppColors.border),
                      boxShadow: canAdd
                          ? const [
                              BoxShadow(
                                  color: AppColors.primaryColor,
                                  blurRadius: 12,
                                  spreadRadius: -4)
                            ]
                          : null,
                    ),
                    child: Icon(canAdd ? item.icon : PhosphorIcons.lock(),
                        size: canAdd ? 24 : 18,
                        color: canAdd ? Colors.white : AppColors.textMuted),
                  )
                : isGoals
                    ? Container(
                        key: goalsKey,
                        child: Icon(item.icon, size: 24),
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
    if (location.startsWith('/settings') || location.startsWith('/profile')) {
      return 4;
    }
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
    // On mobile drawer, Settings is already accessible via the bottom navigation bar.
    // We only show it in the full desktop/web sidebar.
    final displayedNavItems = isDrawer
        ? navItems.where((item) => item.route != '/settings').toList()
        : navItems;
    final user = ref.watch(currentUserProvider);

    return Container(
      width: isDrawer ? null : 288,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: isDrawer
            ? null
            : const Border(
                right: BorderSide(color: AppColors.border, width: 0.5)),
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
                  height: 42,
                  fit: BoxFit.contain,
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
                ...displayedNavItems.map((item) {
                  final route = item.route;
                  final isActive = location == route ||
                      (route != '/' && location.startsWith(route));
                  return _NavItem(
                    icon: item.icon,
                    label: navLabelFor(context, route, item.label),
                    isActive: isActive,
                    onTap: () async {
                      Haptics.light();
                      if (!await canNavigateAwayFromCurrentScreen(ref)) return;
                      if (!context.mounted) return;
                      if (isDrawer) Navigator.pop(context);
                      context.go(route);
                    },
                  );
                }),
                const SizedBox(height: 24),
                const GlowingPremiumButton(),
                const SizedBox(height: 40),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                border: Border(
                    top: BorderSide(color: AppColors.border, width: 0.5)),
              ),
              child: Column(
                children: [
                  InkWell(
                    onTap: () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          backgroundColor: AppColors.surface,
                          title: Text(context.l10n.logOutConfirmTitle,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textMain)),
                          content: Text(context.l10n.logOutConfirmBody,
                              style:
                                  const TextStyle(color: AppColors.textMuted)),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24)),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: Text(context.l10n.cancel)),
                            TextButton(
                                onPressed: () => Navigator.pop(context, true),
                                style: TextButton.styleFrom(
                                    foregroundColor: AppColors.danger),
                                child: Text(context.l10n.logOut,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold))),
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
                          Icon(PhosphorIcons.signOut(),
                              size: 16, color: AppColors.danger),
                          const SizedBox(width: 8),
                          Text(context.l10n.logOut,
                              style: const TextStyle(
                                  color: AppColors.danger,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder<PackageInfo>(
                    future: PackageInfo.fromPlatform(),
                    builder: (context, snapshot) {
                      final version = snapshot.data?.version ?? '...';
                      return Text('v$version',
                          style: const TextStyle(
                              color: AppColors.textMuted, fontSize: 9));
                    },
                  ),
                ],
              ),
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
    final workspace = ref.watch(currentWorkspaceProvider);
    final userId = ref.watch(currentUserProvider)?.uid;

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
            _TopBarAction(
                icon: PhosphorIcons.list(),
                onTap: () => Scaffold.of(context).openDrawer()),
            const SizedBox(width: 16),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textMain,
                    ),
                  ),
                ),
                if (isMobile && workspace != null)
                  GestureDetector(
                    onTap: () => showWorkspaceMenu(context),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        workspace.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: RbacHelper.roleColorForWorkspace(
                              workspace, userId),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          _OfflineIndicator(),
          const SizedBox(width: 16),
          const _NotificationBell(),
          const SizedBox(width: 8),
          const _SmsDetectionBadge(),
          if (!isMobile) ...[
            const SizedBox(width: 8),
            _TopBarAction(
              icon: PhosphorIcons.gear(),
              tooltip: context.l10n.settings,
              onTap: () async {
                if (!await canNavigateAwayFromCurrentScreen(ref)) return;
                if (context.mounted) context.go('/settings');
              },
            ),
          ],
        ],
      ),
    );
  }

  String _getTitle(BuildContext context, String route) {
    final base =
        '/${route.split('/').where((s) => s.isNotEmpty).map((s) => s.split('?').first).join('/')}';
    final name = route.split('/').last.replaceAll('-', ' ').split('?').first;
    final fallback =
        name.isEmpty ? 'Dashboard' : name[0].toUpperCase() + name.substring(1);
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
            Icon(PhosphorIcons.cloudSlash(PhosphorIconsStyle.bold),
                color: AppColors.warning, size: 14),
            const SizedBox(width: 6),
            const Text(
              'OFFLINE',
              style: TextStyle(
                  color: AppColors.warning,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.5),
            ),
          ],
        ),
      ),
    );
  }
}

final _pendingCountProvider = StreamProvider<int>((ref) {
  return ref.watch(offlineSyncServiceProvider).pendingCountStream;
});

final _isSyncingProvider = StreamProvider<bool>((ref) {
  return ref.watch(offlineSyncServiceProvider).isSyncingStream;
});

class _OfflineBanner extends ConsumerWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOffline = ref.watch(isOfflineProvider).valueOrNull ?? false;
    final pendingCount = ref.watch(_pendingCountProvider).valueOrNull ?? 0;
    final isSyncing = ref.watch(_isSyncingProvider).valueOrNull ?? false;

    final show = isOffline || pendingCount > 0 || isSyncing;

    final isWarning = isOffline || pendingCount > 0;
    final bgColor = isSyncing
        ? AppColors.primaryColor.withOpacity(0.12)
        : isWarning
            ? AppColors.warning.withOpacity(0.15)
            : AppColors.success.withOpacity(0.12);
    final fgColor = isSyncing
        ? AppColors.primaryColor
        : isWarning
            ? AppColors.warning
            : AppColors.success;

    Widget leading;
    if (isSyncing) {
      leading = SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2, color: fgColor),
      );
    } else {
      leading = Icon(
        isOffline
            ? PhosphorIcons.cloudSlash(PhosphorIconsStyle.bold)
            : PhosphorIcons.cloudCheck(PhosphorIconsStyle.bold),
        color: fgColor,
        size: 14,
      );
    }

    String message;
    if (isSyncing) {
      message =
          'Syncing $pendingCount change${pendingCount == 1 ? '' : 's'}...';
    } else if (isOffline && pendingCount > 0) {
      message =
          'Offline mode \u2014 $pendingCount transaction${pendingCount == 1 ? '' : 's'} saved locally and will auto-sync';
    } else if (isOffline) {
      message = "Offline mode \u2014 Your data is safe locally and will auto-sync";
    } else {
      message = 'All changes synced';
    }

    return AnimatedCrossFade(
      firstChild: const SizedBox(width: double.infinity, height: 0),
      secondChild: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: bgColor,
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                    color: isSyncing
                        ? AppColors.primaryColor
                        : isOffline
                            ? AppColors.danger
                            : AppColors.success,
                    fontSize: 13,
                    fontWeight: FontWeight.bold),
              ),
            ),
            if (isOffline)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: InkWell(
                  onTap: () {
                    FirebaseFirestore.instance.enableNetwork();
                    ref.invalidate(isOfflineProvider);
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'Retry',
                      style: TextStyle(
                          color: AppColors.danger,
                          fontSize: 12,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ),
            if (pendingCount > 0 && !isSyncing && !isOffline)
              GestureDetector(
                onTap: () => ref.read(offlineSyncServiceProvider).forceSync(),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: fgColor.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Sync Now',
                    style: TextStyle(
                        color: fgColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w700),
                  ),
                ),
              ),
          ],
        ),
      ),
      crossFadeState:
          show ? CrossFadeState.showSecond : CrossFadeState.showFirst,
      duration: const Duration(milliseconds: 300),
      sizeCurve: Curves.easeInOut,
    );
  }
}

/// Dismissed only for the current app session — re-evaluating
/// appUpdateStatusProvider (a fresh check per launch) is what makes it
/// reappear on the next open rather than this flag persisting forever.
final _updateBannerDismissedProvider = StateProvider<bool>((ref) => false);

/// Optional-update nudge. Mandatory updates (system_config/app_version's
/// updateRequired: true) are handled separately by the blocking dialog in
/// _AppScaffoldState, not here — this banner is dismissible by design.
class _UpdateBanner extends ConsumerWidget {
  const _UpdateBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(appUpdateStatusProvider).valueOrNull;
    final dismissed = ref.watch(_updateBannerDismissedProvider);
    final show = status != null && !status.updateRequired && !dismissed;

    return AnimatedCrossFade(
      firstChild: const SizedBox(width: double.infinity, height: 0),
      secondChild: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: AppColors.primaryColor.withOpacity(0.12),
        child: Row(
          children: [
            Icon(PhosphorIcons.arrowCircleUp(PhosphorIconsStyle.bold),
                color: AppColors.primaryColor, size: 14),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                status?.updateMessage ?? '',
                style: const TextStyle(
                    color: AppColors.primaryColor,
                    fontSize: 13,
                    fontWeight: FontWeight.bold),
              ),
            ),
            InkWell(
              onTap: () => launchUrl(Uri.parse(playStoreUrl),
                  mode: LaunchMode.externalApplication),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.primaryColor.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Update',
                  style: TextStyle(
                      color: AppColors.primaryColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w800),
                ),
              ),
            ),
            IconButton(
              icon: Icon(PhosphorIcons.x(),
                  size: 14, color: AppColors.primaryColor),
              padding: const EdgeInsets.only(left: 4),
              constraints: const BoxConstraints(),
              onPressed: () => ref
                  .read(_updateBannerDismissedProvider.notifier)
                  .state = true,
            ),
          ],
        ),
      ),
      crossFadeState:
          show ? CrossFadeState.showSecond : CrossFadeState.showFirst,
      duration: const Duration(milliseconds: 300),
      sizeCurve: Curves.easeInOut,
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
                    constraints:
                        const BoxConstraints(minWidth: 18, minHeight: 18),
                    child: Text(
                      unreadCount > 99 ? '99+' : '$unreadCount',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 8,
                          fontWeight: FontWeight.w900),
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
            Positioned(
              top: 80,
              right: 24,
              child: NotificationPanel(
                onClose: () {
                  _overlayEntry?.remove();
                  _overlayEntry = null;
                },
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

class _SmsDetectionBadge extends ConsumerWidget {
  const _SmsDetectionBadge();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendingCount =
        ref.watch(pendingDetectionCountProvider).valueOrNull ?? 0;
    final enabled = ref.watch(smsDetectionEnabledProvider);

    // Detections are auto-added immediately now, so `pendingCount` is
    // normally 0 — this icon is the only way back into the SMS Detection
    // screen (to review/edit/undo auto-added transactions), so it must stay
    // visible whenever detection is enabled, not just while something is
    // stuck pending.
    if (!enabled) return const SizedBox.shrink();

    return InkWell(
      onTap: () => context.push('/sms-detections'),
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
            Icon(PhosphorIcons.chatText(),
                color: AppColors.textMuted, size: 22),
            if (pendingCount > 0)
              Positioned(
                right: -6,
                top: -6,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.warning,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.bgDeep, width: 2),
                  ),
                  constraints:
                      const BoxConstraints(minWidth: 18, minHeight: 18),
                  child: Text(
                    pendingCount > 99 ? '99+' : '$pendingCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 8,
                      fontWeight: FontWeight.w900,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TopBarAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  const _TopBarAction({required this.icon, required this.onTap, this.tooltip});

  @override
  Widget build(BuildContext context) {
    Widget button = InkWell(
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
    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }
    return button;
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

  const _NavItem(
      {required this.icon,
      required this.label,
      required this.isActive,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: isActive
            ? AppColors.primaryColor.withOpacity(0.12)
            : Colors.transparent,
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
                    color:
                        isActive ? AppColors.primaryColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Icon(icon,
                    size: 22,
                    color: isActive
                        ? AppColors.primaryColor
                        : AppColors.textMuted),
                const SizedBox(width: 12),
                Text(label,
                    style: TextStyle(
                      fontSize: 15,
                      color:
                          isActive ? AppColors.textMain : AppColors.textMuted,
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
