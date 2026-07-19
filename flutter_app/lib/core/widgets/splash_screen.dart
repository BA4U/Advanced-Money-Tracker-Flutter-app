import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import '../theme/colors.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  late final Animation<Offset> _slide;
  late final Animation<double> _progress;

  @override
  void initState() {
    super.initState();
    debugPrint('[DIAG-SPLASH] initState @ ${DateTime.now()}');
    // Smooth, deliberate splash over 2.4s so it never feels like it "pops in
    // and out". Timeline (fractions of the 2400ms controller):
    //   Fade in:  0.00 -> 0.22  (~530ms) — logo + tagline + bar ease in gently
    //   Hold:     0.22 -> 0.82  (~1440ms) — fully visible, > 1s as requested
    //   Fade out: 0.82 -> 1.00  (~430ms) — whole screen eases out
    // The progress bar fills across 0.00 -> 0.80 so it completes just before the
    // exit fade. main.dart keeps the splash mounted until just past 2400ms.
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _controller.addStatusListener((status) {
      debugPrint('[DIAG-SPLASH] status=$status value=${_controller.value} @ ${DateTime.now()}');
    });
    // Logo + tagline: gentle entrance (slower so it visibly eases in)
    _fade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.22, curve: Curves.easeInOut),
    );
    // Exit fade: entire screen fades out at the very end
    final exitFade = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.85, 1.0, curve: Curves.easeIn),
      ),
    );

    _scale = Tween<double>(begin: 0.97, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.22, curve: Curves.easeOutCubic),
      ),
    );
    _slide = Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero)
        .animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.22, curve: Curves.easeOutCubic),
      ),
    );
    // Progress bar: fills smoothly and completes just before the exit fade
    _progress = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.80, curve: Curves.easeInOut),
    );

    // Start the entrance only after the first frame is painted, so the fade
    // genuinely begins at opacity 0 (prevents the logo popping in mid-fade
    // during the native -> Flutter handoff).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      debugPrint('[DIAG-SPLASH] postFrameCallback fired, mounted=$mounted @ ${DateTime.now()}');
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    debugPrint('[DIAG-SPLASH] dispose @ ${DateTime.now()}');
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        // Hold fully visible until 0.82, then ease the whole screen out smoothly.
        double exitOpacity = 1.0;
        if (_controller.value > 0.82) {
          final t = ((_controller.value - 0.82) / (1.0 - 0.82)).clamp(0.0, 1.0);
          exitOpacity = 1.0 - Curves.easeInOut.transform(t);
        }

        return Opacity(
          opacity: exitOpacity.clamp(0.0, 1.0),
          child: Scaffold(
            backgroundColor: const Color(0xFF0B0F19),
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

                // Brand lockup
                Align(
                  alignment: const Alignment(0.0, -0.16),
                  child: FadeTransition(
                    opacity: _fade,
                    child: SlideTransition(
                      position: _slide,
                      child: ScaleTransition(
                        scale: _scale,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primaryColor.withOpacity(0.2),
                                    blurRadius: 60,
                                    spreadRadius: 10,
                                  ),
                                ],
                              ),
                              child: Image.asset(
                                'assets/images/logo_square.png',
                                width: 160,
                                fit: BoxFit.contain,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Take control of your finances',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.55),
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Determinate progress bar
                Positioned(
                  bottom: 54,
                  left: 0,
                  right: 0,
                  child: FadeTransition(
                    opacity: _fade,
                    child: Column(
                      children: [
                        SizedBox(
                          width: 150,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: _progress.value,
                              minHeight: 4,
                              backgroundColor: const Color(0x14FFFFFF),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                Color(0xFF0088DD),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Advanced Money Tracker',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.38),
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
