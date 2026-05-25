import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../providers/workspace_provider.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class InviteModal extends ConsumerStatefulWidget {
  final String workspaceId;
  final String workspaceName;
  const InviteModal({super.key, required this.workspaceId, required this.workspaceName});

  @override
  ConsumerState<InviteModal> createState() => _InviteModalState();
}

class _InviteModalState extends ConsumerState<InviteModal> {
  final _emailController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;
  String _role = 'editor';

  Future<void> _sendInvite() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    try {
      final firestore = ref.read(firestoreServiceProvider);
      
      // Create invite document with auto-generated ID
      await firestore.db.collection('workspace_invites').add({
        'workspaceId': widget.workspaceId,
        'workspaceName': widget.workspaceName,
        'email': _emailController.text.trim().toLowerCase(),
        'role': _role,
        'invitedBy': user.uid,
        'invitedByName': user.displayName ?? user.email ?? 'User',
        'status': 'pending',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invite sent successfully!'), backgroundColor: AppColors.success),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(24, 24, 24, MediaQuery.of(context).viewInsets.bottom + 32),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border.withOpacity(0.5), borderRadius: BorderRadius.circular(2))),
            ),
            const SizedBox(height: 24),
            Text('Invite to ${widget.workspaceName}', 
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.textMain, letterSpacing: -0.5)),
            const SizedBox(height: 8),
            const Text('Share your financial workspace with others.', style: TextStyle(color: AppColors.textMuted, fontSize: 14)),
            const SizedBox(height: 32),
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                labelText: 'Email Address',
                hintText: 'user@example.com',
                prefixIcon: Icon(PhosphorIcons.envelope(), color: AppColors.primaryColor),
              ),
              validator: (v) => (v == null || !v.contains('@')) ? 'Invalid email' : null,
            ),
            const SizedBox(height: 24),
            const Text('Assign Role', style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 12),
            Row(
              children: [
                _RoleOption(
                  label: 'Editor',
                  desc: 'Can add/edit data',
                  isSelected: _role == 'editor',
                  onTap: () => setState(() => _role = 'editor'),
                ),
                const SizedBox(width: 12),
                _RoleOption(
                  label: 'Viewer',
                  desc: 'Can only view',
                  isSelected: _role == 'viewer',
                  onTap: () => setState(() => _role = 'viewer'),
                ),
              ],
            ),
            const SizedBox(height: 40),
            ElevatedButton(
              onPressed: _loading ? null : _sendInvite,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor,
                minimumSize: const Size(double.infinity, 60),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                elevation: 0,
              ),
              child: _loading
                  ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Text('Send Invitation', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoleOption extends StatelessWidget {
  final String label;
  final String desc;
  final bool isSelected;
  final VoidCallback onTap;

  const _RoleOption({required this.label, required this.desc, required this.isSelected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primaryColor.withOpacity(0.05) : Colors.transparent,
            border: Border.all(color: isSelected ? AppColors.primaryColor : AppColors.border.withOpacity(0.3), width: 2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: isSelected ? AppColors.primaryColor : AppColors.textMain, fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 4),
              Text(desc, style: const TextStyle(color: AppColors.textMuted, fontSize: 10)),
            ],
          ),
        ),
      ),
    );
  }
}
