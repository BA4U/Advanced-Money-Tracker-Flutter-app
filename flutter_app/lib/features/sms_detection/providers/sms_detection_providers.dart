import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/common_providers.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/budget_alert_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/local_notification_service.dart';
import '../../transactions/models/category_type.dart';
import '../../transactions/models/transaction.dart' as app;
import '../../workspace_v2/providers/notification_provider.dart';
import '../models/detected_sms_transaction.dart';
import '../models/user_sms_pattern.dart';
import '../services/sms_transaction_parser.dart';
import '../services/sms_detection_repository.dart';
import '../services/sms_detection_service.dart';
import '../utils/bank_name_helper.dart';
import '../services/sms_event_logger.dart';
import '../utils/category_matcher.dart';

final smsDetectionRepositoryProvider = Provider<SmsDetectionRepository>((ref) {
  return SmsDetectionRepository();
});

final smsEventLoggerProvider = Provider<SmsEventLogger>((ref) {
  return SmsEventLogger();
});

final smsTransactionParserProvider = Provider<SmsTransactionParser>((ref) {
  return SmsTransactionParser();
});

final smsDetectionServiceProvider = Provider<SmsDetectionService>((ref) {
  final repo = ref.watch(smsDetectionRepositoryProvider);
  final parser = ref.watch(smsTransactionParserProvider);
  final logger = ref.watch(smsEventLoggerProvider);
  return SmsDetectionService(
    parser: parser,
    repository: repo,
    logger: logger,
    onNewDetection: (txn) => _autoAddTransaction(ref, txn),
  );
});

/// The moment an SMS transaction is detected, it's written as a REAL
/// transaction automatically (no manual "Confirm" step) — the same
/// `addTransaction` path the rest of the app uses, so it shows up
/// immediately in Recent Activity, the dashboard total, and Reports.
/// The user is notified and can undo it with a single tap ("Remove") from
/// either the system notification or the in-app bell — no separate review
/// screen required for the common case.
///
/// Target workspace(s) come from [smsAutoAddWorkspaceIdsProvider], NOT
/// whichever workspace happens to be active in the UI — "active workspace"
/// persists across app restarts, so a personal purchase detected while a
/// shared workspace was last open would otherwise land in that shared
/// workspace, visible to every other member. Unconfigured defaults to the
/// user's own personal workspace only.
Future<void> _autoAddTransaction(Ref ref, DetectedSmsTransaction txn) async {
  final user = ref.read(currentUserProvider);
  if (user == null) return;

  final displayName = txn.parsedMerchant ?? prettyBankName(txn.sender);
  final type = txn.transactionType;

  final configuredIds = ref.read(smsAutoAddWorkspaceIdsProvider);
  final targetWorkspaceIds =
      configuredIds.isEmpty ? [user.uid] : configuredIds;

  final createdTxnIds = <String>[];
  String? categoryName;
  try {
    if (txn.parsedAmount != null && txn.parsedAmount! > 0) {
      final firestore = ref.read(firestoreServiceProvider);
      for (final workspaceId in targetWorkspaceIds) {
        final categorySnap =
            await firestore.userCategoryTypes(workspaceId).get();
        final categories = categorySnap.docs
            .map((d) => CategoryType.fromMap(
                (d.data() as Map<String, dynamic>?) ?? {}, d.id))
            .toList();
        final options =
            categories.where((c) => c.transactionType == type).toList();
        final category =
            matchSuggestedCategory(options, txn.suggestedCategory);
        if (category == null) continue;
        categoryName ??= category.name;
        final newTxn = app.Transaction(
          amount: txn.parsedAmount!,
          category: category.name,
          categoryId: category.id,
          categoryType: category.transactionType,
          date: txn.receivedAt,
          note: displayName,
          type: type,
          userId: user.uid,
          workspaceId: workspaceId,
          icon: category.icon,
          detectedFromSms: true,
        );
        final txnId = await firestore.addTransaction(newTxn);
        createdTxnIds.add(txnId);

        // SMS auto-added expenses previously skipped the budget check
        // entirely — it only ran from the manual "add transaction" UI
        // flows, so a big auto-detected expense could blow straight
        // through a category budget with zero alert.
        ref.read(budgetAlertServiceProvider).checkTransactionBudget(
              userId: user.uid,
              txData: newTxn.toMap(),
            );
      }
    }
  } catch (e) {
    debugPrint('[SmsDetection] Auto-add error: $e');
  }

  // Straight to the repository, NOT via `ref.read(smsDetectionServiceProvider)`.
  // This function runs as that provider's own `onNewDetection` callback, so
  // `ref` belongs to smsDetectionServiceProvider — reading it here made the
  // provider depend on itself, which trips Riverpod's
  // "A provider cannot depend on itself" assertion. Release builds strip
  // asserts so it appeared to work, but debug and profile builds crashed the
  // moment a high-confidence SMS was auto-added.
  //
  // Nothing is lost: SmsDetectionService.confirmTransaction is a one-line
  // delegation to exactly this call.
  final repository = ref.read(smsDetectionRepositoryProvider);
  final realTxnId = createdTxnIds.isNotEmpty ? createdTxnIds.first : null;
  if (realTxnId != null) {
    await repository.markConfirmed(txn.id, realTxnId, null,
        firestoreTxnIds: createdTxnIds);
  }
  ref.invalidate(pendingDetectionsProvider);
  ref.invalidate(pendingDetectionCountProvider);
  ref.invalidate(detectionHistoryProvider);

  final added = realTxnId != null;
  final isIncome = type == 'income';

  // Say what actually happened to the money and how much, rather than the
  // bookkeeping-speak "Transaction added" — from the lock screen the user
  // should be able to tell a spend from a receipt without opening the app.
  final amountText = txn.parsedAmount != null
      ? '${_currencySymbol(txn.currency)}${_formatAmount(txn.parsedAmount!)}'
      : null;
  final title = isIncome ? 'Money received' : 'Spend detected';

  // "spent at Swiggy" / "received from Rahul Kumar" — the preposition has to
  // follow the direction or it reads backwards.
  final party = isIncome ? 'from $displayName' : 'at $displayName';
  final movement = isIncome ? 'received' : 'spent';
  final opening = amountText != null
      ? '$amountText $movement $party'
      : 'Money $movement $party';

  final destination = createdTxnIds.length > 1
      ? '${createdTxnIds.length} workspaces'
      : categoryName;
  final body = added
      ? (destination != null
          ? '$opening · added to $destination. Tap to remove.'
          : '$opening · added. Tap to remove.')
      : '$opening · tap to review.';

  ref
      .read(localNotificationServiceProvider)
      .showSmsDetectionNotification(
        // Keyed on the SMS content hash, not the freshly-generated detection
        // id — if the same message is ever reprocessed (e.g. history
        // cleared and rescanned), this replaces the earlier notification
        // instead of stacking a duplicate-looking one alongside it.
        id: txn.smsHash.hashCode,
        title: title,
        body: body,
        payload: 'sms_detected:${txn.id}',
        showRemoveAction: added,
      )
      .catchError((e) => debugPrint('[SmsDetection] Notification error: $e'));

  // silent: true — the local notification above already delivered the push
  // (with its "Remove" action button, which FCM can't express). Without
  // this flag, writing to `notifications` here ALSO triggers the
  // onNotificationCreated Cloud Function's FCM send, so every SMS-detected
  // transaction showed up as two separate device notifications a few
  // seconds apart. This write still records the event for the in-app
  // Notification Center — only the duplicate push is suppressed.
  ref.read(createNotificationProvider)(
    userId: user.uid,
    // Kept as-is deliberately: notification_panel.dart keys its SMS-specific
    // UI (including the Remove action) off these exact strings. Direction is
    // conveyed by the title and body instead.
    type: added ? 'sms_transaction_added' : 'sms_transaction_detected',
    title: title,
    message: body,
    link: 'sms:${txn.id}',
    silent: true,
  ).catchError((e) => debugPrint('[SmsDetection] In-app notification error: $e'));
}

/// The parser tags each detection with the currency its pattern was written
/// for, so a USD or GBP alert isn't announced with a rupee sign.
String _currencySymbol(String? currency) {
  switch (currency) {
    case 'USD':
      return '\$';
    case 'GBP':
      return '£';
    case 'EUR':
      return '€';
    default:
      return '₹';
  }
}

/// Drops the ".00" that most bank amounts carry — "₹349 spent at Jio" reads
/// better on a lock screen than "₹349.00 spent at Jio" — while keeping real
/// paise when there are any.
String _formatAmount(double amount) {
  return amount == amount.roundToDouble()
      ? amount.toStringAsFixed(0)
      : amount.toStringAsFixed(2);
}

/// Undoes an auto-added SMS transaction in one step: deletes the real
/// transaction it created and marks the local detection record removed.
/// Exposed as a provider (rather than a bare top-level function taking
/// `Ref`) so it's callable from both `Ref` (provider bodies) and `WidgetRef`
/// (widgets) contexts via `ref.read(...)`.
final removeAutoAddedTransactionProvider =
    Provider<Future<void> Function(String detectionId)>((ref) {
  return (detectionId) async {
    final repo = ref.read(smsDetectionRepositoryProvider);
    final txn = await repo.getById(detectionId);
    // A detection fanned out to multiple workspaces creates one real
    // transaction per workspace — undo needs to remove all of them, not
    // just the first, or the other workspaces silently keep their copy.
    final realTxnIds = txn?.confirmedTransactionIds ??
        (txn?.confirmedTransactionId != null
            ? [txn!.confirmedTransactionId!]
            : const <String>[]);
    if (realTxnIds.isNotEmpty) {
      final firestore = ref.read(firestoreServiceProvider);
      for (final realTxnId in realTxnIds) {
        final doc = await firestore.transactions.doc(realTxnId).get();
        if (doc.exists) {
          final data = doc.data() as Map<String, dynamic>;
          await firestore
              .deleteTransaction(app.Transaction.fromMap(data, doc.id));
        }
      }
    }
    await repo.removeConfirmed(detectionId);
    if (txn != null) {
      await ref
          .read(localNotificationServiceProvider)
          .cancelNotification(txn.smsHash.hashCode);
    }
    ref.invalidate(pendingDetectionsProvider);
    ref.invalidate(pendingDetectionCountProvider);
    ref.invalidate(detectionHistoryProvider);
  };
});

// Derives its initial value directly from the persisted setting, rather
// than defaulting to false and relying on some imperative startup step to
// restore it — that's what silently made the SMS badge (and any other UI
// gated on this) look "off" after every app restart even though the user
// had turned detection on. `.notifier.state =` (e.g. from the Settings
// toggle) still overrides it live within the same session as normal.
final smsDetectionEnabledProvider = StateProvider<bool>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return prefs.getBool('sms_detection_enabled') ?? false;
});

/// Which workspace(s) an auto-added SMS transaction is posted to, set from
/// Settings. An empty list (the unconfigured default) means "the user's own
/// personal workspace only" — see the comment on [_autoAddTransaction] for
/// why this must never silently fall back to whatever workspace happened to
/// be active in the UI.
final smsAutoAddWorkspaceIdsProvider = StateProvider<List<String>>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return prefs.getStringList('sms_auto_add_workspace_ids') ?? const [];
});

final smsPermissionGrantedProvider = FutureProvider<bool>((ref) async {
  final service = ref.watch(smsDetectionServiceProvider);
  if (!service.isInitialized) return false;
  return service.checkSmsPermission();
});

final notificationListenerEnabledProvider = FutureProvider<bool>((ref) async {
  final service = ref.watch(smsDetectionServiceProvider);
  if (!service.isInitialized) return false;
  return service.isNotificationListenerEnabled();
});

final batteryExemptProvider = FutureProvider<bool>((ref) async {
  final service = ref.watch(smsDetectionServiceProvider);
  if (!service.isInitialized) return false;
  return service.isBatteryOptimizationExempt();
});

final pendingDetectionsProvider =
    FutureProvider<List<DetectedSmsTransaction>>((ref) async {
  final service = ref.watch(smsDetectionServiceProvider);
  return service.getPendingTransactions();
});

final pendingDetectionCountProvider = FutureProvider<int>((ref) async {
  final service = ref.watch(smsDetectionServiceProvider);
  return service.getPendingCount();
});

final detectionHistoryProvider =
    FutureProvider<List<DetectedSmsTransaction>>((ref) async {
  final repo = ref.watch(smsDetectionRepositoryProvider);
  final confirmed = await repo.getConfirmed();
  final ignored = await repo.getIgnored();
  return [...confirmed, ...ignored];
});

final smsScanInProgressProvider = StateProvider<bool>((ref) => false);

final unmatchedSmsProvider =
    FutureProvider<List<DetectedSmsTransaction>>((ref) async {
  final repo = ref.watch(smsDetectionRepositoryProvider);
  return repo.getUnmatched();
});

final unmatchedSmsCountProvider = FutureProvider<int>((ref) async {
  final list = await ref.watch(unmatchedSmsProvider.future);
  return list.length;
});

/// Persists a user-taught pattern, makes it effective immediately in the
/// running parser (no restart needed), records the message it was taught
/// from in the "Added" tab (pointing at the real transaction that was just
/// created for it), and removes it from the unmatched list.
final teachSmsPatternProvider = Provider<
    Future<void> Function(
  UserSmsPattern pattern,
  DetectedSmsTransaction source, {
  required double confirmedAmount,
  String? realTxnId,
})>((ref) {
  return (pattern, source, {required confirmedAmount, realTxnId}) async {
    final repo = ref.read(smsDetectionRepositoryProvider);
    final parser = ref.read(smsTransactionParserProvider);

    await repo.saveUserPattern(pattern);
    parser.addUserPattern(pattern);

    // Without this the taught message vanished entirely — a real
    // transaction was created in Firestore but nothing showed under
    // "Added", so there was no record of it having been handled and no way
    // to undo it from this screen.
    final handled = source.copyWith(
      parsedAmount: confirmedAmount,
      confidence: 1.0,
      matchedPattern:
          pattern.transactionType == 'income' ? 'user_taught_credit' : 'user_taught',
      suggestedCategory: pattern.categoryHint,
      transactionType: pattern.transactionType,
    );
    await repo.savePending(handled);
    if (realTxnId != null) {
      await repo.markConfirmed(handled.id, realTxnId, null,
          firestoreTxnIds: [realTxnId]);
    }

    await repo.dismissUnmatched(source.id);
    ref.invalidate(unmatchedSmsProvider);
    ref.invalidate(unmatchedSmsCountProvider);
    ref.invalidate(pendingDetectionsProvider);
    ref.invalidate(pendingDetectionCountProvider);
    ref.invalidate(detectionHistoryProvider);
  };
});

final smsDetectionQuotaProvider = Provider<int>((ref) {
  return 10;
});
