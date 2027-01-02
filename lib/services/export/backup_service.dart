import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../../core/security/crypto_service.dart';
import '../pdf/pdf_signer_service.dart';

/// Thrown when an encrypted `.gstbak` backup fails decryption or integrity
/// verification prior to restore.
final class BackupIntegrityException implements Exception {
  /// Creates a [BackupIntegrityException].
  const BackupIntegrityException(this.message);

  /// Human-readable error explaining why backup verification failed.
  final String message;

  @override
  String toString() => 'BackupIntegrityException: $message';
}

/// Encrypted `.gstbak` backup/restore service using AES-256-GCM +
/// PBKDF2-HMAC-SHA256 with pre-restore SHA-256 integrity checks.
class BackupService {
  /// Creates a [BackupService].
  BackupService({CryptoService? crypto})
    : _crypto = crypto ?? CryptoService();

  /// Minimum backup passphrase length.
  static const int minPassphraseLength = 10;

  final CryptoService _crypto;
  static final AesGcm _aesGcm = AesGcm.with256bits();

  /// Encrypts [sourceBytes] with [passphrase] into a versioned `.gstbak`
  /// envelope string.
  Future<Uint8List> encryptBytes({
    required Uint8List sourceBytes,
    required String passphrase,
  }) async {
    _validatePassphrase(passphrase);
    final Uint8List salt = _crypto.generateSalt();
    final Uint8List nonce = _crypto.generateMasterDek().sublist(
      0,
      CryptoService.gcmNonceLengthBytes,
    );
    final Uint8List kek = await _crypto.deriveKek(
      password: passphrase,
      salt: salt,
    );

    try {
      final String plainSha256 = await PdfSignerService.sha256Hex(sourceBytes);
      final SecretBox box = await _aesGcm.encrypt(
        sourceBytes,
        secretKey: SecretKey(kek),
        nonce: nonce,
      );
      final String envelope = jsonEncode(<String, Object>{
        'v': 1,
        'alg': 'A256GCM-PBKDF2',
        'iter': _crypto.pbkdf2Iterations,
        'salt': base64Encode(salt),
        'sha256': plainSha256,
        'n': base64Encode(box.nonce),
        'c': base64Encode(box.cipherText),
        't': base64Encode(box.mac.bytes),
      });
      return Uint8List.fromList(utf8.encode(envelope));
    } finally {
      CryptoService.zeroBytes(kek);
      CryptoService.zeroBytes(salt);
    }
  }

  /// Decrypts and verifies a `.gstbak` payload using [passphrase].
  ///
  /// Throws [BackupIntegrityException] on wrong passphrase, malformed JSON,
  /// tampered tag/ciphertext, or SHA-256 mismatch.
  Future<Uint8List> decryptAndVerify({
    required Uint8List backupBytes,
    required String passphrase,
  }) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(backupBytes));
    } catch (_) {
      throw const BackupIntegrityException('Corrupted backup container.');
    }
    if (decoded is! Map<String, Object?> ||
        decoded['v'] != 1 ||
        decoded['alg'] != 'A256GCM-PBKDF2') {
      throw const BackupIntegrityException('Unsupported backup format.');
    }

    final int? iterations = decoded['iter'] as int?;
    final String? saltB64 = decoded['salt'] as String?;
    final String? expectedSha = decoded['sha256'] as String?;
    final String? nonceB64 = decoded['n'] as String?;
    final String? cipherB64 = decoded['c'] as String?;
    final String? tagB64 = decoded['t'] as String?;

    if (iterations == null ||
        iterations < 1 ||
        saltB64 == null ||
        expectedSha == null ||
        nonceB64 == null ||
        cipherB64 == null ||
        tagB64 == null) {
      throw const BackupIntegrityException('Incomplete backup metadata.');
    }

    final Uint8List salt = base64Decode(saltB64);
    final Uint8List kek = await _crypto.deriveKek(
      password: passphrase,
      salt: salt,
      iterations: iterations,
    );

    try {
      final SecretBox box = SecretBox(
        base64Decode(cipherB64),
        nonce: base64Decode(nonceB64),
        mac: Mac(base64Decode(tagB64)),
      );
      final List<int> plain;
      try {
        plain = await _aesGcm.decrypt(box, secretKey: SecretKey(kek));
      } catch (_) {
        throw const BackupIntegrityException(
          'Wrong backup passphrase or tampered backup file.',
        );
      }
      final String actualSha = await PdfSignerService.sha256Hex(plain);
      if (!CryptoService.constantTimeEquals(actualSha, expectedSha)) {
        throw const BackupIntegrityException('Backup SHA-256 checksum mismatch.');
      }
      return Uint8List.fromList(plain);
    } finally {
      CryptoService.zeroBytes(kek);
      CryptoService.zeroBytes(salt);
    }
  }

  /// Exports [sourceFile] as an encrypted `.gstbak` at [destinationFile].
  Future<void> exportBackup({
    required File sourceFile,
    required File destinationFile,
    required String passphrase,
  }) async {
    final Uint8List plain = await sourceFile.readAsBytes();
    final Uint8List encrypted = await encryptBytes(
      sourceBytes: plain,
      passphrase: passphrase,
    );
    await destinationFile.parent.create(recursive: true);
    await destinationFile.writeAsBytes(encrypted, flush: true);
  }

  /// Verifies and restores [backupFile] into [destinationFile] atomically via
  /// a temporary staging file so failed restores never corrupt live data.
  Future<void> restoreBackup({
    required File backupFile,
    required File destinationFile,
    required String passphrase,
  }) async {
    final Uint8List encrypted = await backupFile.readAsBytes();
    final Uint8List plain = await decryptAndVerify(
      backupBytes: encrypted,
      passphrase: passphrase,
    );
    await destinationFile.parent.create(recursive: true);
    final File tempFile = File('${destinationFile.path}.restore_tmp');
    await tempFile.writeAsBytes(plain, flush: true);
    await tempFile.rename(destinationFile.path);
  }

  static void _validatePassphrase(String passphrase) {
    if (passphrase.length < minPassphraseLength) {
      throw ArgumentError.value(
        passphrase.length,
        'passphrase',
        'Backup passphrase must be at least $minPassphraseLength characters.',
      );
    }
  }
}
