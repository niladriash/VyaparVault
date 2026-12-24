import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraction for storing company SMTP App Passwords outside SQLite.
abstract interface class SmtpSecretStore {
  /// Saves an SMTP password/App Password for [companyId].
  Future<void> savePassword(String companyId, String password);

  /// Reads the stored SMTP password for [companyId], or `null` if absent.
  Future<String?> readPassword(String companyId);

  /// Deletes the stored SMTP password for [companyId].
  Future<void> deletePassword(String companyId);
}

/// OS keychain implementation backed by `flutter_secure_storage`.
final class SecureSmtpSecretStore implements SmtpSecretStore {
  /// Creates a [SecureSmtpSecretStore].
  SecureSmtpSecretStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _keyPrefix = 'gst_billing_smtp_pwd_';
  final FlutterSecureStorage _storage;

  @override
  Future<void> savePassword(String companyId, String password) async {
    await _storage.write(key: '$_keyPrefix$companyId', value: password);
  }

  @override
  Future<String?> readPassword(String companyId) =>
      _storage.read(key: '$_keyPrefix$companyId');

  @override
  Future<void> deletePassword(String companyId) =>
      _storage.delete(key: '$_keyPrefix$companyId');
}

/// In-memory [SmtpSecretStore] intended for widget and unit tests.
final class InMemorySmtpSecretStore implements SmtpSecretStore {
  final Map<String, String> _secrets = <String, String>{};

  @override
  Future<void> savePassword(String companyId, String password) async {
    _secrets[companyId] = password;
  }

  @override
  Future<String?> readPassword(String companyId) async => _secrets[companyId];

  @override
  Future<void> deletePassword(String companyId) async {
    _secrets.remove(companyId);
  }
}
