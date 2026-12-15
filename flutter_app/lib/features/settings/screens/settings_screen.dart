import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/guided_spotlight_overlay.dart'
    show showWalkthroughProvider;
import '../../../core/widgets/app_scaffold.dart'
    show unsavedChangesGuardProvider;
import '../../../core/services/auth_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/constants/firebase_constants.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/router/app_router.dart' show rootNavigatorKey;
import '../../../core/services/secure_storage_service.dart';
import '../../../core/services/app_lock_service.dart';
import '../../../core/services/local_notification_service.dart';
import '../../../core/services/in_app_review_service.dart';
import '../../../core/providers/locale_provider.dart';
import '../../../core/utils/l10n_ext.dart';
import '../../../core/utils/error_handler.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../premium/open_paywall.dart';
import '../../workspace/widgets/member_avatar.dart';
import '../../workspace/models/workspace.dart';
import '../../workspace_v2/widgets/invite_modal_v2.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/providers/invite_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../workspace/widgets/pending_invite_card.dart';
import '../../activity_logs/screens/activity_logs_screen.dart';
import '../../transactions/models/category_type.dart';
import '../../sms_detection/providers/sms_detection_providers.dart';
import '../../sms_detection/widgets/battery_optimization_dialog.dart';
import 'package:go_router/go_router.dart';
import '../../transactions/providers/category_provider.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth_api;
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_tts/flutter_tts.dart' hide ErrorHandler;
import '../widgets/fresh_start_dialog.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

/// Wraps [child] in a tap handler only when [onTap] is non-null — avoids a
/// GestureDetector that silently swallows taps and does nothing when a user
/// lacks permission, which feels like the app is broken rather than just
/// not offering that action to them.
class _MaybeTappable extends StatelessWidget {
  final VoidCallback? onTap;
  final Widget child;
  const _MaybeTappable({required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    if (onTap == null) return child;
    return GestureDetector(onTap: onTap, child: child);
  }
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _nameController = TextEditingController();
  final _aboutMeController = TextEditingController();
  final _apiKeyController = TextEditingController();
  final _aboutMeKey = GlobalKey();

  String _currency = 'INR';
  String _language = 'en';
  int _monthlyCycleStart = 1;
  bool _showProjections = false;
  bool _budgetAlerts = true;
  bool _smartAdvisor = false;
  double _monthlySavingsGoal = 0;
  double _monthlyEarningGoal = 0;
  String? _photoURL;
  bool _loading = true;
  bool _isSaving = false;

  // Tracks whether the user has actually touched anything since the last
  // load/save, so the Save button stays dimmed/disabled on a no-op tap
  // instead of writing unchanged data and showing a misleading success
  // snackbar. Preferences tab fields no longer need this — every toggle/
  // dropdown there saves itself immediately (see _savePreferenceField) —
  // only the Profile tab (name/about-me) still needs an explicit Save.
  bool _profileFieldsDirty = false;
  Timer? _apiKeyDebounce;

  // Baselines to diff text fields against. TextEditingController notifies
  // listeners on selection changes too (e.g. just tapping into a field to
  // place the cursor), not only on actual text edits — comparing against
  // these lets us tell "touched" apart from "changed".
  String _originalName = '';
  String _originalAboutMe = '';
  String _originalApiKey = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _nameController.addListener(_recomputeProfileDirty);
    _aboutMeController.addListener(_recomputeProfileDirty);
    _apiKeyController.addListener(() {
      if (_loading || _apiKeyController.text == _originalApiKey) return;
      // Debounced auto-save: waits for a pause in typing rather than
      // hitting secure storage on every keystroke.
      _apiKeyDebounce?.cancel();
      _apiKeyDebounce = Timer(const Duration(milliseconds: 700), () async {
        final value = _apiKeyController.text.trim();
        await ref.read(secureStorageServiceProvider).write('gemini_api_key', value);
        if (mounted) _originalApiKey = value;
      });
    });
    _loadSettings();
    // Deferred: Riverpod disallows modifying provider state synchronously
    // during a widget's own build/initState pass.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(unsavedChangesGuardProvider.notifier).state =
            _unsavedChangesGuard;
      }
    });
  }

  void _recomputeProfileDirty() {
    if (_loading) return;
    final dirty = _nameController.text != _originalName ||
        _aboutMeController.text != _originalAboutMe;
    if (dirty != _profileFieldsDirty)
      setState(() => _profileFieldsDirty = dirty);
  }

  Future<void> _loadSettings() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final secureStorage = ref.read(secureStorageServiceProvider);
    final firestore = ref.read(firestoreServiceProvider);

    try {
      final doc = await firestore.userDoc(user.uid).get();
      final data = doc.data() ?? {};
      final apiKey = await secureStorage.read('gemini_api_key') ?? '';

      setState(() {
        _nameController.text =
            data['displayName'] as String? ?? user.displayName ?? '';
        _aboutMeController.text = data['aboutMe'] as String? ?? '';
        _apiKeyController.text = apiKey;
        final rawCurrency = data['currency'] as String? ?? 'INR';
        _currency = AppConstants.currencies.contains(rawCurrency) ? rawCurrency : 'INR';
        final rawLanguage = data['language'] as String? ?? 'en';
        _language = AppConstants.languages.contains(rawLanguage) ? rawLanguage : 'en';
        final rawCycle = (data['monthlyCycleStart'] as num?)?.toInt() ?? 1;
        _monthlyCycleStart = (rawCycle >= 1 && rawCycle <= 28) ? rawCycle : 1;
        _showProjections = data['showProjections'] as bool? ?? false;
        _budgetAlerts = data['budgetAlerts'] as bool? ?? true;
        _smartAdvisor = data['smartAdvisor'] as bool? ?? false;
        _monthlySavingsGoal =
            (data['monthlySavingsGoal'] as num?)?.toDouble() ?? 0;
        _monthlyEarningGoal =
            (data['monthlyEarningGoal'] as num?)?.toDouble() ?? 0;
        _photoURL = data['photoURL'] as String?;
        _originalName = _nameController.text;
        _originalAboutMe = _aboutMeController.text;
        _originalApiKey = _apiKeyController.text;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final image =
        await picker.pickImage(source: ImageSource.gallery, imageQuality: 50);

    if (image != null) {
      try {
        final user = ref.read(currentUserProvider);
        if (user == null) return;

        final storageService = ref.read(storageServiceProvider);
        final url = await storageService.uploadProfileImage(user.uid, image);

        setState(() => _photoURL = url);
        await _saveProfileUpdate({'photoURL': url});
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(ErrorHandler.userFriendlyError(e)),
                backgroundColor: AppColors.danger),
          );
        }
      }
    }
  }

  Future<void> _saveProfileUpdate(Map<String, dynamic> updates) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    setState(() => _isSaving = true);

    try {
      if (updates.containsKey('displayName')) {
        final newName = updates['displayName'] as String;
        final success = await _tryUpdateName(newName);
        if (!success) {
          if (mounted) setState(() => _isSaving = false);
          return;
        }
      }

      final otherUpdates = Map<String, dynamic>.from(updates)
        ..remove('displayName');
      if (otherUpdates.isNotEmpty) {
        // Use set with merge to avoid "document not found" errors if the doc was never created
        await ref
            .read(firestoreServiceProvider)
            .userDoc(user.uid)
            .set(otherUpdates, SetOptions(merge: true));
      }

      if (mounted) {
        setState(() {
          _profileFieldsDirty = false;
          _originalName = _nameController.text;
          _originalAboutMe = _aboutMeController.text;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Profile updated successfully'),
              backgroundColor: AppColors.success),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ErrorHandler.userFriendlyError(e)),
            backgroundColor: AppColors.danger));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<bool> _tryUpdateName(String newName) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return false;

    if (newName.trim().length < 2) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Name must be at least 2 characters long.'),
          backgroundColor: AppColors.danger,
        ));
      }
      return false;
    }
    final reservedNames = ['admin', 'system', 'owner', 'support', 'moderator'];
    if (reservedNames.contains(newName.trim().toLowerCase())) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('This name is reserved and cannot be used.'),
          backgroundColor: AppColors.danger,
        ));
      }
      return false;
    }

    final firestore = ref.read(firestoreServiceProvider);

    final userDoc = await firestore.userDoc(user.uid).get();
    final data = userDoc.data() ?? {};
    final currentName = data['displayName'] as String? ?? '';
    if (currentName == newName) return true;

    // REMOVED CONFIRMATION POPUP AS REQUESTED

    await firestore.updateUserName(user.uid, newName);

    // Log name change to activity history
    final activeWorkspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
    await firestore.recordLog(
      workspaceId: activeWorkspaceId,
      userId: user.uid,
      userName: currentName, // Use old name for the log record "Actor"
      action: 'Updated name to $newName',
      entityType: 'Profile',
      entityName: newName,
    );

    await auth_api.FirebaseAuth.instance.currentUser
        ?.updateDisplayName(newName);

    return true;
  }

  /// Persists a single Preferences-tab field (or a couple of related ones)
  /// the moment it changes — no separate Save button for this tab anymore.
  /// Errors surface as a snackbar; the toggle/dropdown itself already
  /// reflects the new value optimistically, so there's nothing else to roll
  /// back on failure (matches how the SMS-detection and App-lock toggles
  /// elsewhere on this screen already behave).
  Future<void> _savePreferenceField(Map<String, dynamic> updates) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    try {
      await ref
          .read(firestoreServiceProvider)
          .userDoc(user.uid)
          .set(updates, SetOptions(merge: true));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(ErrorHandler.userFriendlyError(e)),
              backgroundColor: AppColors.danger),
        );
      }
    }
  }

  @override
  void dispose() {
    // Matches Crashlytics' "Cannot use 'ref' after the widget was disposed"
    // on this exact method: if this screen is torn down as part of a wider
    // teardown (e.g. sign-out clearing the whole authenticated widget tree),
    // the ProviderScope above this widget can already be gone by the time
    // this dispose() runs, so ref.read here can throw. Clearing the guard is
    // best-effort cleanup only — if the container's already gone, there's
    // nothing left to clear, so swallowing that specific failure is safe.
    try {
      if (ref.read(unsavedChangesGuardProvider) == _unsavedChangesGuard) {
        ref.read(unsavedChangesGuardProvider.notifier).state = null;
      }
    } catch (_) {}
    _apiKeyDebounce?.cancel();
    _tabController.dispose();
    _nameController.dispose();
    _aboutMeController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  /// Shows the Save/Discard/Keep Editing prompt and returns whether it's
  /// safe to proceed with leaving the screen (true for Save-then-proceed or
  /// Discard, false for Keep Editing / dismissed). Shared by the back-button
  /// guard (PopScope, below) and the bottom-nav/sidebar guard registered
  /// into [unsavedChangesGuardProvider] — GoRouter's `context.go()` from
  /// those doesn't go through a Navigator pop, so PopScope alone can't
  /// catch someone tapping "Dashboard" away from here with unsaved edits.
  Future<bool> _confirmDiscardOrSave() async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved changes'),
        content: const Text(
            'Do you want to save your changes before leaving, or discard them?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('Keep Editing')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              child: const Text('Discard')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: const Text('Save')),
        ],
      ),
    );
    if (action == 'save') {
      await _saveProfileUpdate({
        'displayName': _nameController.text.trim(),
        'aboutMe': _aboutMeController.text.trim(),
      });
      return true;
    }
    return action == 'discard';
  }

  Future<void> _handleUnsavedChangesPop() async {
    final proceed = await _confirmDiscardOrSave();
    if (proceed && mounted) Navigator.of(context).pop();
  }

  Future<bool> _unsavedChangesGuard() async {
    if (!_profileFieldsDirty) return true;
    return _confirmDiscardOrSave();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final hasUnsavedChanges = _profileFieldsDirty;

    return PopScope(
      canPop: !hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleUnsavedChangesPop();
      },
      child: Scaffold(
        backgroundColor: AppColors.bgDeep,
        appBar: AppBar(
          title: const FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              'Profile, preferences & workspace',
              maxLines: 1,
              style: TextStyle(
                fontSize: 17,
                color: AppColors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          backgroundColor: Colors.transparent,
          elevation: 0,
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            labelColor: AppColors.primaryColor,
            unselectedLabelColor: AppColors.textMuted,
            indicatorColor: AppColors.primaryColor,
            indicatorWeight: 3,
            labelStyle:
                const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            unselectedLabelStyle:
                const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            tabs: [
              Tab(
                  text: context.l10n.profile,
                  icon: Icon(PhosphorIcons.user(), size: 20)),
              Tab(
                  text: context.l10n.preferences,
                  icon: Icon(PhosphorIcons.sliders(), size: 20)),
              Tab(
                  text: context.l10n.workspace,
                  icon: Icon(PhosphorIcons.users(), size: 20)),
              Tab(
                  text: context.l10n.categories,
                  icon: Icon(PhosphorIcons.tag(), size: 20)),
            ],
          ),
        ),
        body: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: TabBarView(
              controller: _tabController,
              children: [
                _ProfileTab(
                  nameController: _nameController,
                  aboutMeController: _aboutMeController,
                  aboutMeKey: _aboutMeKey,
                  photoURL: _photoURL,
                  onPickImage: _pickImage,
                  isSaving: _isSaving,
                  hasChanges: _profileFieldsDirty,
                  onSave: () => _saveProfileUpdate({
                    'displayName': _nameController.text.trim(),
                    'aboutMe': _aboutMeController.text.trim(),
                  }),
                ),
                _PreferencesTab(
                  currency: _currency,
                  language: _language,
                  monthlyCycleStart: _monthlyCycleStart,
                  showProjections: _showProjections,
                  budgetAlerts: _budgetAlerts,
                  smartAdvisor: _smartAdvisor,
                  apiKeyController: _apiKeyController,
                  onCurrencyChanged: (v) {
                    if (v == null) return;
                    setState(() => _currency = v);
                    _savePreferenceField({'currency': v});
                  },
                  onLanguageChanged: (v) {
                    if (v == null) return;
                    setState(() => _language = v);
                    _savePreferenceField({'language': v});
                    ref.read(localeProvider.notifier).setLocale(v);
                  },
                  onMonthlyCycleStartChanged: (v) {
                    if (v == null) return;
                    setState(() => _monthlyCycleStart = v);
                    _savePreferenceField({'monthlyCycleStart': v});
                  },
                  onShowProjectionsChanged: (v) {
                    setState(() => _showProjections = v);
                    _savePreferenceField({'showProjections': v});
                  },
                  onBudgetAlertsChanged: (v) {
                    setState(() => _budgetAlerts = v);
                    _savePreferenceField({'budgetAlerts': v});
                  },
                  onSmartAdvisorChanged: (v) {
                    setState(() => _smartAdvisor = v);
                    _savePreferenceField({'smartAdvisor': v});
                  },
                ),
                const _WorkspaceTab(),
                const _CategoriesTab(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileTab extends ConsumerWidget {
  final TextEditingController nameController;
  final TextEditingController aboutMeController;
  final GlobalKey aboutMeKey;
  final String? photoURL;
  final VoidCallback onPickImage;
  final VoidCallback onSave;
  final bool isSaving;
  final bool hasChanges;

  const _ProfileTab({
    required this.nameController,
    required this.aboutMeController,
    required this.aboutMeKey,
    this.photoURL,
    required this.onPickImage,
    required this.onSave,
    this.isSaving = false,
    required this.hasChanges,
  });

  String _maskEmail(String? email) {
    if (email == null || !email.contains('@')) return '';
    final parts = email.split('@');
    final name = parts[0];
    if (name.length <= 2) return '${name[0]}***@${parts[1]}';
    return '${name.substring(0, 2)}***@${parts[1]}';
  }

  ImageProvider? _getProfileImage(String? url) {
    if (url == null || url.isEmpty || url.contains(r'${')) return null;
    try {
      if (url.startsWith('data')) {
        final data = url.split(',').last;
        return MemoryImage(base64Decode(data));
      }
      return NetworkImage(url);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = auth_api.FirebaseAuth.instance.currentUser;

    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.border.withOpacity(0.1)),
                ),
                child: Row(
                  children: [
                    Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        CircleAvatar(
                          radius: 36,
                          backgroundColor:
                              AppColors.primaryColor.withOpacity(0.1),
                          backgroundImage: _getProfileImage(photoURL),
                          child: (photoURL == null || photoURL!.contains(r'${'))
                              ? Text(
                                  nameController.text.isNotEmpty
                                      ? nameController.text[0].toUpperCase()
                                      : 'U',
                                  style: const TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.primaryColor))
                              : null,
                        ),
                        GestureDetector(
                          onTap: onPickImage,
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: AppColors.primaryColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: AppColors.surface, width: 2),
                            ),
                            child: Icon(
                                PhosphorIcons.camera(PhosphorIconsStyle.fill),
                                color: Colors.white,
                                size: 12),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              nameController.text.isNotEmpty
                                  ? nameController.text
                                  : 'Your Name',
                              style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.textMain)),
                          const SizedBox(height: 4),
                          Text(_maskEmail(user?.email),
                              style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textMuted,
                                  fontWeight: FontWeight.w500)),
                          const SizedBox(height: 8),
                          _buildPlanBadge(user?.uid),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.border.withOpacity(0.1)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('PERSONAL DETAILS',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: AppColors.textMuted,
                            letterSpacing: 1.5)),
                    const SizedBox(height: 16),
                    _buildTextField(
                      controller: nameController,
                      label: 'Full Name',
                      icon: PhosphorIcons.user(),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: aboutMeKey,
                      controller: aboutMeController,
                      maxLines: 3,
                      maxLength: 150,
                      style: const TextStyle(
                          color: AppColors.textMain, fontSize: 14),
                      decoration: InputDecoration(
                        labelText: 'More about you',
                        hintText:
                            'e.g. Entrepreneur seeking to build wealth and manage business expenses efficiently.',
                        hintStyle: TextStyle(
                            color: AppColors.textMuted.withOpacity(0.5),
                            fontSize: 12),
                        alignLabelWithHint: true,
                        prefixIcon: Padding(
                          padding: const EdgeInsets.only(bottom: 40),
                          child: Icon(PhosphorIcons.info(),
                              color: AppColors.textMuted, size: 20),
                        ),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16)),
                        filled: true,
                        fillColor: AppColors.bgDeep.withOpacity(0.5),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              AnimatedOpacity(
                opacity: hasChanges ? 1.0 : 0.5,
                duration: const Duration(milliseconds: 200),
                child: ElevatedButton(
                  onPressed: (isSaving || !hasChanges) ? null : onSave,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryColor,
                    minimumSize: const Size(double.infinity, 54),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  child: isSaving
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2))
                      : Text(context.l10n.saveChanges,
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 15)),
                ),
              ),
              const SizedBox(height: 24),
              const Text('LEGAL & APP INFO',
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textMuted,
                      letterSpacing: 1.5)),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.border.withOpacity(0.1)),
                ),
                child: Column(
                  children: [
                    _buildLegalTile(
                      context,
                      title: 'Privacy Policy',
                      icon: PhosphorIcons.shieldCheck(),
                      url: 'https://www.advancedmoneytracker.com/privacy/',
                    ),
                    const Divider(height: 1, indent: 56),
                    _buildLegalTile(
                      context,
                      title: 'Terms of Service',
                      icon: PhosphorIcons.fileText(),
                      url: 'https://www.advancedmoneytracker.com/terms/',
                    ),
                    const Divider(height: 1, indent: 56),
                    _buildLegalTile(
                      context,
                      title: 'Data Safety',
                      icon: PhosphorIcons.shieldStar(),
                      url: 'https://www.advancedmoneytracker.com/data-safety/',
                    ),
                    const Divider(height: 1, indent: 56),
                    ListTile(
                      leading: Icon(PhosphorIcons.info(),
                          color: AppColors.textMuted),
                      title: const Text('Version',
                          style: TextStyle(
                              color: AppColors.textMain,
                              fontWeight: FontWeight.w600,
                              fontSize: 14)),
                      trailing: FutureBuilder<PackageInfo>(
                        future: PackageInfo.fromPlatform(),
                        builder: (context, snapshot) {
                          final version = snapshot.data?.version ?? '...';
                          return Text(version,
                              style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontWeight: FontWeight.bold));
                        },
                      ),
                    ),
                    const Divider(height: 1, indent: 56),
                    ListTile(
                      onTap: () => _showFeedbackDialog(context, ref),
                      leading: Icon(PhosphorIcons.chatTeardropDots(),
                          color: AppColors.primaryColor),
                      title: const Text('Send Feedback',
                          style: TextStyle(
                              color: AppColors.textMain,
                              fontWeight: FontWeight.w600,
                              fontSize: 14)),
                      subtitle: const Text('Suggestions or issues? Let us know',
                          style: TextStyle(
                              color: AppColors.textMuted, fontSize: 11)),
                      trailing: Icon(PhosphorIcons.caretRight(),
                          size: 16, color: AppColors.textMuted),
                    ),
                    const Divider(height: 1, indent: 56),
                    ListTile(
                      onTap: () {
                        ref.read(showWalkthroughProvider.notifier).state = true;
                        context.go('/');
                      },
                      leading: Icon(PhosphorIcons.compass(),
                          color: AppColors.primaryColor),
                      title: const Text('Replay App Tour',
                          style: TextStyle(
                              color: AppColors.textMain,
                              fontWeight: FontWeight.w600,
                              fontSize: 14)),
                      subtitle: const Text('Interactive feature walkthrough',
                          style: TextStyle(
                              color: AppColors.textMuted, fontSize: 11)),
                      trailing: Icon(PhosphorIcons.caretRight(),
                          size: 16, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const Text('DATA & WORKSPACE RESET',
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textMuted,
                      letterSpacing: 1.5)),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.border.withOpacity(0.1)),
                ),
                child: Column(
                  children: [
                    ListTile(
                      onTap: () => FreshStartDialog.show(context),
                      leading: Icon(PhosphorIcons.arrowsCounterClockwise(),
                          color: AppColors.primaryColor),
                      title: const Text('Fresh Start & Reset Balance',
                          style: TextStyle(
                              color: AppColors.textMain,
                              fontWeight: FontWeight.w600,
                              fontSize: 14)),
                      subtitle: const Text('Clear past transactions & reset your total balance',
                          style: TextStyle(
                              color: AppColors.textMuted, fontSize: 11)),
                      trailing: Icon(PhosphorIcons.caretRight(),
                          size: 16, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const Text('ACCOUNT ACTIONS',
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textMuted,
                      letterSpacing: 1.5)),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.border.withOpacity(0.1)),
                ),
                child: Column(
                  children: [
                    ListTile(
                      onTap: () => _handleLogout(context, ref),
                      leading: Icon(PhosphorIcons.signOut(),
                          color: AppColors.warning),
                      title: const Text('Log Out',
                          style: TextStyle(
                              color: AppColors.textMain,
                              fontWeight: FontWeight.w600,
                              fontSize: 14)),
                      trailing: Icon(PhosphorIcons.caretRight(),
                          size: 16, color: AppColors.textMuted),
                    ),
                    const Divider(height: 1, indent: 56),
                    ListTile(
                      onTap: () => _handleDeleteAccount(context, ref),
                      leading:
                          Icon(PhosphorIcons.trash(), color: AppColors.danger),
                      title: const Text('Delete Account',
                          style: TextStyle(
                              color: AppColors.danger,
                              fontWeight: FontWeight.w600,
                              fontSize: 14)),
                      trailing: Icon(PhosphorIcons.caretRight(),
                          size: 16, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              TextButton(
                onPressed: () async {
                  if (user?.email != null) {
                    await auth_api.FirebaseAuth.instance
                        .sendPasswordResetEmail(email: user!.email!);
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Password reset email sent!')));
                  }
                },
                child: const Text('Reset Password',
                    style: TextStyle(
                        color: AppColors.textMuted,
                        fontWeight: FontWeight.bold,
                        fontSize: 13)),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showFeedbackDialog(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();

    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Send Feedback',
            style: TextStyle(
                color: AppColors.textMain, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
                'Have a suggestion or found an issue? We\'d love to hear from you.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 14)),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              maxLines: 4,
              maxLength: 500,
              style: const TextStyle(color: AppColors.textMain, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Tell us what\'s on your mind...',
                hintStyle: TextStyle(
                    color: AppColors.textMuted.withOpacity(0.5), fontSize: 13),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                filled: true,
                fillColor: AppColors.bgDeep.withOpacity(0.5),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel',
                style: TextStyle(color: AppColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor),
            child: const Text('Submit',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (text == null || text.isEmpty) return;

    try {
      final user = auth_api.FirebaseAuth.instance.currentUser;
      await FirebaseFirestore.instance.collection('user_feedback').add({
        'userId': user?.uid ?? 'anonymous',
        'email': user?.email ?? '',
        'feedback': text,
        'source': 'settings',
        'timestamp': FieldValue.serverTimestamp(),
      });

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Thank you for your feedback!'),
              backgroundColor: AppColors.success),
        );
      }
    } catch (e) {
      debugPrint('Feedback submission error: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(ErrorHandler.userFriendlyError(e)),
              backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _handleLogout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Log Out?',
            style: TextStyle(
                fontWeight: FontWeight.bold, color: AppColors.textMain)),
        content: const Text(
            'Are you sure you want to log out? You will need to sign in again to access your data.',
            style: TextStyle(color: AppColors.textMuted)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              child: const Text('Log Out',
                  style: TextStyle(fontWeight: FontWeight.bold))),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!context.mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator(color: AppColors.primaryColor)),
    );

    try {
      await ref.read(authServiceProvider).signOut();
    } catch (e) {
      debugPrint('Sign out error: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(ErrorHandler.userFriendlyError(e)),
              backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (rootNavigatorKey.currentState?.canPop() == true) {
        rootNavigatorKey.currentState?.pop();
      }
    }
  }

  Widget _buildLegalTile(BuildContext context,
      {required String title, required IconData icon, required String url}) {
    return ListTile(
      leading: Icon(icon, color: AppColors.textMuted),
      title: Text(title,
          style: const TextStyle(
              color: AppColors.textMain,
              fontWeight: FontWeight.w600,
              fontSize: 14)),
      trailing: Icon(PhosphorIcons.arrowSquareOut(),
          size: 16, color: AppColors.textMuted),
      onTap: () async {
        final uri = Uri.parse(url);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      },
    );
  }

  Future<void> _handleDeleteAccount(BuildContext context, WidgetRef ref) async {
    final auth = ref.read(authServiceProvider);
    final user = auth.currentUser;
    if (user == null) return;

    final workspaceState = ref.read(workspaceProvider);
    String displayName = user.displayName ?? 'User';
    try {
      final userDoc = await ref
          .read(firestoreServiceProvider)
          .userDoc(user.uid)
          .get()
          .timeout(const Duration(seconds: 4));
      final userData = userDoc.data();
      if (userData != null && userData['displayName'] is String && (userData['displayName'] as String).isNotEmpty) {
        displayName = userData['displayName'] as String;
      }
    } catch (e) {
      debugPrint('[DeleteAccount] User doc fetch fallback to auth displayName (handled): $e');
    }

    // 1. Strict Workspace & Association Check
    final ownedShared = workspaceState.workspaces
        .where((ws) =>
            ws.ownerId == user.uid && !ws.isPersonal && ws.members.length > 1)
        .toList();

    final memberOfOthers = workspaceState.workspaces
        .where((ws) => ws.ownerId != user.uid)
        .toList();

    if (ownedShared.isNotEmpty || memberOfOthers.isNotEmpty) {
      if (context.mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: AppColors.surface,
            title: const Text('Account Deletion Blocked',
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: AppColors.warning)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                    'To protect shared data, you must remove all workspace associations before you can delete your account:',
                    style: TextStyle(
                        color: AppColors.textMain,
                        fontWeight: FontWeight.bold,
                        fontSize: 13)),
                const SizedBox(height: 16),
                if (ownedShared.isNotEmpty) ...[
                  Text('Shared Workspaces you OWN:',
                      style: TextStyle(
                          color: AppColors.primaryColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  ...ownedShared.map((ws) => Padding(
                        padding: const EdgeInsets.only(left: 8, bottom: 4),
                        child: Text(
                            '• ${ws.name} (${ws.members.length - 1} other members)',
                            style: const TextStyle(
                                color: AppColors.textMuted, fontSize: 12)),
                      )),
                  const SizedBox(height: 8),
                  const Text(
                      'Action: Remove all members or delete these workspaces in the Workspace tab.',
                      style: TextStyle(
                          color: AppColors.danger,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                ],
                if (memberOfOthers.isNotEmpty) ...[
                  Text('Workspaces you have JOINED:',
                      style: TextStyle(
                          color: AppColors.primaryColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  ...memberOfOthers.map((ws) => Padding(
                        padding: const EdgeInsets.only(left: 8, bottom: 4),
                        child: Text('• ${ws.name}',
                            style: const TextStyle(
                                color: AppColors.textMuted, fontSize: 12)),
                      )),
                  const SizedBox(height: 8),
                  const Text(
                      'Action: You must "Leave" these workspaces first from the Workspace tab.',
                      style: TextStyle(
                          color: AppColors.danger,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                ],
              ],
            ),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Got it')),
            ],
          ),
        );
      }
      return;
    }

    // 2. Name Confirmation Dialog
    final confirmController = TextEditingController();
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Confirm Account Deletion',
              style: TextStyle(
                  fontWeight: FontWeight.bold, color: AppColors.danger)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                  'This is permanent. All your transactions and goals will be lost. To confirm, please type your name: "$displayName" or type "DELETE"',
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 13)),
              const SizedBox(height: 16),
              TextField(
                controller: confirmController,
                onChanged: (v) => setModalState(() {}),
                style: const TextStyle(
                    color: AppColors.textMain, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  hintText: 'Enter name or DELETE',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12)),
                  filled: true,
                  fillColor: AppColors.bgDeep.withOpacity(0.5),
                ),
              ),
            ],
          ),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: (confirmController.text.trim().toLowerCase() == displayName.trim().toLowerCase() ||
                            confirmController.text.trim().toLowerCase() == 'delete')
                    ? () => Navigator.pop(context, true)
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.danger,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Delete Permanently',
                    style: TextStyle(fontWeight: FontWeight.bold))),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      if (context.mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) =>
              const Center(child: CircularProgressIndicator(color: AppColors.primaryColor)),
        );
      }

      try {
        await auth.deleteAccount(ref);

        if (context.mounted) {
          context.go('/welcome');
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Account and data deleted successfully.'),
                backgroundColor: AppColors.success),
          );
        }
      } catch (e) {
        if (e.toString().contains('requires-recent-login')) {
          if (context.mounted) {
            final isGoogle =
                user.providerData.any((p) => p.providerId == 'google.com');
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                backgroundColor: AppColors.surface,
                title: const Text('Security Verification',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.textMain)),
                content: Text(
                    isGoogle
                        ? 'For security, please tap below to verify your Google account and complete deletion.'
                        : 'For security, please sign in again before deleting your account.',
                    style: const TextStyle(color: AppColors.textMuted)),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24)),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel',
                        style: TextStyle(color: AppColors.textMuted)),
                  ),
                  ElevatedButton(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      if (isGoogle) {
                        final reauthed = await auth.reauthenticate();
                        if (reauthed && context.mounted) {
                          _handleDeleteAccount(context, ref);
                        }
                      } else {
                        await ref.read(authServiceProvider).signOut();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.danger),
                    child: Text(isGoogle ? 'Verify & Delete' : 'Sign In Again',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, color: Colors.white)),
                  ),
                ],
              ),
            );
          }
        } else {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: Text(ErrorHandler.userFriendlyError(e)),
                  backgroundColor: AppColors.danger),
            );
          }
        }
      } finally {
        if (rootNavigatorKey.currentState?.canPop() == true) {
          rootNavigatorKey.currentState?.pop();
        }
      }

      if (context.mounted) {
        context.go('/welcome');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Account and data deleted successfully.'),
              backgroundColor: AppColors.success),
        );
      }
    }
  }

  Widget _buildTextField(
      {required TextEditingController controller,
      required String label,
      required IconData icon}) {
    return TextFormField(
      controller: controller,
      maxLength: 20,
      keyboardType: TextInputType.name,
      style: const TextStyle(
          color: AppColors.textMain, fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: label,
        counterText: "",
        prefixIcon: Icon(icon, color: AppColors.textMuted, size: 20),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        filled: true,
        fillColor: AppColors.bgDeep.withOpacity(0.5),
      ),
    );
  }

  Widget _buildPlanBadge(String? uid) {
    if (uid == null) return const SizedBox.shrink();

    return Consumer(
      builder: (context, ref, _) {
        return StreamBuilder<DocumentSnapshot>(
          stream: ref.read(firestoreServiceProvider).userDoc(uid).snapshots(),
          builder: (context, snapshot) {
            final data = snapshot.data?.data() as Map<String, dynamic>? ?? {};
            final tier = (data['tier'] ?? 'free').toString().toLowerCase();
            final expiresAt = data['planExpiresAt'] as int?;

            Color badgeColor;
            String label;
            IconData icon;

            if (tier == 'pro') {
              badgeColor = const Color(0xFF8B5CF6);
              label = 'PRO MAX';
              icon = PhosphorIcons.crown(PhosphorIconsStyle.fill);
            } else if (tier == 'premium') {
              badgeColor = AppColors.success;
              label = 'SAVVY';
              icon = PhosphorIcons.sketchLogo(PhosphorIconsStyle.fill);
            } else {
              badgeColor = AppColors.textMuted;
              label = 'FREE';
              icon = PhosphorIcons.user();
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () => openPaywall(context),
                  borderRadius: BorderRadius.circular(100),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: badgeColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(100),
                      border: Border.all(color: badgeColor.withOpacity(0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, color: badgeColor, size: 14),
                        const SizedBox(width: 6),
                        Text(label,
                            style: TextStyle(
                                color: badgeColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.5)),
                      ],
                    ),
                  ),
                ),
                if (expiresAt != null && tier != 'free')
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 4),
                    child: Text(
                      'Ends on: ${DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(expiresAt))}',
                      style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _PreferencesTab extends ConsumerWidget {
  final String currency;
  final String language;
  final int monthlyCycleStart;
  final bool showProjections;
  final bool budgetAlerts;
  final bool smartAdvisor;
  final TextEditingController apiKeyController;
  final ValueChanged<String?> onCurrencyChanged;
  final ValueChanged<String?> onLanguageChanged;
  final ValueChanged<int?> onMonthlyCycleStartChanged;
  final ValueChanged<bool> onShowProjectionsChanged;
  final ValueChanged<bool> onBudgetAlertsChanged;
  final ValueChanged<bool> onSmartAdvisorChanged;

  const _PreferencesTab({
    required this.currency,
    required this.language,
    required this.monthlyCycleStart,
    required this.showProjections,
    required this.budgetAlerts,
    required this.smartAdvisor,
    required this.apiKeyController,
    required this.onCurrencyChanged,
    required this.onLanguageChanged,
    required this.onMonthlyCycleStartChanged,
    required this.onShowProjectionsChanged,
    required this.onBudgetAlertsChanged,
    required this.onSmartAdvisorChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user?.uid)
          .snapshots(),
      builder: (context, snapshot) {
        final userData = snapshot.data?.data() as Map<String, dynamic>? ?? {};
        final tier = userData['tier'] ?? 'free';
        final isPremium = tier == 'premium' || tier == 'pro';

        return Align(
          alignment: Alignment.topCenter,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 800),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Regional & AI',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryColor)),
                  const SizedBox(height: 16),
                  _buildDropdown(
                    label: context.l10n.currency,
                    value: currency,
                    icon: PhosphorIcons.currencyDollar(),
                    items: AppConstants.currencies
                        .map((c) => DropdownMenuItem(
                              value: c,
                              child: Text(
                                  '${AppConstants.currencySymbols[c] ?? c} - $c'),
                            ))
                        .toList(),
                    onChanged: onCurrencyChanged,
                  ),
                  const SizedBox(height: 16),
                  _buildDropdown(
                    label: context.l10n.language,
                    value: language,
                    icon: PhosphorIcons.translate(),
                    items: AppConstants.languages
                        .map((l) => DropdownMenuItem(
                              value: l,
                              child: Text(AppConstants.languageNames[l] ?? l),
                            ))
                        .toList(),
                    onChanged: onLanguageChanged,
                  ),
                  const SizedBox(height: 16),
                  _buildDropdown<int>(
                    label: 'Monthly Cycle Start Day',
                    value: monthlyCycleStart,
                    icon: PhosphorIcons.calendar(),
                    items: List.generate(28, (i) => i + 1)
                        .map((d) => DropdownMenuItem(
                              value: d,
                              child: Text('Day $d of the month'),
                            ))
                        .toList(),
                    onChanged: onMonthlyCycleStartChanged,
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    title: const Text('Show End-of-Month Projections',
                        style: TextStyle(
                            color: AppColors.textMain,
                            fontWeight: FontWeight.w600)),
                    subtitle: const Text(
                        'Display estimated balance based on recurring items on dashboard',
                        style: TextStyle(fontSize: 11)),
                    value: showProjections,
                    onChanged: onShowProjectionsChanged,
                    activeColor: AppColors.primaryColor,
                    contentPadding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: 12),
                  const _SmsDetectionSetting(),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    title: const Text('Smart Budget Alerts',
                        style: TextStyle(
                            color: AppColors.textMain,
                            fontWeight: FontWeight.w600)),
                    subtitle: const Text(
                        'Receive notifications when nearing budget limits',
                        style: TextStyle(fontSize: 12)),
                    value: budgetAlerts,
                    onChanged: onBudgetAlertsChanged,
                    activeColor: AppColors.primaryColor,
                    contentPadding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: 12),
                  Opacity(
                    opacity: isPremium ? 1.0 : 0.5,
                    child: SwitchListTile(
                      title: Row(
                        children: [
                          const Text('Smart AI Advisor',
                              style: TextStyle(
                                  color: AppColors.textMain,
                                  fontWeight: FontWeight.w600)),
                          if (!isPremium) ...[
                            const SizedBox(width: 8),
                            Icon(PhosphorIcons.lockKey(PhosphorIconsStyle.fill),
                                size: 14, color: AppColors.warning),
                          ],
                        ],
                      ),
                      subtitle: const Text(
                          'Get advanced goal analysis and deal suggestions (Premium only)',
                          style: TextStyle(fontSize: 11)),
                      value: isPremium && smartAdvisor,
                      onChanged: isPremium ? onSmartAdvisorChanged : null,
                      activeColor: AppColors.primaryColor,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const _AppLockSetting(),
                  const SizedBox(height: 12),
                  const _DailyReminderSetting(),
                  const SizedBox(height: 16),
                  const _RateAppCard(),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDropdown<T>({
    required String label,
    required T value,
    required IconData icon,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    final effectiveValue = items.any((i) => i.value == value)
        ? value
        : (items.isNotEmpty ? items.first.value : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: AppColors.textMuted)),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border.withOpacity(0.3)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: effectiveValue,
              isExpanded: true,
              items: items,
              onChanged: onChanged,
              icon: Icon(PhosphorIcons.caretDown(), size: 18),
              style: const TextStyle(
                  color: AppColors.textMain, fontWeight: FontWeight.w600),
              dropdownColor: AppColors.surface,
            ),
          ),
        ),
      ],
    );
  }
}

/// Self-contained: reads/writes secure storage directly rather than going
/// through the Save Preferences flow, since app lock is a per-device
/// security setting (not synced to Firestore) and should take effect the
/// moment it's toggled, not after a separate explicit save.
class _AppLockSetting extends ConsumerStatefulWidget {
  const _AppLockSetting();

  @override
  ConsumerState<_AppLockSetting> createState() => _AppLockSettingState();
}

class _AppLockSettingState extends ConsumerState<_AppLockSetting> {
  bool _loading = true;
  bool _enabled = false;
  bool _hasPin = false;
  bool _canBiometric = false;
  bool _biometricEnabled = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = ref.read(appLockServiceProvider);
    final enabled = await service.isEnabled();
    final hasPin = await service.hasPin();
    final canBiometric = await service.canUseBiometrics();
    final biometricEnabled = await service.isBiometricEnabled();
    if (mounted) {
      setState(() {
        _enabled = enabled;
        _hasPin = hasPin;
        _canBiometric = canBiometric;
        _biometricEnabled = biometricEnabled;
        _loading = false;
      });
    }
  }

  Future<void> _onToggleBiometric(bool value) async {
    final service = ref.read(appLockServiceProvider);
    // Confirm a working scan before switching it on, so the user isn't left
    // relying on a biometric that turns out not to work.
    if (value && !await service.authenticateBiometric()) return;
    await service.setBiometricEnabled(value);
    if (mounted) setState(() => _biometricEnabled = value);
  }

  Future<void> _onToggle(bool value) async {
    final service = ref.read(appLockServiceProvider);
    if (value && !_hasPin) {
      final pinSet = await _showSetPinDialog();
      if (pinSet != true) return; // cancelled — leave the toggle off
      if (mounted) setState(() => _hasPin = true);
    }
    await service.setEnabled(value);
    if (mounted) setState(() => _enabled = value);
  }

  Future<bool?> _showSetPinDialog() {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _SetPinDialog(onSet: (pin) => ref.read(appLockServiceProvider).setPin(pin)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          title: const Text('App Lock',
              style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w600)),
          subtitle: const Text(
              'Require a PIN to open the app after it\'s been in the background',
              style: TextStyle(fontSize: 11)),
          value: _enabled,
          onChanged: _onToggle,
          activeColor: AppColors.primaryColor,
          contentPadding: EdgeInsets.zero,
        ),
        if (_enabled && _canBiometric)
          SwitchListTile(
            title: const Text('Unlock with fingerprint / face',
                style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w600)),
            subtitle: const Text(
                'Use your device biometrics instead of typing the PIN',
                style: TextStyle(fontSize: 11)),
            value: _biometricEnabled,
            onChanged: _onToggleBiometric,
            activeColor: AppColors.primaryColor,
            contentPadding: EdgeInsets.zero,
          ),
        if (_enabled)
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 2),
            child: TextButton(
              onPressed: () async {
                final changed = await _showSetPinDialog();
                if (changed == true && mounted) setState(() => _hasPin = true);
              },
              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 0), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              child: const Text('Change PIN', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryColor)),
            ),
          ),
      ],
    );
  }
}

/// Small "BETA" pill shown next to the SMS detection toggle. SMS capture
/// can't be made fully reliable — wording varies by bank and Android kills
/// background listeners — so this sets expectations up front rather than
/// letting a missed message read as a broken feature.
class _BetaChip extends StatelessWidget {
  const _BetaChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.warning.withOpacity(0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text(
        'BETA',
        style: TextStyle(
          color: AppColors.warning,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

/// self-contained SMS detection setting — reads/writes locally (SharedPreferences)
/// and takes effect immediately, following the same pattern as _AppLockSetting.
class _SmsDetectionSetting extends ConsumerStatefulWidget {
  const _SmsDetectionSetting();

  @override
  ConsumerState<_SmsDetectionSetting> createState() => _SmsDetectionSettingState();
}

class _SmsDetectionSettingState extends ConsumerState<_SmsDetectionSetting> {
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _enabled = prefs.getBool('sms_detection_enabled') ?? false;
      });
    }
  }

  Future<void> _onToggle(bool value) async {
    if (value) {
      final service = ref.read(smsDetectionServiceProvider);
      final granted = await service.requestSmsPermission();
      if (!granted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('SMS permission is required for detection')),
          );
        }
        return;
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('sms_detection_enabled', value);

    final service = ref.read(smsDetectionServiceProvider);
    await service.enableDetection(value);

    if (mounted) {
      setState(() => _enabled = value);
      ref.read(smsDetectionEnabledProvider.notifier).state = value;
    }

    if (value && mounted) {
      final result = await service.scanInbox(limit: 50);
      if (result.matchedCount > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Found ${result.matchedCount} transaction(s) from SMS')),
        );
      }
    }

    if (value && mounted) {
      final alreadyExempt = await service.isBatteryOptimizationExempt();
      if (!alreadyExempt && mounted) {
        final allow = await showBatteryOptimizationExplainer(context);
        if (allow) {
          await service.requestBatteryOptimizationExemption();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          title: Row(
            children: const [
              Flexible(
                child: Text('SMS Expense Detection',
                    style: TextStyle(
                        color: AppColors.textMain,
                        fontWeight: FontWeight.w600)),
              ),
              SizedBox(width: 8),
              _BetaChip(),
            ],
          ),
          // Says plainly that detection is imperfect. Banks word their alerts
          // in endlessly many ways and Android throttles background wake-ups,
          // so some messages will be missed — better to set that expectation
          // here than to have it read as a bug.
          subtitle: const Text(
              'Auto-detect expenses from SMS and banking notifications. '
              'Still improving — some messages may need review.',
              style: TextStyle(fontSize: 11)),
          value: _enabled,
          onChanged: _onToggle,
          activeColor: AppColors.primaryColor,
          contentPadding: EdgeInsets.zero,
        ),
        if (_enabled)
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 2),
            child: TextButton.icon(
              onPressed: () => context.push('/sms-detections'),
              icon: const Icon(Icons.history, size: 14, color: AppColors.primaryColor),
              label: const Text('View detection history',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryColor)),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 0),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
        if (_enabled) const _SmsAutoAddWorkspaceSetting(),
      ],
    );
  }
}

/// Lets the user pick which workspace(s) an auto-detected SMS transaction is
/// posted to. Defaults to the personal workspace only — critical, because
/// the app can have shared workspaces (family, roommates, etc.) and a
/// personal purchase silently landing in one of those would be visible to
/// every other member. Only shown once the user actually has more than one
/// workspace to choose from.
class _SmsAutoAddWorkspaceSetting extends ConsumerWidget {
  const _SmsAutoAddWorkspaceSetting();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final workspaces = ref.watch(workspaceProvider).workspaces;
    if (user == null || workspaces.length < 2) return const SizedBox.shrink();

    final selected = ref.watch(smsAutoAddWorkspaceIdsProvider);
    final effectiveSelected = selected.isEmpty ? [user.uid] : selected;

    String summary;
    if (effectiveSelected.length == 1) {
      final ws = workspaces.where((w) => w.id == effectiveSelected.first);
      summary = ws.isNotEmpty ? ws.first.name : 'Personal Workspace';
    } else {
      summary = '${effectiveSelected.length} workspaces';
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: InkWell(
        onTap: () => _openPicker(context, ref, user.uid, workspaces, effectiveSelected),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              const Icon(Icons.workspaces_outline, size: 14, color: AppColors.textMuted),
              const SizedBox(width: 6),
              const Text('Add detected transactions to',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              const Spacer(),
              Flexible(
                child: Text(summary,
                    textAlign: TextAlign.right,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryColor)),
              ),
              const SizedBox(width: 2),
              const Icon(Icons.chevron_right, size: 16, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openPicker(BuildContext context, WidgetRef ref, String userId,
      List<Workspace> workspaces, List<String> currentSelection) async {
    final picked = await showDialog<List<String>>(
      context: context,
      builder: (context) => _SmsWorkspacePickerDialog(
        userId: userId,
        workspaces: workspaces,
        initialSelection: currentSelection,
      ),
    );
    if (picked == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('sms_auto_add_workspace_ids', picked);
    ref.read(smsAutoAddWorkspaceIdsProvider.notifier).state = picked;
  }
}

class _SmsWorkspacePickerDialog extends StatefulWidget {
  final String userId;
  final List<Workspace> workspaces;
  final List<String> initialSelection;

  const _SmsWorkspacePickerDialog({
    required this.userId,
    required this.workspaces,
    required this.initialSelection,
  });

  @override
  State<_SmsWorkspacePickerDialog> createState() => _SmsWorkspacePickerDialogState();
}

class _SmsWorkspacePickerDialogState extends State<_SmsWorkspacePickerDialog> {
  late Set<String> _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialSelection.toSet();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add detected transactions to'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Pick one or more workspaces. Each detected SMS transaction is added to every workspace selected here.',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
            ...widget.workspaces.map((ws) => CheckboxListTile(
                  value: _selected.contains(ws.id),
                  title: Text(ws.name, style: const TextStyle(fontSize: 14)),
                  subtitle: ws.id == widget.userId ? const Text('Personal', style: TextStyle(fontSize: 11)) : null,
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  onChanged: (checked) {
                    setState(() {
                      if (checked == true) {
                        final id = ws.id;
                        if (id != null) _selected.add(id);
                      } else {
                        _selected.remove(ws.id);
                      }
                    });
                  },
                )),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.of(context).pop(_selected.toList()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Two-step "enter new PIN, then confirm it" dialog used both when first
/// enabling App Lock and when changing an existing PIN.
class _SetPinDialog extends StatefulWidget {
  final Future<void> Function(String pin) onSet;
  const _SetPinDialog({required this.onSet});

  @override
  State<_SetPinDialog> createState() => _SetPinDialogState();
}

class _SetPinDialogState extends State<_SetPinDialog> {
  final _pinController = TextEditingController();
  final _confirmController = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _pinController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pin = _pinController.text.trim();
    final confirm = _confirmController.text.trim();
    if (pin.length != 4 || int.tryParse(pin) == null) {
      setState(() => _error = 'Enter a 4-digit PIN');
      return;
    }
    if (pin != confirm) {
      setState(() => _error = 'PINs don\'t match');
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    await widget.onSet(pin);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('Set App Lock PIN', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textMain)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _pinController,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 4,
            style: const TextStyle(color: AppColors.textMain, letterSpacing: 4),
            decoration: const InputDecoration(labelText: 'New 4-digit PIN', counterText: ''),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _confirmController,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 4,
            style: const TextStyle(color: AppColors.textMain, letterSpacing: 4),
            decoration: const InputDecoration(labelText: 'Confirm PIN', counterText: ''),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
          ],
        ],
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Set PIN', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

class _DailyReminderSetting extends ConsumerStatefulWidget {
  const _DailyReminderSetting();

  @override
  ConsumerState<_DailyReminderSetting> createState() => _DailyReminderSettingState();
}

class _DailyReminderSettingState extends ConsumerState<_DailyReminderSetting> {
  bool _loading = true;
  bool _enabled = false;
  int _hour = 20;
  int _minute = 30;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _enabled = prefs.getBool('daily_reminder_enabled') ?? false;
        _hour = prefs.getInt('daily_reminder_hour') ?? 20;
        _minute = prefs.getInt('daily_reminder_minute') ?? 30;
        _loading = false;
      });
    }
  }

  String _formatTime() {
    final period = _hour >= 12 ? 'PM' : 'AM';
    final displayHour = _hour % 12 == 0 ? 12 : _hour % 12;
    final displayMinute = _minute.toString().padLeft(2, '0');
    return '$displayHour:$displayMinute $period';
  }

  Future<void> _onToggle(bool value) async {
    final notifService = ref.read(localNotificationServiceProvider);
    if (value) {
      // Request permission only on explicit user action (zero onboarding friction)
      final granted = await notifService.requestNotificationPermission();
      if (!granted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please enable notification permission in Android Settings to receive reminders.'),
              backgroundColor: AppColors.danger,
            ),
          );
        }
        return;
      }
      await notifService.scheduleDailyExpenseReminder(hour: _hour, minute: _minute);
    } else {
      await notifService.cancelDailyExpenseReminder();
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('daily_reminder_enabled', value);
    if (mounted) setState(() => _enabled = value);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _hour, minute: _minute),
    );
    if (picked != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('daily_reminder_hour', picked.hour);
      await prefs.setInt('daily_reminder_minute', picked.minute);
      if (mounted) {
        setState(() {
          _hour = picked.hour;
          _minute = picked.minute;
        });
      }
      if (_enabled) {
        final notifService = ref.read(localNotificationServiceProvider);
        await notifService.scheduleDailyExpenseReminder(hour: picked.hour, minute: picked.minute);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          title: const Text('Daily Expense Reminder',
              style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w600)),
          subtitle: Text(
            'Evening check-in at ${_formatTime()} to log daily transactions',
            style: const TextStyle(fontSize: 11),
          ),
          value: _enabled,
          onChanged: _onToggle,
          activeColor: AppColors.primaryColor,
          contentPadding: EdgeInsets.zero,
        ),
        if (_enabled) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: _pickTime,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(PhosphorIcons.clock(PhosphorIconsStyle.bold), size: 14, color: AppColors.primaryColor),
                    const SizedBox(width: 6),
                    Text(
                      'Reminder Time: ${_formatTime()}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textMain),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.arrow_drop_down, size: 16, color: AppColors.textMuted),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _RateAppCard extends StatelessWidget {
  const _RateAppCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF59E0B).withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 24),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Enjoying the App?',
                  style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold, fontSize: 14),
                ),
                SizedBox(height: 2),
                Text(
                  'Support us with a 5-star review on Google Play!',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () => InAppReviewService.openStoreListing(),
            style: TextButton.styleFrom(
              backgroundColor: AppColors.primaryColor,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Rate Us', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _WorkspaceTab extends ConsumerStatefulWidget {
  const _WorkspaceTab();

  @override
  ConsumerState<_WorkspaceTab> createState() => _WorkspaceTabState();
}

class _WorkspaceTabState extends ConsumerState<_WorkspaceTab> {
  final Set<String> _expandedWsIds = {};

  final List<Map<String, dynamic>> _workspaceIcons = [
    {'name': 'buildings', 'icon': PhosphorIcons.buildings()},
    {'name': 'user', 'icon': PhosphorIcons.user()},
    {'name': 'users', 'icon': PhosphorIcons.users()},
    {'name': 'briefcase', 'icon': PhosphorIcons.briefcase()},
    {'name': 'house', 'icon': PhosphorIcons.house()},
    {'name': 'storefront', 'icon': PhosphorIcons.storefront()},
    {'name': 'globe', 'icon': PhosphorIcons.globe()},
    {'name': 'heart', 'icon': PhosphorIcons.heart()},
    {'name': 'graduationCap', 'icon': PhosphorIcons.graduationCap()},
    {'name': 'palette', 'icon': PhosphorIcons.palette()},
  ];

  IconData _getWorkspaceIcon(String? name, bool isPersonal) {
    if (name == null)
      return isPersonal ? PhosphorIcons.user() : PhosphorIcons.buildings();
    try {
      return _workspaceIcons.firstWhere((i) => i['name'] == name)['icon']
          as IconData;
    } catch (_) {
      return isPersonal ? PhosphorIcons.user() : PhosphorIcons.buildings();
    }
  }

  void _toggleExpanded(String id) {
    setState(() {
      if (_expandedWsIds.contains(id)) {
        _expandedWsIds.remove(id);
      } else {
        _expandedWsIds.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(workspaceProvider);
    final workspaces = workspaceState.workspaces;
    final activeWsId = workspaceState.activeWorkspaceId;
    final user = ref.watch(currentUserProvider);

    if (workspaceState.loading) {
      return const Center(
          child: CircularProgressIndicator(color: AppColors.primaryColor));
    }

    return StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(user?.uid)
            .snapshots(),
        builder: (context, snapshot) {
          final userData = snapshot.data?.data() as Map<String, dynamic>? ?? {};
          final tier = userData['tier'] ?? 'free';
          final isFree = tier == 'free';

          if (workspaces.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(PhosphorIcons.warningCircle(),
                      size: 48, color: AppColors.textMuted),
                  const SizedBox(height: 16),
                  const Text('No workspaces found',
                      style: TextStyle(
                          color: AppColors.textMain,
                          fontSize: 16,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: () =>
                        ref.read(workspaceProvider.notifier).refresh(),
                    icon: Icon(PhosphorIcons.arrowClockwise()),
                    label: const Text('Refresh Data'),
                  ),
                ],
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () => ref.read(workspaceProvider.notifier).refresh(),
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 800),
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Your Workspaces',
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: AppColors.textMain,
                                letterSpacing: -0.5)),
                        if (isFree)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                                color: AppColors.warning.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(8)),
                            child: Row(
                              children: [
                                Icon(PhosphorIcons.lockKey(),
                                    size: 12, color: AppColors.warning),
                                const SizedBox(width: 4),
                                const Text('LIMIT: 1',
                                    style: TextStyle(
                                        color: AppColors.warning,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ...workspaces
                        .map((ws) => _buildWorkspaceCard(
                            ws, activeWsId == ws.id, user?.uid, isFree))
                        .toList(),
                    if (workspaceState.pendingInvites.isNotEmpty) ...[
                      const SizedBox(height: 32),
                      const Text('Invitations Received',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: AppColors.textMain,
                              letterSpacing: -0.5)),
                      const SizedBox(height: 16),
                      ...workspaceState.pendingInvites
                          .map((invite) => PendingInviteCard(invite: invite)),
                    ],
                    const SizedBox(height: 32),
                    _buildCreateWorkspaceButton(isFree, workspaces.length),
                    if (isFree && workspaces.length >= 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                            'Upgrade to Savvy to create unlimited shared workspaces.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11,
                                fontWeight: FontWeight.w500)),
                      ),
                  ],
                ),
              ),
            ),
          );
        });
  }

  Widget _buildWorkspaceCard(
      Workspace ws, bool isActive, String? userId, bool isFree) {
    final isOwner = ws.ownerId == userId;
    final isPersonal = ws.id == userId;
    final currentMember = userId != null ? ws.members[userId] : null;
    final userRole = currentMember?.role ?? (isOwner ? 'owner' : 'viewer');
    final perms = ref.watch(workspacePermissionsProvider);
    final canManage = RbacHelper.canManageMembers(perms);
    final isExpanded = _expandedWsIds.contains(ws.id);
    final roleLabel = RbacHelper.roleDisplayName(ws, userId);
    final roleColor = RbacHelper.roleColorForWorkspace(ws, userId);

    return GestureDetector(
      onLongPress: (isOwner && !isPersonal) ? () => _confirmDeleteWorkspace(ws) : null,
      onTap: !isActive
          ? () {
              if (ws.id != null)
                ref.read(workspaceProvider.notifier).switchWorkspace(ws.id!);
            }
          : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              roleColor.withOpacity(isActive ? 0.10 : 0.05),
              AppColors.surface
            ],
          ),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
              color: isActive
                  ? AppColors.primaryColor.withOpacity(0.5)
                  : AppColors.border.withOpacity(0.15),
              width: isActive ? 2 : 1),
          boxShadow: isActive
              ? [
                  BoxShadow(
                      color: AppColors.primaryColor.withOpacity(0.1),
                      blurRadius: 15,
                      offset: const Offset(0, 5))
                ]
              : [],
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _MaybeTappable(
                        onTap: canManage ? () => _showIconPicker(ws) : null,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: roleColor.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(16),
                            border: canManage
                                ? Border.all(color: roleColor.withOpacity(0.3))
                                : null,
                          ),
                          child: Icon(_getWorkspaceIcon(ws.icon, isOwner),
                              color: roleColor, size: 24),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: _MaybeTappable(
                                    onTap: canManage
                                        ? () => _showRenameWorkspaceModal(
                                            context, ref, ws)
                                        : null,
                                    child: Text(ws.name,
                                        style: const TextStyle(
                                            color: AppColors.textMain,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: -0.5),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis),
                                  ),
                                ),
                                if (canManage && !isOwner) ...[
                                  const SizedBox(width: 4),
                                  GestureDetector(
                                    onTap: () => _showRenameWorkspaceModal(
                                        context, ref, ws),
                                    child: Icon(PhosphorIcons.pencilSimple(),
                                        color: AppColors.textMuted, size: 14),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: roleColor.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(RbacHelper.roleIcon(roleLabel),
                                          size: 10, color: roleColor),
                                      const SizedBox(width: 3),
                                      Text(roleLabel.toUpperCase(),
                                          style: TextStyle(
                                              color: roleColor,
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: 0.4)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppColors.textMuted.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                      '${ws.members.length} member${ws.members.length == 1 ? '' : 's'}',
                                      style: TextStyle(
                                          color: AppColors.textMuted,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (isActive)
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                              color: AppColors.income.withOpacity(0.15),
                              shape: BoxShape.circle),
                          child: Icon(
                              PhosphorIcons.check(PhosphorIconsStyle.bold),
                              color: AppColors.income,
                              size: 16),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.bgDeep,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: AppColors.border.withOpacity(0.4)),
                          ),
                          child: const Text('Switch',
                              style: TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (canManage)
                        Expanded(child: _buildInviteButton(ws, isFree)),
                      const SizedBox(width: 12),
                      IconButton(
                        onPressed: () {
                          if (ws.id != null) _toggleExpanded(ws.id!);
                        },
                        icon: Icon(
                            isExpanded
                                ? PhosphorIcons.caretUp()
                                : PhosphorIcons.caretDown(),
                            size: 20),
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.bgDeep,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (isExpanded) ...[
              const Divider(height: 1),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                    color: AppColors.bgDeep.withOpacity(0.5),
                    borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(24))),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Members',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: AppColors.textMain)),
                        if (!isOwner && isActive)
                          TextButton.icon(
                            onPressed: () {
                              if (ws.id != null)
                                _leaveWorkspace(context, ref, ws.id!, ws.name);
                            },
                            icon: Icon(PhosphorIcons.signOut(), size: 14),
                            label: const Text('Leave',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w800)),
                            style: TextButton.styleFrom(
                                foregroundColor: AppColors.danger,
                                padding: EdgeInsets.zero),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ...ws.members.entries
                        .map((entry) => _buildMemberRow(ws, entry.key,
                            entry.value, canManage, userId, userRole))
                        .toList(),
                    _buildPendingInvites(ws.id ?? '', canManage),
                    if (isOwner && !ws.isPersonal) ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Divider(height: 1, thickness: 0.5),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => _confirmDeleteWorkspace(ws),
                          icon: Icon(PhosphorIcons.trash(), size: 14),
                          label: const Text('Delete Workspace',
                              style: TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w800)),
                          style: TextButton.styleFrom(
                              foregroundColor:
                                  AppColors.danger.withOpacity(0.7),
                              padding: EdgeInsets.zero),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMemberRow(Workspace ws, String memberId, WorkspaceMember member,
      bool canManage, String? currentUserId, String currentUserRole) {
    final isTargetOwner = memberId == ws.ownerId;
    final isSelf = memberId == currentUserId;
    final canManageThisMember = canManage &&
        !isTargetOwner &&
        !isSelf &&
        !(currentUserRole == 'admin' && member.role == 'admin');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          MemberAvatar(
            userId: memberId,
            fallbackPhotoURL: member.photoURL,
            displayName: member.displayName,
            email: member.email,
            radius: 20,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(member.displayName ?? member.email,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.textMain,
                              fontSize: 15),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    if (isSelf)
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                            color: AppColors.primaryColor.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(6)),
                        child: const Text('YOU',
                            style: TextStyle(
                                fontSize: 9,
                                color: AppColors.primaryColor,
                                fontWeight: FontWeight.w900)),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(member.email,
                    style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                        fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(width: 24),
          if (canManageThisMember)
            Theme(
              // The default light splash/highlight otherwise washes out
              // this small colored badge on tap, making it briefly look
              // like it's disappeared.
              data: Theme.of(context).copyWith(
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent),
              child: PopupMenuButton<String>(
                color: AppColors.surface,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                offset: const Offset(0, 30),
                onSelected: (value) async {
                  final wsId = ws.id;
                  if (wsId == null) return;
                  if (value == 'remove') {
                    _removeMember(context, ref, wsId, memberId,
                        member.displayName ?? member.email);
                  } else if (member.role != value) {
                    try {
                      await ref
                          .read(workspaceProvider.notifier)
                          .updateMemberRole(wsId, memberId, value);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(
                                  'Role updated to ${value[0].toUpperCase()}${value.substring(1)}'),
                              backgroundColor: AppColors.success),
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(ErrorHandler.userFriendlyError(e)),
                              backgroundColor: AppColors.danger),
                        );
                      }
                    }
                  }
                },
                itemBuilder: (context) => [
                  _buildPopupItem('admin', 'Admin', PhosphorIcons.shieldStar()),
                  _buildPopupItem(
                      'editor', 'Editor', PhosphorIcons.pencilLine()),
                  _buildPopupItem('viewer', 'Viewer', PhosphorIcons.eye()),
                  const PopupMenuDivider(),
                  _buildPopupItem(
                      'remove', 'Remove', PhosphorIcons.userMinus()),
                ],
                child: _buildRoleBadge(isTargetOwner ? 'owner' : member.role,
                    isManageable: true),
              ),
            )
          else
            _buildRoleBadge(isTargetOwner ? 'owner' : member.role),
        ],
      ),
    );
  }

  Widget _buildRoleBadge(String role, {bool isManageable = false}) {
    final color = RbacHelper.roleColor(role);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.3), width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(RbacHelper.roleIcon(role), size: 11, color: color),
          const SizedBox(width: 5),
          Text(role.toUpperCase(),
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: color,
                  letterSpacing: 0.8)),
          if (isManageable) ...[
            const SizedBox(width: 6),
            Icon(PhosphorIcons.caretDown(), size: 12, color: color),
          ],
        ],
      ),
    );
  }

  Widget _buildPendingInvites(String workspaceId, bool canManage) {
    if (!canManage) return const SizedBox.shrink();
    final sentInvitesAsync =
        ref.watch(workspaceSentInvitesProvider(workspaceId));

    return sentInvitesAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (invites) {
        if (invites.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Pending Invites',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: AppColors.textMuted)),
            ),
            ...invites.map((invite) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: AppColors.warning.withOpacity(0.2))),
                  child: Row(
                    children: [
                      Icon(PhosphorIcons.envelope(),
                          color: AppColors.warning, size: 16),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(invite.email,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.textMain,
                                fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        icon: Icon(PhosphorIcons.shareNetwork(),
                            color: AppColors.primaryColor, size: 16),
                        tooltip: 'Share Invite Link',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () {
                          if (invite.id == null) return;
                          final link =
                              'https://app.advancedmoneytracker.com/invite?id=${invite.id}';
                          Share.share(
                            'Join our workspace on Advanced Money Tracker:\n$link',
                            subject: 'Workspace Invitation',
                          );
                        },
                      ),
                      const SizedBox(width: 6),
                      Theme(
                        data: Theme.of(context).copyWith(
                            splashColor: Colors.transparent,
                            highlightColor: Colors.transparent),
                        child: PopupMenuButton<String>(
                          color: AppColors.surface,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                          offset: const Offset(0, 30),
                          onSelected: (value) async {
                            if (invite.id == null) return;
                            if (value == 'cancel') {
                              _cancelInvite(context, invite.id!);
                              return;
                            }
                            if (value == 'copy_link') {
                              final link =
                                  'https://app.advancedmoneytracker.com/invite?id=${invite.id}';
                              Clipboard.setData(ClipboardData(text: link));
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Invite link copied to clipboard!'),
                                    backgroundColor: AppColors.success,
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                              }
                              return;
                            }
                            if (value == 'share_link') {
                              final link =
                                  'https://app.advancedmoneytracker.com/invite?id=${invite.id}';
                              Share.share(
                                'Join our workspace on Advanced Money Tracker:\n$link',
                                subject: 'Workspace Invitation',
                              );
                              return;
                            }
                            try {
                              await ref.read(changeInviteRoleProvider)(
                                  inviteId: invite.id!, role: value);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          'Role changed to ${value[0].toUpperCase()}${value.substring(1)}'),
                                      backgroundColor: AppColors.success),
                                );
                              }
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          ErrorHandler.userFriendlyError(e)),
                                      backgroundColor: AppColors.danger),
                                );
                              }
                            }
                          },
                          itemBuilder: (context) => [
                            _buildPopupItem(
                                'copy_link', 'Copy Invite Link', PhosphorIcons.copy()),
                            _buildPopupItem(
                                'share_link', 'Share Link', PhosphorIcons.shareNetwork()),
                            const PopupMenuDivider(),
                            _buildPopupItem(
                                'admin', 'Admin', PhosphorIcons.shieldStar()),
                            _buildPopupItem(
                                'editor', 'Editor', PhosphorIcons.pencilLine()),
                            _buildPopupItem(
                                'viewer', 'Viewer', PhosphorIcons.eye()),
                            const PopupMenuDivider(),
                            _buildPopupItem('cancel', 'Cancel Invitation',
                                PhosphorIcons.trash(),
                                isDanger: true),
                          ],
                          child:
                              _buildRoleBadge(invite.role, isManageable: true),
                        ),
                      ),
                    ],
                  ),
                )),
          ],
        );
      },
    );
  }

  Future<void> _cancelInvite(BuildContext context, String inviteId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Cancel Invitation',
            style: TextStyle(
                fontWeight: FontWeight.w900,
                color: AppColors.textMain,
                fontSize: 18)),
        content: const Text(
            'The invitee will no longer be able to join. Continue?',
            style: TextStyle(color: AppColors.textMuted)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Go Back',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel Invite',
                style: TextStyle(
                    color: AppColors.danger, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(cancelInviteProvider)(inviteId: inviteId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Invitation cancelled'),
              backgroundColor: AppColors.success),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(ErrorHandler.userFriendlyError(e)),
              backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Widget _buildCreateWorkspaceButton(bool isFree, int count) {
    final bool canCreate = !isFree || count < 1;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: canCreate
                ? AppColors.primaryColor.withOpacity(0.2)
                : AppColors.textMuted.withOpacity(0.1)),
        color:
            canCreate ? Colors.transparent : AppColors.bgDeep.withOpacity(0.5),
      ),
      child: InkWell(
        onTap: canCreate
            ? () => _showCreateWorkspaceDialog(context, ref)
            : () => openPaywall(context),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(canCreate ? PhosphorIcons.plus() : PhosphorIcons.lockKey(),
                  color:
                      canCreate ? AppColors.primaryColor : AppColors.textMuted,
                  size: 18),
              const SizedBox(width: 10),
              Text(
                  canCreate
                      ? 'Create New Workspace'
                      : 'Unlock Multi-Workspaces',
                  style: TextStyle(
                      color: canCreate
                          ? AppColors.primaryColor
                          : AppColors.textMuted,
                      fontWeight: FontWeight.w800,
                      fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInviteButton(Workspace ws, bool isFree) {
    final memberCount = ws.members.length;
    final bool isLocked = isFree && memberCount > 1;

    return ElevatedButton.icon(
      onPressed: isLocked
          ? () => openPaywall(context)
          : (ws.id != null)
              ? () => _showInviteModal(context, ref, ws.id!, ws.name)
              : null,
      icon: Icon(isLocked ? PhosphorIcons.lockKey() : PhosphorIcons.userPlus(),
          size: 14),
      label: Text(
        isLocked ? 'Upgrade to invite more' : 'Invite Members',
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: isLocked
            ? AppColors.textMuted.withOpacity(0.1)
            : AppColors.primaryColor,
        foregroundColor: isLocked ? AppColors.textMuted : Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _confirmDeleteWorkspace(Workspace ws) async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Delete Workspace?',
              style: TextStyle(
                  fontWeight: FontWeight.bold, color: AppColors.textMain)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  'Are you sure you want to delete "${ws.name}"? This action cannot be undone and all data within this workspace will be lost.',
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 13)),
              const SizedBox(height: 20),
              Text('Type "${ws.name}" to confirm:',
                  style: const TextStyle(
                      color: AppColors.textMain,
                      fontWeight: FontWeight.bold,
                      fontSize: 12)),
              const SizedBox(height: 8),
              TextField(
                controller: controller,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                    color: AppColors.textMain, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  hintText: ws.name,
                  hintStyle:
                      TextStyle(color: AppColors.textMuted.withOpacity(0.3)),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            TextButton(
                onPressed: controller.text.trim() == ws.name
                    ? () => Navigator.pop(context, true)
                    : null,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  disabledForegroundColor: AppColors.textMuted.withOpacity(0.3),
                ),
                child: const Text('Delete Workspace',
                    style: TextStyle(fontWeight: FontWeight.bold))),
          ],
        ),
      ),
    );

    final wsId = ws.id;
    if (wsId == null) return;
    if (confirmed == true) {
      try {
        await ref.read(workspaceProvider.notifier).deleteWorkspace(wsId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Workspace deleted'),
                backgroundColor: AppColors.success),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(ErrorHandler.userFriendlyError(e)),
                backgroundColor: AppColors.danger),
          );
        }
      }
    }
  }

  void _showCreateWorkspaceDialog(BuildContext context, WidgetRef ref) {
    final controller = TextEditingController();
    String selectedIcon = 'buildings';
    bool isCreating = false;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text('New Workspace',
              style: TextStyle(
                  fontWeight: FontWeight.bold, color: AppColors.textMain)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                maxLength: 25,
                enabled: !isCreating,
                style: const TextStyle(color: AppColors.textMain),
                decoration: InputDecoration(
                  labelText: 'Workspace Name',
                  hintText: 'e.g. Family, Business',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
              const SizedBox(height: 20),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Select Icon',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textMuted)),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 50,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _workspaceIcons.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final item = _workspaceIcons[index];
                    final isSelected = selectedIcon == item['name'];
                    return GestureDetector(
                      onTap: isCreating
                          ? null
                          : () =>
                              setModalState(() => selectedIcon = item['name']),
                      child: Container(
                        width: 50,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColors.primaryColor
                              : AppColors.bgDeep,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: isSelected
                                  ? AppColors.primaryColor
                                  : AppColors.border.withOpacity(0.3)),
                        ),
                        child: Icon(item['icon'],
                            color:
                                isSelected ? Colors.white : AppColors.textMuted,
                            size: 20),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: isCreating ? null : () => Navigator.pop(context),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: isCreating
                  ? null
                  : () async {
                      if (controller.text.trim().isNotEmpty) {
                        setModalState(() => isCreating = true);
                        try {
                          await ref
                              .read(workspaceProvider.notifier)
                              .createWorkspace(controller.text.trim(),
                                  icon: selectedIcon);
                          if (context.mounted) Navigator.pop(context);
                        } catch (e) {
                          setModalState(() => isCreating = false);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content:
                                      Text(ErrorHandler.userFriendlyError(e)),
                                  backgroundColor: AppColors.danger),
                            );
                          }
                        }
                      }
                    },
              style: ElevatedButton.styleFrom(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                minimumSize: const Size(100, 44),
              ),
              child: isCreating
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Text('Create'),
            ),
          ],
        ),
      ),
    );
  }

  void _showIconPicker(Workspace ws) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Change Icon',
            style: TextStyle(
                fontWeight: FontWeight.bold, color: AppColors.textMain)),
        content: SizedBox(
          width: double.maxFinite,
          child: GridView.builder(
            shrinkWrap: true,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
            ),
            itemCount: _workspaceIcons.length,
            itemBuilder: (context, index) {
              final item = _workspaceIcons[index];
              final isSelected = ws.icon == item['name'];
              final wsId = ws.id;
              return GestureDetector(
                onTap: wsId == null
                    ? null
                    : () async {
                        await ref
                            .read(workspaceProvider.notifier)
                            .updateWorkspaceIcon(wsId, item['name']);
                        if (context.mounted) Navigator.pop(context);
                      },
                child: Container(
                  decoration: BoxDecoration(
                    color:
                        isSelected ? AppColors.primaryColor : AppColors.bgDeep,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: isSelected
                            ? AppColors.primaryColor
                            : AppColors.border.withOpacity(0.3)),
                  ),
                  child: Icon(item['icon'],
                      color: isSelected ? Colors.white : AppColors.textMuted,
                      size: 20),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  PopupMenuItem<String> _buildPopupItem(
      String value, String label, IconData icon,
      {bool isDanger = false}) {
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon,
              size: 18,
              color: isDanger ? AppColors.danger : AppColors.textMuted),
          const SizedBox(width: 12),
          Text(label,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: isDanger ? AppColors.danger : AppColors.textMain,
              )),
        ],
      ),
    );
  }

  void _showInviteModal(BuildContext context, WidgetRef ref, String workspaceId,
      String workspaceName) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) =>
          InviteModalV2(workspaceId: workspaceId, workspaceName: workspaceName),
    );
  }

  void _showRenameWorkspaceModal(
      BuildContext context, WidgetRef ref, Workspace workspace) {
    final controller = TextEditingController(text: workspace.name);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Rename Workspace',
            style: TextStyle(
                fontWeight: FontWeight.bold, color: AppColors.textMain)),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 20,
          keyboardType: TextInputType.name,
          inputFormatters: [
            FilteringTextInputFormatter.allow(
                RegExp(r'[a-zA-Z0-9\s&#\-_.,!@()]'))
          ], // Expanded symbols
          style: const TextStyle(color: AppColors.textMain),
          decoration: InputDecoration(
            labelText: 'Workspace Name',
            counterText: "",
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              if (controller.text.trim().isNotEmpty && workspace.id != null) {
                await ref
                    .read(workspaceProvider.notifier)
                    .renameWorkspace(workspace.id!, controller.text.trim());
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('Rename',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryColor)),
          ),
        ],
      ),
    );
  }

  void _removeMember(BuildContext context, WidgetRef ref, String workspaceId,
      String userId, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Remove Member?',
            style: TextStyle(
                fontWeight: FontWeight.bold, color: AppColors.textMain)),
        content: Text(
            'Are you sure you want to remove $name from this workspace?',
            style: const TextStyle(color: AppColors.textMuted)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              child: const Text('Remove',
                  style: TextStyle(fontWeight: FontWeight.bold))),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await ref
            .read(workspaceProvider.notifier)
            .removeMember(workspaceId, userId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Member removed'),
                backgroundColor: AppColors.success),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(ErrorHandler.userFriendlyError(e)),
                backgroundColor: AppColors.danger),
          );
        }
      }
    }
  }

  void _leaveWorkspace(BuildContext context, WidgetRef ref, String workspaceId,
      String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Leave Workspace?',
            style: TextStyle(
                fontWeight: FontWeight.bold, color: AppColors.textMain)),
        content: Text('You will no longer have access to $name data.',
            style: const TextStyle(color: AppColors.textMuted)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Stay')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              child: const Text('Leave',
                  style: TextStyle(fontWeight: FontWeight.bold))),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await ref.read(workspaceProvider.notifier).leaveWorkspace(workspaceId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Left workspace'),
                backgroundColor: AppColors.success),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(ErrorHandler.userFriendlyError(e)),
                backgroundColor: AppColors.danger),
          );
        }
      }
    }
  }
}

class _CategoriesTab extends ConsumerStatefulWidget {
  const _CategoriesTab();

  @override
  ConsumerState<_CategoriesTab> createState() => _CategoriesTabState();
}

class _CategoriesTabState extends ConsumerState<_CategoriesTab> {
  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(categoryTypesProvider);
    final canManageCategories =
        RbacHelper.canWriteData(ref.watch(workspacePermissionsProvider));

    return categoriesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text(ErrorHandler.userFriendlyError(e))),
      data: (allCategories) {
        // DEDUPLICATION LOGIC
        final uniqueCategoriesMap = <String, CategoryType>{};
        for (var c in allCategories) {
          final key = '${c.transactionType}_${c.name.toLowerCase()}';
          if (!uniqueCategoriesMap.containsKey(key)) {
            uniqueCategoriesMap[key] = c;
          }
        }
        final categories = uniqueCategoriesMap.values.toList();

        final incomeCats =
            categories.where((c) => c.transactionType == 'income').toList();
        final expenseCats =
            categories.where((c) => c.transactionType == 'expense').toList();
        final goalCats =
            categories.where((c) => c.transactionType == 'goal').toList();
        final scheduledCats =
            categories.where((c) => c.transactionType == 'scheduled').toList();
        final loanCats =
            categories.where((c) => c.transactionType == 'loan').toList();

        return Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 800),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                _buildAccordion(
                  'Income',
                  PhosphorIcons.trendUp(PhosphorIconsStyle.bold),
                  AppColors.success,
                  'income',
                  incomeCats,
                  canManageCategories,
                ),
                const SizedBox(height: 16),
                _buildAccordion(
                  'Expense',
                  PhosphorIcons.trendDown(PhosphorIconsStyle.bold),
                  AppColors.expense,
                  'expense',
                  expenseCats,
                  canManageCategories,
                ),
                const SizedBox(height: 16),
                _buildAccordion(
                  'Goals',
                  PhosphorIcons.target(PhosphorIconsStyle.bold),
                  AppColors.primaryColor,
                  'goal',
                  goalCats,
                  canManageCategories,
                ),
                const SizedBox(height: 16),
                _buildAccordion(
                  'Scheduled',
                  PhosphorIcons.calendarCheck(PhosphorIconsStyle.bold),
                  AppColors.warning,
                  'scheduled',
                  scheduledCats,
                  canManageCategories,
                ),
                const SizedBox(height: 16),
                _buildAccordion(
                  'Loans & EMI',
                  PhosphorIcons.bank(PhosphorIconsStyle.bold),
                  const Color(0xFF6366F1),
                  'loan',
                  loanCats,
                  canManageCategories,
                ),
                if (categories.isEmpty) ...[
                  const SizedBox(height: 40),
                  Center(
                    child: TextButton.icon(
                      onPressed: () => _initializeDefaultCategories(ref),
                      icon: Icon(PhosphorIcons.sparkle()),
                      label: const Text('Initialize Defaults'),
                    ),
                  ),
                ]
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAccordion(String title, IconData icon, Color color, String type,
      List<CategoryType> cats, bool canManageCategories) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border.withOpacity(0.1)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, color: color, size: 20),
          ),
          title: Text(title,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textMain)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Opacity(
                opacity: canManageCategories ? 1.0 : 0.4,
                child: IconButton(
                  onPressed: canManageCategories
                      ? () =>
                          _showCategoryEditor(context, ref, initialType: type)
                      : () => RbacHelper.showNoPermissionSnackbar(context),
                  icon: Icon(
                      canManageCategories
                          ? PhosphorIcons.plusCircle()
                          : PhosphorIcons.lock(),
                      color: AppColors.primaryColor,
                      size: 22),
                ),
              ),
              Icon(PhosphorIcons.caretDown(),
                  size: 16, color: AppColors.textMuted),
            ],
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            if (cats.isEmpty)
              _buildEmptyHint('No categories added yet.')
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount:
                      MediaQuery.of(context).size.width > 900 ? 2 : 1,
                  mainAxisExtent: 80,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 0,
                ),
                itemCount: cats.length,
                itemBuilder: (context, index) => _CategoryTile(
                  cat: cats[index],
                  onTap: canManageCategories
                      ? () => _showCategoryEditor(context, ref,
                          category: cats[index])
                      : () => RbacHelper.showNoPermissionSnackbar(context),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyHint(String message) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border.withOpacity(0.1)),
      ),
      child: Text(message,
          style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
              fontWeight: FontWeight.w500)),
    );
  }

  void _initializeDefaultCategories(WidgetRef ref) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    await ref
        .read(firestoreServiceProvider)
        .initializeDefaultCategories(user.uid);
  }

  void _showCategoryEditor(BuildContext context, WidgetRef ref,
      {CategoryType? category, String? initialType}) {
    final nameController = TextEditingController(text: category?.name ?? '');
    String type = category?.transactionType ?? initialType ?? 'expense';
    Color pickerColor = Color(
        int.parse((category?.color ?? '#3B82F6').replaceAll('#', '0xFF')));
    String selectedIcon = category?.icon ?? 'tag';
    final budgetController = TextEditingController(
        text: (category?.budgetLimit ?? 0) > 0
            ? Formatters.amountInput(category!.budgetLimit)
            : '');

    final List<Map<String, dynamic>> iconOptions = [
      {'name': 'money', 'icon': PhosphorIcons.money()},
      {'name': 'briefcase', 'icon': PhosphorIcons.briefcase()},
      {'name': 'bag', 'icon': PhosphorIcons.bag()},
      {'name': 'gameController', 'icon': PhosphorIcons.gameController()},
      {'name': 'piggyBank', 'icon': PhosphorIcons.piggyBank()},
      {'name': 'chartLineUp', 'icon': PhosphorIcons.chartLineUp()},
      {'name': 'target', 'icon': PhosphorIcons.target()},
      {'name': 'calendarCheck', 'icon': PhosphorIcons.calendarCheck()},
      {'name': 'pizza', 'icon': PhosphorIcons.pizza()},
      {'name': 'car', 'icon': PhosphorIcons.car()},
      {'name': 'house', 'icon': PhosphorIcons.house()},
      {'name': 'lightning', 'icon': PhosphorIcons.lightning()},
      {'name': 'tag', 'icon': PhosphorIcons.tag()},
      {'name': 'heart', 'icon': PhosphorIcons.heart()},
    ];

    final isExpenseCategory = type == 'expense';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                          category == null
                              ? 'New ${type.toUpperCase()} Category'
                              : 'Edit Category',
                          style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: AppColors.textMain)),
                      IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: Icon(PhosphorIcons.x())),
                    ],
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: nameController,
                    maxLength: 20,
                    style: const TextStyle(
                        color: AppColors.textMain, fontWeight: FontWeight.w700),
                    decoration: InputDecoration(
                      labelText: 'Category Name',
                      hintText: 'e.g. Coffee, Rent, Side Gig',
                      counterText: "",
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Category Color',
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textMuted)),
                      GestureDetector(
                        onTap: () {
                          showDialog(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('Pick a color'),
                              content: SingleChildScrollView(
                                child: ColorPicker(
                                  pickerColor: pickerColor,
                                  onColorChanged: (c) =>
                                      setModalState(() => pickerColor = c),
                                ),
                              ),
                              actions: [
                                ElevatedButton(
                                  child: const Text('Got it'),
                                  onPressed: () => Navigator.of(context).pop(),
                                ),
                              ],
                            ),
                          );
                        },
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: pickerColor,
                            shape: BoxShape.circle,
                            border:
                                Border.all(color: AppColors.border, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  const Text('Select Icon',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textMuted)),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 60,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: iconOptions.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final item = iconOptions[index];
                        final isSelected = selectedIcon == item['name'];
                        return GestureDetector(
                          onTap: () =>
                              setModalState(() => selectedIcon = item['name']),
                          child: Container(
                            width: 50,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.primaryColor
                                  : AppColors.bgDeep,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: isSelected
                                      ? AppColors.primaryColor
                                      : AppColors.border.withOpacity(0.3)),
                            ),
                            child: Icon(item['icon'],
                                color: isSelected
                                    ? Colors.white
                                    : AppColors.textMuted,
                                size: 24),
                          ),
                        );
                      },
                    ),
                  ),
                  if (isExpenseCategory) ...[
                    const SizedBox(height: 24),
                    const Text('Set Budget (Optional)',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textMuted)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: budgetController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(
                          color: AppColors.textMain,
                          fontWeight: FontWeight.w700),
                      decoration: InputDecoration(
                        labelText: 'Monthly Budget',
                        hintText: 'e.g. 5000',
                        prefixText: '₹ ',
                        prefixStyle: const TextStyle(
                            color: AppColors.textMain,
                            fontWeight: FontWeight.w700),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16)),
                        helperText: 'Leave empty for no budget limit',
                        helperStyle:
                            TextStyle(color: AppColors.textMuted, fontSize: 12),
                      ),
                    ),
                  ],
                  const SizedBox(height: 32),
                  ElevatedButton(
                    onPressed: () async {
                      if (nameController.text.isEmpty) return;
                      final user = ref.read(currentUserProvider);
                      final workspaceId =
                          ref.read(activeWorkspaceProvider) ?? user?.uid;

                      if (workspaceId == null) return;

                      final colorHex =
                          '#${pickerColor.value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
                      final budgetLimit =
                          double.tryParse(budgetController.text.trim()) ?? 0.0;

                      final data = {
                        'name': nameController.text.trim(),
                        'transactionType': type,
                        'color': colorHex,
                        'icon': selectedIcon,
                        'workspaceId': workspaceId,
                        'updatedAt': DateTime.now().millisecondsSinceEpoch,
                        'budgetLimit': budgetLimit,
                      };

                      // Backfill: best-effort — rename should succeed even if backfill fails
                      if (category != null &&
                          category.name != nameController.text.trim()) {
                        try {
                          final oldTxnSnap = await FirebaseFirestore.instance
                              .collection('transactions')
                              .where('category', isEqualTo: category.name)
                              .where('workspaceId', isEqualTo: workspaceId)
                              .limit(500)
                              .get();
                          if (oldTxnSnap.docs.isNotEmpty) {
                            final batch = FirebaseFirestore.instance.batch();
                            for (final doc in oldTxnSnap.docs) {
                              batch.set(doc.reference, {
                                'category': nameController.text.trim(),
                                'categoryId': category.id,
                              }, SetOptions(merge: true));
                            }
                            await batch.commit();
                          }
                        } catch (e) {
                          debugPrint(
                              'Category backfill failed (non-fatal): $e');
                        }
                      }

                      try {
                        if (category == null) {
                          data['createdAt'] =
                              DateTime.now().millisecondsSinceEpoch;
                          await FirebaseFirestore.instance
                              .collection('categoryTypes')
                              .add(data);
                        } else {
                          await FirebaseFirestore.instance
                              .collection('categoryTypes')
                              .doc(category.id)
                              .set(data, SetOptions(merge: true));
                        }
                        if (context.mounted) Navigator.pop(context);
                      } catch (e) {
                        debugPrint('Category save error: $e');
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text(
                                    'Failed to save category. Please try again.'),
                                backgroundColor: AppColors.danger),
                          );
                        }
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryColor,
                      minimumSize: const Size(double.infinity, 56),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Text(
                        category == null ? 'Create Category' : 'Save Changes',
                        style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryTile extends ConsumerWidget {
  final CategoryType cat;
  final VoidCallback onTap;
  const _CategoryTile({required this.cat, required this.onTap});

  IconData _getIcon(String? iconName) {
    switch (iconName) {
      case 'money':
        return PhosphorIcons.money();
      case 'briefcase':
        return PhosphorIcons.briefcase();
      case 'bag':
        return PhosphorIcons.bag();
      case 'gameController':
        return PhosphorIcons.gameController();
      case 'piggyBank':
        return PhosphorIcons.piggyBank();
      case 'chartLineUp':
        return PhosphorIcons.chartLineUp();
      case 'target':
        return PhosphorIcons.target();
      case 'calendarCheck':
        return PhosphorIcons.calendarCheck();
      case 'pizza':
        return PhosphorIcons.pizza();
      case 'car':
        return PhosphorIcons.car();
      case 'house':
        return PhosphorIcons.house();
      case 'lightning':
        return PhosphorIcons.lightning();
      case 'heart':
        return PhosphorIcons.heart();
      default:
        return PhosphorIcons.tag();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Color itemColor;
    try {
      itemColor = Color(int.parse(cat.color.replaceAll('#', '0xFF')));
    } catch (_) {
      itemColor = AppColors.primaryColor;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.bgDeep.withOpacity(0.3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border.withOpacity(0.05)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                      color: itemColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12)),
                  child: Icon(_getIcon(cat.icon), color: itemColor, size: 20),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(cat.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.textMain,
                              fontSize: 15),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(cat.transactionType.toUpperCase(),
                          style: TextStyle(
                              fontSize: 9,
                              color: itemColor.withOpacity(0.7),
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5)),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(PhosphorIcons.trash(),
                      size: 18, color: AppColors.danger.withOpacity(0.5)),
                  onPressed: () => _confirmDelete(context, ref),
                  constraints: const BoxConstraints(),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref) async {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;

    final user = ref.read(currentUserProvider);
    final activeWorkspaceId = ref.read(activeWorkspaceProvider) ?? user?.uid;

    if (activeWorkspaceId == null) return;

    // Check if any current-month transactions use this category
    // Single where() to avoid needing a composite index
    List<Map<String, dynamic>> allTxnData;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('transactions')
          .where('workspaceId', isEqualTo: activeWorkspaceId)
          .limit(100)
          .get();
      allTxnData = snap.docs.map((d) => d.data()).toList();
    } catch (_) {
      allTxnData = [];
    }

    final hasCurrentMonthTxn = allTxnData.any((data) {
      final date = data['date'] as int? ?? 0;
      return date >= monthStart &&
          ((data['categoryId'] as String?) == cat.id ||
              (data['category'] as String?) == cat.name);
    });

    if (hasCurrentMonthTxn) {
      if (!context.mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Category In Use',
              style: TextStyle(
                  fontWeight: FontWeight.bold, color: AppColors.textMain)),
          content: Text(
              '"${cat.name}" is being used this month. Reassign or delete those transactions before removing this category.',
              style: const TextStyle(color: AppColors.textMuted)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Delete Category?',
            style: TextStyle(
                fontWeight: FontWeight.bold, color: AppColors.textMain)),
        content: Text('Are you sure you want to delete "${cat.name}"?',
            style: const TextStyle(color: AppColors.textMuted)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              child: const Text('Delete')),
        ],
      ),
    );

    if (confirmed == true) {
      FirebaseFirestore.instance
          .collection('categoryTypes')
          .doc(cat.id)
          .delete();
    }
  }
}

class _RoleOption extends StatelessWidget {
  final String role;
  final String label;
  final String desc;
  final bool isSelected;
  final VoidCallback onTap;

  const _RoleOption({
    required this.role,
    required this.label,
    required this.desc,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = role == 'admin'
        ? AppColors.warning
        : role == 'viewer'
            ? AppColors.success
            : role == 'editor'
                ? const Color(0xFF00ACC1)
                : AppColors.textMuted;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? color.withOpacity(0.08) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? color : AppColors.border.withOpacity(0.3),
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: isSelected ? color : AppColors.textMain,
                          fontSize: 14)),
                  Text(desc,
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.textMuted)),
                ],
              ),
            ),
            if (isSelected)
              Icon(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill),
                  color: color, size: 20),
          ],
        ),
      ),
    );
  }
}
