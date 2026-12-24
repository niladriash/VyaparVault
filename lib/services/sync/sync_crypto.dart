import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../../core/security/crypto_service.dart';
import 'cloud_sync_provider.dart';

/// Zero-knowledge E2EE helper for cloud sync deltas and signed PDF blobs.
///
/// Derives a dedicated 256-bit Sync Key from the Master DEK using HKDF-SHA256
/// and encrypts all outbound payloads client-side with AES-256-GCM.
class SyncCrypto {
  /// Creates a [SyncCrypto] helper with an optional [random] source.
  SyncCrypto({Random? random}) : _random = random ?? Random.secure();

  static const int _nonceLength = 12;
  static const int _macLength = 16;
  static final List<int> _hkdfInfo = utf8.encode('GST_BILLING_E2EE_SYNC_V1');
  static final List<int> _hkdfSalt = utf8.encode('GST_BILLING_SYNC_SALT_V1');
  static final AesGcm _aesGcm = AesGcm.with256bits();
  static final Hkdf _hkdf = Hkdf(
    hmac: Hmac.sha256(),
    outputLength: 32,
  );

  final Random _random;

  /// Derives a 256-bit Sync Key from [masterDek] using HKDF-SHA256.
  Future<Uint8List> deriveSyncKey(Uint8List masterDek) async {
    if (masterDek.length != CryptoService.dekLengthBytes) {
      throw ArgumentError.value(
        masterDek.length,
        'masterDek',
        'Master DEK must be 32 bytes.',
      );
    }
    final SecretKey derived = await _hkdf.deriveKey(
      secretKey: SecretKey(masterDek),
      nonce: _hkdfSalt,
      info: _hkdfInfo,
    );
    return Uint8List.fromList(await derived.extractBytes());
  }

  /// Encrypts a JSON delta map into an opaque [EncryptedSyncEnvelope].
  Future<EncryptedSyncEnvelope> encryptDelta({
    required String envelopeId,
    required Map<String, Object?> payload,
    required Uint8List syncKey,
  }) async {
    final Uint8List plain = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final Uint8List nonce = _randomBytes(_nonceLength);
    final SecretBox box = await _aesGcm.encrypt(
      plain,
      secretKey: SecretKey(syncKey),
      nonce: nonce,
    );
    return EncryptedSyncEnvelope(
      id: envelopeId,
      cursor: 0,
      ciphertext: Uint8List.fromList(box.cipherText),
      nonce: Uint8List.fromList(box.nonce),
      mac: Uint8List.fromList(box.mac.bytes),
    );
  }

  /// Decrypts an [EncryptedSyncEnvelope] back into its JSON delta map.
  Future<Map<String, Object?>> decryptDelta({
    required EncryptedSyncEnvelope envelope,
    required Uint8List syncKey,
  }) async {
    final SecretBox box = SecretBox(
      envelope.ciphertext,
      nonce: envelope.nonce,
      mac: Mac(envelope.mac),
    );
    final List<int> plain = await _aesGcm.decrypt(
      box,
      secretKey: SecretKey(syncKey),
    );
    final Object? decoded = jsonDecode(utf8.decode(plain));
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Decrypted sync delta is not a JSON object.');
    }
    return decoded;
  }

  /// Encrypts binary blob bytes (e.g., signed PDF) into a self-contained
  /// `[12-byte nonce][16-byte GCM tag][ciphertext]` payload.
  Future<Uint8List> encryptBlob({
    required Uint8List plaintext,
    required Uint8List syncKey,
  }) async {
    final Uint8List nonce = _randomBytes(_nonceLength);
    final SecretBox box = await _aesGcm.encrypt(
      plaintext,
      secretKey: SecretKey(syncKey),
      nonce: nonce,
    );
    final Uint8List out = Uint8List(
      _nonceLength + _macLength + box.cipherText.length,
    );
    out.setRange(0, _nonceLength, box.nonce);
    out.setRange(_nonceLength, _nonceLength + _macLength, box.mac.bytes);
    out.setRange(_nonceLength + _macLength, out.length, box.cipherText);
    return out;
  }

  /// Decrypts a packed `[nonce][tag][ciphertext]` blob produced by [encryptBlob].
  Future<Uint8List> decryptBlob({
    required Uint8List packedCiphertext,
    required Uint8List syncKey,
  }) async {
    if (packedCiphertext.length < _nonceLength + _macLength) {
      throw const FormatException('Encrypted blob payload is truncated.');
    }
    final Uint8List nonce = packedCiphertext.sublist(0, _nonceLength);
    final Uint8List mac = packedCiphertext.sublist(
      _nonceLength,
      _nonceLength + _macLength,
    );
    final Uint8List cipher = packedCiphertext.sublist(
      _nonceLength + _macLength,
    );
    final SecretBox box = SecretBox(cipher, nonce: nonce, mac: Mac(mac));
    final List<int> plain = await _aesGcm.decrypt(
      box,
      secretKey: SecretKey(syncKey),
    );
    return Uint8List.fromList(plain);
  }

  Uint8List _randomBytes(int length) => Uint8List.fromList(
    List<int>.generate(length, (_) => _random.nextInt(256)),
  );
}
