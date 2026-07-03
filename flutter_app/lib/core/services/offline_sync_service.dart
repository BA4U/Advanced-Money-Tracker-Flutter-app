import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

final offlineSyncServiceProvider = Provider<OfflineSyncService>((ref) => OfflineSyncService());

/// Tracks pending offline changes and auto-syncs when connectivity restores.
class OfflineSyncService {
  static const _boxName = 'pending_ops';
  Box? _box;
  int _pendingCount = 0;
  bool _isSyncing = false;
  bool _isInitialized = false;
  StreamSubscription<bool>? _connSub;
  bool _syncingLock = false;

  final _pendingCountCtrl = StreamController<int>.broadcast();
  final _isSyncingCtrl = StreamController<bool>.broadcast();
  final _onSyncCompleted = StreamController<void>.broadcast();

  Stream<int> get pendingCountStream => _pendingCountCtrl.stream;
  Stream<bool> get isSyncingStream => _isSyncingCtrl.stream;
  Stream<void> get onSyncCompleted => _onSyncCompleted.stream;
  int get pendingCount => _pendingCount;
  bool get isSyncing => _isSyncing;

  static Future<void> ensureBox() async {
    if (!Hive.isBoxOpen(_boxName)) {
      await Hive.openBox(_boxName);
    }
  }

  Future<Box> _getBox() async {
    if (_box != null && _box!.isOpen) return _box!;
    _box = Hive.isBoxOpen(_boxName)
        ? Hive.box(_boxName)
        : await Hive.openBox(_boxName);
    return _box!;
  }

  Future<void> init() async {
    if (_isInitialized) return;
    _isInitialized = true;
    try {
      final box = await _getBox();
      _pendingCount = box.length;
    } catch (e) {
      _pendingCount = 0;
    }
    _pendingCountCtrl.add(_pendingCount);

    _connSub = FirebaseFirestore.instance
        .collection('.info')
        .doc('connected')
        .snapshots()
        .skip(1)
        .map((snap) => snap.data()?['connected'] as bool? ?? false)
        .distinct()
        .listen((connected) {
      if (connected && _pendingCount > 0) {
        unawaited(_onReconnected());
      }
    });
  }

  /// Register one pending offline change.
  Future<void> markPending() async {
    final box = await _getBox();
    final key = 'op_${DateTime.now().millisecondsSinceEpoch}_${box.length}';
    await box.put(key, DateTime.now().millisecondsSinceEpoch);
    _pendingCount = box.length;
    _pendingCountCtrl.add(_pendingCount);
  }

  /// Called when connectivity is restored. Waits a reasonable time for
  /// Firestore's persistence layer to flush, then clears the counter.
  Future<void> _onReconnected() async {
    if (_syncingLock) return;
    _syncingLock = true;
    _isSyncing = true;
    _isSyncingCtrl.add(true);

    // Wait for Firestore's internal queue to flush to server
    await Future.delayed(const Duration(seconds: 3));

    try {
      final box = await _getBox();
      if (box.length > 0) {
        await box.clear();
      }
    } catch (e) {
      debugPrint('OfflineSync: clear error $e');
    }

    _pendingCount = 0;
    _pendingCountCtrl.add(0);
    _isSyncing = false;
    _isSyncingCtrl.add(false);
    _onSyncCompleted.add(null);
    _syncingLock = false;
  }

  /// Manual sync button handler.
  Future<void> forceSync() async {
    if (_pendingCount == 0 || _syncingLock) return;
    _syncingLock = true;
    _isSyncing = true;
    _isSyncingCtrl.add(true);

    await Future.delayed(const Duration(seconds: 1));

    try {
      final box = await _getBox();
      if (box.length > 0) {
        await box.clear();
      }
    } catch (e) {
      debugPrint('OfflineSync: forceSync error $e');
    }

    _pendingCount = 0;
    _pendingCountCtrl.add(0);
    _isSyncing = false;
    _isSyncingCtrl.add(false);
    _onSyncCompleted.add(null);
    _syncingLock = false;
  }

  /// Restore count after app restart.
  Future<void> reconcileCount() async {
    try {
      final box = await _getBox();
      _pendingCount = box.length;
      _pendingCountCtrl.add(_pendingCount);
    } catch (_) {}
  }

  void dispose() {
    _connSub?.cancel();
    _pendingCountCtrl.close();
    _isSyncingCtrl.close();
    _onSyncCompleted.close();
  }
}
