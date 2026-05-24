import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/constants/firebase_constants.dart';
import '../../../core/constants/app_constants.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _nameController = TextEditingController();
  final _apiKeyController = TextEditingController();
  String _currency = 'INR';
  String _language = 'en';
  bool _notificationsEnabled = true;
  bool _budgetAlerts = true;
  double _monthlySavingsGoal = 0;
  double _monthlyEarningGoal = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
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
        _currency = data['currency'] as String? ?? prefs.getString('currency') ?? 'INR';
        _language = data['language'] as String? ?? prefs.getString('language') ?? 'en';
        _notificationsEnabled = data['notificationsEnabled'] as bool? ?? true;
        _budgetAlerts = data['budgetAlerts'] as bool? ?? true;
        _monthlySavingsGoal = (data['monthlySavingsGoal'] as num?)?.toDouble() ?? 0;
        _monthlyEarningGoal = (data['monthlyEarningGoal'] as num?)?.toDouble() ?? 0;
        _loading = false;
      });
    } catch (e) {
      setState(() => _loading = false);
    }
  }

  Future<void> _saveSettings() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final firestore = ref.read(firestoreServiceProvider);
    final prefs = await SharedPreferences.getInstance();

    try {
      await firestore.setDoc(FirebaseConstants.usersCollection, user.uid, {
        'displayName': _nameController.text.trim(),
        'currency': _currency,
        'language': _language,
        'notificationsEnabled': _notificationsEnabled,
        'budgetAlerts': _budgetAlerts,
        'monthlySavingsGoal': _monthlySavingsGoal,
        'monthlyEarningGoal': _monthlyEarningGoal,
      });

      await prefs.setString('language', _language);
      await prefs.setString('currency', _currency);
      await prefs.setString('gemini_api_key', _apiKeyController.text.trim());

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Settings saved successfully'), backgroundColor: AppColors.success),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error saving settings: $e'), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSection(
              title: 'Profile Settings',
              children: [
                _buildTextField(
                  controller: _nameController,
                  label: 'Display Name',
                  icon: PhosphorIcons.user(),
                ),
                const SizedBox(height: 16),
                _buildTextField(
                  controller: _apiKeyController,
                  label: 'Gemini AI API Key',
                  icon: PhosphorIcons.key(),
                  hint: 'Enter your API key for AI features',
                ),
              ],
            ),
            
            const SizedBox(height: 24),
            
            _buildSection(
              title: 'Financial Preferences',
              children: [
                _buildDropdown(
                  label: 'Primary Currency',
                  value: _currency,
                  icon: PhosphorIcons.coin(),
                  items: AppConstants.currencies.map((c) => DropdownMenuItem(
                    value: c,
                    child: Text('${AppConstants.currencySymbols[c] ?? c} - $c'),
                  )).toList(),
                  onChanged: (v) => setState(() => _currency = v!),
                ),
                const SizedBox(height: 16),
                _buildTextField(
                  label: 'Monthly Earning Goal',
                  icon: PhosphorIcons.trendUp(),
                  initialValue: _monthlyEarningGoal > 0 ? _monthlyEarningGoal.toString() : '',
                  onChanged: (v) => _monthlyEarningGoal = double.tryParse(v) ?? 0,
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 16),
                _buildTextField(
                  label: 'Monthly Savings Goal',
                  icon: PhosphorIcons.piggyBank(),
                  initialValue: _monthlySavingsGoal > 0 ? _monthlySavingsGoal.toString() : '',
                  onChanged: (v) => _monthlySavingsGoal = double.tryParse(v) ?? 0,
                  keyboardType: TextInputType.number,
                ),
              ],
            ),

            const SizedBox(height: 24),

            _buildSection(
              title: 'App Configuration',
              children: [
                _buildDropdown(
                  label: 'App Language',
                  value: _language,
                  icon: PhosphorIcons.translate(),
                  items: AppConstants.languages.map((l) => DropdownMenuItem(
                    value: l,
                    child: Text(AppConstants.languageNames[l] ?? l),
                  )).toList(),
                  onChanged: (v) => setState(() => _language = v!),
                ),
                const SizedBox(height: 12),
                _buildSwitch('Enable Notifications', _notificationsEnabled, (v) => setState(() => _notificationsEnabled = v)),
                _buildSwitch('Budget Alerts', _budgetAlerts, (v) => setState(() => _budgetAlerts = v)),
              ],
            ),

            const SizedBox(height: 40),
            
            ElevatedButton(
              onPressed: _saveSettings,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor,
                minimumSize: const Size(double.infinity, 56),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: const Text('Update Preferences', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            
            const SizedBox(height: 100),
          ],
        ),
      ),
    );
  }

  Widget _buildSection({required String title, required List<Widget> children}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 12),
          child: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.primaryColor, letterSpacing: 1)),
        ),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border.withOpacity(0.3)),
          ),
          child: Column(children: children),
        ),
      ],
    );
  }

  Widget _buildTextField({TextEditingController? controller, required String label, required IconData icon, String? initialValue, String? hint, ValueChanged<String>? onChanged, TextInputType? keyboardType}) {
    return TextFormField(
      controller: controller,
      initialValue: initialValue,
      onChanged: onChanged,
      keyboardType: keyboardType,
      style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, color: AppColors.textMuted, size: 20),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _buildSwitch(String title, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile(
      title: Text(title, style: const TextStyle(color: AppColors.textMain, fontSize: 15, fontWeight: FontWeight.w500)),
      value: value,
      onChanged: onChanged,
      activeColor: AppColors.primaryColor,
      contentPadding: EdgeInsets.zero,
    );
  }
}
