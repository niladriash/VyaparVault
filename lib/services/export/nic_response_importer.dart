import 'dart:convert';

import 'nic_json_helpers.dart';

/// Parsed signed response returned by the NIC e-Invoice portal.
///
/// Matches the **Download Signed JSON** (`SampleJson.json`) format.
final class NicSignedResponse {
  /// Creates a [NicSignedResponse].
  const NicSignedResponse({
    required this.irn,
    required this.ackNo,
    required this.ackDate,
    required this.signedQrCode,
    this.docNo = '',
    this.ewbNo = '',
    this.ewbDt = '',
    this.ewbValidTill = '',
  });

  /// 64-character Invoice Reference Number assigned by NIC-IRP.
  final String irn;

  /// Portal acknowledgment number.
  final String ackNo;

  /// Acknowledgment date (`DD/MM/YYYY`, or with time when preserved).
  final String ackDate;

  /// Raw signed QR code JWT payload returned by NIC-IRP.
  final String signedQrCode;

  /// Document / invoice number matched against local invoices.
  final String docNo;

  /// Optional generated e-Way Bill number.
  final String ewbNo;

  /// Optional e-Way Bill generation date.
  final String ewbDt;

  /// Optional e-Way Bill validity expiry timestamp.
  final String ewbValidTill;
}

/// Parses NIC-IRP signed response JSON files (single object, array, or nested
/// `"Data"` string payloads) for 1-click import back into VyaparVault.
abstract final class NicResponseImporter {
  /// Parses all signed e-Invoice records contained in [rawJson].
  static List<NicSignedResponse> parseResponses(String rawJson) {
    final Object? decoded = jsonDecode(rawJson);
    final List<Object?> rawItems = decoded is List<Object?>
        ? decoded
        : <Object?>[decoded];

    final List<NicSignedResponse> results = <NicSignedResponse>[];
    for (final Object? entry in rawItems) {
      if (entry is! Map<String, Object?>) {
        continue;
      }
      Map<String, Object?> map = entry;
      // Unwrap NIC API wrapper `{ "Data": "{...}" }` when present.
      final Object? nestedData = map['Data'];
      if (nestedData is String && nestedData.trim().startsWith('{')) {
        final Object? parsed = jsonDecode(nestedData);
        if (parsed is Map<String, Object?>) {
          map = <String, Object?>{...map, ...parsed};
        }
      } else if (nestedData is Map<String, Object?>) {
        map = <String, Object?>{...map, ...nestedData};
      }

      final String irn = _str(map, 'Irn');
      final String ackNo = _str(map, 'AckNo');
      final String ackDt = formatAckDate(_str(map, 'AckDt'));
      final String qr = _str(map, 'SignedQRCode');
      final String ewbNo = _str(map, 'EwbNo');
      final String ewbDt = formatAckDate(_str(map, 'EwbDt'));
      final String ewbValidTill = formatAckDate(_str(map, 'EwbValidTill'));

      String docNo = '';
      final Object? docDtls = map['DocDtls'];
      if (docDtls is Map<String, Object?>) {
        docNo = _str(docDtls, 'No');
      } else if (map['SignedInvoice'] is String) {
        docNo = _extractDocNoFromSignedJwt(_str(map, 'SignedInvoice'));
      }
      if (docNo.isEmpty) {
        docNo = _str(map, 'DocNo');
      }

      if (irn.isNotEmpty || ewbNo.isNotEmpty) {
        results.add(
          NicSignedResponse(
            irn: irn,
            ackNo: ackNo,
            ackDate: ackDt,
            signedQrCode: qr,
            docNo: docNo,
            ewbNo: ewbNo,
            ewbDt: ewbDt,
            ewbValidTill: ewbValidTill,
          ),
        );
      }
    }
    return results;
  }

  /// Converts NIC timestamp `'YYYY-MM-DD HH:mm:ss'` (or `'YYYY-MM-DD'`) into
  /// `'DD/MM/YYYY'` (preserving optional time when useful).
  static String formatAckDate(String raw, {bool includeTime = false}) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    final RegExpMatch? m = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}:\d{2}(?::\d{2})?))?$',
    ).firstMatch(trimmed);
    if (m != null) {
      final String ddmmyyyy = '${m.group(3)}/${m.group(2)}/${m.group(1)}';
      final String? time = m.group(4);
      if (includeTime && time != null && time.isNotEmpty) {
        return '$ddmmyyyy $time';
      }
      return ddmmyyyy;
    }
    return NicJsonHelpers.nicDate(trimmed);
  }

  static String _str(Map<String, Object?> map, String key) {
    final Object? v = map[key];
    if (v == null) {
      return '';
    }
    return v.toString().trim();
  }

  static String _extractDocNoFromSignedJwt(String jwt) {
    try {
      final List<String> parts = jwt.split('.');
      if (parts.length < 2) {
        return '';
      }
      final String payloadStr = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final Object? payload = jsonDecode(payloadStr);
      if (payload is Map<String, Object?>) {
        final Object? data = payload['data'];
        final Map<String, Object?>? inner = data is String
            ? jsonDecode(data) as Map<String, Object?>?
            : (data is Map<String, Object?> ? data : payload);
        if (inner != null && inner['DocDtls'] is Map<String, Object?>) {
          return _str(inner['DocDtls'] as Map<String, Object?>, 'No');
        }
      }
    } catch (_) {
      // Ignore unparseable JWT payloads safely.
    }
    return '';
  }
}
