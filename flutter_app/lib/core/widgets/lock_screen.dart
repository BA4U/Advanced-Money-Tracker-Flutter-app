import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../theme/colors.dart';
import '../services/app_lock_service.dart';
import '../services/auth_service.dart';

const _kPinLength = 4;

/// Full-screen PIN entry shown over the whole app (via the Stack in
/// main.dart's MaterialApp.builder) whenever [appLockEngagedProvider] is
/// true. Blocks all interaction with the app underneath until the correct
/// PIN is entered.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String _entered = '';
  bool _wrongPin = false;
  bool _verifying = false;
  bool _biometricEnabled = false;

  @override
  void initState() {
    super.initState();
    // Auto-offer biometrics as soon as the lock screen appears (if enabled),
    // so an enrolled user rarely needs to touch the PIN pad.
    WidgetsBinding.instance.addPostFrameCallback((_) => _initBiometric());
  }

  Future<void> _initBiometric() async {
    final service = ref.read(appLockServiceProvider);
    final enabled = await service.isBiometricEnabled();
    if (!mounted) return;
    setState(() => _biometricEnabled = enabled);
    if (enabled) _promptBiometric();
  }

  Future<void> _promptBiometric() async {
    if (_verifying) return;
    final ok = await ref.read(appLockServiceProvider).authenticateBiometric();
    if (!mounted) return;
    if (ok) {
      ref.read(appLockEngagedProvider.notifier).state = false;
    }
  }

  Future<void> _onDigit(String digit) async {
    if (_verifying || _entered.length >= _kPinLength) return;
    setState(() {
      _entered += digit;
      _wrongPin = false;
    });
    if (_entered.length == _kPinLength) {
      setState(() => _verifying = true);
      final ok = await ref.read(appLockServiceProvider).verifyPin(_entered);
      if (!mounted) return;
      if (ok) {
        ref.read(appLockEngagedProvider.notifier).state = false;
      } else {
        setState(() {
          _wrongPin = true;
          _entered = '';
          _verifying = false;
        });
      }
    }
  }

  void _onBackspace() {
    if (_verifying || _entered.isEmpty) return;
    setState(() => _entered = _entered.substring(0, _entered.length - 1));
  }

  Future<void> _onForgotPin() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Forgot PIN?', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textMain)),
        content: const Text(
          "You'll be signed out and can log back in with your account password. App Lock will be turned off until you set a new PIN.",
          style: TextStyle(color: AppColors.textMuted),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Sign Out', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await ref.read(appLockServiceProvider).clearPin();
    ref.read(appLockEngagedProvider.notifier).state = false;
    await ref.read(authServiceProvider).signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.bgDeep,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: AppColors.primaryColor.withOpacity(0.1), shape: BoxShape.circle),
                  child: Icon(PhosphorIcons.lockKey(PhosphorIconsStyle.fill), color: AppColors.primaryColor, size: 36),
                ),
                const SizedBox(height: 20),
                const Text('Enter PIN', style: TextStyle(color: AppColors.textMain, fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Text(
                  _wrongPin ? 'Incorrect PIN, try again' : 'Unlock Advanced Money Tracker',
                  style: TextStyle(color: _wrongPin ? AppColors.danger : AppColors.textMuted, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 28),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(_kPinLength, (i) {
                    final filled = i < _entered.length;
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: filled ? (_wrongPin ? AppColors.danger : AppColors.primaryColor) : Colors.transparent,
                        border: Border.all(color: _wrongPin ? AppColors.danger : AppColors.border, width: 1.5),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 36),
                _buildKeypad(),
                if (_biometricEnabled) ...[
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: _promptBiometric,
                    icon: const Icon(Icons.fingerprint, color: AppColors.primaryColor),
                    label: const Text('Use fingerprint',
                        style: TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.w800)),
                  ),
                ],
                const SizedBox(height: 24),
                TextButton(
                  onPressed: _onForgotPin,
                  child: const Text('Forgot PIN?', style: TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKeypad() {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['', '0', 'back'],
    ];
    return Column(
      children: rows.map((row) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: row.map((key) {
              if (key.isEmpty) return const SizedBox(width: 72, height: 64);
              if (key == 'back') {
                return SizedBox(
                  width: 72,
                  height: 64,
                  child: IconButton(
                    onPressed: _onBackspace,
                    icon: Icon(PhosphorIcons.backspace(), color: AppColors.textMuted),
                  ),
                );
              }
              return SizedBox(
                width: 72,
                height: 64,
                child: Material(
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => _onDigit(key),
                    child: Center(
                      child: Text(key, style: const TextStyle(color: AppColors.textMain, fontSize: 24, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      }).toList(),
    );
  }
}
