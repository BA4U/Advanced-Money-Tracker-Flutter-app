import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../providers/workspace_provider.dart';
import '../../services/workspace_service.dart';
import '../../services/email_invitation_service.dart';

class WorkspaceManagerScreen extends StatefulWidget {
  const WorkspaceManagerScreen({Key? key}) : super(key: key);

  @override
  _WorkspaceManagerScreenState createState() => _WorkspaceManagerScreenState();
}

class _WorkspaceManagerScreenState extends State<WorkspaceManagerScreen> {
  final _emailController = TextEditingController();
  String _selectedRole = 'Editor';
  bool _isSending = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  void _showInviteModal(BuildContext context, String workspaceId) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
            left: 16,
            right: 16,
            top: 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Invite Member', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              TextField(
                controller: _emailController,
                decoration: const InputDecoration(
                  labelText: 'Email Address',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.emailAddress,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                value: _selectedRole,
                decoration: const InputDecoration(
                  labelText: 'Role',
                  border: OutlineInputBorder(),
                ),
                items: ['Admin', 'Editor', 'Viewer'].map((role) {
                  return DropdownMenuItem(
                    value: role,
                    child: Text(role),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedRole = val);
                },
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isSending ? null : () => _sendInvite(workspaceId),
                  child: _isSending 
                      ? const CircularProgressIndicator() 
                      : const Text('Send Invitation'),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }

  Future<void> _sendInvite(String workspaceId) async {
    if (_emailController.text.isEmpty) return;

    setState(() => _isSending = true);
    
    try {
      final workspaceService = WorkspaceService();
      final token = await workspaceService.createInvitation(
        workspaceId, 
        _emailController.text.trim(), 
        _selectedRole,
      );

      if (token != null) {
        final currentUser = FirebaseAuth.instance.currentUser;
        
        // This link would be intercepted by Firebase Dynamic Links or standard App Links
        final inviteLink = 'https://advancedmoneytracker.page.link/invite?token=$token';

        final success = await EmailInvitationService.sendInvitationEmail(
          toEmail: _emailController.text.trim(),
          roleName: _selectedRole,
          inviteLink: inviteLink,
          inviterName: currentUser?.displayName ?? currentUser?.email ?? 'A user',
        );

        if (success) {
          if (mounted) {
            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Invitation sent successfully!')),
            );
          }
        } else {
          throw Exception('Email JS failed');
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to send invitation.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspaceProvider = context.watch<WorkspaceProvider>();
    final currentWorkspace = workspaceProvider.currentWorkspace;
    final currentUser = FirebaseAuth.instance.currentUser;

    if (workspaceProvider.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (currentWorkspace == null) {
      return const Scaffold(body: Center(child: Text('No workspace found.')));
    }

    final isOwner = currentWorkspace.ownerId == currentUser?.uid;
    final currentUserRole = currentUser != null ? currentWorkspace.getRole(currentUser.uid) : null;
    final canManageMembers = isOwner || currentUserRole == 'Admin';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Workspace Settings'),
      ),
      body: Column(
        children: [
          ListTile(
            title: const Text('Current Workspace'),
            subtitle: Text(currentWorkspace.name),
            trailing: isOwner ? const Chip(label: Text('Owner')) : null,
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Members', style: Theme.of(context).textTheme.titleMedium),
                if (canManageMembers)
                  TextButton.icon(
                    onPressed: () => _showInviteModal(context, currentWorkspace.workspaceId),
                    icon: const Icon(Icons.person_add),
                    label: const Text('Invite'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: currentWorkspace.members.length,
              itemBuilder: (context, index) {
                final userId = currentWorkspace.members.keys.elementAt(index);
                final role = currentWorkspace.members[userId];
                
                // In a real app, you'd fetch the user's name/email from a users collection
                // For now, we display the ID or 'You'
                final isMe = userId == currentUser?.uid;
                final displayName = isMe ? 'You ($userId)' : userId;

                return ListTile(
                  leading: CircleAvatar(child: Text(role![0])),
                  title: Text(displayName),
                  subtitle: Text(role),
                  trailing: canManageMembers && !isMe 
                    ? IconButton(
                        icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                        onPressed: () {
                          // Implement remove member logic here
                        },
                      )
                    : null,
                );
              },
            ),
          )
        ],
      ),
    );
  }
}
