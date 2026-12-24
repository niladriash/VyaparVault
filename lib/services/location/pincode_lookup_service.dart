import 'dart:convert';
import 'dart:io';

import '../../core/constants/indian_states.dart';

/// Result returned from an Indian postal pincode lookup.
final class PincodeInfo {
  /// Creates a [PincodeInfo].
  const PincodeInfo({
    required this.pincode,
    required this.city,
    required this.stateName,
    required this.stateCode,
  });

  final String pincode;
  final String city;
  final String stateName;
  final String stateCode;
}

/// Callback fetching JSON text for a validated HTTPS URL (injectable for tests).
typedef PincodeHttpFetcher = Future<String> Function(Uri uri);

/// Looks up Indian City/District and GST State from a 6-digit pincode via the
/// official India Post public API (`https://api.postalpincode.in`).
///
/// Fails gracefully when offline so manual entry always remains available.
class PincodeLookupService {
  /// Creates a [PincodeLookupService].
  PincodeLookupService({PincodeHttpFetcher? fetcher})
    : _fetcher = fetcher ?? _defaultFetch;

  static final RegExp _pincodePattern = RegExp(r'^[1-9][0-9]{5}$');
  static const Map<String, String> _stateAliases = <String, String>{
    'nct of delhi': '07',
    'delhi': '07',
    'orissa': '21',
    'jammu & kashmir': '01',
    'andaman & nicobar islands': '35',
    'andaman & nicobar': '35',
    'dadra and nagar haveli': '26',
    'daman and diu': '26',
    'dadra & nagar haveli and daman & diu': '26',
    'pondicherry': '34',
    'uttaranchal': '05',
  };

  final PincodeHttpFetcher _fetcher;

  /// Returns `true` if [pincode] is a valid 6-digit Indian postal code.
  static bool isValidPincode(String pincode) =>
      _pincodePattern.hasMatch(pincode.trim());

  /// Resolves [pincode] to city/district and GST state code, or `null` if
  /// invalid, not found, or offline.
  Future<PincodeInfo?> lookup(String pincode) async {
    final String clean = pincode.trim();
    if (!isValidPincode(clean)) {
      return null;
    }
    try {
      final Uri uri = Uri.https('api.postalpincode.in', '/pincode/$clean');
      final String body = await _fetcher(uri);
      return parseApiResponse(clean, body);
    } catch (_) {
      return null;
    }
  }

  /// Parses an India Post API JSON payload into a [PincodeInfo].
  static PincodeInfo? parseApiResponse(String pincode, String jsonBody) {
    final Object? decoded = jsonDecode(jsonBody);
    if (decoded is! List<Object?> || decoded.isEmpty) {
      return null;
    }
    final Object? first = decoded.first;
    if (first is! Map<String, Object?> || first['Status'] != 'Success') {
      return null;
    }
    final Object? offices = first['PostOffice'];
    if (offices is! List<Object?> || offices.isEmpty) {
      return null;
    }
    final Object? po = offices.first;
    if (po is! Map<String, Object?>) {
      return null;
    }
    final String city =
        ((po['District'] as String?) ?? (po['Block'] as String?) ?? '').trim();
    final String rawState = ((po['State'] as String?) ?? '').trim();
    final IndianState? matchedState = _resolveState(rawState);
    if (matchedState == null) {
      return null;
    }
    return PincodeInfo(
      pincode: pincode,
      city: city,
      stateName: matchedState.name,
      stateCode: matchedState.code,
    );
  }

  static IndianState? _resolveState(String rawName) {
    final IndianState? exact = IndianStates.byName(rawName);
    if (exact != null) {
      return exact;
    }
    final String? aliasCode = _stateAliases[rawName.trim().toLowerCase()];
    return aliasCode == null ? null : IndianStates.byCode(aliasCode);
  }

  static Future<String> _defaultFetch(Uri uri) async {
    if (uri.scheme != 'https') {
      throw ArgumentError('Pincode lookup requires HTTPS.');
    }
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
    try {
      final HttpClientRequest req = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 4));
      final HttpClientResponse res = await req.close().timeout(
        const Duration(seconds: 4),
      );
      if (res.statusCode != HttpStatus.ok) {
        await res.drain<void>();
        throw HttpException('HTTP ${res.statusCode}');
      }
      return await utf8.decodeStream(res).timeout(const Duration(seconds: 4));
    } finally {
      client.close(force: true);
    }
  }
}

/// Structured address helper that formats/parses street, city, and pincode
/// into the existing single-column `address` DB field (zero breaking migration).
final class StructuredAddress {
  /// Creates a [StructuredAddress].
  const StructuredAddress({
    required this.street,
    this.city = '',
    this.pincode = '',
  });

  final String street;
  final String city;
  final String pincode;

  /// Formats non-empty components into a clean multi-line display address.
  String format() {
    final String cleanStreet = street.trim();
    final String cleanCity = city.trim();
    final String cleanPin = pincode.trim();

    final String tail;
    if (cleanCity.isNotEmpty && cleanPin.isNotEmpty) {
      tail = '$cleanCity - $cleanPin';
    } else if (cleanCity.isNotEmpty) {
      tail = cleanCity;
    } else if (cleanPin.isNotEmpty) {
      tail = 'PIN - $cleanPin';
    } else {
      tail = '';
    }

    if (tail.isEmpty) {
      return cleanStreet;
    }
    if (cleanStreet.isEmpty) {
      return tail;
    }
    return '$cleanStreet\n$tail';
  }

  /// Best-effort parser splitting an existing formatted address into parts.
  static StructuredAddress parse(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const StructuredAddress(street: '');
    }
    final List<String> lines = trimmed
        .split('\n')
        .map((String l) => l.trim())
        .where((String l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) {
      return StructuredAddress(street: trimmed);
    }
    final String last = lines.last;
    final RegExpMatch? cityPinMatch = RegExp(
      r'^(.+?)\s*-\s*([1-9][0-9]{5})$',
    ).firstMatch(last);
    if (cityPinMatch != null) {
      final String cityPart = cityPinMatch.group(1)!.trim();
      return StructuredAddress(
        street: lines.sublist(0, lines.length - 1).join('\n'),
        city: cityPart.toUpperCase() == 'PIN' ? '' : cityPart,
        pincode: cityPinMatch.group(2)!,
      );
    }
    return StructuredAddress(street: trimmed);
  }
}
