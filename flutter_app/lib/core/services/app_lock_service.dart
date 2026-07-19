import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'secure_storage_service.dart';

/// App lock with a PIN plus optional biometric (fingerprint / face) unlock.
///
/// The PIN is always the base credential (and the fallback if biometrics fail
/// or aren't enrolled); biometrics are an opt-in convenience layered on top,
/// only offered when the device actually supports them. Biometric auth is
/// handled by the OS via `local_auth` — the app never sees the biometric data
/// itself, only a success/failure result. `MainActivity` already extends
/// `FlutterFragmentActivity`, which is the one native requirement for
/// `local_auth` on Android.
///
/// The enabled flag, PIN hash, and biometric preference are stored ONLY in
/// local secure storage (device keychain/keystore), not synced to Firestore —
/// app lock is inherently per-device, not an account-wide preference.
class AppLockService {
  final SecureStorageService _storage;
  AppLockService(this._storage);

  final LocalAuthentication _localAuth = LocalAuthentication();

  static const _kEnabledKey = 'app_lock_enabled';
  static const _kPinHashKey = 'app_lock_pin_hash';
  static const _kBiometricKey = 'app_lock_biometric_enabled';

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
    await _storage.delete(_kBiometricKey);
    await setEnabled(false);
  }

  // --- Biometrics ---------------------------------------------------------

  /// Whether this device has usable, enrolled biometric hardware
  /// (fingerprint / face). Used to decide whether to even show the toggle.
  Future<bool> canUseBiometrics() async {
    try {
      if (!await _localAuth.isDeviceSupported()) return false;
      if (!await _localAuth.canCheckBiometrics) return false;
      final available = await _localAuth.getAvailableBiometrics();
      return available.isNotEmpty;
    } catch (e) {
      debugPrint('canUseBiometrics error: $e');
      return false;
    }
  }

  Future<bool> isBiometricEnabled() async {
    final v = await _storage.read(_kBiometricKey);
    return v == 'true';
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    await _storage.write(_kBiometricKey, enabled.toString());
  }

  /// Prompts the OS biometric sheet. Returns true only on a successful scan.
  /// `biometricOnly` keeps this to fingerprint/face — our own PIN screen is the
  /// fallback, so we don't want the OS device-credential sheet here too.
  Future<bool> authenticateBiometric() async {
    try {
      return await _localAuth.authenticate(
        localizedReason: 'Unlock Advanced Money Tracker',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );
    } catch (e) {
      debugPrint('authenticateBiometric error: $e');
      return false;
    }
  }
}

final appLockServiceProvider = Provider<AppLockService>((ref) {
  return AppLockService(ref.read(secureStorageServiceProvider));
});

/// True while the lock screen should be shown over the whole app.
final appLockEngagedProvider = StateProvider<bool>((ref) => false);
