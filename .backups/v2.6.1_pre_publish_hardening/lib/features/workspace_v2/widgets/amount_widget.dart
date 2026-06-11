import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/colors.dart';
import '../providers/permissions_provider.dart';
import '../utils/rbac_helper.dart';

class AmountWidget extends ConsumerWidget {
  final double amount;
  final String? currency;
  final TextStyle? style;
  final bool alwaysShow;

  const AmountWidget({
    super.key,
    required this.amount,
    this.currency,
    this.style,
    this.alwaysShow = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(workspacePermissionsProvider);
    final canView = alwaysShow || RbacHelper.canViewAmounts(perms);

    if (!canView) {
      return Text(
        '***',
        style: style ??
            const TextStyle(
              color: AppColors.textMuted,
              fontWeight: FontWeight.w700,
              fontSize: 15,
              letterSpacing: 2,
            ),
      );
    }

    final formatted = NumberFormat.currency(
      symbol: currency ?? '\$',
      decimalDigits: 0,
    ).format(amount);

    return Text(
      formatted,
      style: style ??
          const TextStyle(
            color: AppColors.textMain,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
    );
  }
}
