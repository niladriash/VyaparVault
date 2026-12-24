import 'dart:async';
import 'dart:typed_data';

import 'crypto_service.dart';

/// Tracks the active unlocked session, enforces idle auto-lock, and zeroes the
/// in-memory Master DEK buffer on lock or disposal.
class SessionGuard {
  /// Creates a [SessionGuard] with an optional [onLocked] callback.
  SessionGuard({
    this._idleTimeout = const Duration(minutes: 15),
    this.onLocked,
  });

  /// Invoked immediately after the session transitions to locked and wipes DEK.
  final void Function()? onLocked;

  Duration _idleTimeout;
  Uint8List? _activeDek;
  Timer? _idleTimer;

  /// Current configured idle timeout.
  Duration get idleTimeout => _idleTimeout;

  /// Whether a session is currently unlocked.
  bool get isUnlocked => _activeDek != null;

  /// Active Master DEK bytes while unlocked, or `null` when locked.
  Uint8List? get activeDek => _activeDek;

  /// Starts an unlocked session holding [masterDek] and arms the idle timer.
  void unlock(Uint8List masterDek) {
    lock(notify: false);
    _activeDek = Uint8List.fromList(masterDek);
    _resetTimer();
  }

  /// Resets the idle countdown after user interaction.
  void recordActivity() {
    if (_activeDek == null) {
      return;
    }
    _resetTimer();
  }

  /// Updates the idle timeout duration and restarts the timer if unlocked.
  void updateIdleTimeout(Duration timeout) {
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(
        timeout,
        'timeout',
        'Idle timeout must be positive.',
      );
    }
    _idleTimeout = timeout;
    if (_activeDek != null) {
      _resetTimer();
    }
  }

  /// Immediately zeroes the active DEK buffer in memory and locks the session.
  void lock({bool notify = true}) {
    _idleTimer?.cancel();
    _idleTimer = null;

    final Uint8List? dek = _activeDek;
    if (dek != null) {
      CryptoService.zeroBytes(dek);
      _activeDek = null;
      if (notify) {
        onLocked?.call();
      }
    }
  }

  /// Releases timers and wipes sensitive memory.
  void dispose() {
    lock(notify: false);
  }

  void _resetTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleTimeout, lock);
  }
}
