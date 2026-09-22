import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/formatters.dart';
import '../models/detected_sms_transaction.dart';
import '../utils/bank_name_helper.dart';

/// Detected-SMS-transaction card, styled to match the app's real transaction
/// cards (`_TransactionCard` in transactions_screen.dart) — same rounded
/// surface, icon circle, category chip, and amount styling — so this screen
/// doesn't feel like a separate mini-app bolted onto the side.
class DetectedTransactionTile extends StatelessWidget {
  final DetectedSmsTransaction transaction;
  final VoidCallback? onConfirm;
  final VoidCallback? onEdit;
  final VoidCallback? onIgnore;

  /// Puts a Removed item back in the review queue. Ignoring used to be a
  /// one-way door — a mis-tap on the wrong card was unrecoverable.
  final VoidCallback? onRestore;

  const DetectedTransactionTile({
    super.key,
    required this.transaction,
    this.onConfirm,
    this.onEdit,
    this.onIgnore,
    this.onRestore,
  });

  bool get _isIncome => transaction.isIncome;

  @override
  Widget build(BuildContext context) {
    final color = _isIncome ? AppColors.income : AppColors.expense;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border.withOpacity(0.2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      _isIncome
                          ? PhosphorIcons.trendUp()
                          : PhosphorIcons.trendDown(),
                      color: color,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          transaction.parsedMerchant ??
                              prettyBankName(transaction.sender),
                          style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: AppColors.textMain),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        // A Row, not a Wrap. Confidence moved down here from
                        // the amount column so the timestamp could take its
                        // place — but with a Wrap, category + sender + score
                        // simply spilled onto a second line and the card was
                        // no shorter than before. A Row with the sender
                        // ellipsizing pins this to exactly one line whatever
                        // the content, which is the whole point of the move.
                        Row(
                          children: [
                            if (transaction.suggestedCategory != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: AppColors.bgDeep,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(transaction.suggestedCategory!,
                                    style: const TextStyle(
                                        color: AppColors.textMuted,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700)),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Text(
                                shortSenderCode(transaction.sender),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _buildConfidenceBadge(transaction.confidence),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _formatAmount(transaction.parsedAmount),
                        style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w800,
                            fontSize: 16),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatTimestamp(transaction.receivedAt),
                        style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ],
              ),
              if (transaction.status == 'pending') ...[
                const SizedBox(height: 14),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _ActionButton(
                        icon: PhosphorIcons.checkCircle(
                            PhosphorIconsStyle.fill),
                        label: 'Add',
                        color: AppColors.success,
                        onTap: onConfirm,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ActionButton(
                        icon: PhosphorIcons.xCircle(),
                        label: 'Ignore',
                        color: AppColors.textMuted,
                        onTap: onIgnore,
                      ),
                    ),
                  ],
                ),
              ],
              if (transaction.status == 'confirmed') ...[
                const SizedBox(height: 10),
                _buildStatusPill(
                    PhosphorIcons.checkCircle(PhosphorIconsStyle.fill),
                    'Auto-added',
                    AppColors.success),
                if (onEdit != null || onIgnore != null) ...[
                  const SizedBox(height: 10),
                  const Divider(height: 1, color: AppColors.border),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (onEdit != null)
                        Expanded(
                          child: _ActionButton(
                            icon: PhosphorIcons.pencilSimple(),
                            label: 'Edit',
                            color: AppColors.primaryColor,
                            onTap: onEdit,
                          ),
                        ),
                      if (onEdit != null && onIgnore != null)
                        const SizedBox(width: 8),
                      if (onIgnore != null)
                        Expanded(
                          child: _ActionButton(
                            icon: PhosphorIcons.arrowUUpLeft(),
                            label: 'Remove',
                            color: AppColors.danger,
                            onTap: onIgnore,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
              if (transaction.status == 'ignored' ||
                  transaction.status == 'removed') ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildStatusPill(
                        transaction.status == 'ignored'
                            ? PhosphorIcons.xCircle()
                            : PhosphorIcons.arrowUUpLeft(),
                        transaction.status == 'ignored'
                            ? 'Ignored'
                            : 'Removed',
                        AppColors.textMuted),
                    const Spacer(),
                    if (onRestore != null)
                      TextButton.icon(
                        onPressed: onRestore,
                        icon: Icon(PhosphorIcons.arrowCounterClockwise(),
                            size: 15, color: AppColors.primaryColor),
                        label: const Text('Restore',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryColor)),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusPill(IconData icon, String label, Color color) {
    return Row(
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(
                color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      ],
    );
  }

  /// At or above this, the message matched a bank's exact SMS template and
  /// both the amount and the counterparty came out of named capture groups —
  /// there is nothing left for the app to be unsure about, so showing "92%"
  /// understated it and invited second-guessing of transactions that are
  /// simply correct. Anything below still shows its real score, because
  /// below this the app genuinely is guessing.
  static const _certainAt = 0.85;

  Widget _buildConfidenceBadge(double confidence) {
    final certain = confidence >= _certainAt;

    Color color;
    if (certain) {
      color = AppColors.success;
    } else if (confidence >= 0.6) {
      color = AppColors.warning;
    } else {
      color = AppColors.textMuted;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        certain ? '100%' : '${(confidence * 100).toInt()}%',
        style: TextStyle(
            fontSize: 10, color: color, fontWeight: FontWeight.w700),
      ),
    );
  }

  String _formatAmount(double? amount) {
    if (amount == null) return 'Unknown';
    const symbols = {'USD': '\$', 'GBP': '£', 'EUR': '€'};
    final symbol = symbols[transaction.currency] ?? '₹';
    return '${_isIncome ? '+' : '-'}$symbol${Formatters.number(amount)}';
  }

  String _formatTimestamp(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';

    return '${dt.day}/${dt.month}/${dt.year}';
  }
}

/// A clearly-labeled, always-visible action button — deliberately not a
/// hidden three-dot menu, so Confirm/Edit/Ignore are obvious at a glance.
class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withOpacity(0.1),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(height: 3),
              Text(label,
                  style: TextStyle(
                      color: color, fontSize: 11, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}
