import 'package:flutter/material.dart';
import '../../../core/theme/colors.dart';

/// Explains why the app wants a battery-optimization exemption BEFORE
/// firing the system prompt. Android's bare `ACTION_REQUEST_IGNORE_BATTERY_
/// OPTIMIZATIONS` prompt has a bad reputation and is often denied on
/// reflex when shown without context — this dialog is the only place that
/// system prompt is ever triggered from.
Future<bool> showBatteryOptimizationExplainer(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('Keep tracking transactions in the background?',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      content: const Text(
        'Some phones aggressively stop apps running in the background to '
        'save battery. That can stop us from catching a bank or UPI SMS '
        'the moment it arrives if the app is closed.\n\n'
        'Allowing background activity for Advanced Money Tracker lets us '
        'keep tracking your transactions live, even when the app isn\'t '
        'open.',
        style: TextStyle(fontSize: 13, height: 1.4),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Allow'),
        ),
      ],
    ),
  );
  return result ?? false;
}
