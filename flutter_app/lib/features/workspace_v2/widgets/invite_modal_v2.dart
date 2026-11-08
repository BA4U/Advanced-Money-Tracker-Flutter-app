import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/error_handler.dart';
import '../../../core/utils/validators.dart';
import '../../../core/services/auth_service.dart';
import '../../premium/providers/premium_provider.dart';
import '../models/permissions.dart';
import '../providers/invite_provider.dart';
import 'permissions_editor.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class InviteModalV2 extends ConsumerStatefulWidget {
  final String workspaceId;
  final String workspaceName;

  const InviteModalV2({
    super.key,
    required this.workspaceId,
    required this.workspaceName,
  });

  @override
  ConsumerState<InviteModalV2> createState() => _InviteModalV2State();
}

class _InviteModalV2State extends ConsumerState<InviteModalV2> {
  final _emailController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;
  bool _permissionsCustomized = false;
  String _role = 'editor';
  late WorkspacePermissionsV2 _customPerms;

  @override
  void initState() {
    super.initState();
    _customPerms = RolePresets.forRole(_role);
  }

  Future<void> _sendInvite() async {
    if (!_formKey.currentState!.validate()) return;

    final targetEmail = _emailController.text.trim().toLowerCase();
    final user = ref.read(currentUserProvider);

    if (targetEmail == user?.email?.toLowerCase()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You cannot invite yourself to your own workspace.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    setState(() => _loading = true);

    try {
      final result = await ref.read(sendInviteV2Provider)(
        workspaceId: widget.workspaceId,
        workspaceName: widget.workspaceName,
        targetEmail: targetEmail,
        role: _role,
        permissions: _customPerms,
      );

      if (mounted) {
        final inviteLink = result['inviteLink'] ??
            'https://app.advancedmoneytracker.com/invite?id=${result['inviteId']}';
        Navigator.pop(context); // Close input modal
        _showInviteSuccessSheet(context, targetEmail, inviteLink);
      }
    } catch (e) {
      if (mounted) {
        // Custom app-thrown exceptions (e.g. "An invite is already pending
        // for this email") are already user-readable, so show them as-is.
        // Anything that looks like a raw backend/Firestore error (the kind
        // a permission-denied write throws) goes through the friendly
        // handler instead of leaking words like "Cloud Firestore" or
        // "PERMISSION_DENIED" to the user.
        final raw = e.toString();
        final looksTechnical = raw.contains('PERMISSION_DENIED') ||
            raw.contains('Firestore') ||
            raw.contains('PlatformException') ||
            raw.contains('FirebaseException') ||
            raw.toLowerCase().contains('permission-denied');
        final message = (e is Exception && !looksTechnical)
            ? raw.replaceFirst('Exception: ', '')
            : ErrorHandler.userFriendlyError(e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showInviteSuccessSheet(BuildContext context, String email, String inviteLink) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border.withOpacity(0.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.success.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 36),
            ),
            const SizedBox(height: 16),
            const Text(
              'Invitation Created!',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.textMain,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Invitation registered for $email.\nYou can share or copy the direct invite link below:',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textMuted,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.bgDeep,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border.withOpacity(0.4)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      inviteLink,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                        fontFamily: 'monospace',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 18, color: AppColors.primaryColor),
                    tooltip: 'Copy Link',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: inviteLink));
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text('Invite link copied to clipboard!'),
                          backgroundColor: AppColors.success,
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: inviteLink));
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text('Invite link copied!'),
                          backgroundColor: AppColors.success,
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy Link'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Share.share(
                        'Join my workspace "${widget.workspaceName}" on Advanced Money Tracker:\n$inviteLink',
                        subject: 'Invitation to ${widget.workspaceName}',
                      );
                    },
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: const Text('Share Link'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done', style: TextStyle(color: AppColors.textMuted)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPro = ref.watch(isProProvider);

    return Container(
      padding: EdgeInsets.fromLTRB(
          24, 24, 24, MediaQuery.of(context).viewInsets.bottom + 32),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border.withOpacity(0.5),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Invite to ${widget.workspaceName}',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textMain,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Set exactly what each member can see and do.',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                autofocus: true,
                maxLength: 50,
                style: const TextStyle(
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  labelText: 'Email Address',
                  hintText: 'user@example.com',
                  counterText: "",
                  prefixIcon: Icon(
                    PhosphorIcons.envelope(),
                    color: AppColors.primaryColor,
                  ),
                ),
                validator: Validators.email,
              ),
              const SizedBox(height: 16),
              const Text(
                'Base Role',
                style: TextStyle(
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _RoleChip(
                      'Admin',
                      'Manage members + full access',
                      _role == 'admin',
                      () => setState(() {
                            _role = 'admin';
                            _customPerms = RolePresets.forRole('admin');
                          })),
                  const SizedBox(width: 8),
                  _RoleChip(
                      'Editor',
                      'Read & write',
                      _role == 'editor',
                      () => setState(() {
                            _role = 'editor';
                            _customPerms = RolePresets.forRole('editor');
                          })),
                  const SizedBox(width: 8),
                  _RoleChip(
                      'Viewer',
                      'Read only',
                      _role == 'viewer',
                      () => setState(() {
                            _role = 'viewer';
                            _customPerms = RolePresets.forRole('viewer');
                          })),
                ],
              ),
              const SizedBox(height: 16),
              PermissionsEditor(
                initialPermissions: _customPerms,
                onChanged: (p) {
                  _customPerms = p;
                  _permissionsCustomized = true;
                },
                enabled: isPro,
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _loading ? null : _sendInvite,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryColor,
                  minimumSize: const Size(double.infinity, 60),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  elevation: 0,
                ),
                child: _loading
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text(
                        'Send Invitation',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  final String label;
  final String desc;
  final bool isSelected;
  final VoidCallback onTap;

  const _RoleChip(this.label, this.desc, this.isSelected, this.onTap);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.primaryColor.withOpacity(0.1)
                : Colors.transparent,
            border: Border.all(
              color: isSelected
                  ? AppColors.primaryColor
                  : AppColors.border.withOpacity(0.3),
              width: 1.5,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color:
                      isSelected ? AppColors.primaryColor : AppColors.textMain,
                ),
              ),
              Text(
                desc,
                style: const TextStyle(
                  fontSize: 9,
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
