import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../theme/colors.dart';
import '../services/capability_service.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class PremiumGuard extends ConsumerWidget {
  final Widget child;
  final String featureName;
  final bool fallbackBlur;

  const PremiumGuard({
    super.key,
    required this.child,
    required this.featureName,
    this.fallbackBlur = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<UserCapabilities>(
      future: ref.read(capabilityProvider).getCapabilities(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();
        
        final caps = snapshot.data!;
        bool hasAccess = false;
        
        // Define capability checks here
        if (featureName == 'smart_advisor') hasAccess = caps.canUseSmartAI;
        if (featureName == 'workspaces') hasAccess = caps.canUseWorkspaces;
        if (featureName == 'export') hasAccess = caps.canExportData;

        if (hasAccess) return child;

        // --- THE "LINKEDIN" STYLE TEASER ---
        return Stack(
          children: [
            Opacity(
              opacity: fallbackBlur ? 0.2 : 1.0,
              child: IgnorePointer(child: child),
            ),
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.transparent, AppColors.bgDeep.withOpacity(0.8), AppColors.bgDeep],
                    begin: Alignment.topCenter, end: Alignment.bottomCenter,
                  ),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.orange.withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(PhosphorIcons.lockKey(PhosphorIconsStyle.fill), color: Colors.orange, size: 24),
                      ),
                      const SizedBox(height: 16),
                      Text('Unlock $featureName'.toUpperCase(), 
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14, letterSpacing: 1)),
                      const SizedBox(height: 8),
                      const Text('This strategic feature is for Premium users.', 
                        style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: () => context.push('/premium'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                        ),
                        child: const Text('View Plans', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.white)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
