import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:quick_actions/quick_actions.dart';
import '../router/app_router.dart';
import '../../features/transactions/widgets/transaction_modal.dart';

/// Manages native Android/iOS App Icon Quick Actions (Home Screen Long-press).
/// Allows users to quickly:
/// 1. + Add Expense (instantly opens Transaction modal)
/// 2. 🎙️ Voice Entry (routes to Dashboard voice input)
/// 3. 🤖 Ask AI Coach (opens AI Coach chat)
class QuickActionsService {
  static const String actionAddExpense = 'action_add_expense';
  static const String actionVoiceEntry = 'action_voice_entry';
  static const String actionAiCoach = 'action_ai_coach';

  static final QuickActionsService instance = QuickActionsService._();
  QuickActionsService._();

  final QuickActions _quickActions = const QuickActions();
  bool _initialized = false;
  String? _pendingAction;

  /// Initializes App Shortcuts on app startup.
  Future<void> initialize() async {
    if (kIsWeb || _initialized) return;

    try {
      _quickActions.initialize((String type) {
        debugPrint('[QuickActions] Triggered shortcut type: $type');
        _handleShortcut(type);
      });

      await _quickActions.setShortcutItems(const <ShortcutItem>[
        ShortcutItem(
          type: actionAddExpense,
          localizedTitle: '+ Add Expense',
          icon: 'ic_stat_notify',
        ),
        ShortcutItem(
          type: actionVoiceEntry,
          localizedTitle: 'Voice Entry',
          icon: 'ic_stat_notify',
        ),
        ShortcutItem(
          type: actionAiCoach,
          localizedTitle: 'Ask AI Coach',
          icon: 'ic_stat_notify',
        ),
      ]);

      _initialized = true;
      debugPrint('[QuickActions] Shortcuts registered successfully.');
    } catch (e) {
      debugPrint('[QuickActions] Error registering quick actions: $e');
    }
  }

  void _handleShortcut(String type) {
    final context = rootNavigatorKey.currentContext;
    if (context == null) {
      // App may still be mounting during cold start — save action to run after first frame
      _pendingAction = type;
      WidgetsBinding.instance.addPostFrameCallback((_) => checkPendingAction());
      return;
    }

    _executeAction(context, type);
  }

  /// Call this when the first screen is mounted to handle any launch shortcut.
  void checkPendingAction() {
    if (_pendingAction == null) return;
    final context = rootNavigatorKey.currentContext;
    if (context != null && context.mounted) {
      final action = _pendingAction!;
      _pendingAction = null;
      _executeAction(context, action);
    }
  }

  void _executeAction(BuildContext context, String actionType) {
    try {
      switch (actionType) {
        case actionAddExpense:
          // Go to transactions and open modal
          GoRouter.of(context).go('/transactions');
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => const TransactionModal(),
          );
          break;
        case actionVoiceEntry:
          GoRouter.of(context).go('/dashboard');
          break;
        case actionAiCoach:
          GoRouter.of(context).go('/ai-coach');
          break;
        default:
          debugPrint('[QuickActions] Unknown action: $actionType');
      }
    } catch (e) {
      debugPrint('[QuickActions] Error executing action: $e');
    }
  }
}
