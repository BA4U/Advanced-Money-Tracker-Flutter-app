import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../models/detected_sms_transaction.dart';
import '../models/user_sms_pattern.dart';

class SmsDetectionRepository {
  static const _boxName = 'sms_detections';
  static const _userPatternsBoxName = 'sms_user_patterns';
  static const _pendingPrefix = 'pending_';
  static const _confirmedPrefix = 'confirmed_';
  static const _ignoredPrefix = 'ignored_';
  static const _unmatchedPrefix = 'unmatched_';
  static const _dedupSetKey = '_processed_hashes';
  static const _maxUnmatched = 30;

  static bool _initialized = false;
  static bool _patternsBoxInitialized = false;

  Box? _box;
  Box? _patternsBox;

  static Future<void> ensureBox() async {
    if (_initialized) return;
    if (!Hive.isBoxOpen(_boxName)) {
      await Hive.openBox(_boxName);
    }
    _initialized = true;
  }

  Future<Box> _getBox() async {
    if (_box != null && _box!.isOpen) return _box!;
    if (!_initialized) await ensureBox();
    _box = Hive.isBoxOpen(_boxName)
        ? Hive.box(_boxName)
        : await Hive.openBox(_boxName);
    return _box!;
  }

  Future<Box> _getPatternsBox() async {
    if (_patternsBox != null && _patternsBox!.isOpen) return _patternsBox!;
    if (!_patternsBoxInitialized) {
      if (!Hive.isBoxOpen(_userPatternsBoxName)) {
        await Hive.openBox(_userPatternsBoxName);
      }
      _patternsBoxInitialized = true;
    }
    _patternsBox = Hive.isBoxOpen(_userPatternsBoxName)
        ? Hive.box(_userPatternsBoxName)
        : await Hive.openBox(_userPatternsBoxName);
    return _patternsBox!;
  }

  Future<void> saveUserPattern(UserSmsPattern pattern) async {
    final box = await _getPatternsBox();
    await box.put(pattern.id, pattern.toJsonString());
    debugPrint('[SmsRepo] Saved user pattern for sender: ${pattern.sender}');
  }

  Future<List<UserSmsPattern>> getUserPatterns() async {
    final box = await _getPatternsBox();
    final results = <UserSmsPattern>[];
    for (final key in box.keys) {
      final raw = box.get(key) as String?;
      if (raw == null) continue;
      try {
        results.add(UserSmsPattern.fromJsonString(raw));
      } catch (e) {
        debugPrint('[SmsRepo] Error parsing user pattern $key: $e');
      }
    }
    return results;
  }

  Future<String> savePending(DetectedSmsTransaction txn) async {
    final box = await _getBox();
    final key = '$_pendingPrefix${txn.id}';
    await box.put(key, txn.toJsonString());
    debugPrint('[SmsRepo] Saved pending: ${txn.id}');
    return key;
  }

  Future<List<DetectedSmsTransaction>> getPending() async {
    return _getByPrefix(_pendingPrefix);
  }

  Future<List<DetectedSmsTransaction>> getConfirmed() async {
    return _getByPrefix(_confirmedPrefix);
  }

  Future<List<DetectedSmsTransaction>> getIgnored() async {
    return _getByPrefix(_ignoredPrefix);
  }

  /// Messages that couldn't be auto-matched (below confidence threshold, or
  /// no pattern at all) but looked transaction-shaped (currency symbol +
  /// debit/credit-style keyword) rather than an OTP/balance notice — kept
  /// so the user can teach the parser this format instead of it vanishing.
  Future<void> saveUnmatched(DetectedSmsTransaction txn) async {
    final box = await _getBox();
    await box.put('$_unmatchedPrefix${txn.id}', txn.toJsonString());

    final all = await getUnmatched();
    if (all.length > _maxUnmatched) {
      final overflow = all.sublist(_maxUnmatched);
      for (final old in overflow) {
        await box.delete('$_unmatchedPrefix${old.id}');
      }
    }
    debugPrint('[SmsRepo] Saved unmatched: ${txn.id}');
  }

  Future<List<DetectedSmsTransaction>> getUnmatched() async {
    return _getByPrefix(_unmatchedPrefix);
  }

  Future<void> dismissUnmatched(String id) async {
    final box = await _getBox();
    await box.delete('$_unmatchedPrefix$id');
  }

  /// Empties the unmatched bucket AND un-marks those messages as processed,
  /// so the next inbox scan re-evaluates them from their full original text
  /// with the current pattern set — including patterns the user has taught
  /// since, and any shipped in an app update. Without this, anything that
  /// once failed to match stayed unrecognized forever, because the dedup
  /// set would skip it on every future scan.
  ///
  /// Messages the user explicitly dismissed are NOT resurrected: dismissal
  /// removes them from the bucket while leaving their hash marked, so they
  /// aren't in the set this un-marks.
  Future<void> clearUnmatchedForRescan() async {
    final box = await _getBox();
    final items = await getUnmatched();
    if (items.isEmpty) return;

    final hashes = items.map((e) => e.smsHash).toSet();
    for (final item in items) {
      await box.delete('$_unmatchedPrefix${item.id}');
    }

    final raw = box.get(_dedupSetKey) as String?;
    if (raw != null) {
      final remaining = (jsonDecode(raw) as List<dynamic>)
          .cast<String>()
          .where((h) => !hashes.contains(h))
          .toList();
      await box.put(_dedupSetKey, jsonEncode(remaining));
    }
    debugPrint('[SmsRepo] Cleared ${items.length} unmatched for re-scan');
  }

  /// Clears processed hashes for low-confidence messages (below the auto-add
  /// threshold) so they can be re-evaluated with updated patterns. Used when
  /// the user explicitly requests a rescan of low-confidence messages.
  ///
  /// Deletes the stale `pending_` records alongside their hashes:
  /// [DetectedSmsTransaction.id] is timestamp-derived, so re-saving the same
  /// SMS writes a NEW key rather than overwriting, which would leave two
  /// copies of every re-evaluated message in "Needs Review".
  Future<void> clearLowConfidenceProcessedForRescan() async {
    final box = await _getBox();
    final raw = box.get(_dedupSetKey) as String?;
    if (raw == null) return;

    final allHashes = (jsonDecode(raw) as List<dynamic>).cast<String>();
    final pendingItems = await getPending();
    final unmatchedItems = await getUnmatched();

    // Messages currently sitting in pending below the auto-add threshold, or
    // in the unmatched bucket — i.e. everything not already auto-added.
    final lowConfidenceHashes = <String>{};
    final stalePendingIds = <String>[];
    for (final item in pendingItems) {
      if (item.confidence < 0.6) { // mirrors SmsDetectionService._autoAddThreshold
        lowConfidenceHashes.add(item.smsHash);
        stalePendingIds.add(item.id);
      }
    }
    for (final item in unmatchedItems) {
      lowConfidenceHashes.add(item.smsHash);
    }

    if (lowConfidenceHashes.isEmpty) return;

    for (final id in stalePendingIds) {
      await box.delete('$_pendingPrefix$id');
    }

    final remaining = allHashes.where((h) => !lowConfidenceHashes.contains(h)).toList();
    await box.put(_dedupSetKey, jsonEncode(remaining));
    debugPrint(
        '[SmsRepo] Cleared ${lowConfidenceHashes.length} low-confidence hashes '
        'and ${stalePendingIds.length} stale pending records for re-scan');
  }

  Future<int> getPendingCount() async {
    final box = await _getBox();
    int count = 0;
    for (final key in box.keys) {
      if (key.toString().startsWith(_pendingPrefix)) count++;
    }
    return count;
  }

  Future<void> markConfirmed(
      String id, String? firestoreTxnId, String? userNote,
      {List<String>? firestoreTxnIds}) async {
    final box = await _getBox();
    final pendingKey = '$_pendingPrefix$id';
    final raw = box.get(pendingKey) as String?;
    if (raw == null) {
      debugPrint('[SmsRepo] No pending found for ID: $id');
      return;
    }
    final txn = DetectedSmsTransaction.fromJsonString(raw);
    final updated = txn.copyWith(
      status: 'confirmed',
      confirmedAt: DateTime.now(),
      userNote: userNote ?? txn.userNote,
      confirmedTransactionId: firestoreTxnId,
      confirmedTransactionIds: firestoreTxnIds,
    );
    await box.delete(pendingKey);
    await box.put('$_confirmedPrefix$id', updated.toJsonString());
    debugPrint('[SmsRepo] Confirmed: $id (txn: $firestoreTxnId)');
  }

  /// Finds a detection by id regardless of which bucket (pending/confirmed/
  /// ignored) it currently lives in — used when a caller only has the id
  /// (e.g. a system notification action) and needs the full record.
  Future<DetectedSmsTransaction?> getById(String id) async {
    final box = await _getBox();
    for (final prefix in [_pendingPrefix, _confirmedPrefix, _ignoredPrefix]) {
      final raw = box.get('$prefix$id') as String?;
      if (raw != null) return DetectedSmsTransaction.fromJsonString(raw);
    }
    return null;
  }

  /// Removes an auto-added transaction's local record after the caller has
  /// already deleted the real Firestore transaction it points to. Kept in
  /// the ignored bucket (status 'removed') so it doesn't get re-detected.
  Future<void> removeConfirmed(String id) async {
    final box = await _getBox();
    final confirmedKey = '$_confirmedPrefix$id';
    final raw = box.get(confirmedKey) as String?;
    if (raw == null) return;
    final txn = DetectedSmsTransaction.fromJsonString(raw);
    final updated = txn.copyWith(status: 'removed');
    await box.delete(confirmedKey);
    await box.put('$_ignoredPrefix$id', updated.toJsonString());
    debugPrint('[SmsRepo] Removed auto-added transaction: $id');
  }

  Future<void> markIgnored(String id) async {
    final box = await _getBox();
    final pendingKey = '$_pendingPrefix$id';
    final raw = box.get(pendingKey) as String?;
    if (raw == null) return;
    final txn = DetectedSmsTransaction.fromJsonString(raw);
    final updated = txn.copyWith(status: 'ignored');
    await box.delete(pendingKey);
    await box.put('$_ignoredPrefix$id', updated.toJsonString());
    debugPrint('[SmsRepo] Ignored: $id');
  }

  /// Moves a detection back out of Removed and into the review queue.
  ///
  /// Covers both ways something lands there: `ignored` (dismissed from
  /// Review) and `removed` (an auto-added transaction the user undid). The
  /// hash stays marked either way — restoring is about making the record
  /// actionable again, not about re-reading the SMS, so a later scan still
  /// won't duplicate it.
  ///
  /// The real Firestore transaction of a `removed` record was already
  /// deleted by [removeConfirmed]'s caller, so the restored record is
  /// deliberately cleared of its transaction ids — it goes back to Review as
  /// something to decide on, not as something still linked to live data.
  Future<void> restoreToPending(String id) async {
    final box = await _getBox();
    final ignoredKey = '$_ignoredPrefix$id';
    final raw = box.get(ignoredKey) as String?;
    if (raw == null) return;
    final txn = DetectedSmsTransaction.fromJsonString(raw);
    final restored = DetectedSmsTransaction(
      id: txn.id,
      smsSnippet: txn.smsSnippet,
      sender: txn.sender,
      receivedAt: txn.receivedAt,
      parsedAmount: txn.parsedAmount,
      parsedMerchant: txn.parsedMerchant,
      parsedDate: txn.parsedDate,
      currency: txn.currency,
      status: 'pending',
      confidence: txn.confidence,
      matchedPattern: txn.matchedPattern,
      createdAt: txn.createdAt,
      smsHash: txn.smsHash,
      suggestedCategory: txn.suggestedCategory,
      transactionType: txn.transactionType,
    );
    await box.delete(ignoredKey);
    await box.put('$_pendingPrefix$id', restored.toJsonString());
    debugPrint('[SmsRepo] Restored to pending: $id');
  }

  Future<bool> isProcessed(String smsHash) async {
    final box = await _getBox();
    final raw = box.get(_dedupSetKey) as String?;
    if (raw == null) return false;
    final hashes = (jsonDecode(raw) as List<dynamic>).cast<String>();
    return hashes.contains(smsHash);
  }

  Future<void> markProcessed(String smsHash) async {
    final box = await _getBox();
    final raw = box.get(_dedupSetKey) as String?;
    final hashes = raw != null
        ? (jsonDecode(raw) as List<dynamic>).cast<String>()
        : <String>[];
    hashes.add(smsHash);
    await box.put(_dedupSetKey, jsonEncode(hashes));
  }

  /// Atomically checks whether [smsHash] has been processed and claims it if
  /// not, in a single read-modify-write. Returns `true` if this call was the
  /// first to claim the hash (caller should proceed), `false` if another
  /// call already claimed it. Eliminates the race between `isProcessed +
  /// markProcessed` across isolates/processes.
  Future<bool> claimProcessed(String smsHash) async {
    final box = await _getBox();
    final raw = box.get(_dedupSetKey) as String?;
    final hashes = raw != null
        ? (jsonDecode(raw) as List<dynamic>).cast<String>()
        : <String>[];
    if (hashes.contains(smsHash)) return false;
    hashes.add(smsHash);
    await box.put(_dedupSetKey, jsonEncode(hashes));
    return true;
  }

  Future<void> clearProcessedHashes() async {
    final box = await _getBox();
    await box.delete(_dedupSetKey);
    debugPrint('[SmsRepo] Cleared all processed hashes');
  }

  Future<void> clearHistory() async {
    final box = await _getBox();
    final keysToDelete = <String>[];
    for (final key in box.keys) {
      final ks = key.toString();
      if (ks.startsWith(_pendingPrefix) ||
          ks.startsWith(_confirmedPrefix) ||
          ks.startsWith(_ignoredPrefix) ||
          ks.startsWith(_unmatchedPrefix)) {
        keysToDelete.add(ks);
      }
    }
    for (final key in keysToDelete) {
      await box.delete(key);
    }
    await box.delete(_dedupSetKey);
    debugPrint('[SmsRepo] Cleared all detection history');
  }

  Future<List<DetectedSmsTransaction>> _getByPrefix(String prefix) async {
    final box = await _getBox();
    final results = <DetectedSmsTransaction>[];
    for (final key in box.keys) {
      final ks = key.toString();
      if (ks.startsWith(prefix)) {
        final raw = box.get(key) as String?;
        if (raw != null) {
          try {
            results.add(DetectedSmsTransaction.fromJsonString(raw));
          } catch (e) {
            debugPrint('[SmsRepo] Error parsing $ks: $e');
          }
        }
      }
    }
    results.sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
    return results;
  }
}
