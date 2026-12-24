import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Cryptographic primitives for password KDF, AES-256-GCM DEK wrapping, and
/// memory hygiene.
///
/// Uses PBKDF2-HMAC-SHA256 (`>= 600,000` iterations in production) and
/// AES-256-GCM via `package:cryptography`.
class CryptoService {
  /// Creates a [CryptoService].
  ///
  /// [pbkdf2Iterations] defaults to [defaultPbkdf2Iterations] (`600,000`).
  CryptoService({
    this.pbkdf2Iterations = defaultPbkdf2Iterations,
    Random? random,
  }) : _random = random ?? Random.secure() {
    if (pbkdf2Iterations < 1) {
      throw ArgumentError.value(
        pbkdf2Iterations,
        'pbkdf2Iterations',
        'Iteration count must be positive.',
      );
    }
  }

  /// Production PBKDF2-HMAC-SHA256 iteration count (OWASP 2023+ baseline).
  static const int defaultPbkdf2Iterations = 600000;

  /// Required Master DEK length in bytes (256 bits).
  static const int dekLengthBytes = 32;

  /// Required random salt length in bytes (256 bits).
  static const int saltLengthBytes = 32;

  /// AES-256-GCM nonce length in bytes (96 bits).
  static const int gcmNonceLengthBytes = 12;

  /// Active PBKDF2 iteration count.
  final int pbkdf2Iterations;

  final Random _random;
  static final AesGcm _aesGcm = AesGcm.with256bits();
  static final Sha256 _sha256 = Sha256();
  static final List<int> _verifierDomain = utf8.encode(
    'GST_BILLING_PWD_VERIFIER_V1',
  );

  /// Generates a fresh 256-bit CSPRNG Master DEK.
  Uint8List generateMasterDek() => _randomBytes(dekLengthBytes);

  /// Generates a fresh 256-bit CSPRNG salt.
  Uint8List generateSalt() => _randomBytes(saltLengthBytes);

  /// Derives a 256-bit Key Encryption Key (KEK) from [password] and [salt].
  Future<Uint8List> deriveKek({
    required String password,
    required Uint8List salt,
    int? iterations,
  }) async {
    final int effectiveIterations = iterations ?? pbkdf2Iterations;
    final Pbkdf2 kdf = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: effectiveIterations,
      bits: 256,
    );
    final SecretKey key = await kdf.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    final List<int> bytes = await key.extractBytes();
    return Uint8List.fromList(bytes);
  }

  /// Computes a domain-separated SHA-256 verifier hash from a derived [kek].
  ///
  /// Returned as lowercase hex so raw KEK bytes are never persisted.
  Future<String> computeVerifierHash(Uint8List kek) async {
    final List<int> input = <int>[..._verifierDomain, ...kek];
    final Hash digest = await _sha256.hash(input);
    return _bytesToHex(digest.bytes);
  }

  /// Wraps [dek] with [kek] using AES-256-GCM and a fresh random 96-bit nonce.
  ///
  /// Returns a versioned JSON envelope string suitable for persistent storage.
  Future<String> wrapDek({
    required Uint8List dek,
    required Uint8List kek,
  }) async {
    if (dek.length != dekLengthBytes) {
      throw ArgumentError.value(
        dek.length,
        'dek',
        'DEK must be $dekLengthBytes bytes.',
      );
    }
    if (kek.length != dekLengthBytes) {
      throw ArgumentError.value(
        kek.length,
        'kek',
        'KEK must be $dekLengthBytes bytes.',
      );
    }

    final Uint8List nonce = _randomBytes(gcmNonceLengthBytes);
    final SecretBox box = await _aesGcm.encrypt(
      dek,
      secretKey: SecretKey(kek),
      nonce: nonce,
    );

    return jsonEncode(<String, Object>{
      'v': 1,
      'alg': 'A256GCM',
      'n': base64Encode(box.nonce),
      'c': base64Encode(box.cipherText),
      't': base64Encode(box.mac.bytes),
    });
  }

  /// Unwraps an AES-256-GCM envelope produced by [wrapDek] using [kek].
  ///
  /// Throws [SecretBoxAuthenticationError] if [kek] is wrong or ciphertext is
  /// tampered with.
  Future<Uint8List> unwrapDek({
    required String envelopeJson,
    required Uint8List kek,
  }) async {
    if (kek.length != dekLengthBytes) {
      throw ArgumentError.value(
        kek.length,
        'kek',
        'KEK must be $dekLengthBytes bytes.',
      );
    }

    final Object? decoded = jsonDecode(envelopeJson);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Invalid wrapped DEK envelope format.');
    }
    final int? version = decoded['v'] as int?;
    final String? alg = decoded['alg'] as String?;
    final String? nonceB64 = decoded['n'] as String?;
    final String? cipherB64 = decoded['c'] as String?;
    final String? tagB64 = decoded['t'] as String?;

    if (version != 1 ||
        alg != 'A256GCM' ||
        nonceB64 == null ||
        cipherB64 == null ||
        tagB64 == null) {
      throw const FormatException('Unsupported wrapped DEK envelope.');
    }

    final SecretBox box = SecretBox(
      base64Decode(cipherB64),
      nonce: base64Decode(nonceB64),
      mac: Mac(base64Decode(tagB64)),
    );
    final List<int> plain = await _aesGcm.decrypt(
      box,
      secretKey: SecretKey(kek),
    );
    return Uint8List.fromList(plain);
  }

  /// Compares two strings in constant time to avoid timing side channels.
  static bool constantTimeEquals(String a, String b) {
    final List<int> aBytes = utf8.encode(a);
    final List<int> bBytes = utf8.encode(b);
    if (aBytes.length != bBytes.length) {
      return false;
    }
    int diff = 0;
    for (int i = 0; i < aBytes.length; i++) {
      diff |= aBytes[i] ^ bBytes[i];
    }
    return diff == 0;
  }

  /// Overwrites [bytes] with zeros in place.
  static void zeroBytes(Uint8List bytes) {
    bytes.fillRange(0, bytes.length, 0);
  }

  Uint8List _randomBytes(int length) => Uint8List.fromList(
    List<int>.generate(length, (_) => _random.nextInt(256)),
  );

  static String _bytesToHex(List<int> bytes) {
    final StringBuffer out = StringBuffer();
    for (final int b in bytes) {
      out.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return out.toString();
  }
}
