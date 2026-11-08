import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/constants/firebase_constants.dart';
import '../../../core/utils/error_handler.dart';
import '../models/workspace.dart';
import '../providers/workspace_provider.dart';
import '../../workspace_v2/providers/invite_provider.dart';

class InviteAcceptScreen extends ConsumerStatefulWidget {
  final String inviteId;
  const InviteAcceptScreen({super.key, required this.inviteId});

  @override
  ConsumerState<InviteAcceptScreen> createState() => _InviteAcceptScreenState();
}

class _InviteAcceptScreenState extends ConsumerState<InviteAcceptScreen> {
  bool _loading = true;
  WorkspaceInvite? _invite;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchInvite();
  }

  Future<void> _fetchInvite() async {
    try {
      final user = ref.read(currentUserProvider);
      if (user == null) {
        setState(() {
          _error = "Please sign in to your account first to view and accept this invitation.";
          _loading = false;
        });
        return;
      }

      final doc = await ref.read(firestoreServiceProvider).db
          .collection(FirebaseConstants.workspaceInvitesCollection)
          .doc(widget.inviteId)
          .get();

      if (!doc.exists) {
        setState(() {
          _error = "This invitation link is invalid or the invitation was cancelled. Please ask the workspace owner to send a new invitation.";
          _loading = false;
        });
        return;
      }

      final invite = WorkspaceInvite.fromMap(doc.data() ?? <String, dynamic>{}, doc.id);
      if (invite.status != 'pending') {
        final statusText = invite.status == 'accepted'
            ? 'already accepted. If you were trying to join, you may already be a member.'
            : '${invite.status}. Please ask the workspace owner to send a new invitation.';
        setState(() {
          _error = "This invitation has been $statusText";
          _loading = false;
        });
        return;
      }

      setState(() {
        _invite = invite;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = ErrorHandler.userFriendlyError(e);
        _loading = false;
      });
    }
  }

  Future<void> _acceptInvite() async {
    if (_invite == null) return;
    setState(() => _loading = true);

    try {
      await ref.read(acceptInviteProvider)(invite: _invite!);
      await ref.read(workspaceProvider.notifier).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Welcome to the workspace!'), backgroundColor: AppColors.success),
        );
        context.go('/');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = ErrorHandler.userFriendlyError(e);
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: _loading
              ? const CircularProgressIndicator(color: AppColors.primaryColor)
              : _error != null
                  ? _buildErrorState()
                  : _buildInviteCard(),
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    final user = ref.watch(currentUserProvider);
    final isNotSignedIn = user == null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          isNotSignedIn
              ? PhosphorIcons.signIn(PhosphorIconsStyle.fill)
              : PhosphorIcons.warningCircle(PhosphorIconsStyle.fill),
          size: 64,
          color: isNotSignedIn ? AppColors.primaryColor : AppColors.danger,
        ),
        const SizedBox(height: 16),
        Text(
          isNotSignedIn ? 'Sign In Required' : 'Invitation Error',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textMain),
        ),
        const SizedBox(height: 8),
        Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted)),
        const SizedBox(height: 32),
        ElevatedButton(
          onPressed: () => context.go(isNotSignedIn ? '/login' : '/'),
          child: Text(isNotSignedIn ? 'Sign In to Accept' : 'Go to Dashboard'),
        ),
      ],
    );
  }

  Widget _buildInviteCard() {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: AppColors.border.withOpacity(0.1)),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 20, offset: const Offset(0, 10)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: AppColors.primaryColor.withOpacity(0.1), shape: BoxShape.circle),
            child: Icon(PhosphorIcons.usersThree(PhosphorIconsStyle.fill), size: 40, color: AppColors.primaryColor),
          ),
          const SizedBox(height: 24),
          Text('Team Invitation', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.textMain, letterSpacing: -0.5)),
          const SizedBox(height: 12),
          RichText(
            textAlign: TextAlign.center,
            text: TextSpan(
              style: TextStyle(color: AppColors.textMuted, fontSize: 16, height: 1.5),
              children: [
                TextSpan(text: _invite!.invitedByName, style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textMain)),
                const TextSpan(text: ' has invited you to join '),
                TextSpan(text: _invite!.workspaceName, style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textMain)),
                const TextSpan(text: ' as an '),
                TextSpan(text: _invite!.role.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryColor)),
                const TextSpan(text: '.'),
              ],
            ),
          ),
          const SizedBox(height: 40),
          ElevatedButton(
            onPressed: _acceptInvite,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryColor,
              minimumSize: const Size(double.infinity, 60),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            child: const Text('Accept & Join Workspace', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => context.go('/'),
            child: const Text('Not now', style: TextStyle(color: AppColors.textMuted)),
          ),
        ],
      ),
    );
  }
}
