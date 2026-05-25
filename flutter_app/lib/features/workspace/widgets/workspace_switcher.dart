import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../providers/workspace_provider.dart';
import '../models/workspace.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'invite_modal.dart';

class WorkspaceSwitcher extends ConsumerWidget {
  const WorkspaceSwitcher({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(workspaceProvider);
    final user = ref.watch(currentUserProvider);

    if (state.loading) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    final activeWorkspace = state.activeWorkspace;
    if (activeWorkspace == null) return const SizedBox.shrink();

    final isPersonal = activeWorkspace.id == user?.uid;

    return InkWell(
      onTap: () => _showWorkspaceMenu(context, ref),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border.withOpacity(0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isPersonal ? PhosphorIcons.user() : PhosphorIcons.buildings(),
              size: 16,
              color: AppColors.primaryColor,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _getWorkspaceName(activeWorkspace, user?.uid, user?.email),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textMain),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(PhosphorIcons.caretDown(), size: 12, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }

  String _getWorkspaceName(Workspace ws, String? userId, String? email) {
    if (ws.id == userId) return 'Personal Workspace';
    if (ws.name == 'Personal Workspace') {
      final member = ws.members[userId] ?? ws.members[email];
      if (member?.invitedByName != null) {
        return "${member!.invitedByName}'s Workspace";
      }
    }
    return ws.name;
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

class WorkspaceMenu extends ConsumerWidget {
  const WorkspaceMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(workspaceProvider);
    final user = ref.watch(currentUserProvider);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Switch Workspace',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain),
              ),
              if (state.activeWorkspace != null)
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (context) => InviteModal(
                        workspaceId: state.activeWorkspaceId!,
                        workspaceName: state.activeWorkspace!.name,
                      ),
                    );
                  },
                  icon: Icon(PhosphorIcons.userPlus(), size: 18),
                  label: const Text('Invite', style: TextStyle(fontWeight: FontWeight.bold)),
                  style: TextButton.styleFrom(foregroundColor: AppColors.primaryColor),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: state.workspaces.length,
              itemBuilder: (context, index) {
                final ws = state.workspaces[index];
                final isActive = ws.id == state.activeWorkspaceId;
                final isPersonal = ws.id == user?.uid;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    onTap: () {
                      ref.read(workspaceProvider.notifier).switchWorkspace(ws.id!);
                      Navigator.pop(context);
                    },
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: isActive ? AppColors.primaryColor : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    tileColor: isActive ? AppColors.primaryColor.withOpacity(0.05) : AppColors.bgDeep,
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isActive ? AppColors.primaryColor : AppColors.border.withOpacity(0.3),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        isPersonal ? PhosphorIcons.user() : PhosphorIcons.buildings(),
                        color: isActive ? Colors.white : AppColors.textMuted,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      isPersonal ? 'Personal Workspace' : ws.name,
                      style: TextStyle(
                        fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
                        color: AppColors.textMain,
                      ),
                    ),
                    subtitle: Text(
                      isPersonal ? 'Your private data' : '${ws.members.length} Members',
                      style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                    trailing: isActive
                        ? Icon(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), color: AppColors.primaryColor)
                        : null,
                  ),
                );
              },
            ),
          ),
          if (state.pendingInvites.isNotEmpty) ...[
            const SizedBox(height: 24),
            Row(
              children: [
                Icon(PhosphorIcons.bell(), size: 16, color: AppColors.primaryColor),
                const SizedBox(width: 8),
                const Text(
                  'Pending Invitations',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textMain),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...state.pendingInvites.map((invite) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.bgDeep,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.primaryColor.withOpacity(0.2)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(invite.workspaceName,
                                style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textMain)),
                            Text('Invited by ${invite.invitedByName}',
                                style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                          ],
                        ),
                      ),
                      ElevatedButton(
                        onPressed: () => ref.read(workspaceProvider.notifier).acceptInvitation(invite),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
                          minimumSize: const Size(60, 32),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        child: const Text('Join', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                )),
          ],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.primaryColor.withOpacity(0.05),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.primaryColor.withOpacity(0.1)),
            ),
            child: Row(
              children: [
                Icon(PhosphorIcons.info(), color: AppColors.primaryColor, size: 20),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'To join a shared workspace, ask the owner to invite you via email.',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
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
