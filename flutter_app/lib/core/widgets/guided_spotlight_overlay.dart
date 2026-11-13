import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show SetOptions;
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../theme/colors.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../providers/tutorial_keys_provider.dart';

class SpotlightStep {
  final GlobalKey key;
  final String title;
  final String prompt;
  final String subPrompt;
  final IconData icon;

  const SpotlightStep({
    required this.key,
    required this.title,
    required this.prompt,
    required this.subPrompt,
    required this.icon,
  });
}

final showWalkthroughProvider = StateProvider<bool>((ref) => false);

class GuidedSpotlightOverlay extends ConsumerStatefulWidget {
  final VoidCallback onCompleted;

  const GuidedSpotlightOverlay({
    super.key,
    required this.onCompleted,
  });

  /// Device-wide flag used before 2026-11-13. It could not tell accounts
  /// apart, so after "delete account -> sign up again" (or a second person
  /// signing in on the same phone) the new account never saw the tour.
  static const String legacyPrefKey = 'has_completed_walkthrough';

  /// The flag is now stored per account.
  static String prefKeyFor(String uid) => 'has_completed_walkthrough_$uid';

  /// Whether THIS account has completed the walkthrough on this device.
  static Future<bool> hasCompleted(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(prefKeyFor(uid)) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> legacyCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(legacyPrefKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> rememberCompleted(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefKeyFor(uid), true);
    } catch (e) {
      debugPrint('[Walkthrough] SharedPreferences error: $e');
    }
  }

  /// Forget the tour state for an account being deleted, so signing up
  /// again on this device shows the tour.
  static Future<void> forget(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(prefKeyFor(uid));
      await prefs.remove(legacyPrefKey);
    } catch (_) {}
  }

  /// Mark the walkthrough as completed in SharedPreferences and Firestore.
  static Future<void> markCompleted(WidgetRef ref) async {
    final uid = ref.read(currentUserProvider)?.uid;
    if (uid != null) await rememberCompleted(uid);

    final user = ref.read(currentUserProvider);
    if (user != null) {
      try {
        await ref
            .read(firestoreServiceProvider)
            .userDoc(user.uid)
            .set({'hasCompletedWalkthrough': true}, SetOptions(merge: true))
            .timeout(const Duration(seconds: 2));
      } catch (e) {
        debugPrint('[Walkthrough] Firestore sync error: $e');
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
  int _retryCount = 0;
  late final FocusNode _focusNode;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.0, end: 8.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    // Initial frame layout trigger & keyboard focus
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusNode.requestFocus();
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  void _dismissWalkthrough() {
    HapticFeedback.lightImpact();
    // 1. Immediately dismiss overlay to prevent freezing
    widget.onCompleted();

    // 2. Persist completion asynchronously in background
    GuidedSpotlightOverlay.markCompleted(ref);
  }

  List<SpotlightStep> _buildSteps(TutorialKeys keys) {
    return [
      SpotlightStep(
        key: keys.micKey,
        title: 'Step 1 of 4 • Voice & Quick-Log',
        prompt: 'Tap the mic to try voice logging, or click Next',
        subPrompt: "Try saying: 'Salary 50000' or 'Spent 100 on snacks'",
        icon: PhosphorIcons.microphone(PhosphorIconsStyle.fill),
      ),
      SpotlightStep(
        key: keys.addButtonKey,
        title: 'Step 2 of 4 • Add Expenses',
        prompt: "Tap '+' to open transaction modal, or click Next",
        subPrompt: 'Quickly record an income or expense manually',
        icon: PhosphorIcons.plusCircle(PhosphorIconsStyle.fill),
      ),
      SpotlightStep(
        key: keys.goalsTabKey,
        title: 'Step 3 of 4 • Financial Goals',
        prompt: "Tap 'Goals' to view targets, or click Next",
        subPrompt: 'Set savings targets and track your financial milestones',
        icon: PhosphorIcons.target(PhosphorIconsStyle.fill),
      ),
      SpotlightStep(
        key: keys.aiCoachFabKey,
        title: 'Step 4 of 4 • AI Wealth Coach',
        prompt: 'Tap the AI Coach for smart insights, or click Done',
        subPrompt: 'Get tailored financial suggestions powered by Gemini AI',
        icon: PhosphorIcons.sparkle(PhosphorIconsStyle.fill),
      ),
    ];
  }

  Rect? _getTargetRect(GlobalKey key) {
    final targetContext = key.currentContext;
    if (targetContext == null) return null;
    final targetRenderBox = targetContext.findRenderObject() as RenderBox?;
    if (targetRenderBox == null ||
        !targetRenderBox.hasSize ||
        !targetRenderBox.attached) {
      return null;
    }

    final globalOffset = targetRenderBox.localToGlobal(Offset.zero);
    final size = targetRenderBox.size;
    if (size.width <= 0 || size.height <= 0) return null;

    const padding = 8.0;
    return Rect.fromLTWH(
      globalOffset.dx - padding,
      globalOffset.dy - padding,
      size.width + (padding * 2),
      size.height + (padding * 2),
    );
  }

  void _nextStep(int totalSteps) {
    HapticFeedback.selectionClick();
    if (_currentStepIndex < totalSteps - 1) {
      setState(() {
        _currentStepIndex++;
        _retryCount = 0;
      });
    } else {
      _dismissWalkthrough();
    }
  }

  @override
  Widget build(BuildContext context) {
    final keys = ref.watch(tutorialKeysProvider);
    final steps = _buildSteps(keys);
    final currentStep = steps[_currentStepIndex];
    final targetRect = _getTargetRect(currentStep.key);
    final screenSize = MediaQuery.of(context).size;

    // If target widget is still laying out, retry up to 25 frames
    if (targetRect == null && _retryCount < 25) {
      _retryCount++;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return const SizedBox.shrink();
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _dismissWalkthrough();
        }
      },
      child: KeyboardListener(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: (event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            _dismissWalkthrough();
          }
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerUp: (event) {
            final liveRect = _getTargetRect(currentStep.key) ?? targetRect;
            if (liveRect != null && liveRect.contains(event.position)) {
              // The user tapped the highlighted action (mic, +, goals, etc.)!
              // Advance to next step so the tour continues through all steps!
              _nextStep(steps.length);
            }
          },
          child: HoleTouchBlocker(
            targetRect: targetRect,
            child: Stack(
            children: [
              // Darkened background with spotlight cutout for target
              AnimatedBuilder(
                animation: _pulseAnimation,
                builder: (context, child) {
                  final liveRect = _getTargetRect(currentStep.key) ?? targetRect;
                  return CustomPaint(
                    size: screenSize,
                    painter: _SpotlightPainter(
                      targetRect: liveRect,
                      pulseOffset: _pulseAnimation.value,
                    ),
                  );
                },
              ),

              // Tooltip card positioned dynamically relative to target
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
                Center(
                  child: _buildFallbackCard(
                    step: currentStep,
                    stepIndex: _currentStepIndex,
                    totalSteps: steps.length,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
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
    final isLowerHalf = targetRect.center.dy > (screenSize.height / 2);
    const cardMargin = 20.0;
    const cardWidth = 320.0;

    final leftPosition = max(
      cardMargin,
      min(
        (screenSize.width - cardWidth) / 2,
        screenSize.width - cardWidth - cardMargin,
      ),
    );

    return Positioned(
      top: !isLowerHalf ? targetRect.bottom + 14 : null,
      bottom: isLowerHalf ? (screenSize.height - targetRect.top) + 14 : null,
      left: leftPosition,
      width: min(cardWidth, screenSize.width - (cardMargin * 2)),
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: AppColors.primaryColor.withOpacity(0.7),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.65),
                blurRadius: 24,
                spreadRadius: 2,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: AppColors.primaryColor.withOpacity(0.2),
                blurRadius: 18,
                spreadRadius: -3,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header row
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppColors.primaryColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      step.icon,
                      color: AppColors.primaryColor,
                      size: 16,
                    ),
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
                  TextButton.icon(
                    onPressed: _dismissWalkthrough,
                    icon: Icon(
                      PhosphorIcons.x(PhosphorIconsStyle.bold),
                      size: 13,
                      color: AppColors.textMuted,
                    ),
                    label: const Text(
                      'Skip',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Action prompt
              Text(
                step.prompt,
                style: const TextStyle(
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                step.subPrompt,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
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
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.primaryColor, width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  step.title,
                  style: const TextStyle(
                    color: AppColors.primaryColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                IconButton(
                  icon: Icon(PhosphorIcons.x(),
                      size: 16, color: AppColors.textMuted),
                  onPressed: _dismissWalkthrough,
                ),
              ],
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

/// Allows touch events inside [targetRect] to pass through directly to the
/// underlying target widget (so the mic, (+) button, etc. execute their actual
/// functions natively), while absorbing touches on the dimmed background.
class HoleTouchBlocker extends SingleChildRenderObjectWidget {
  final Rect? targetRect;

  const HoleTouchBlocker({
    super.key,
    required this.targetRect,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderHoleTouchBlocker(targetRect: targetRect);
  }

  @override
  void updateRenderObject(
      BuildContext context, covariant _RenderHoleTouchBlocker renderObject) {
    renderObject.targetRect = targetRect;
  }
}

class _RenderHoleTouchBlocker extends RenderProxyBox {
  Rect? targetRect;

  _RenderHoleTouchBlocker({this.targetRect});

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // 1. If inside the target cutout, do NOT consume the hit — let it fall through
    // to the underlying widget natively!
    if (targetRect != null && targetRect!.contains(position)) {
      return false;
    }

    // 2. If hitting the tooltip card or other children, let them handle it
    if (hitTestChildren(result, position: position)) {
      return true;
    }

    // 3. Otherwise, absorb the touch on the dimmed background
    result.add(BoxHitTestEntry(this, position));
    return true;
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

    final isCircular = (targetRect!.width - targetRect!.height).abs() < 24;
    final rrect = RRect.fromRectAndRadius(
      targetRect!,
      Radius.circular(isCircular ? targetRect!.width / 2 : 16),
    );

    final holePath = Path()..addRRect(rrect);
    final transparentHole =
        Path.combine(PathOperation.difference, fullScreenPath, holePath);

    canvas.drawPath(transparentHole, backgroundPaint);

    // Glowing border around cutout
    final borderPaint = Paint()
      ..color = AppColors.primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    canvas.drawRRect(rrect, borderPaint);

    // Outer subtle pulse ring
    final pulseRRect = rrect.inflate(pulseOffset);
    final pulsePaint = Paint()
      ..color = AppColors.primaryColor
          .withOpacity(max(0.0, 0.45 - (pulseOffset / 18)))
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
