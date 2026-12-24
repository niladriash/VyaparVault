import 'dart:convert';
import 'dart:typed_data';

import 'auth_config_store.dart';
import 'auth_method.dart';
import 'crypto_service.dart';

/// Optional audit hook invoked for authentication events (never receives secrets).
typedef AuthAuditCallback = Future<void> Function(
  String eventType,
  String authMode,
  Map<String, Object?> meta,
);

/// Mode A (Password Login) authentication service with persisted exponential
/// lockout and AES-256-GCM Master DEK wrapping.
///
/// Implements [AuthMethod] so Mode B (eMudhra USB DSC / Dual Auth) plugs in
/// cleanly behind the same interface in a future phase.
class AuthService implements AuthMethod {
  /// Creates an [AuthService].
  AuthService({
    required this._store,
    required this._crypto,
    DateTime Function()? clock,
    this._onAuditEvent,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  /// Minimum required password length.
  static const int minPasswordLength = 10;

  /// Failed attempts threshold triggering a 30-second lockout.
  static const int firstLockoutThreshold = 5;

  /// First lockout duration (30 seconds).
  static const Duration firstLockoutDuration = Duration(seconds: 30);

  /// Failed attempts threshold triggering a 5-minute lockout.
  static const int secondLockoutThreshold = 10;

  /// Second lockout duration (5 minutes).
  static const Duration secondLockoutDuration = Duration(minutes: 5);

  /// Allowed idle timeout bounds in minutes.
  static const int minIdleTimeoutMins = 1;
  static const int maxIdleTimeoutMins = 120;

  final AuthConfigStore _store;
  final CryptoService _crypto;
  final DateTime Function() _clock;
  final AuthAuditCallback? _onAuditEvent;

  @override
  String get modeId => 'PASSWORD';

  @override
  String get displayName => 'Password';

  /// Returns `true` when initial password setup has already been completed.
  Future<bool> isConfigured() async => (await _store.read()) != null;

  /// Reads persisted auth configuration, if present.
  Future<AuthConfigData?> readConfig() => _store.read();

  /// Validates password strength against the security policy.
  ///
  /// Returns a non-sensitive error string, or `null` if valid.
  static String? validatePasswordPolicy(String password) {
    if (password.length < minPasswordLength) {
      return 'Password must be at least $minPasswordLength characters long.';
    }
    return null;
  }

  /// Completes first-run setup: generates a 256-bit Master DEK, wraps it under
  /// [password], persists configuration, and returns [AuthUnlocked].
  Future<AuthUnlocked> setupPassword(
    String password, {
    int idleTimeoutMins = 15,
  }) async {
    if (await isConfigured()) {
      throw StateError('Password authentication is already configured.');
    }
    final String? policyError = validatePasswordPolicy(password);
    if (policyError != null) {
      throw ArgumentError.value(password.length, 'password', policyError);
    }
    _validateIdleTimeout(idleTimeoutMins);

    final Uint8List masterDek = _crypto.generateMasterDek();
    final Uint8List salt = _crypto.generateSalt();
    final Uint8List kek = await _crypto.deriveKek(
      password: password,
      salt: salt,
    );

    try {
      final String pwdHash = await _crypto.computeVerifierHash(kek);
      final String wrappedDek = await _crypto.wrapDek(dek: masterDek, kek: kek);
      final AuthConfigData config = AuthConfigData(
        pwdHash: pwdHash,
        pwdSaltB64: base64Encode(salt),
        pwdWrappedDek: wrappedDek,
        kdfIterations: _crypto.pbkdf2Iterations,
        idleTimeoutMins: idleTimeoutMins,
      );
      await _store.write(config);
      await _audit('AUTH_SETUP', <String, Object?>{
        'idle_timeout_mins': idleTimeoutMins,
      });
      return AuthUnlocked(masterDek: masterDek, authMode: modeId);
    } finally {
      CryptoService.zeroBytes(kek);
      CryptoService.zeroBytes(salt);
    }
  }

  @override
  Future<AuthOutcome> unlock(String credential) => loginWithPassword(credential);

  /// Verifies [password], enforces persisted exponential lockout, and returns
  /// the unwrapped Master DEK on success.
  Future<AuthOutcome> loginWithPassword(String password) async {
    final AuthConfigData? config = await _store.read();
    if (config == null) {
      return const AuthFailed(message: 'App password has not been set up yet.');
    }

    final int nowMs = _clock().toUtc().millisecondsSinceEpoch;
    final int? lockedUntil = config.lockedUntilUtc;
    if (lockedUntil != null && nowMs < lockedUntil) {
      final int remainingSec = ((lockedUntil - nowMs) / 1000).ceil();
      return AuthFailed(
        message: 'Too many failed attempts. Try again in ${remainingSec}s.',
        lockedUntilUtcMs: lockedUntil,
        failedAttempts: config.failedAttempts,
      );
    }

    final Uint8List salt = base64Decode(config.pwdSaltB64);
    final Uint8List kek = await _crypto.deriveKek(
      password: password,
      salt: salt,
      iterations: config.kdfIterations,
    );

    try {
      final String computedHash = await _crypto.computeVerifierHash(kek);
      if (!CryptoService.constantTimeEquals(computedHash, config.pwdHash)) {
        return await _recordFailure(config, nowMs);
      }

      final Uint8List dek = await _crypto.unwrapDek(
        envelopeJson: config.pwdWrappedDek,
        kek: kek,
      );
      await _store.write(
        config.copyWith(failedAttempts: 0, clearLockout: true),
      );
      await _audit('LOGIN_SUCCESS', const <String, Object?>{});
      return AuthUnlocked(masterDek: dek, authMode: modeId);
    } catch (_) {
      return _recordFailure(config, nowMs);
    } finally {
      CryptoService.zeroBytes(kek);
      CryptoService.zeroBytes(salt);
    }
  }

  /// Re-wraps the existing Master DEK under [newPassword] after verifying
  /// [currentPassword].
  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final String? policyError = validatePasswordPolicy(newPassword);
    if (policyError != null) {
      throw ArgumentError.value(newPassword.length, 'newPassword', policyError);
    }

    final AuthOutcome current = await loginWithPassword(currentPassword);
    if (current is! AuthUnlocked) {
      return false;
    }

    final AuthConfigData config = (await _store.read())!;
    final Uint8List newSalt = _crypto.generateSalt();
    final Uint8List newKek = await _crypto.deriveKek(
      password: newPassword,
      salt: newSalt,
    );

    try {
      final String newHash = await _crypto.computeVerifierHash(newKek);
      final String rewrappedDek = await _crypto.wrapDek(
        dek: current.masterDek,
        kek: newKek,
      );
      await _store.write(
        config.copyWith(
          pwdHash: newHash,
          pwdSaltB64: base64Encode(newSalt),
          pwdWrappedDek: rewrappedDek,
          kdfIterations: _crypto.pbkdf2Iterations,
          failedAttempts: 0,
          clearLockout: true,
        ),
      );
      await _audit('PASSWORD_CHANGED', const <String, Object?>{});
      return true;
    } finally {
      CryptoService.zeroBytes(current.masterDek);
      CryptoService.zeroBytes(newKek);
      CryptoService.zeroBytes(newSalt);
    }
  }

  /// Updates the persisted idle auto-lock timeout in minutes.
  Future<void> setIdleTimeoutMins(int mins) async {
    _validateIdleTimeout(mins);
    final AuthConfigData? config = await _store.read();
    if (config == null) {
      throw StateError('Auth configuration not initialized.');
    }
    await _store.write(config.copyWith(idleTimeoutMins: mins));
    await _audit('IDLE_TIMEOUT_UPDATED', <String, Object?>{'mins': mins});
  }

  Future<AuthFailed> _recordFailure(AuthConfigData config, int nowMs) async {
    final int nextAttempts = config.failedAttempts + 1;
    Duration? lockout;
    if (nextAttempts >= secondLockoutThreshold) {
      lockout = secondLockoutDuration;
    } else if (nextAttempts >= firstLockoutThreshold) {
      lockout = firstLockoutDuration;
    }
    final int? lockedUntil = lockout == null
        ? null
        : nowMs + lockout.inMilliseconds;

    await _store.write(
      config.copyWith(
        failedAttempts: nextAttempts,
        lockedUntilUtc: lockedUntil,
        clearLockout: lockedUntil == null,
      ),
    );
    await _audit('LOGIN_FAILED', <String, Object?>{
      'failed_attempts': nextAttempts,
      'locked': lockedUntil != null,
    });

    if (lockedUntil != null && lockout != null) {
      return AuthFailed(
        message:
            'Incorrect password. Account locked for ${lockout.inSeconds}s.',
        lockedUntilUtcMs: lockedUntil,
        failedAttempts: nextAttempts,
      );
    }
    return AuthFailed(
      message: 'Incorrect password.',
      failedAttempts: nextAttempts,
    );
  }

  Future<void> _audit(String eventType, Map<String, Object?> meta) async {
    final AuthAuditCallback? callback = _onAuditEvent;
    if (callback != null) {
      await callback(eventType, modeId, meta);
    }
  }

  static void _validateIdleTimeout(int mins) {
    if (mins < minIdleTimeoutMins || mins > maxIdleTimeoutMins) {
      throw ArgumentError.value(
        mins,
        'idleTimeoutMins',
        'Idle timeout must be between $minIdleTimeoutMins and $maxIdleTimeoutMins minutes.',
      );
    }
  }
}
