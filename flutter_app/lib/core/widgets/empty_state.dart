import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../theme/colors.dart';

class EmptyState extends StatelessWidget {
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  // When true, the action button is shown muted with a lock icon instead of
  // being hidden — so a view-only user sees *why* they can't act instead of
  // the button just disappearing.
  final bool actionDisabled;

  const EmptyState({
    super.key,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.actionDisabled = false,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(PhosphorIcons.archive(), size: 64, color: AppColors.textMuted.withOpacity(0.5)),
            const SizedBox(height: 16),
            Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 16)),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              Opacity(
                opacity: actionDisabled ? 0.45 : 1.0,
                child: ElevatedButton.icon(
                  onPressed: onAction,
                  icon: Icon(actionDisabled ? PhosphorIcons.lock() : PhosphorIcons.plus(), size: 16),
                  label: Text(actionLabel!),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(160, 44),
                  ),
                ),
              ),
              if (actionDisabled) ...[
                const SizedBox(height: 8),
                Text('View-only access in this workspace',
                  style: TextStyle(color: AppColors.textMuted.withOpacity(0.6), fontSize: 12)),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
