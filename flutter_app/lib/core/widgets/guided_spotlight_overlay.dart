import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../theme/colors.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../providers/tutorial_keys_provider.dart';

class SpotlightStep {
  final GlobalKey key;
  final String title;
  final String prompt;
  final IconData icon;

  const SpotlightStep({
    required this.key,
    required this.title,
    required this.prompt,
    required this.icon,
  });
}

class GuidedSpotlightOverlay extends ConsumerStatefulWidget {
  final VoidCallback onCompleted;

  const GuidedSpotlightOverlay({
    super.key,
    required this.onCompleted,
  });

  /// Check whether the user has already completed the walkthrough.
  static Future<bool> hasCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('has_completed_walkthrough') ?? false;
  }

  /// Mark the walkthrough as completed in SharedPreferences and Firestore.
  static Future<void> markCompleted(WidgetRef ref) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('has_completed_walkthrough', true);

    final user = ref.read(currentUserProvider);
    if (user != null) {
      try {
        await ref.read(firestoreServiceProvider).userDoc(user.uid).update({
          'hasCompletedWalkthrough': true,
        });
      } catch (_) {
        // Non-blocking if offline or user doc not yet synced
      }
    }
  }

  @override
  ConsumerState<GuidedSpotlightOverlay> createState() =>
      _GuidedSpotlightOverlayState();
}

class _GuidedSpotlightOverlayState
    extends ConsumerState<GuidedSpotlightOverlay>
    with SingleTickerProviderStateMixin {
  int _currentStepIndex = 0;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.0, end: 8.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  List<SpotlightStep> _buildSteps(TutorialKeys keys) {
    return [
      SpotlightStep(
        key: keys.micKey,
        title: 'Step 1 of 4 • Voice & Quick-Log',
        prompt: "Tap the mic and try saying: 'Salary 50000'",
        icon: PhosphorIcons.microphone(PhosphorIconsStyle.fill),
      ),
      SpotlightStep(
        key: keys.addButtonKey,
        title: 'Step 2 of 4 • Add Expenses',
        prompt: "Tap '+' to add expenses (e.g. '50 rs coffee')",
        icon: PhosphorIcons.plusCircle(PhosphorIconsStyle.fill),
      ),
      SpotlightStep(
        key: keys.goalsTabKey,
        title: 'Step 3 of 4 • Financial Goals',
        prompt: 'Track & hit your financial targets',
        icon: PhosphorIcons.target(PhosphorIconsStyle.fill),
      ),
      SpotlightStep(
        key: keys.aiCoachFabKey,
        title: 'Step 4 of 4 • AI Wealth Coach',
        prompt: 'We will help you achieve your financial goals',
        icon: PhosphorIcons.sparkle(PhosphorIconsStyle.fill),
      ),
    ];
  }

  Rect? _getTargetRect(GlobalKey key) {
    final context = key.currentContext;
    if (context == null) return null;
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return null;

    final offset = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;

    // Add gentle padding around target
    const padding = 8.0;
    return Rect.fromLTWH(
      offset.dx - padding,
      offset.dy - padding,
      size.width + (padding * 2),
      size.height + (padding * 2),
    );
  }

  void _nextStep(int totalSteps) async {
    if (_currentStepIndex < totalSteps - 1) {
      setState(() {
        _currentStepIndex++;
      });
    } else {
      await GuidedSpotlightOverlay.markCompleted(ref);
      widget.onCompleted();
    }
  }

  @override
  Widget build(BuildContext context) {
    final keys = ref.watch(tutorialKeysProvider);
    final steps = _buildSteps(keys);
    final currentStep = steps[_currentStepIndex];
    final targetRect = _getTargetRect(currentStep.key);
    final screenSize = MediaQuery.of(context).size;

    return Stack(
      children: [
        // Darkened background with cutout for target
        AnimatedBuilder(
          animation: _pulseAnimation,
          builder: (context, child) {
            return CustomPaint(
              size: screenSize,
              painter: _SpotlightPainter(
                targetRect: targetRect,
                pulseOffset: _pulseAnimation.value,
              ),
            );
          },
        ),

        // Tooltip card positioned dynamically above or below the target
        if (targetRect != null)
          _buildTooltipCard(
            context: context,
            screenSize: screenSize,
            targetRect: targetRect,
            step: currentStep,
            stepIndex: _currentStepIndex,
            totalSteps: steps.length,
          )
        else
          // Fallback if target render box is still laying out
          Center(
            child: _buildFallbackCard(
              step: currentStep,
              stepIndex: _currentStepIndex,
              totalSteps: steps.length,
            ),
          ),
      ],
    );
  }

  Widget _buildTooltipCard({
    required BuildContext context,
    required Size screenSize,
    required Rect targetRect,
    required SpotlightStep step,
    required int stepIndex,
    required int totalSteps,
  }) {
    // If target is in lower half of screen, place card above it; otherwise below it
    final isLowerHalf = targetRect.center.dy > (screenSize.height / 2);
    const cardMargin = 20.0;
    const cardWidth = 320.0;

    double topPosition;
    if (isLowerHalf) {
      topPosition = max(
        cardMargin,
        targetRect.top - 170, // Height estimated for compact card + spacing
      );
    } else {
      topPosition = min(
        screenSize.height - 200,
        targetRect.bottom + 16,
      );
    }

    // Center horizontally relative to screen
    final leftPosition = max(
      cardMargin,
      (screenSize.width - cardWidth) / 2,
    );

    return Positioned(
      top: topPosition,
      left: leftPosition,
      width: min(cardWidth, screenSize.width - (cardMargin * 2)),
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppColors.primaryColor.withOpacity(0.6),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.6),
                blurRadius: 24,
                spreadRadius: 2,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: AppColors.primaryColor.withOpacity(0.15),
                blurRadius: 16,
                spreadRadius: -4,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header row with step badge and icon
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppColors.primaryColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(step.icon,
                        color: AppColors.primaryColor, size: 16),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      step.title,
                      style: const TextStyle(
                        color: AppColors.primaryColor,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Punchy prompt text
              Text(
                step.prompt,
                style: const TextStyle(
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 16),

              // Footer row with dots & Next button
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Progress dots
                  Row(
                    children: List.generate(totalSteps, (i) {
                      final isActive = i == stepIndex;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.only(right: 6),
                        width: isActive ? 16 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: isActive
                              ? AppColors.primaryColor
                              : AppColors.border,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      );
                    }),
                  ),

                  // Next / Done Button
                  ElevatedButton(
                    onPressed: () => _nextStep(totalSteps),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryColor,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      minimumSize: const Size(0, 36),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          stepIndex == totalSteps - 1 ? 'Done' : 'Next',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          stepIndex == totalSteps - 1
                              ? PhosphorIcons.check(PhosphorIconsStyle.bold)
                              : PhosphorIcons.arrowRight(
                                  PhosphorIconsStyle.bold),
                          size: 14,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFallbackCard({
    required SpotlightStep step,
    required int stepIndex,
    required int totalSteps,
  }) {
    return Material(
      color: Colors.transparent,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.primaryColor, width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              step.title,
              style: const TextStyle(
                color: AppColors.primaryColor,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              step.prompt,
              style: const TextStyle(
                color: AppColors.textMain,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton(
                onPressed: () => _nextStep(totalSteps),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryColor,
                  foregroundColor: Colors.white,
                ),
                child: Text(stepIndex == totalSteps - 1 ? 'Done' : 'Next'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// CustomPainter that renders a dimmed overlay with a transparent hole
/// cut out around the target Rect, plus a pulsating highlight border.
class _SpotlightPainter extends CustomPainter {
  final Rect? targetRect;
  final double pulseOffset;

  _SpotlightPainter({
    required this.targetRect,
    required this.pulseOffset,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final backgroundPaint = Paint()
      ..color = Colors.black.withOpacity(0.78)
      ..style = PaintingStyle.fill;

    final fullScreenPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));

    if (targetRect == null) {
      canvas.drawPath(fullScreenPath, backgroundPaint);
      return;
    }

    final rrect = RRect.fromRectAndRadius(
      targetRect!,
      Radius.circular(targetRect!.width == targetRect!.height
          ? targetRect!.width / 2
          : 14),
    );

    final holePath = Path()..addRRect(rrect);
    final transparentHole =
        Path.combine(PathOperation.difference, fullScreenPath, holePath);

    canvas.drawPath(transparentHole, backgroundPaint);

    // Glowing border around cutout
    final borderPaint = Paint()
      ..color = AppColors.primaryColor.withOpacity(0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    canvas.drawRRect(rrect, borderPaint);

    // Outer subtle pulse ring
    final pulseRRect = rrect.inflate(pulseOffset);
    final pulsePaint = Paint()
      ..color = AppColors.primaryColor
          .withOpacity(max(0.0, 0.4 - (pulseOffset / 20)))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    canvas.drawRRect(pulseRRect, pulsePaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter oldDelegate) {
    return oldDelegate.targetRect != targetRect ||
        oldDelegate.pulseOffset != pulseOffset;
  }
}
