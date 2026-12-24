import 'dart:typed_data';

/// Result returned by an [AuthMethod] unlock attempt.
sealed class AuthOutcome {
  const AuthOutcome();
}

/// Authentication succeeded and produced the unlocked 256-bit Master DEK.
final class AuthUnlocked extends AuthOutcome {
  /// Creates an [AuthUnlocked] outcome owning [masterDek].
  const AuthUnlocked({required this.masterDek, required this.authMode});

  /// Unlocked 32-byte Master DEK (caller must wipe via `SessionGuard.lock()`).
  final Uint8List masterDek;

  /// Audit-friendly identifier (e.g., `'PASSWORD'`, `'DSC'`).
  final String authMode;
}

/// Authentication failed with an optional lockout expiry timestamp.
final class AuthFailed extends AuthOutcome {
  /// Creates an [AuthFailed] outcome.
  const AuthFailed({
    required this.message,
    this.lockedUntilUtcMs,
    this.failedAttempts = 0,
  });

  /// Non-sensitive user-facing failure reason.
  final String message;

  /// Epoch ms (UTC) until which further login attempts are blocked, if locked.
  final int? lockedUntilUtcMs;

  /// Current consecutive failed attempt count.
  final int failedAttempts;
}

/// Pluggable authentication strategy interface.
///
/// Phase 3 activates Mode A (`PASSWORD`). Deferred Mode B (eMudhra USB DSC
/// challenge-response / Dual Auth) implements this contract without modifying
/// Password Login or UI routing.
abstract interface class AuthMethod {
  /// Stable identifier written to `audit_logs.auth_mode`.
  String get modeId;

  /// Human-readable method name.
  String get displayName;

  /// Attempts to unlock and return the Master DEK using [credential].
  Future<AuthOutcome> unlock(String credential);
}
