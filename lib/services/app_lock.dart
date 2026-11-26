/// The app lock: Face ID / Touch ID / the phone's passcode (the rules are in core/security.dart).
library;

import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

import '../core/security.dart';

class AppLock {
  AppLock({LocalAuthentication? auth}) : _auth = auth ?? LocalAuthentication();
  final LocalAuthentication _auth;
  DateTime? _unlockedAt;
  DateTime? _leftAt;
  bool _isAsking = false;

  /// Locked: the app shows only the lock screen.
  final isLocked = ValueNotifier(true);

  /// False when the phone has no passcode (or no way to check one): the app can't be protected.
  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<bool> unlock(String reason) async {
    if (_isAsking) return false;
    _isAsking = true;
    var isOwner = false;
    try {
      // The passcode always works too (not only biometrics), as on the lock screen.
      isOwner = await _auth.authenticate(localizedReason: reason, biometricOnly: false, persistAcrossBackgrounding: true);
    } catch (_) {
      isOwner = false;
    } finally {
      _isAsking = false;
    }
    if (isOwner) {
      _unlockedAt = DateTime.now();
      isLocked.value = false;
    }
    return isOwner;
  }

  /// Before something sensitive: asks again unless the owner unlocked in the last 30 seconds.
  Future<bool> confirm(String reason) async => isWithinGrace(_unlockedAt, DateTime.now()) || await unlock(reason);

  /// Development only (a simulator with no passcode): opens without checking. Never in release builds.
  void unlockForDevelopment() {
    if (!kDebugMode) return;
    _unlockedAt = DateTime.now();
    isLocked.value = false;
  }

  /// The app went to the background (asking for Face ID does this too, briefly).
  void left() {
    if (!_isAsking) _leftAt = DateTime.now();
  }

  void returned() {
    if (_isAsking) return;
    if (shouldLockOnReturn(_leftAt, DateTime.now())) {
      _unlockedAt = null;
      isLocked.value = true;
    }
    _leftAt = null;
  }
}
