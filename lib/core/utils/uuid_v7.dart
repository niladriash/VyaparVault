import 'dart:math';
import 'dart:typed_data';

/// RFC 9562 time-ordered UUIDv7 generator using a CSPRNG.
///
/// Used as primary keys for all sync-ready business tables so offline devices
/// can generate globally unique, chronologically sortable IDs.
abstract final class UuidV7 {
  static final Random _secureRandom = Random.secure();
  static final RegExp _uuidV7Pattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  /// Generates a lowercase hyphenated UUIDv7 string.
  ///
  /// Optional [nowUtc] and [random] parameters allow deterministic unit tests.
  static String generate({DateTime? nowUtc, Random? random}) {
    final Random rng = random ?? _secureRandom;
    final int epochMs = (nowUtc ?? DateTime.now().toUtc())
        .toUtc()
        .millisecondsSinceEpoch;
    if (epochMs < 0) {
      throw ArgumentError.value(
        nowUtc,
        'nowUtc',
        'Timestamp cannot precede the Unix epoch.',
      );
    }

    final Uint8List bytes = Uint8List(16);
    // Top 48 bits: big-endian Unix timestamp in milliseconds.
    bytes[0] = (epochMs >> 40) & 0xFF;
    bytes[1] = (epochMs >> 32) & 0xFF;
    bytes[2] = (epochMs >> 24) & 0xFF;
    bytes[3] = (epochMs >> 16) & 0xFF;
    bytes[4] = (epochMs >> 8) & 0xFF;
    bytes[5] = epochMs & 0xFF;

    // Remaining 80 bits: cryptographically random bytes.
    for (int i = 6; i < 16; i++) {
      bytes[i] = rng.nextInt(256);
    }

    // Set version nibble to 0b0111 (UUIDv7).
    bytes[6] = (bytes[6] & 0x0F) | 0x70;
    // Set RFC 9562 variant bits to 0b10.
    bytes[8] = (bytes[8] & 0x3F) | 0x80;

    return _formatBytes(bytes);
  }

  /// Returns `true` if [value] is a valid lowercase RFC 9562 UUIDv7 string.
  static bool isValid(String value) => _uuidV7Pattern.hasMatch(value);

  static String _formatBytes(Uint8List bytes) {
    final StringBuffer hex = StringBuffer();
    for (int i = 0; i < 16; i++) {
      if (i == 4 || i == 6 || i == 8 || i == 10) {
        hex.write('-');
      }
      hex.write(bytes[i].toRadixString(16).padLeft(2, '0'));
    }
    return hex.toString();
  }
}
