import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/sms_data.dart';
import '../models/detected_sms_transaction.dart';
import 'sms_transaction_parser.dart';
import 'sms_detection_repository.dart';
import 'sms_event_logger.dart';

enum SmsScanStatus { ok, permissionDenied }

/// Result of a manual "Scan SMS Inbox" pass — replaces a bare `List` return
/// so the UI can tell "permission denied" apart from "genuinely 0 matches",
/// which previously both looked like an empty list with no explanation.
class ScanInboxResult {
  final SmsScanStatus status;
  final int scannedCount;

  /// Auto-added as real transactions (high confidence).
  final int matchedCount;

  /// Queued in "Needs Review" for one-tap confirmation (medium confidence).
  final int reviewCount;

  /// Queued in "Unrecognized messages" to be taught (low confidence).
  final int unmatchedCount;

  final List<DetectedSmsTransaction> transactions;

  const ScanInboxResult({
    required this.status,
    this.scannedCount = 0,
    this.matchedCount = 0,
    this.reviewCount = 0,
    this.unmatchedCount = 0,
    this.transactions = const [],
  });

  /// True when the scan completed but produced nothing anywhere — the only
  /// case where "we found nothing" is the honest summary.
  bool get foundNothing =>
      matchedCount == 0 && reviewCount == 0 && unmatchedCount == 0;
}

class SmsDetectionService {
  static const _channel = MethodChannel('com.advancedmoneytracker/sms');

  /// At or above this, the transaction is written automatically and lands in
  /// the "Added" tab. Between [_reviewThreshold] and this, we're confident
  /// enough that it IS a transaction but not confident enough to post it
  /// unasked, so it goes to "Needs Review" for one-tap confirmation. Below
  /// [_reviewThreshold] it goes to the unrecognized list to be taught.
  static const double _autoAddThreshold = 0.6;
  static const double _reviewThreshold = 0.35;

  final SmsTransactionParser _parser;
  final SmsDetectionRepository _repository;
  final SmsEventLogger _logger;
  final void Function(DetectedSmsTransaction txn)? onNewDetection;
  bool _initialized = false;
  bool _detectionEnabled = false;
  StreamController<DetectedSmsTransaction>? _detectionController;

  /// SMS hashes currently being processed. A manual "Scan SMS Inbox" and the
  /// real-time broadcast listener both read the same inbox and could
  /// otherwise both pass an `isProcessed` check for the same message before
  /// either has written `markProcessed` (both awaits, so genuinely
  /// concurrent) — this in-memory claim is a plain `Set.add`, synchronous
  /// with no await in between, so it closes that race completely within
  /// this isolate: whichever call claims the hash first proceeds, the
  /// other sees `add` return false and backs off immediately.
  final Set<String> _inFlightHashes = {};

  SmsDetectionService({
    required SmsTransactionParser parser,
    required SmsDetectionRepository repository,
    this.onNewDetection,
    SmsEventLogger? logger,
  })  : _parser = parser,
        _repository = repository,
        _logger = logger ?? SmsEventLogger();

  Stream<DetectedSmsTransaction> get onTransactionDetected =>
      _detectionController?.stream ?? const Stream.empty();

  bool get isInitialized => _initialized;
  bool get isDetectionEnabled => _detectionEnabled;

  Future<void> initialize() async {
    if (_initialized) return;

    _detectionController = StreamController<DetectedSmsTransaction>.broadcast();
    _initialized = true;

    _channel.setMethodCallHandler(_handleMethodCall);

    _logger.log(event: 'service_initialized');
    debugPrint('[SmsDetectionService] Initialized');
  }

  Future<bool> requestSmsPermission() async {
    try {
      final result = await _channel.invokeMethod<bool>('requestPermission');
      return result ?? false;
    } catch (e) {
      debugPrint('[SmsDetectionService] Permission request error: $e');
      return false;
    }
  }

  Future<bool> checkSmsPermission() async {
    try {
      final result = await _channel.invokeMethod<bool>('checkPermission');
      return result ?? false;
    } catch (e) {
      debugPrint('[SmsDetectionService] Permission check error: $e');
      return false;
    }
  }

  Future<bool> requestReadSmsPermission() async {
    try {
      final result = await _channel.invokeMethod<bool>('requestPermission');
      return result ?? false;
    } catch (e) {
      debugPrint('[SmsDetectionService] READ_SMS permission request error: $e');
      return false;
    }
  }

  /// Throws a [PlatformException] with code `PERMISSION_DENIED` (rather than
  /// silently returning an empty list) when READ_SMS isn't granted — the
  /// only way callers can distinguish "no permission" from "no messages".
  Future<List<SmsData>> readInbox({int limit = 50, int offset = 0}) async {
    try {
      final result = await _channel.invokeMethod<List<dynamic>>(
          'readInbox', {'limit': limit, 'offset': offset});
      if (result == null) return [];
      return result
          .map((e) => SmsData.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_DENIED') rethrow;
      debugPrint('[SmsDetectionService] Read inbox error: $e');
      return [];
    } catch (e) {
      debugPrint('[SmsDetectionService] Read inbox error: $e');
      return [];
    }
  }

  Future<ScanInboxResult> scanInbox({int limit = 50, bool rescanLowConfidence = false}) async {
    // Give previously-unrecognized messages another chance with the current
    // pattern set (including anything the user has taught since the last
    // scan) rather than leaving them stuck in the unrecognized list forever.
    await _repository.clearUnmatchedForRescan();

    // If rescanning low-confidence messages, also clear their processed hashes
    if (rescanLowConfidence) {
      await _repository.clearLowConfidenceProcessedForRescan();
    }

    _logger.log(event: 'scan_started', data: {'limit': limit, 'rescanLowConfidence': rescanLowConfidence});

    List<SmsData> smsList;
    try {
      smsList = await readInbox(limit: limit);
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        _logger.log(event: 'scan_permission_denied');
        return const ScanInboxResult(status: SmsScanStatus.permissionDenied);
      }
      _logger.log(event: 'scan_error', detail: e.toString());
      rethrow;
    }

    final results = <DetectedSmsTransaction>[];
    int reviewCount = 0;
    int unmatchedCount = 0;

    for (final sms in smsList) {
      final hash = _hashSms(sms.sender, sms.body);
      if (!_inFlightHashes.add(hash)) continue;

      try {
        // Always honour the dedup set. A low-confidence rescan works by
        // selectively un-marking only those hashes in
        // `clearLowConfidenceProcessedForRescan()` above — bypassing this
        // check instead would also reprocess every already-auto-added
        // message, firing onNewDetection again and writing a duplicate
        // real transaction for each one.
        if (await _repository.isProcessed(hash)) continue;

        final parsed = _parser.parse(sms.body, sms.sender);
        final txn = _parser.toDetectedTransaction(
            sms.body, sms.sender, sms.timestampMillis);

        if (txn.confidence >= _autoAddThreshold) {
          await _repository.markProcessed(hash);
          await _repository.savePending(txn);
          results.add(txn);
          _detectionController?.add(txn);
          onNewDetection?.call(txn);
        } else if (txn.confidence >= _reviewThreshold) {
          // Confident it's a transaction, not confident enough to post it
          // unasked — sits in "Needs Review" with the amount pre-filled.
          await _repository.markProcessed(hash);
          await _repository.savePending(txn);
          reviewCount++;
        } else if (_isTransactional(parsed.type)) {
          // Before saving to unmatched, check the message has at least
          // one transaction keyword OR a number — promos/notifications
          // with zero transaction signal are silently discarded.
          if (_looksLikePotentialTransaction(sms.body)) {
            await _repository.markProcessed(hash);
            await _repository.saveUnmatched(txn);
            unmatchedCount++;
          }
        }
      } finally {
        _inFlightHashes.remove(hash);
      }
    }

    _logger.log(event: 'scan_completed', data: {
      'scanned': smsList.length,
      'matched': results.length,
      'review': reviewCount,
      'unmatched': unmatchedCount,
    });

    return ScanInboxResult(
      status: SmsScanStatus.ok,
      scannedCount: smsList.length,
      matchedCount: results.length,
      reviewCount: reviewCount,
      unmatchedCount: unmatchedCount,
      transactions: results,
    );
  }

  Future<void> enableDetection(bool enabled) async {
    _detectionEnabled = enabled;
    if (enabled) {
      await _channel.invokeMethod('startListening');
    } else {
      await _channel.invokeMethod('stopListening');
    }
    _logger.log(event: enabled ? 'detection_enabled' : 'detection_disabled');
    debugPrint('[SmsDetectionService] Detection enabled: $enabled');
  }

  Future<List<DetectedSmsTransaction>> getPendingTransactions() async {
    return _repository.getPending();
  }

  Future<int> getPendingCount() async {
    return _repository.getPendingCount();
  }

  Future<void> confirmTransaction(
      String id, String? firestoreTxnId, String? userNote,
      {List<String>? firestoreTxnIds}) async {
    await _repository.markConfirmed(id, firestoreTxnId, userNote,
        firestoreTxnIds: firestoreTxnIds);
  }

  Future<void> ignoreTransaction(String id) async {
    await _repository.markIgnored(id);
  }

  Future<void> clearHistory() async {
    await _repository.clearHistory();
  }

  Future<bool> requestNotificationAccess() async {
    try {
      final result =
          await _channel.invokeMethod<bool>('requestNotificationAccess');
      return result ?? false;
    } catch (e) {
      debugPrint('[SmsDetectionService] Notification access request error: $e');
      return false;
    }
  }

  /// Drains SMS the native side stashed while the Flutter engine wasn't
  /// attached (app closed) — the `SmsBroadcastReceiver`/`SmsCatchUpWorker`
  /// dead-letter queue. Must be called on every cold start; nothing else
  /// ever triggers `onBackgroundSmsPending` on its own.
  Future<void> drainPendingBackgroundSms() async {
    final data = await getPendingBackgroundSms();
    if (data.isEmpty) return;
    debugPrint('[SmsDetectionService] Draining ${data.length} pending background SMS');
    for (final entry in data.entries) {
      final sms =
          SmsData.fromJson(Map<String, dynamic>.from(entry.value as Map));
      _onSmsReceived(sms);
    }
  }

  Future<bool> isBatteryOptimizationExempt() async {
    try {
      final result = await _channel
          .invokeMethod<bool>('checkBatteryOptimizationExempt');
      return result ?? false;
    } catch (e) {
      debugPrint('[SmsDetectionService] Battery optimization check error: $e');
      return false;
    }
  }

  Future<void> requestBatteryOptimizationExemption() async {
    try {
      await _channel.invokeMethod('requestBatteryOptimizationExemption');
    } catch (e) {
      debugPrint('[SmsDetectionService] Battery optimization request error: $e');
    }
  }

  Future<bool> isNotificationListenerEnabled() async {
    try {
      final result = await _channel.invokeMethod<bool>(
          'checkNotificationListenerEnabled');
      return result ?? false;
    } catch (e) {
      debugPrint('[SmsDetectionService] Notification listener check error: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> getPendingBackgroundSms() async {
    try {
      final result =
          await _channel.invokeMethod<Map<dynamic, dynamic>>(
              'getPendingBackgroundSms');
      if (result == null) return {};
      return result.cast<String, dynamic>();
    } catch (e) {
      debugPrint('[SmsDetectionService] Get pending background SMS error: $e');
      return {};
    }
  }

  void _onSmsReceived(SmsData sms) {
    if (!_detectionEnabled) {
      _logger.log(event: 'sms_ignored_detection_disabled',
          data: {'sender': sms.sender});
      return;
    }

    final parsed = _parser.parse(sms.body, sms.sender);
    final txn = _parser.toDetectedTransaction(
        sms.body, sms.sender, sms.timestampMillis);

    _logger.log(event: 'sms_received', data: {
      'sender': sms.sender,
      'confidence': txn.confidence,
      'matched_pattern': txn.matchedPattern,
      // Surfaced so a message vanishing into none of the three buckets is
      // explainable from the in-app event log ("future_notice") rather than
      // looking like detection silently failed.
      'type': parsed.type,
    });

    if (txn.confidence < _autoAddThreshold) {
      final hash = _hashSms(sms.sender, sms.body);
      if (txn.confidence >= _reviewThreshold) {
        // Medium confidence — queue for review rather than posting it
        // unasked or dropping it into the teach list.
        _isProcessedAndSaveForReview(txn, hash);
      } else if (_isTransactional(parsed.type)) {
        _isProcessedAndSaveUnmatched(txn, hash);
      }
      return;
    }

    final hash = _hashSms(sms.sender, sms.body);
    _isProcessedAndSave(txn, hash);
  }

  Future<void> _isProcessedAndSave(
      DetectedSmsTransaction txn, String hash) async {
    if (!_inFlightHashes.add(hash)) return;
    try {
      if (!await _repository.claimProcessed(hash)) return;
      await _repository.savePending(txn);
      _detectionController?.add(txn);
      onNewDetection?.call(txn);
    } finally {
      _inFlightHashes.remove(hash);
    }
  }

  /// Saves to the pending bucket WITHOUT firing [onNewDetection], so it
  /// shows up in "Needs Review" instead of being auto-posted.
  Future<void> _isProcessedAndSaveForReview(
      DetectedSmsTransaction txn, String hash) async {
    if (!_inFlightHashes.add(hash)) return;
    try {
      if (!await _repository.claimProcessed(hash)) return;
      await _repository.savePending(txn);
      _detectionController?.add(txn);
    } finally {
      _inFlightHashes.remove(hash);
    }
  }

  Future<void> _isProcessedAndSaveUnmatched(
      DetectedSmsTransaction txn, String hash) async {
    if (!_inFlightHashes.add(hash)) return;
    try {
      if (!await _repository.claimProcessed(hash)) return;
      await _repository.saveUnmatched(txn);
    } finally {
      _inFlightHashes.remove(hash);
    }
  }

  /// Message kinds that describe money but aren't a movement of it, and so
  /// must never reach ANY bucket — not even "Unrecognized".
  ///
  /// `future_notice` matters most here: an upcoming-SIP or EMI-due message
  /// looks exactly like a real debit alert. Surfacing it to be taught would
  /// be actively harmful, because the taught pattern would then auto-add
  /// every future notice as a real spend. The actual debit arrives on the
  /// due date and gets detected then.
  static const _nonTransactionalTypes = {
    'otp',
    'balance_inquiry',
    'future_notice',
  };

  bool _isTransactional(String type) =>
      !_nonTransactionalTypes.contains(type);

  /// Returns true if the message has at least one transaction keyword OR a
  /// numeric amount — promos/notifications with neither are silently dropped
  /// from the unrecognized tab instead of cluttering it with irrelevant noise.
  bool _looksLikePotentialTransaction(String body) {
    final lower = body.toLowerCase();
    const keywords = [
      'debited', 'debit', 'credited', 'credit', 'paid', 'received',
      'spent', 'refund', 'sent', 'transfer', 'transfered', 'payment',
      'purchased', 'purchase', 'withdrawal', 'withdraw', 'deposited',
      'deposit', 'txn', 'trf', 'utr', 'imps', 'neft', 'upi',
      'a/c', 'acct', 'account', 'card', 'wallet', 'balance',
      'repayment', 'emi', 'bill', 'invoice', 'charge',
    ];
    if (keywords.any((kw) => lower.contains(kw))) return true;
    // No keyword found — check for any digit as a last resort
    return RegExp(r'\d').hasMatch(body);
  }

  String _hashSms(String sender, String body) {
    final input = '$sender|$body';
    final bytes = input.codeUnits;
    int hash = 0;
    for (final byte in bytes) {
      hash = ((hash << 5) - hash) + byte;
      hash = hash & hash;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'onSmsReceived':
        final args = call.arguments as Map<dynamic, dynamic>;
        final sms = SmsData.fromJson(args.cast<String, dynamic>());
        _onSmsReceived(sms);
        break;
      case 'onBackgroundSmsPending':
        final data = await getPendingBackgroundSms();
        if (data.isNotEmpty) {
          for (final entry in data.entries) {
            final sms = SmsData.fromJson(
                Map<String, dynamic>.from(entry.value as Map));
            _onSmsReceived(sms);
          }
        }
        break;
      default:
        debugPrint('[SmsDetectionService] Unknown method: ${call.method}');
    }
  }

  void dispose() {
    _detectionController?.close();
    _channel.setMethodCallHandler(null);
    _initialized = false;
  }
}
