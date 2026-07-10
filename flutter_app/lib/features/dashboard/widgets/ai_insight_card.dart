import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/gemini_service.dart';
import '../../../core/services/financial_snapshot_service.dart';
import '../../../core/services/smart_tip_service.dart';
import '../../workspace/providers/workspace_provider.dart';

/// Shows a smart, dismissible tip on the dashboard.
/// Prioritizes local rule-based tips (free) and falls back to AI for premium users.
class AiInsightCard extends ConsumerStatefulWidget {
  const AiInsightCard({super.key});

  @override
  ConsumerState<AiInsightCard> createState() => _AiInsightCardState();
}

class _AiInsightCardState extends ConsumerState<AiInsightCard> {
  SmartTip? _tip;
  bool _loaded = false;
  bool _isDismissed = false;
  // Smart AI Advisor defaults to OFF and previously hid this card with zero
  // indication why — most users would never discover the setting. Surface a
  // small hint pointing at it instead of showing nothing at all.
  bool _advisorDisabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    // 0. Check User Preference (Default Off)
    final userDoc = await ref.read(firestoreServiceProvider).userDoc(user.uid).get();
    final userData = userDoc.data() ?? {};
    final bool isAdvisorEnabled = userData['smartAdvisor'] as bool? ?? false;

    if (!isAdvisorEnabled) {
      if (mounted) setState(() {
        _loaded = true;
        _advisorDisabled = true;
      });
      return;
    }

    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

    // 1. Try Local Smart Tips first (Instant & Free)
    final localTip = await ref.read(smartTipServiceProvider).getActiveTip(user.uid, workspaceId);

    if (localTip != null) {
      if (mounted) {
        setState(() {
          _tip = localTip;
          _loaded = true;
        });
      }
      return;
    }

    // 2. Fallback to AI only for Premium users if no local tip exists
    final lang = mounted ? Localizations.localeOf(context).languageCode : 'en';
    final aiInsight = await ref.read(geminiServiceProvider).getDailyInsight(
          user.uid,
          workspaceId,
          () => ref.read(financialSnapshotServiceProvider).build(workspaceId),
          languageCode: lang,
        );

    if (aiInsight != null && mounted) {
      setState(() {
        _tip = SmartTip(
          id: aiInsight['date'] ?? 'ai_insight',
          title: aiInsight['title'] ?? 'AI Insight',
          message: aiInsight['message'] ?? '',
          type: aiInsight['type'] ?? 'saving',
        );
        _loaded = true;
      });
    } else {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _handleDismiss() async {
    final user = ref.read(currentUserProvider);
    if (user == null || _tip == null) return;

    setState(() => _isDismissed = true);
    await ref.read(smartTipServiceProvider).dismissTip(user.uid, _tip!.id);
  }

  (IconData, Color) _styleFor(String type) {
    switch (type) {
      case 'warning':
        return (PhosphorIcons.warning(PhosphorIconsStyle.fill), AppColors.warning);
      case 'goal':
        return (PhosphorIcons.target(PhosphorIconsStyle.fill), AppColors.purple);
      case 'positive':
        return (PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), AppColors.success);
      default:
        return (PhosphorIcons.piggyBank(PhosphorIconsStyle.fill), AppColors.primaryColor);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();

    if (_advisorDisabled) {
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => context.push('/settings'),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border.withOpacity(0.4)),
              ),
              child: Row(
                children: [
                  Icon(PhosphorIcons.sparkle(), size: 16, color: AppColors.textMuted),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Turn on Smart AI Advisor in Preferences for personalized money tips',
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Icon(PhosphorIcons.caretRight(), size: 14, color: AppColors.textMuted),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (_tip == null || _isDismissed) return const SizedBox.shrink();

    final (icon, color) = _styleFor(_tip!.type);

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Dismissible(
        key: Key(_tip!.id),
        direction: DismissDirection.horizontal,
        onDismissed: (_) => _handleDismiss(),
        background: _buildDismissBackground(Alignment.centerLeft),
        secondaryBackground: _buildDismissBackground(Alignment.centerRight),
        child: Material(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: _tip!.actionRoute != null 
                ? () => context.push(_tip!.actionRoute!)
                : () => context.push('/ai-coach'),
            borderRadius: BorderRadius.circular(16),
            hoverColor: color.withOpacity(0.04),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: color.withOpacity(0.35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: color, size: 22),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              _tip!.id.contains('ai') ? PhosphorIcons.sparkle(PhosphorIconsStyle.fill) : PhosphorIcons.info(PhosphorIconsStyle.fill), 
                              color: color, 
                              size: 12
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                _tip!.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 13, letterSpacing: 0.2),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _tip!.message,
                          style: const TextStyle(color: AppColors.textMain, fontSize: 13.5, fontWeight: FontWeight.w500, height: 1.45),
                        ),
                        if (_tip!.actionLabel != null) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Text(_tip!.actionLabel!, 
                                style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w900)),
                              const SizedBox(width: 4),
                              Icon(PhosphorIcons.arrowRight(), color: color, size: 12),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(PhosphorIcons.caretRight(), color: AppColors.textMuted, size: 16),
                      const SizedBox(height: 8),
                      Icon(PhosphorIcons.pushPin(), color: AppColors.textMuted.withOpacity(0.3), size: 12),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDismissBackground(Alignment alignment) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      alignment: alignment,
      decoration: BoxDecoration(
        color: AppColors.danger.withOpacity(0.1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Icon(PhosphorIcons.trash(), color: AppColors.danger, size: 24),
    );
  }
}
