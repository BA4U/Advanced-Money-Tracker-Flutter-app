import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/error_handler.dart';

class EmailVerificationScreen extends ConsumerStatefulWidget {
  const EmailVerificationScreen({super.key});

  @override
  ConsumerState<EmailVerificationScreen> createState() => _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends ConsumerState<EmailVerificationScreen> {
  Timer? _pollTimer;
  Timer? _cooldownTimer;
  int _cooldown = 30;
  bool _checking = false;
  bool _verified = false;
  bool _sending = false;
  String _message = '';
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    _startPolling();
    _startCooldown();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _cooldown = 30;
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_cooldown <= 1) {
        timer.cancel();
        _cooldown = 0;
      } else {
        _cooldown--;
      }
      if (mounted) setState(() {});
    });
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) => _checkVerification());
  }

  Future<void> _checkVerification() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      await user.reload();
      final updated = FirebaseAuth.instance.currentUser;
      if (updated != null && updated.emailVerified) {
        _pollTimer?.cancel();
        _cooldownTimer?.cancel();
        if (mounted) {
          setState(() {
            _verified = true;
            _message = '';
          });
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) {
              final redirect = GoRouterState.of(context).uri.queryParameters['redirect'];
              context.pushReplacement(redirect ?? '/');
            }
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _handleCheckNow() async {
    setState(() {
      _checking = true;
      _message = '';
    });
    await _checkVerification();
    if (mounted && !_verified) {
      setState(() {
        _message = 'Email not verified yet. Please check your inbox and click the link.';
        _isError = false;
      });
    }
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _handleResend() async {
    if (_cooldown > 0 || _verified || _sending) return;
    setState(() {
      _sending = true;
      _message = '';
    });
    try {
      await ref.read(authServiceProvider).sendVerificationEmail();
      setState(() {
        _message = 'Verification email resent. Please check your inbox.';
        _isError = false;
      });
      _startCooldown();
    } catch (e) {
      setState(() {
        _message = ErrorHandler.userFriendlyError(e);
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);

    if (user == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.pushReplacement('/login');
      });
      return const SizedBox.shrink();
    }

    if (_verified) {
      return Scaffold(
        backgroundColor: AppColors.bgDeep,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 80, height: 80,
                  decoration: BoxDecoration(
                    color: AppColors.income.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Icon(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill),
                    color: AppColors.income, size: 40),
                ),
                const SizedBox(height: 24),
                const Text('Email Verified!',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                const SizedBox(height: 12),
                const Text('Your email has been verified successfully. Redirecting you to the app...',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted)),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 80, height: 80,
                    decoration: BoxDecoration(
                      color: AppColors.primaryColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Icon(PhosphorIcons.envelope(PhosphorIconsStyle.fill),
                      color: AppColors.primaryColor, size: 40),
                  ),
                  const SizedBox(height: 24),
                  const Text('Verify Your Email',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                  const SizedBox(height: 12),
                  Text.rich(
                    TextSpan(
                      text: 'We sent a verification email to ',
                      style: const TextStyle(color: AppColors.textMuted, fontSize: 15),
                      children: [
                        TextSpan(
                          text: user.email ?? '',
                          style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold),
                        ),
                        const TextSpan(text: '. Please click the link in the email to activate your account.'),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  if (_message.isNotEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: _isError
                          ? AppColors.danger.withOpacity(0.1)
                          : AppColors.income.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(_message,
                        style: TextStyle(
                          color: _isError ? AppColors.danger : AppColors.income,
                          fontSize: 13,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _checking ? null : _handleCheckNow,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryColor,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: _checking
                        ? const SizedBox(height: 20, width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(PhosphorIcons.arrowsClockwise(), size: 18, color: Colors.white),
                              const SizedBox(width: 8),
                              const Text("I've Verified My Email",
                                style: TextStyle(fontSize: 15, color: Colors.white)),
                            ],
                          ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton(
                      onPressed: (_cooldown > 0 || _sending) ? null : _handleResend,
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppColors.textMuted.withOpacity(0.3)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: _sending
                        ? const SizedBox(height: 20, width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.textMuted))
                        : Text(
                            _cooldown > 0 ? 'Resend in $_cooldown' : 'Resend Email',
                            style: TextStyle(
                              fontSize: 15,
                              color: _cooldown > 0 ? AppColors.textMuted : AppColors.primaryColor,
                            ),
                          ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextButton(
                    onPressed: () async {
                      await ref.read(authServiceProvider).signOut();
                      if (context.mounted) {
                        context.go('/login');
                      }
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(PhosphorIcons.arrowLeft(), size: 16, color: AppColors.textMuted),
                        const SizedBox(width: 6),
                        const Text('Back to Login',
                          style: TextStyle(color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
