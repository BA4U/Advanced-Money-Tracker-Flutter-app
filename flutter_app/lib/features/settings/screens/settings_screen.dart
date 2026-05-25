import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:io';

import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/constants/firebase_constants.dart';
import '../../../core/constants/app_constants.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace/models/workspace.dart';
import '../../transactions/models/category_type.dart';
import '../../transactions/providers/category_provider.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth_api;

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _nameController = TextEditingController();
  final _apiKeyController = TextEditingController();
  
  String _currency = 'INR';
  String _language = 'en';
  bool _budgetAlerts = true;
  double _monthlySavingsGoal = 0;
  double _monthlyEarningGoal = 0;
  String? _photoURL;
  bool _loading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final prefs = await SharedPreferences.getInstance();
    final firestore = ref.read(firestoreServiceProvider);
    
    try {
      final doc = await firestore.userDoc(user.uid).get();
      final data = doc.data() ?? {};

      setState(() {
        _nameController.text = data['displayName'] as String? ?? user.displayName ?? '';
        _apiKeyController.text = prefs.getString('gemini_api_key') ?? '';
        _currency = data['currency'] as String? ?? 'INR';
        _language = data['language'] as String? ?? 'en';
        _budgetAlerts = data['budgetAlerts'] as bool? ?? true;
        _monthlySavingsGoal = (data['monthlySavingsGoal'] as num?)?.toDouble() ?? 0;
        _monthlyEarningGoal = (data['monthlyEarningGoal'] as num?)?.toDouble() ?? 0;
        _photoURL = data['photoURL'] as String?;
        _loading = false;
      });
    } catch (e) {
      setState(() => _loading = false);
    }
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(source: ImageSource.gallery, imageQuality: 50);
    
    if (image != null) {
      // In a real app, you'd upload this to Firebase Storage. 
      // For now, we'll convert to base64 to match web's "result as string" behavior if needed, 
      // or just simulate the update.
      final bytes = await image.readAsBytes();
      final base64Image = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      
      setState(() => _photoURL = base64Image);
      await _saveProfileUpdate({'photoURL': base64Image});
    }
  }

  Future<void> _saveProfileUpdate(Map<String, dynamic> updates) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    try {
      await ref.read(firestoreServiceProvider).userDoc(user.uid).update(updates);
      if (updates.containsKey('displayName')) {
        await auth_api.FirebaseAuth.instance.currentUser?.updateDisplayName(updates['displayName']);
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Update failed: $e')));
    }
  }

  Future<void> _saveAllSettings() async {
    setState(() => _isSaving = true);
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final firestore = ref.read(firestoreServiceProvider);
    final prefs = await SharedPreferences.getInstance();

    try {
      await firestore.userDoc(user.uid).update({
        'displayName': _nameController.text.trim(),
        'currency': _currency,
        'language': _language,
        'budgetAlerts': _budgetAlerts,
        'monthlySavingsGoal': _monthlySavingsGoal,
        'monthlyEarningGoal': _monthlyEarningGoal,
      });

      await prefs.setString('gemini_api_key', _apiKeyController.text.trim());

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Settings saved successfully'), backgroundColor: AppColors.success),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _nameController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      appBar: AppBar(
        title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.w800)),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          labelColor: AppColors.primaryColor,
          unselectedLabelColor: AppColors.textMuted,
          indicatorColor: AppColors.primaryColor,
          tabs: [
            Tab(text: 'Profile', icon: Icon(PhosphorIcons.user(), size: 20)),
            Tab(text: 'Preferences', icon: Icon(PhosphorIcons.sliders(), size: 20)),
            Tab(text: 'Workspace', icon: Icon(PhosphorIcons.users(), size: 20)),
            Tab(text: 'Categories', icon: Icon(PhosphorIcons.tag(), size: 20)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _ProfileTab(
            nameController: _nameController,
            photoURL: _photoURL,
            onPickImage: _pickImage,
            onSave: () => _saveProfileUpdate({'displayName': _nameController.text.trim()}),
          ),
          _PreferencesTab(
            currency: _currency,
            language: _language,
            budgetAlerts: _budgetAlerts,
            apiKeyController: _apiKeyController,
            onCurrencyChanged: (v) => setState(() => _currency = v!),
            onLanguageChanged: (v) => setState(() => _language = v!),
            onBudgetAlertsChanged: (v) => setState(() => _budgetAlerts = v),
            onSave: _saveAllSettings,
            isSaving: _isSaving,
          ),
          const _WorkspaceTab(),
          const _CategoriesTab(),
        ],
      ),
    );
  }
}

class _ProfileTab extends StatelessWidget {
  final TextEditingController nameController;
  final String? photoURL;
  final VoidCallback onPickImage;
  final VoidCallback onSave;

  const _ProfileTab({
    required this.nameController,
    this.photoURL,
    required this.onPickImage,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final user = auth_api.FirebaseAuth.instance.currentUser;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Center(
            child: Stack(
              children: [
                CircleAvatar(
                  radius: 60,
                  backgroundColor: AppColors.primaryColor.withOpacity(0.1),
                  backgroundImage: photoURL != null 
                    ? (photoURL!.startsWith('data') 
                        ? MemoryImage(base64Decode(photoURL!.split(',').last)) 
                        : NetworkImage(photoURL!) as ImageProvider)
                    : null,
                  child: photoURL == null
                    ? Text(nameController.text.isNotEmpty ? nameController.text[0].toUpperCase() : 'U',
                        style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold, color: AppColors.primaryColor))
                    : null,
                ),
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: GestureDetector(
                    onTap: onPickImage,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(color: AppColors.primaryColor, shape: BoxShape.circle),
                      child: Icon(PhosphorIcons.camera(), color: Colors.white, size: 20),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
          _buildTextField(
            controller: nameController,
            label: 'Display Name',
            icon: PhosphorIcons.user(),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border.withOpacity(0.3)),
            ),
            child: Row(
              children: [
                Icon(PhosphorIcons.envelope(), color: AppColors.textMuted, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Email Address', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                      Text(user?.email ?? '', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textMain)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onSave,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: const Text('Update Profile', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                if (user?.email != null) {
                  await auth_api.FirebaseAuth.instance.sendPasswordResetEmail(email: user!.email!);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password reset email sent!')));
                }
              },
              icon: Icon(PhosphorIcons.lockKey()),
              label: const Text('Reset Password'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                side: const BorderSide(color: AppColors.border),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({required TextEditingController controller, required String label, required IconData icon}) {
    return TextFormField(
      controller: controller,
      style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: AppColors.textMuted, size: 20),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        filled: true,
        fillColor: AppColors.surface,
      ),
    );
  }
}

class _PreferencesTab extends StatelessWidget {
  final String currency;
  final String language;
  final bool budgetAlerts;
  final TextEditingController apiKeyController;
  final ValueChanged<String?> onCurrencyChanged;
  final ValueChanged<String?> onLanguageChanged;
  final ValueChanged<bool> onBudgetAlertsChanged;
  final VoidCallback onSave;
  final bool isSaving;

  const _PreferencesTab({
    required this.currency,
    required this.language,
    required this.budgetAlerts,
    required this.apiKeyController,
    required this.onCurrencyChanged,
    required this.onLanguageChanged,
    required this.onBudgetAlertsChanged,
    required this.onSave,
    required this.isSaving,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Regional & AI', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.primaryColor)),
          const SizedBox(height: 16),
          _buildDropdown(
            label: 'Primary Currency',
            value: currency,
            icon: PhosphorIcons.currencyDollar(),
            items: AppConstants.currencies.map((c) => DropdownMenuItem(
              value: c,
              child: Text('${AppConstants.currencySymbols[c] ?? c} - $c'),
            )).toList(),
            onChanged: onCurrencyChanged,
          ),
          const SizedBox(height: 16),
          _buildDropdown(
            label: 'App Language',
            value: language,
            icon: PhosphorIcons.translate(),
            items: AppConstants.languages.map((l) => DropdownMenuItem(
              value: l,
              child: Text(AppConstants.languageNames[l] ?? l),
            )).toList(),
            onChanged: onLanguageChanged,
          ),
          const SizedBox(height: 24),
          const Text('AI Configuration', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.primaryColor)),
          const SizedBox(height: 16),
          TextFormField(
            controller: apiKeyController,
            obscureText: true,
            style: const TextStyle(color: AppColors.textMain),
            decoration: InputDecoration(
              labelText: 'Gemini API Key',
              prefixIcon: Icon(PhosphorIcons.key(), color: AppColors.textMuted),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              filled: true,
              fillColor: AppColors.surface,
              hintText: 'Enter your API key...',
            ),
          ),
          const SizedBox(height: 24),
          SwitchListTile(
            title: const Text('Smart Budget Alerts', style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w600)),
            subtitle: const Text('Receive notifications when nearing budget limits', style: TextStyle(fontSize: 12)),
            value: budgetAlerts,
            onChanged: onBudgetAlertsChanged,
            activeColor: AppColors.primaryColor,
            contentPadding: EdgeInsets.zero,
          ),
          const SizedBox(height: 40),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: isSaving ? null : onSave,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: isSaving 
                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Text('Save Preferences', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDropdown({required String label, required String value, required IconData icon, required List<DropdownMenuItem<String>> items, required ValueChanged<String?> onChanged}) {
    return DropdownButtonFormField<String>(
      value: value,
      items: items,
      onChanged: onChanged,
      dropdownColor: AppColors.surface,
      style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: AppColors.textMuted, size: 20),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        filled: true,
        fillColor: AppColors.surface,
      ),
    );
  }
}

class _WorkspaceTab extends ConsumerWidget {
  const _WorkspaceTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspaceState = ref.watch(workspaceProvider);
    final activeWs = workspaceState.activeWorkspace;
    final user = ref.watch(currentUserProvider);

    if (workspaceState.loading) return const Center(child: CircularProgressIndicator());
    if (activeWs == null) return const Center(child: Text('No active workspace found', style: TextStyle(color: AppColors.textMuted)));

    final isOwner = activeWs.ownerId == user?.uid;
    final userRole = activeWs.members[user?.uid]?.role ?? 'viewer';
    final isAdmin = isOwner || userRole == 'admin';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [AppColors.primaryColor, AppColors.primaryColor.withOpacity(0.7)]),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Icon(PhosphorIcons.buildings(), color: Colors.white, size: 32),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(activeWs.name, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                      Text(isOwner ? 'Owner' : userRole.toUpperCase(), style: TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 13)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Team Members', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
              if (isAdmin)
                TextButton.icon(
                  onPressed: () => _showInviteModal(context, ref, activeWs.id!),
                  icon: Icon(PhosphorIcons.userPlus()),
                  label: const Text('Invite'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          ...activeWs.members.entries.map((entry) {
            final member = entry.value;
            final isTargetOwner = entry.key == activeWs.ownerId;
            final isSelf = entry.key == user?.uid;

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border.withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: AppColors.bgElevated,
                    child: Text(member.displayName?[0].toUpperCase() ?? 'U', style: const TextStyle(color: AppColors.textMain)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(member.displayName ?? member.email, style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textMain)),
                        Text(member.role.toUpperCase(), style: const TextStyle(fontSize: 10, color: AppColors.textMuted, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                if (isAdmin && !isTargetOwner && !isSelf)
                  PopupMenuButton<String>(
                    icon: Icon(PhosphorIcons.dotsThreeVertical(), color: AppColors.textMuted),
                    tooltip: 'Member Options',
                    onSelected: (value) {
                      if (value == 'remove') {
                        _removeMember(context, ref, activeWs.id!, entry.key);
                      } else {
                        ref.read(workspaceProvider.notifier).updateMemberRole(activeWs.id!, entry.key, value);
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(value: 'admin', child: Text('Promote to Admin')),
                      const PopupMenuItem(value: 'editor', child: Text('Make Editor')),
                      const PopupMenuItem(value: 'viewer', child: Text('Make Viewer')),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'remove', 
                        child: Row(
                          children: [
                            Icon(PhosphorIcons.userMinus(), color: AppColors.danger, size: 18),
                            const SizedBox(width: 8),
                            const Text('Remove from Team', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold)),
                          ],
                        )
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  void _showInviteModal(BuildContext context, WidgetRef ref, String workspaceId) {
    final emailController = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: const BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Invite Member', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textMain)),
              const SizedBox(height: 24),
              TextField(
                controller: emailController,
                decoration: InputDecoration(
                  labelText: 'Email Address',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () async {
                  final email = emailController.text.trim().toLowerCase();
                  if (email.isEmpty) return;
                  
                  final user = ref.read(currentUserProvider);
                  if (user == null) return;
                  
                  try {
                    await FirebaseFirestore.instance.collection('workspace_invites').add({
                      'workspaceId': workspaceId,
                      'workspaceName': 'Shared Workspace',
                      'email': email,
                      'role': 'editor',
                      'invitedBy': user.uid,
                      'invitedByName': user.displayName ?? user.email?.split('@')[0] ?? 'User',
                      'status': 'pending',
                      'createdAt': DateTime.now().millisecondsSinceEpoch,
                    });
                    
                    if (context.mounted) {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Invitation sent successfully!'), backgroundColor: AppColors.success),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Failed to send invite: $e'), backgroundColor: AppColors.danger),
                      );
                    }
                  }
                },
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 56),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: const Text('Send Invitation'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _removeMember(BuildContext context, WidgetRef ref, String workspaceId, String userId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove Member?'),
        content: const Text('Are you sure you want to remove this member?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(workspaceProvider.notifier).removeMember(workspaceId, userId);
    }
  }
}

class _CategoriesTab extends ConsumerWidget {
  const _CategoriesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(categoryTypesProvider);

    return categoriesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (categories) => ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Custom Categories', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
              IconButton(
                icon: Icon(PhosphorIcons.plusCircle(), color: AppColors.primaryColor),
                onPressed: () => _showAddCategoryModal(context, ref),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (categories.isEmpty)
            Center(
              child: Column(
                children: [
                  const SizedBox(height: 40),
                  const Text('No custom categories yet', style: TextStyle(color: AppColors.textMuted)),
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: () => _initializeDefaultCategories(ref),
                    icon: Icon(PhosphorIcons.sparkle()),
                    label: const Text('Load Default Categories'),
                  ),
                ],
              ),
            ),
          ...categories.map((cat) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(backgroundColor: Color(int.parse(cat.color.replaceAll('#', '0xFF'))), radius: 8),
            title: Text(cat.name, style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textMain)),
            subtitle: Text(cat.transactionType.toUpperCase(), style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
            trailing: IconButton(
              icon: Icon(PhosphorIcons.trash(), size: 20, color: AppColors.textMuted),
              onPressed: () => FirebaseFirestore.instance.collection('categoryTypes').doc(cat.id).delete(),
            ),
          )),
        ],
      ),
    );
  }

  void _initializeDefaultCategories(WidgetRef ref) async {
    final user = ref.read(currentUserProvider);
    final workspaceId = ref.read(activeWorkspaceProvider) ?? user?.uid;
    if (workspaceId == null) return;

    final defaults = [
      {'name': 'Need', 'color': '#EF4444', 'transactionType': 'expense'},
      {'name': 'Want', 'color': '#F59E0B', 'transactionType': 'expense'},
      {'name': 'Savings', 'color': '#3B82F6', 'transactionType': 'expense'},
      {'name': 'Investment', 'color': '#10B981', 'transactionType': 'expense'},
      {'name': 'Salary', 'color': '#10B981', 'transactionType': 'income'},
      {'name': 'Freelance', 'color': '#8B5CF6', 'transactionType': 'income'},
      {'name': 'Other', 'color': '#64748B', 'transactionType': 'income'},
    ];

    for (final cat in defaults) {
      await FirebaseFirestore.instance.collection('categoryTypes').add({
        ...cat,
        'userId': workspaceId,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  void _showAddCategoryModal(BuildContext context, WidgetRef ref) {
    final nameController = TextEditingController();
    String type = 'expense';
    String color = '#3B82F6';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: const BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('New Category', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                const SizedBox(height: 24),
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: 'Category Name',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  value: type,
                  items: const [
                    DropdownMenuItem(value: 'expense', child: Text('Expense')),
                    DropdownMenuItem(value: 'income', child: Text('Income')),
                  ],
                  onChanged: (v) => setModalState(() => type = v!),
                  decoration: InputDecoration(border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () async {
                    if (nameController.text.isEmpty) return;
                    final user = ref.read(currentUserProvider);
                    final workspaceId = ref.read(activeWorkspaceProvider) ?? user?.uid;

                    await FirebaseFirestore.instance.collection('categoryTypes').add({
                      'name': nameController.text.trim(),
                      'transactionType': type,
                      'color': color,
                      'userId': workspaceId,
                      'createdAt': DateTime.now().millisecondsSinceEpoch,
                    });
                    Navigator.pop(context);
                  },
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 56),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: const Text('Create Category'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
