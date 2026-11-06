import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/connectivity_service.dart';
import '../../../core/utils/validators.dart';
import '../../../core/utils/error_handler.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Official multi-color Google "G" mark (standard sign-in branding).
const String kGoogleLogoSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48">
<path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z"/>
<path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z"/>
<path fill="#FBBC05" d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z"/>
<path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z"/>
</svg>
''';

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen>
    with SingleTickerProviderStateMixin {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isEmailLoading = false;
  bool _isGoogleLoading = false;
  bool get _isLoading => _isEmailLoading || _isGoogleLoading;
  bool _passwordVisible = false;
  bool _confirmVisible = false;
  bool _termsAccepted = false;

  /// Drives a brief highlight on the terms checkbox when someone taps
  /// Sign Up / Google without checking it first — makes it obvious what's
  /// blocking them instead of the button just appearing to do nothing.
  late final AnimationController _termsPulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  late final Animation<double> _termsScale =
      Tween<double>(begin: 1.0, end: 1.08).animate(
    CurvedAnimation(parent: _termsPulseController, curve: Curves.easeInOut),
  );

  /// Preserved redirect target after email verification
  String? get _redirect =>
      GoRouterState.of(context).uri.queryParameters['redirect'];

  Future<void> _flagTermsRequired() async {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
            'Please check the Terms of Service & Privacy Policy box to continue'),
        backgroundColor: AppColors.danger,
        behavior: SnackBarBehavior.floating,
      ),
    );
    for (var i = 0; i < 2; i++) {
      await _termsPulseController.forward();
      await _termsPulseController.reverse();
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _termsPulseController.dispose();
    super.dispose();
  }

  Future<void> _signup() async {
    if (!_termsAccepted) {
      _flagTermsRequired();
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isEmailLoading = true);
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
          SnackBar(
              content: Text(ErrorHandler.userFriendlyError(e)),
              backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _isEmailLoading = false);
    }
  }

  Future<void> _googleLogin() async {
    if (!_termsAccepted) {
      _flagTermsRequired();
      return;
    }

    // OFFLINE CHECK
    final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;
    if (isOffline) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Internet connection required for Google sign-up.'),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isGoogleLoading = true);
    try {
      await ref.read(authServiceProvider).signInWithGoogle();
      // Navigation and profile sync are handled automatically by router & userSyncProvider
    } catch (e) {
      if (mounted) {
        // IGNORE user cancellation
        if (e.toString().contains('cancelled')) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(ErrorHandler.userFriendlyError(e)),
              backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _isGoogleLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: Stack(
        children: [
          // 1. Premium Background Gradients
          Positioned(
            top: -100,
            right: -100,
            child: Container(
              width: 400,
              height: 400,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppColors.primaryColor.withOpacity(0.08),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -150,
            left: -100,
            child: Container(
              width: 500,
              height: 500,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF6366F1).withOpacity(0.05),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          SafeArea(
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
                        Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primaryColor.withOpacity(0.2),
                                blurRadius: 40,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Image.asset(
                            'assets/images/logo_square.png',
                            height: 110,
                            fit: BoxFit.contain,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text('Create Account',
                            style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textMain)),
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
                              icon: Icon(_passwordVisible
                                  ? PhosphorIcons.eye()
                                  : PhosphorIcons.eyeSlash()),
                              onPressed: () => setState(
                                  () => _passwordVisible = !_passwordVisible),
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
                              icon: Icon(_confirmVisible
                                  ? PhosphorIcons.eye()
                                  : PhosphorIcons.eyeSlash()),
                              onPressed: () => setState(
                                  () => _confirmVisible = !_confirmVisible),
                            ),
                          ),
                          obscureText: !_confirmVisible,
                          validator: (v) => Validators.confirmPassword(
                              v, _passwordController.text),
                        ),
                        const SizedBox(height: 8),
                        AnimatedBuilder(
                          animation: _termsPulseController,
                          builder: (context, child) {
                            final t = _termsPulseController.value;
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: Color.lerp(
                                    Colors.white.withOpacity(0.03),
                                    AppColors.danger.withOpacity(0.1),
                                    t),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: Color.lerp(
                                        Colors.white.withOpacity(0.05),
                                        AppColors.danger,
                                        t)!,
                                    width: 1.2),
                              ),
                              child: child,
                            );
                          },
                          child: Row(
                            children: [
                              ScaleTransition(
                                scale: _termsScale,
                                child: SizedBox(
                                  height: 24,
                                  width: 24,
                                  child: Checkbox(
                                    value: _termsAccepted,
                                    onChanged: (v) => setState(
                                        () => _termsAccepted = v ?? false),
                                    activeColor: AppColors.primaryColor,
                                    side: const BorderSide(
                                        color: AppColors.textMuted),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    text: 'I agree to the ',
                                    style: const TextStyle(
                                        color: AppColors.textMuted,
                                        fontSize: 12),
                                    children: [
                                      TextSpan(
                                        text: 'Terms of Service',
                                        style: const TextStyle(
                                            color: AppColors.primaryColor,
                                            decoration:
                                                TextDecoration.underline,
                                            fontWeight: FontWeight.bold),
                                        recognizer: TapGestureRecognizer()
                                          ..onTap = () => launchUrl(
                                              Uri.parse(
                                                  'https://www.advancedmoneytracker.com/terms/'),
                                              mode: LaunchMode
                                                  .externalApplication),
                                      ),
                                      const TextSpan(text: ' and '),
                                      TextSpan(
                                        text: 'Privacy Policy',
                                        style: const TextStyle(
                                            color: AppColors.primaryColor,
                                            decoration:
                                                TextDecoration.underline,
                                            fontWeight: FontWeight.bold),
                                        recognizer: TapGestureRecognizer()
                                          ..onTap = () => launchUrl(
                                              Uri.parse(
                                                  'https://www.advancedmoneytracker.com/privacy/'),
                                              mode: LaunchMode
                                                  .externalApplication),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        AnimatedOpacity(
                          opacity: _termsAccepted ? 1.0 : 0.55,
                          duration: const Duration(milliseconds: 200),
                          child: SizedBox(
                            width: double.infinity,
                            height: 48,
                            // Always tappable (never null) — a tap while terms are
                            // unchecked runs the guard clause in _signup(), which
                            // shows a snackbar and pulses the checkbox above,
                            // instead of the button silently doing nothing.
                            child: ElevatedButton(
                              onPressed: _isLoading ? null : _signup,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryColor,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                              child: _isEmailLoading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white))
                                  : const Text('Sign Up',
                                      style: TextStyle(
                                          fontSize: 16, color: Colors.white)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        AnimatedOpacity(
                          opacity: _termsAccepted ? 1.0 : 0.55,
                          duration: const Duration(milliseconds: 200),
                          child: SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: OutlinedButton(
                              onPressed:
                                  _isLoading ? null : _googleLogin,
                              style: OutlinedButton.styleFrom(
                                backgroundColor: Colors.white,
                                side: BorderSide(
                                    color:
                                        AppColors.textMuted.withOpacity(0.2)),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                                elevation: 0,
                              ),
                              child: _isGoogleLoading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Color(0xFF1F2937)))
                                  : Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        SvgPicture.string(
                                          kGoogleLogoSvg,
                                          height: 20,
                                          width: 20,
                                        ),
                                        const SizedBox(width: 12),
                                        const Text('Sign Up with Google',
                                            style: TextStyle(
                                              color: Color(0xFF1F2937),
                                              fontWeight: FontWeight.w600,
                                              fontSize: 16,
                                            )),
                                      ],
                                    ),
                            ),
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
        ],
      ),
    );
  }
}
