import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/utils/validators.dart';
import '../../../core/utils/error_handler.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;
  bool _passwordVisible = false;
  bool _confirmVisible = false;
  bool _termsAccepted = false;

  /// Preserved redirect target after email verification
  String? get _redirect => GoRouterState.of(context).uri.queryParameters['redirect'];

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _signup() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_termsAccepted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please accept the Terms of Service and Privacy Policy'), backgroundColor: AppColors.danger),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      final result = await ref.read(authServiceProvider).signUpWithEmail(
        _emailController.text.trim(),
        _passwordController.text,
      );
      final user = result.user;
      if (user != null) {
        await ref.read(firestoreServiceProvider).syncUserProfile(user);
        await ref.read(firestoreServiceProvider).ensurePersonalWorkspace(
          user.uid,
          user.email ?? _emailController.text.trim(),
          user.displayName,
        );
        await ref.read(authServiceProvider).sendVerificationEmail();
      }
      if (mounted) {
        final redirect = _redirect;
        context.pushReplacement(redirect != null && redirect.isNotEmpty
            ? '/verify-email?redirect=${Uri.encodeComponent(redirect)}'
            : '/verify-email');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ErrorHandler.userFriendlyError(e)), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Image.asset(
                      'assets/images/app_icon_source.png',
                      height: 80,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 16),
                    const Text('Create Account',
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                    const SizedBox(height: 48),
                    TextFormField(
                      controller: _emailController,
                      maxLength: 50,
                      decoration: InputDecoration(
                        labelText: 'Email',
                        counterText: "",
                        isDense: true,
                        prefixIcon: Icon(PhosphorIcons.envelope()),
                      ),
                      keyboardType: TextInputType.emailAddress,
                      validator: Validators.email,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _passwordController,
                      maxLength: 128,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        counterText: "",
                        isDense: true,
                        prefixIcon: Icon(PhosphorIcons.lock()),
                        suffixIcon: IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: Icon(_passwordVisible ? PhosphorIcons.eye() : PhosphorIcons.eyeSlash()),
                          onPressed: () => setState(() => _passwordVisible = !_passwordVisible),
                        ),
                      ),
                      obscureText: !_passwordVisible,
                      validator: Validators.password,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _confirmController,
                      maxLength: 128,
                      decoration: InputDecoration(
                        labelText: 'Confirm Password',
                        counterText: "",
                        isDense: true,
                        prefixIcon: Icon(PhosphorIcons.lock()),
                        suffixIcon: IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: Icon(_confirmVisible ? PhosphorIcons.eye() : PhosphorIcons.eyeSlash()),
                          onPressed: () => setState(() => _confirmVisible = !_confirmVisible),
                        ),
                      ),
                      obscureText: !_confirmVisible,
                      validator: (v) => Validators.confirmPassword(v, _passwordController.text),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.03),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white.withOpacity(0.05)),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            height: 24, width: 24,
                            child: Checkbox(
                              value: _termsAccepted,
                              onChanged: (v) => setState(() => _termsAccepted = v ?? false),
                              activeColor: AppColors.primaryColor,
                              side: const BorderSide(color: AppColors.textMuted),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                text: 'I agree to the ',
                                style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                                children: [
                                  TextSpan(
                                    text: 'Terms of Service',
                                    style: const TextStyle(color: AppColors.primaryColor, decoration: TextDecoration.underline, fontWeight: FontWeight.bold),
                                    recognizer: TapGestureRecognizer()
                                      ..onTap = () => launchUrl(Uri.parse('https://www.advancedmoneytracker.com/terms/'), mode: LaunchMode.externalApplication),
                                  ),
                                  const TextSpan(text: ' and '),
                                  TextSpan(
                                    text: 'Privacy Policy',
                                    style: const TextStyle(color: AppColors.primaryColor, decoration: TextDecoration.underline, fontWeight: FontWeight.bold),
                                    recognizer: TapGestureRecognizer()
                                      ..onTap = () => launchUrl(Uri.parse('https://www.advancedmoneytracker.com/privacy/'), mode: LaunchMode.externalApplication),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: (_loading || !_termsAccepted) ? null : _signup,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryColor,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: _loading
                          ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Text('Sign Up', style: TextStyle(fontSize: 16, color: Colors.white)),
                      ),
                    ),
                    const SizedBox(height: 24),
                    TextButton(
                      onPressed: () => context.pushReplacement('/login'),
                      child: const Text('Already have an account? Log In',
                        style: TextStyle(color: AppColors.primaryColor)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
