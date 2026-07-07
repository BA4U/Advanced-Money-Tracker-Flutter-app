import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/error_handler.dart';
import '../models/workspace.dart';
import '../providers/workspace_provider.dart';
import '../../workspace_v2/providers/invite_provider.dart';

class PendingInviteCard extends ConsumerStatefulWidget {
  final WorkspaceInvite invite;
  final bool showJoinButton;
  
  const PendingInviteCard({
    super.key, 
    required this.invite,
    this.showJoinButton = true,
  });

  @override
  ConsumerState<PendingInviteCard> createState() => _PendingInviteCardState();
}

class _PendingInviteCardState extends ConsumerState<PendingInviteCard> {
  bool _isProcessing = false;
  String? _statusText;

  Future<void> _handleAccept() async {
    if (_isProcessing) return;
    setState(() {
      _isProcessing = true;
      _statusText = 'Joining...';
    });

    try {
      await ref.read(acceptInviteProvider)(invite: widget.invite);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Joined workspace successfully!'),
              backgroundColor: AppColors.success),
        );
        ref.read(workspaceProvider.notifier).refresh();
        // If we are in a modal/bottom sheet, close it
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _statusText = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(ErrorHandler.userFriendlyError(e)),
              backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _handleDecline() async {
    if (_isProcessing) return;
    setState(() {
      _isProcessing = true;
      _statusText = 'Declining...';
    });

    try {
      await ref.read(declineInviteProvider)(invite: widget.invite);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invitation declined.')),
        );
        ref.read(workspaceProvider.notifier).refresh();
        setState(() {
          _isProcessing = false;
          _statusText = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _statusText = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(ErrorHandler.userFriendlyError(e)),
              backgroundColor: AppColors.danger),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: AppColors.bgElevated,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.warning.withOpacity(0.3))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.invite.workspaceName,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.textMain,
                        fontSize: 14)),
                Text('From ${widget.invite.invitedByName}',
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textMuted)),
              ],
            ),
          ),
          if (_statusText != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_statusText!,
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: AppColors.warning)),
                  const SizedBox(width: 8),
                  const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: AppColors.warning)),
                ],
              ),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: _handleDecline,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.textMuted,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  child: const Text('Decline',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                ),
                if (widget.showJoinButton) ...[
                  const SizedBox(width: 4),
                  ElevatedButton(
                    onPressed: _handleAccept,
                    style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryColor,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        elevation: 0),
                    child: const Text('Join',
                        style:
                            TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}
