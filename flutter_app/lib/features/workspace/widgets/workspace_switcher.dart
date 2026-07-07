import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../providers/workspace_provider.dart';
import '../models/workspace.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/utils/error_handler.dart';
import '../../workspace_v2/widgets/invite_modal_v2.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/providers/invite_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../premium/providers/premium_provider.dart';

IconData _getWorkspaceIcon(String iconName) {
  switch (iconName) {
    case 'user':
      return PhosphorIcons.user();
    case 'buildings':
      return PhosphorIcons.buildings();
    case 'house':
      return PhosphorIcons.house();
    case 'briefcase':
      return PhosphorIcons.briefcase();
    case 'users':
      return PhosphorIcons.users();
    case 'heart':
      return PhosphorIcons.heart();
    case 'storefront':
      return PhosphorIcons.storefront();
    case 'bank':
      return PhosphorIcons.bank();
    case 'graduationCap':
      return PhosphorIcons.graduationCap();
    default:
      return PhosphorIcons.buildings();
  }
}

String _getUserRoleName(Workspace ws, String? userId) =>
    RbacHelper.roleDisplayName(ws, userId);

Color _roleColor(String role) => RbacHelper.roleColor(role);

/// Shown directly from the workspace switcher so leaving doesn't require
/// digging into Settings > Workspace first — any non-owner member (viewer,
/// editor, or admin) can leave a workspace they've joined.
Future<void> _confirmLeaveWorkspace(
    BuildContext context, WidgetRef ref, Workspace ws) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('Leave Workspace?',
          style: TextStyle(
              fontWeight: FontWeight.bold, color: AppColors.textMain)),
      content: Text('You will no longer have access to ${ws.name} data.',
          style: const TextStyle(color: AppColors.textMuted)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Stay')),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(foregroundColor: AppColors.danger),
          child: const Text('Leave',
              style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    ),
  );
  if (confirmed != true) return;

  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  try {
    await ref.read(workspaceProvider.notifier).leaveWorkspace(ws.id!);
    navigator.pop();
    messenger.showSnackBar(const SnackBar(
        content: Text('Left workspace'), backgroundColor: AppColors.success));
  } catch (e) {
    navigator.pop();
    messenger.showSnackBar(SnackBar(
        content: Text(ErrorHandler.userFriendlyError(e)),
        backgroundColor: AppColors.danger));
  }
}

class WorkspaceSwitcher extends ConsumerWidget {
  const WorkspaceSwitcher({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(workspaceProvider);
    final user = ref.watch(currentUserProvider);

    if (state.loading) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: AppColors.surface, borderRadius: BorderRadius.circular(12)),
        child: const Center(
            child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }

    final activeWorkspace = state.activeWorkspace;
    if (activeWorkspace == null) {
      return InkWell(
        onTap: () => _showWorkspaceMenu(context, ref),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.bgElevated,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border.withOpacity(0.5)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                    color: AppColors.primaryColor.withOpacity(0.1),
                    shape: BoxShape.circle),
                child: Icon(PhosphorIcons.warningCircle(),
                    size: 14, color: AppColors.warning),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Select Workspace',
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textMain),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Icon(PhosphorIcons.caretDown(),
                  size: 14, color: AppColors.textMuted),
            ],
          ),
        ),
      );
    }

    final isPersonal = activeWorkspace.id == user?.uid;
    final wsIcon = activeWorkspace.icon ?? (isPersonal ? 'user' : 'buildings');
    final userRole = _getUserRoleName(activeWorkspace, user?.uid);
    final roleColor = _roleColor(userRole);

    return InkWell(
      onTap: () => _showWorkspaceMenu(context, ref),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [roleColor.withOpacity(0.12), AppColors.bgElevated],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border.withOpacity(0.5)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                  color: roleColor.withOpacity(0.15), shape: BoxShape.circle),
              child:
                  Icon(_getWorkspaceIcon(wsIcon), size: 14, color: roleColor),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    activeWorkspace.name,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textMain),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(RbacHelper.roleIcon(userRole),
                          size: 9, color: roleColor),
                      const SizedBox(width: 3),
                      Text(
                        userRole,
                        style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: roleColor,
                            letterSpacing: 0.5),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(PhosphorIcons.caretDown(),
                size: 14, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }

  void _showWorkspaceMenu(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => const WorkspaceMenu(),
    );
  }
}

class _InviteMemberAction extends ConsumerWidget {
  final Workspace workspace;
  const _InviteMemberAction({required this.workspace});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPremium = ref.watch(isPremiumProvider);
    final canInvite = isPremium || workspace.members.length < 2;

    return ElevatedButton.icon(
      onPressed: () {
        if (canInvite) {
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (ctx) => InviteModalV2(
              workspaceId: workspace.id!,
              workspaceName: workspace.name,
            ),
          );
        } else {
          Navigator.pop(context); // Close menu
          context.push('/subscription');
        }
      },
      icon: Icon(canInvite ? PhosphorIcons.userPlus() : PhosphorIcons.crown(),
          size: 16),
      label: Text(canInvite ? 'Invite Members' : 'Upgrade to Invite More',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
      style: ElevatedButton.styleFrom(
        backgroundColor:
            canInvite ? AppColors.primaryColor : const Color(0xFFFFD700),
        foregroundColor: canInvite ? Colors.white : Colors.black87,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(vertical: 14),
        elevation: 0,
      ),
    );
  }
}

class WorkspaceMenu extends ConsumerWidget {
  const WorkspaceMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(workspaceProvider);
    final user = ref.watch(currentUserProvider);
    final canInvite = ref.watch(canInviteMoreProvider);
    // Tier limits (canInvite, above) are separate from role permission —
    // a viewer/editor on a free-tier workspace with room for more members
    // would otherwise still see "Invite Members" and hit a Firestore
    // permission-denied error on tap, since only admins/owners can invite.
    final canManageMembers =
        RbacHelper.canManageMembers(ref.watch(workspacePermissionsProvider));

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
              child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Switch Workspace',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textMain,
                      letterSpacing: -0.5)),
              if (state.pendingInvites.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                      color: AppColors.warning.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8)),
                  child: Text('${state.pendingInvites.length} NEW',
                      style: const TextStyle(
                          color: AppColors.warning,
                          fontSize: 10,
                          fontWeight: FontWeight.w900)),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: state.workspaces.length,
              itemBuilder: (context, index) {
                final ws = state.workspaces[index];
                final isActive = ws.id == state.activeWorkspaceId;
                final isPersonal = ws.id == user?.uid;
                final isOwner = ws.ownerId == user?.uid;
                final wsIcon = ws.icon ?? (isPersonal ? 'user' : 'buildings');

                final wsRole = _getUserRoleName(ws, user?.uid);
                final wsRoleColor = _roleColor(wsRole);

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        wsRoleColor.withOpacity(isActive ? 0.16 : 0.08),
                        wsRoleColor.withOpacity(0.02),
                      ],
                    ),
                    border: Border.all(
                        color: isActive
                            ? AppColors.primaryColor
                            : AppColors.border.withOpacity(0.3),
                        width: 1.5),
                  ),
                  child: ListTile(
                    onTap: () {
                      ref
                          .read(workspaceProvider.notifier)
                          .switchWorkspace(ws.id!);
                      Navigator.pop(context);
                    },
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    leading: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: isActive
                            ? AppColors.primaryColor
                            : wsRoleColor.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(_getWorkspaceIcon(wsIcon),
                          color: isActive ? Colors.white : wsRoleColor,
                          size: 20),
                    ),
                    title: Text(ws.name,
                        style: TextStyle(
                            fontWeight:
                                isActive ? FontWeight.w900 : FontWeight.w700,
                            color: AppColors.textMain,
                            fontSize: 15)),
                    subtitle: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                              color: wsRoleColor.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(6)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(RbacHelper.roleIcon(wsRole),
                                  size: 9, color: wsRoleColor),
                              const SizedBox(width: 3),
                              Text(wsRole,
                                  style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: wsRoleColor,
                                      letterSpacing: 0.3)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('${ws.members.length} members',
                            style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textMuted,
                                fontWeight: FontWeight.w500)),
                      ],
                    ),
                    trailing: isOwner
                        ? (isActive
                            ? Icon(
                                PhosphorIcons.checkCircle(
                                    PhosphorIconsStyle.fill),
                                color: AppColors.primaryColor,
                                size: 24)
                            : null)
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isActive) ...[
                                Icon(
                                    PhosphorIcons.checkCircle(
                                        PhosphorIconsStyle.fill),
                                    color: AppColors.primaryColor,
                                    size: 20),
                                const SizedBox(width: 6),
                              ],
                              IconButton(
                                icon: Icon(PhosphorIcons.signOut(),
                                    size: 18, color: AppColors.danger),
                                tooltip: 'Leave workspace',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                onPressed: () =>
                                    _confirmLeaveWorkspace(context, ref, ws),
                              ),
                            ],
                          ),
                  ),
                );
              },
            ),
          ),
          if (canManageMembers &&
              canInvite &&
              state.activeWorkspace != null &&
              state.activeWorkspace!.id != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(
                width: double.infinity,
                child: _InviteMemberAction(workspace: state.activeWorkspace!),
              ),
            ),
          const SizedBox(height: 8),
          if (state.pendingInvites.isNotEmpty) ...[
            const SizedBox(height: 24),
            const Text('Pending Invitations',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textMain)),
            const SizedBox(height: 12),
            ...state.pendingInvites.map((invite) => Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                      color: AppColors.bgElevated,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: AppColors.warning.withOpacity(0.3))),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(invite.workspaceName,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textMain,
                                    fontSize: 14)),
                            Text('From ${invite.invitedByName}',
                                style: const TextStyle(
                                    fontSize: 11, color: AppColors.textMuted)),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              final navigator = Navigator.of(context);
                              try {
                                await ref.read(declineInviteProvider)(
                                    invite: invite);
                                await ref
                                    .read(workspaceProvider.notifier)
                                    .refresh();
                                navigator.pop();
                                messenger.showSnackBar(
                                  const SnackBar(
                                      content: Text('Invitation declined.')),
                                );
                              } catch (e) {
                                navigator.pop();
                                messenger.showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          ErrorHandler.userFriendlyError(e)),
                                      backgroundColor: AppColors.danger),
                                );
                              }
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.textMuted,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 8),
                            ),
                            child: const Text('Decline',
                                style: TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 12)),
                          ),
                          const SizedBox(width: 4),
                          ElevatedButton(
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              final navigator = Navigator.of(context);
                              try {
                                await ref.read(acceptInviteProvider)(
                                    invite: invite);
                                await ref
                                    .read(workspaceProvider.notifier)
                                    .refresh();
                                navigator.pop();
                                messenger.showSnackBar(
                                  const SnackBar(
                                      content: Text('Joined workspace!'),
                                      backgroundColor: AppColors.success),
                                );
                              } catch (e) {
                                navigator.pop();
                                messenger.showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          ErrorHandler.userFriendlyError(e)),
                                      backgroundColor: AppColors.danger),
                                );
                              }
                            },
                            style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryColor,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                                elevation: 0),
                            child: const Text('Join',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900, fontSize: 13)),
                          ),
                        ],
                      ),
                    ],
                  ),
                )),
          ],
        ],
      ),
    );
  }
}
