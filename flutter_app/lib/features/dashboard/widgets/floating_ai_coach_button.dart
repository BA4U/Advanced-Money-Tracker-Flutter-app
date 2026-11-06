import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/colors.dart';
import '../../../core/providers/tutorial_keys_provider.dart';

/// Permanent floating circular AI Coach button on the dashboard.
/// Sits in the bottom-right corner above the bottom nav bar.
class FloatingAiCoachButton extends ConsumerWidget {
  const FloatingAiCoachButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tutorialKeys = ref.watch(tutorialKeysProvider);

    return Material(
      color: Colors.transparent,
      child: Tooltip(
        message: 'AI Financial Coach',
        child: InkWell(
          key: tutorialKeys.aiCoachFabKey,
          onTap: () => context.push('/ai-coach'),
          borderRadius: BorderRadius.circular(28),
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.surface,
              border: Border.all(
                color: AppColors.primaryColor.withOpacity(0.4),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primaryColor.withOpacity(0.25),
                  blurRadius: 16,
                  spreadRadius: -2,
                  offset: const Offset(0, 4),
                ),
                BoxShadow(
                  color: Colors.black.withOpacity(0.3),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(
                    PhosphorIcons.sparkle(PhosphorIconsStyle.fill),
                    color: AppColors.primaryColor,
                    size: 24,
                  ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: AppColors.warning,
                        shape: BoxShape.circle,
                      ),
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
