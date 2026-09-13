import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/error_handler.dart';
import '../../sms_detection/models/detected_sms_transaction.dart';
import '../../sms_detection/providers/sms_detection_providers.dart';
import '../../workspace/models/notification_model.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../providers/notification_provider.dart';
import '../providers/invite_provider.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class NotificationPanel extends ConsumerWidget {
  final VoidCallback? onClose;
  const NotificationPanel({super.key, this.onClose});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notificationsAsync = ref.watch(notificationsStreamProvider);
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;

    final panelWidth = screenWidth > 400 ? 360.0 : screenWidth - 32.0;
    final panelMaxHeight = screenHeight * 0.6;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: panelWidth,
        constraints: BoxConstraints(maxHeight: panelMaxHeight),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border.withOpacity(0.3)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.3),
              blurRadius: 30,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: AppColors.border.withOpacity(0.3),
                ),
              ),
            ),
            child: Row(
              children: [
                const Text(
                  'Notifications',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: AppColors.textMain,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () =>
                      ref.read(markAllNotificationsAsReadProvider)(),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primaryColor,
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                  ),
                  child: const Text('Mark all read'),
                ),
              ],
            ),
          ),
          Flexible(
            child: notificationsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(40),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ),
              error: (_, __) => const Padding(
                padding: EdgeInsets.all(40),
                child: Center(
                  child: Text(
                    'Could not load notifications',
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                ),
              ),
              data: (notifications) {
                if (notifications.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            PhosphorIcons.bellSlash(),
                            size: 28,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'No notification right now',
                            style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: notifications.length.clamp(0, 10),
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    color: AppColors.border.withOpacity(0.15),
                    indent: 16,
                    endIndent: 16,
                  ),
                  itemBuilder: (context, index) {
                    final note = notifications[index];
                    return _NotificationTile(note: note, onClose: onClose);
                  },
                );
              },
            ),
          ),
        ],
      ),
    ));
  }
}

class _NotificationTile extends ConsumerStatefulWidget {
  final AppNotification note;
  final VoidCallback? onClose;

  const _NotificationTile({required this.note, this.onClose});

  @override
  ConsumerState<_NotificationTile> createState() => _NotificationTileState();
}

class _NotificationTileState extends ConsumerState<_NotificationTile> {
  bool _isProcessing = false;

  @override
  Widget build(BuildContext context) {
    final note = widget.note;
    final timeStr = _formatTime(note.createdAt);
    final isInvite = note.type == 'workspace_invite' && note.inviteId != null;
    final isSmsDetection = (note.type == 'sms_transaction_added' ||
            note.type == 'sms_transaction_detected') &&
        note.link != null &&
        note.link!.startsWith('sms:');

    return InkWell(
      onTap: () {
        if (!note.read && note.id != null) {
          ref.read(markNotificationAsReadProvider)(note.id!);
        }
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        color: note.read ? Colors.transparent : AppColors.primaryColor.withOpacity(0.03),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 4),
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: note.read ? Colors.transparent : AppColors.primaryColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    note.title,
                    style: TextStyle(
                      fontWeight: note.read ? FontWeight.w600 : FontWeight.w800,
                      fontSize: 13,
                      color: AppColors.textMain,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    note.message,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    timeStr,
                    style: const TextStyle(
                      fontSize: 10,
                      color: AppColors.textMuted,
                    ),
                  ),
                  if (isInvite) _buildInviteActions(note),
                  if (isSmsDetection) _buildSmsActions(note),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInviteActions(AppNotification note) {
    final pendingInvitesAsync = ref.watch(userPendingInvitesProvider);
    return pendingInvitesAsync.when(
      data: (invites) {
        final matching = invites.where((i) => i.id == note.inviteId);
        final invite = matching.isEmpty ? null : matching.first;
        if (invite == null) {
          return const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'This invitation is no longer active.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontStyle: FontStyle.italic),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: _isProcessing
                      ? null
                      : () async {
                          final messenger = ScaffoldMessenger.of(context);
                          setState(() => _isProcessing = true);
                          try {
                            await ref.read(acceptInviteProvider)(invite: invite);
                            ref.read(workspaceProvider.notifier).refresh();
                            if (!note.read && note.id != null) {
                              ref.read(markNotificationAsReadProvider)(note.id!);
                            }
                            widget.onClose?.call();
                            messenger.showSnackBar(
                              const SnackBar(content: Text('Joined workspace!'), backgroundColor: AppColors.success),
                            );
                          } catch (e) {
                            widget.onClose?.call();
                            messenger.showSnackBar(
                              SnackBar(content: Text(ErrorHandler.userFriendlyError(e)), backgroundColor: AppColors.danger),
                            );
                          } finally {
                            if (mounted) setState(() => _isProcessing = false);
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    minimumSize: const Size(0, 34),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: _isProcessing
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Text('Join', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: _isProcessing
                      ? null
                      : () async {
                          final messenger = ScaffoldMessenger.of(context);
                          setState(() => _isProcessing = true);
                          try {
                            await ref.read(declineInviteProvider)(invite: invite);
                            if (!note.read && note.id != null) {
                              ref.read(markNotificationAsReadProvider)(note.id!);
                            }
                            widget.onClose?.call();
                            messenger.showSnackBar(
                              const SnackBar(content: Text('Invitation declined.')),
                            );
                          } catch (e) {
                            widget.onClose?.call();
                            messenger.showSnackBar(
                              SnackBar(content: Text(ErrorHandler.userFriendlyError(e)), backgroundColor: AppColors.danger),
                            );
                          } finally {
                            if (mounted) setState(() => _isProcessing = false);
                          }
                        },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textMain,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    minimumSize: const Size(0, 34),
                    side: BorderSide(color: AppColors.border.withOpacity(0.5)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Decline', style: TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
        );
      },
      loading: () => const Padding(
        padding: EdgeInsets.only(top: 8),
        child: SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)),
      ),
      error: (_, __) => const SizedBox.shrink(),
    );
  }

  Widget _buildSmsActions(AppNotification note) {
    final detectionId = note.link!.substring('sms:'.length);
    final historyAsync = ref.watch(detectionHistoryProvider);
    return historyAsync.when(
      data: (history) {
        final matching =
            history.where((t) => t.id == detectionId && t.status == 'confirmed');
        final txn = matching.isEmpty ? null : matching.first;
        if (txn == null) {
          return const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'This transaction was already removed.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontStyle: FontStyle.italic),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _isProcessing ? null : () => _removeSmsTransaction(note, txn),
              icon: _isProcessing
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.undo, size: 16),
              label: const Text('Remove', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.danger,
                padding: const EdgeInsets.symmetric(vertical: 8),
                minimumSize: const Size(0, 34),
                side: BorderSide(color: AppColors.danger.withOpacity(0.4)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        );
      },
      loading: () => const Padding(
        padding: EdgeInsets.only(top: 8),
        child: SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)),
      ),
      error: (_, __) => const SizedBox.shrink(),
    );
  }

  Future<void> _removeSmsTransaction(AppNotification note, DetectedSmsTransaction txn) async {
    setState(() => _isProcessing = true);
    try {
      await ref.read(removeAutoAddedTransactionProvider)(txn.id);
      if (!note.read && note.id != null) {
        ref.read(markNotificationAsReadProvider)(note.id!);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Transaction removed'), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  String _formatTime(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('MMM d').format(dt);
  }
}
