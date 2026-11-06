import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/connectivity_service.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/utils/l10n_ext.dart';
import '../../../core/utils/error_handler.dart';
import '../../../core/utils/validators.dart';

/// Official multi-color Google "G" mark (standard sign-in branding).
const String kGoogleLogoSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48">
<path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z"/>
<path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z"/>
<path fill="#FBBC05" d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z"/>
<path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z"/>
</svg>
''';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isEmailLoading = false;
  bool _isGoogleLoading = false;
  bool get _isLoading => _isEmailLoading || _isGoogleLoading;
  bool _obscurePassword = true;
  bool _termsAccepted = false;

  /// Drives a brief highlight on the terms checkbox when someone taps
  /// Log In / Google without checking it first — makes it obvious what's
  /// blocking them instead of the button just appearing to do nothing.
  late final AnimationController _termsPulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  late final Animation<double> _termsScale =
      Tween<double>(begin: 1.0, end: 1.08).animate(
    CurvedAnimation(parent: _termsPulseController, curve: Curves.easeInOut),
  );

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
    _termsPulseController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_termsAccepted) {
      _flagTermsRequired();
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    // OFFLINE CHECK
    final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;
    if (isOffline) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Internet connection required to log in.'),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isEmailLoading = true);
    try {
      await ref.read(authServiceProvider).signInWithEmail(
            _emailController.text.trim(),
            _passwordController.text,
          );
      // Navigation and profile sync are handled automatically by router & userSyncProvider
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
          content: Text('Internet connection required for Google sign-in.'),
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
        // IGNORE user cancellation to avoid annoying popups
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
    final isWide = MediaQuery.of(context).size.width > 900;
    final isOffline = ref.watch(isOfflineProvider).valueOrNull ?? false;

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
            child: Column(
              children: [
                if (isOffline)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    color: AppColors.danger.withOpacity(0.15),
                    child: Row(
                      children: [
                        Icon(PhosphorIcons.cloudSlash(PhosphorIconsStyle.bold),
                            color: AppColors.danger, size: 16),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Your internet connectivity is turned off',
                            style: TextStyle(
                                color: AppColors.danger,
                                fontSize: 13,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                        InkWell(
                          onTap: () {
                            ref.invalidate(isOfflineProvider);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppColors.danger.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text('Retry',
                                style: TextStyle(
                                    color: AppColors.danger,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: isWide ? 440 : 400),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Container(
                          padding: isWide
                              ? const EdgeInsets.fromLTRB(40, 48, 40, 32)
                              : EdgeInsets.zero,
                          decoration: isWide
                              ? BoxDecoration(
                                  color: AppColors.surface,
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                      color: AppColors.border.withOpacity(0.4)),
                                  boxShadow: [
                                    BoxShadow(
                                        color: Colors.black.withOpacity(0.25),
                                        blurRadius: 32,
                                        offset: const Offset(0, 12)),
                                  ],
                                )
                              : null,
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
                                        color: AppColors.primaryColor
                                            .withOpacity(0.2),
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
                                const Text('Advanced Money Tracker',
                                    style: TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.textMain)),
                                const SizedBox(height: 8),
                                Text(context.l10n.tagline,
                                    style: const TextStyle(
                                        color: AppColors.textMuted)),
                                const SizedBox(height: 48),
                                TextFormField(
                                  controller: _emailController,
                                  maxLength: 50,
                                  decoration: InputDecoration(
                                    labelText: context.l10n.email,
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
                                    labelText: context.l10n.password,
                                    counterText: "",
                                    isDense: true,
                                    prefixIcon: Icon(PhosphorIcons.lock()),
                                    suffixIcon: IconButton(
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(),
                                      icon: Icon(_obscurePassword
                                          ? PhosphorIcons.eye()
                                          : PhosphorIcons.eyeSlash()),
                                      onPressed: () => setState(() =>
                                          _obscurePassword = !_obscurePassword),
                                    ),
                                  ),
                                  obscureText: _obscurePassword,
                                  validator: (v) {
                                    if (v == null || v.isEmpty)
                                      return 'Password is required';
                                    return null;
                                  },
                                ),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    onPressed: () {
                                      final email =
                                          _emailController.text.trim();
                                      if (email.isEmpty) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          const SnackBar(
                                              content: Text(
                                                  'Enter your email first'),
                                              backgroundColor:
                                                  AppColors.danger),
                                        );
                                        return;
                                      }
                                      ref
                                          .read(authServiceProvider)
                                          .sendPasswordResetEmail(email);
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                            content: Text(
                                                'Password reset email sent'),
                                            backgroundColor: AppColors.success),
                                      );
                                    },
                                    child: const Text('Forgot Password?',
                                        style: TextStyle(
                                            color: AppColors.primaryColor,
                                            fontSize: 13)),
                                  ),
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
                                            onChanged: (v) => setState(() =>
                                                _termsAccepted = v ?? false),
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
                                                    color:
                                                        AppColors.primaryColor,
                                                    decoration: TextDecoration
                                                        .underline,
                                                    fontWeight:
                                                        FontWeight.bold),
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
                                                    color:
                                                        AppColors.primaryColor,
                                                    decoration: TextDecoration
                                                        .underline,
                                                    fontWeight:
                                                        FontWeight.bold),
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
                                    height: 56,
                                    // Always tappable (never null) — a tap while terms
                                    // are unchecked runs the guard clause in _login(),
                                    // which shows a snackbar and pulses the checkbox
                                    // above, instead of the button doing nothing.
                                    child: ElevatedButton(
                                      onPressed: _isLoading ? null : _login,
                                      child: _isEmailLoading
                                          ? const SizedBox(
                                              height: 20,
                                              width: 20,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Colors.white))
                                          : Text(context.l10n.login),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                AnimatedOpacity(
                                  opacity: _termsAccepted ? 1.0 : 0.55,
                                  duration: const Duration(milliseconds: 200),
                                  child: SizedBox(
                                    width: double.infinity,
                                    height: 56,
                                    child: OutlinedButton(
                                      onPressed:
                                          _isLoading ? null : _googleLogin,
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor: Colors.white,
                                        side: BorderSide(
                                            color: AppColors.textMuted
                                                .withOpacity(0.2)),
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12)),
                                        elevation: 0,
                                      ),
                                      child: _isGoogleLoading
                                          ? const SizedBox(
                                              height: 20,
                                              width: 20,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Color(0xFF1F2937),
                                              ),
                                            )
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
                                                Text(
                                                    context
                                                        .l10n.signInWithGoogle,
                                                    style: const TextStyle(
                                                      color: Color(0xFF1F2937),
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      fontSize: 16,
                                                    )),
                                              ],
                                            ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 24),
                                TextButton(
                                  onPressed: () {
                                    final redirect = GoRouterState.of(context)
                                            .uri
                                            .queryParameters['redirect'] ??
                                        '';
                                    context.push(
                                        '/signup?redirect=${Uri.encodeComponent(redirect)}');
                                  },
                                  child: Text(context.l10n.noAccountSignUp,
                                      style: const TextStyle(
                                          color: AppColors.primaryColor)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
