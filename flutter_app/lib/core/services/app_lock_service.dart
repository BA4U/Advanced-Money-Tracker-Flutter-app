import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'secure_storage_service.dart';

/// PIN-based app lock. Deliberately PIN-only (no biometrics) — this app has
/// no `local_auth` dependency, and adding one requires native Android/iOS
/// config changes (e.g. switching MainActivity to FlutterFragmentActivity)
/// that can't be verified without a real device/emulator. A PIN needs no
/// new dependencies or native changes, just the crypto/secure-storage
/// packages already used elsewhere in this app.
///
/// Both the enabled flag and the PIN hash are stored ONLY in local secure
/// storage (device keychain/keystore), not synced to Firestore — app lock
/// is inherently per-device, not an account-wide preference.
class AppLockService {
  final SecureStorageService _storage;
  AppLockService(this._storage);

  static const _kEnabledKey = 'app_lock_enabled';
  static const _kPinHashKey = 'app_lock_pin_hash';

  Future<bool> isEnabled() async {
    final v = await _storage.read(_kEnabledKey);
    return v == 'true';
  }

  Future<void> setEnabled(bool enabled) async {
    await _storage.write(_kEnabledKey, enabled.toString());
  }

  Future<bool> hasPin() async {
    final v = await _storage.read(_kPinHashKey);
    return v != null && v.isNotEmpty;
  }

  String _hash(String pin) => sha256.convert(utf8.encode(pin)).toString();

  Future<void> setPin(String pin) async {
    await _storage.write(_kPinHashKey, _hash(pin));
  }

  Future<bool> verifyPin(String pin) async {
    final stored = await _storage.read(_kPinHashKey);
    if (stored == null) return false;
    return _hash(pin) == stored;
  }

  /// Used by the lock screen's "Forgot PIN?" recovery path — the caller is
  /// still responsible for signing the user out afterward, since a cleared
  /// PIN with an already-unlocked device would otherwise leave the app wide
  /// open.
  Future<void> clearPin() async {
    await _storage.delete(_kPinHashKey);
    await setEnabled(false);
  }
}

final appLockServiceProvider = Provider<AppLockService>((ref) {
  return AppLockService(ref.read(secureStorageServiceProvider));
});

/// True while the lock screen should be shown over the whole app.
final appLockEngagedProvider = StateProvider<bool>((ref) => false);
