import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../data/db/app_database.dart';

/// Persisted authentication configuration (contains zero plaintext secrets).
final class AuthConfigData {
  /// Creates an [AuthConfigData] snapshot.
  const AuthConfigData({
    required this.pwdHash,
    required this.pwdSaltB64,
    required this.pwdWrappedDek,
    this.kdfIterations = 600000,
    this.dscEnrolled = false,
    this.dscThumbprint,
    this.dscCn,
    this.dscSpkiB64,
    this.dscNotAfter,
    this.dscWrappedDekRef,
    this.failedAttempts = 0,
    this.lockedUntilUtc,
    this.idleTimeoutMins = 15,
    this.linuxPkcs11LibPath,
    this.googleSub,
    this.googleEmail,
    this.recoverySaltB64,
    this.recoveryWrappedDek,
    this.recoveryKdfIterations = 600000,
    this.isGuestMode = true,
  });

  final String pwdHash;
  final String pwdSaltB64;
  final String pwdWrappedDek;
  final int kdfIterations;
  final bool dscEnrolled;
  final String? dscThumbprint;
  final String? dscCn;
  final String? dscSpkiB64;
  final int? dscNotAfter;
  final String? dscWrappedDekRef;
  final int failedAttempts;
  final int? lockedUntilUtc;
  final int idleTimeoutMins;
  final String? linuxPkcs11LibPath;
  final String? googleSub;
  final String? googleEmail;
  final String? recoverySaltB64;
  final String? recoveryWrappedDek;
  final int recoveryKdfIterations;
  final bool isGuestMode;

  bool get hasGoogleAccount =>
      googleSub != null &&
      googleSub!.isNotEmpty &&
      googleEmail != null &&
      googleEmail!.isNotEmpty;

  bool get hasRecoveryEnvelope =>
      recoverySaltB64 != null &&
      recoverySaltB64!.isNotEmpty &&
      recoveryWrappedDek != null &&
      recoveryWrappedDek!.isNotEmpty;

  AuthConfigData copyWith({
    String? pwdHash,
    String? pwdSaltB64,
    String? pwdWrappedDek,
    int? kdfIterations,
    int? failedAttempts,
    int? lockedUntilUtc,
    bool clearLockout = false,
    int? idleTimeoutMins,
    String? googleSub,
    String? googleEmail,
    String? recoverySaltB64,
    String? recoveryWrappedDek,
    int? recoveryKdfIterations,
    bool clearGoogleAccount = false,
    bool? isGuestMode,
  }) => AuthConfigData(
    pwdHash: pwdHash ?? this.pwdHash,
    pwdSaltB64: pwdSaltB64 ?? this.pwdSaltB64,
    pwdWrappedDek: pwdWrappedDek ?? this.pwdWrappedDek,
    kdfIterations: kdfIterations ?? this.kdfIterations,
    dscEnrolled: dscEnrolled,
    dscThumbprint: dscThumbprint,
    dscCn: dscCn,
    dscSpkiB64: dscSpkiB64,
    dscNotAfter: dscNotAfter,
    dscWrappedDekRef: dscWrappedDekRef,
    failedAttempts: failedAttempts ?? this.failedAttempts,
    lockedUntilUtc: clearLockout
        ? null
        : (lockedUntilUtc ?? this.lockedUntilUtc),
    idleTimeoutMins: idleTimeoutMins ?? this.idleTimeoutMins,
    linuxPkcs11LibPath: linuxPkcs11LibPath,
    googleSub: clearGoogleAccount ? null : (googleSub ?? this.googleSub),
    googleEmail: clearGoogleAccount ? null : (googleEmail ?? this.googleEmail),
    recoverySaltB64: clearGoogleAccount
        ? null
        : (recoverySaltB64 ?? this.recoverySaltB64),
    recoveryWrappedDek: clearGoogleAccount
        ? null
        : (recoveryWrappedDek ?? this.recoveryWrappedDek),
    recoveryKdfIterations: recoveryKdfIterations ?? this.recoveryKdfIterations,
    isGuestMode: isGuestMode ?? this.isGuestMode,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'pwd_hash': pwdHash,
    'pwd_salt': pwdSaltB64,
    'pwd_wrapped_dek': pwdWrappedDek,
    'kdf_iterations': kdfIterations,
    'dsc_enrolled': dscEnrolled,
    'dsc_thumbprint': dscThumbprint,
    'dsc_cn': dscCn,
    'dsc_spki_b64': dscSpkiB64,
    'dsc_not_after': dscNotAfter,
    'dsc_wrapped_dek_ref': dscWrappedDekRef,
    'failed_attempts': failedAttempts,
    'locked_until_utc': lockedUntilUtc,
    'idle_timeout_mins': idleTimeoutMins,
    'linux_pkcs11_lib_path': linuxPkcs11LibPath,
    'google_sub': googleSub,
    'google_email': googleEmail,
    'recovery_salt': recoverySaltB64,
    'recovery_wrapped_dek': recoveryWrappedDek,
    'recovery_kdf_iterations': recoveryKdfIterations,
    'is_guest_mode': isGuestMode,
  };

  factory AuthConfigData.fromJson(Map<String, Object?> json) => AuthConfigData(
    pwdHash: json['pwd_hash'] as String,
    pwdSaltB64: json['pwd_salt'] as String,
    pwdWrappedDek: json['pwd_wrapped_dek'] as String,
    kdfIterations: (json['kdf_iterations'] as int?) ?? 600000,
    dscEnrolled: (json['dsc_enrolled'] as bool?) ?? false,
    dscThumbprint: json['dsc_thumbprint'] as String?,
    dscCn: json['dsc_cn'] as String?,
    dscSpkiB64: json['dsc_spki_b64'] as String?,
    dscNotAfter: json['dsc_not_after'] as int?,
    dscWrappedDekRef: json['dsc_wrapped_dek_ref'] as String?,
    failedAttempts: (json['failed_attempts'] as int?) ?? 0,
    lockedUntilUtc: json['locked_until_utc'] as int?,
    idleTimeoutMins: (json['idle_timeout_mins'] as int?) ?? 15,
    linuxPkcs11LibPath: json['linux_pkcs11_lib_path'] as String?,
    googleSub: json['google_sub'] as String?,
    googleEmail: json['google_email'] as String?,
    recoverySaltB64: json['recovery_salt'] as String?,
    recoveryWrappedDek: json['recovery_wrapped_dek'] as String?,
    recoveryKdfIterations: (json['recovery_kdf_iterations'] as int?) ?? 600000,
    isGuestMode: (json['is_guest_mode'] as bool?) ?? true,
  );
}

/// Persistence contract for cold-start-accessible auth metadata.
abstract interface class AuthConfigStore {
  /// Reads the stored [AuthConfigData], or `null` if first run.
  Future<AuthConfigData?> read();

  /// Persists [config] atomically.
  Future<void> write(AuthConfigData config);
}

/// In-memory [AuthConfigStore] intended for isolated unit tests.
final class InMemoryAuthConfigStore implements AuthConfigStore {
  AuthConfigData? _data;

  @override
  Future<AuthConfigData?> read() async => _data;

  @override
  Future<void> write(AuthConfigData config) async {
    _data = config;
  }
}

/// OS keychain-backed [AuthConfigStore] (Windows Credential Manager).
///
/// Allows verifying the user password and reading lockout state *before* the
/// encrypted SQLite database is opened with the unwrapped Master DEK.
final class SecureStorageAuthConfigStore implements AuthConfigStore {
  /// Creates a [SecureStorageAuthConfigStore].
  SecureStorageAuthConfigStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _storageKey = 'gst_billing_auth_config_v1';
  final FlutterSecureStorage _storage;

  @override
  Future<AuthConfigData?> read() async {
    final String? raw = await _storage.read(key: _storageKey);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map<String, Object?>) {
      return null;
    }
    return AuthConfigData.fromJson(decoded);
  }

  @override
  Future<void> write(AuthConfigData config) async {
    await _storage.write(key: _storageKey, value: jsonEncode(config.toJson()));
  }
}

/// Mirrors [AuthConfigData] into the encrypted SQLite `auth_config` table once
/// the database has been unlocked.
final class DbAuthConfigMirror {
  /// Writes [config] to row `id = 1` in [db].
  static Future<void> sync(AppDatabase db, AuthConfigData config) async {
    await db.customStatement(
      'INSERT INTO auth_config ('
      'id, pwd_hash, pwd_salt, pwd_wrapped_dek, dsc_enrolled, dsc_thumbprint, '
      'dsc_cn, dsc_spki_b64, dsc_not_after, dsc_wrapped_dek_ref, '
      'failed_attempts, locked_until_utc, idle_timeout_mins, linux_pkcs11_lib_path'
      ') VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(id) DO UPDATE SET '
      'pwd_hash = excluded.pwd_hash, '
      'pwd_salt = excluded.pwd_salt, '
      'pwd_wrapped_dek = excluded.pwd_wrapped_dek, '
      'dsc_enrolled = excluded.dsc_enrolled, '
      'dsc_thumbprint = excluded.dsc_thumbprint, '
      'dsc_cn = excluded.dsc_cn, '
      'dsc_spki_b64 = excluded.dsc_spki_b64, '
      'dsc_not_after = excluded.dsc_not_after, '
      'dsc_wrapped_dek_ref = excluded.dsc_wrapped_dek_ref, '
      'failed_attempts = excluded.failed_attempts, '
      'locked_until_utc = excluded.locked_until_utc, '
      'idle_timeout_mins = excluded.idle_timeout_mins, '
      'linux_pkcs11_lib_path = excluded.linux_pkcs11_lib_path',
      <Object?>[
        config.pwdHash,
        config.pwdSaltB64,
        config.pwdWrappedDek,
        config.dscEnrolled ? 1 : 0,
        config.dscThumbprint,
        config.dscCn,
        config.dscSpkiB64,
        config.dscNotAfter,
        config.dscWrappedDekRef,
        config.failedAttempts,
        config.lockedUntilUtc,
        config.idleTimeoutMins,
        config.linuxPkcs11LibPath,
      ],
    );
  }
}
