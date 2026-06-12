import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/gemini_service.dart';
import '../../../core/services/financial_snapshot_service.dart';
import '../../workspace/providers/workspace_provider.dart';

/// Shows the once-a-day personalized AI recommendation on the dashboard.
/// Hidden entirely when no insight is available (no key, offline, disabled).
class AiInsightCard extends ConsumerStatefulWidget {
  const AiInsightCard({super.key});

  @override
  ConsumerState<AiInsightCard> createState() => _AiInsightCardState();
}

class _AiInsightCardState extends ConsumerState<AiInsightCard> {
  Map<String, dynamic>? _insight;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
    final lang = mounted ? Localizations.localeOf(context).languageCode : 'en';

    final insight = await ref.read(geminiServiceProvider).getDailyInsight(
          user.uid,
          () => ref.read(financialSnapshotServiceProvider).build(workspaceId),
          languageCode: lang,
        );

    if (mounted) {
      setState(() {
        _insight = insight;
        _loaded = true;
      });
    }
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
    if (!_loaded || _insight == null) return const SizedBox.shrink();

    final title = (_insight!['title'] ?? '').toString();
    final message = (_insight!['message'] ?? '').toString();
    if (message.isEmpty) return const SizedBox.shrink();

    final (icon, color) = _styleFor((_insight!['type'] ?? 'saving').toString());

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => context.push('/ai-coach'),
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
                          Icon(PhosphorIcons.sparkle(PhosphorIconsStyle.fill), color: color, size: 12),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 13, letterSpacing: 0.2),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        message,
                        style: const TextStyle(color: AppColors.textMain, fontSize: 13.5, fontWeight: FontWeight.w500, height: 1.45),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(PhosphorIcons.caretRight(), color: AppColors.textMuted, size: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
