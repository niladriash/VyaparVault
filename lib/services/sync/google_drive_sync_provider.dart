import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'cloud_sync_provider.dart';

/// Minimal HTTP response model enabling offline unit testing of Drive sync.
final class DriveHttpResponse {
  const DriveHttpResponse({required this.statusCode, required this.bodyBytes});

  final int statusCode;
  final Uint8List bodyBytes;

  String get bodyText => utf8.decode(bodyBytes);
}

/// Injectable HTTP transport callback for [GoogleDriveSyncProvider].
typedef DriveHttpSender = Future<DriveHttpResponse> Function({
  required String method,
  required Uri uri,
  required Map<String, String> headers,
  Uint8List? body,
});

/// Zero-knowledge Google Drive `appDataFolder` adapter implementing
/// [CloudSyncProvider].
///
/// Only opaque AES-256-GCM ciphertext payloads leave the device. Users store
/// encrypted deltas, signed PDF blobs, and the wrapped DEK recovery file inside
/// their own private Google Drive app data space (₹0 server cost).
final class GoogleDriveSyncProvider implements CloudSyncProvider {
  /// Creates a [GoogleDriveSyncProvider].
  GoogleDriveSyncProvider({
    required this._accessTokenProvider,
    DriveHttpSender? httpSender,
  }) : _send = httpSender ?? _defaultSender;

  /// Fixed remote filename for the encrypted Master DEK recovery envelope.
  static const String recoveryEnvelopeFileName =
      'vyaparvault_dek_recovery_v1.enc';

  static const String _deltaPrefix = 'vyaparvault_delta_';
  static const String _blobPrefix = 'vyaparvault_blob_';
  static const String _driveFilesBase = 'https://www.googleapis.com/drive/v3/files';
  static const String _driveUploadBase =
      'https://www.googleapis.com/upload/drive/v3/files';

  final Future<String> Function() _accessTokenProvider;
  final DriveHttpSender _send;

  @override
  Future<void> pushDelta(List<EncryptedSyncEnvelope> envelopes) async {
    if (envelopes.isEmpty) {
      return;
    }
    int maxCursor = await _findMaxDeltaCursor();
    for (final EncryptedSyncEnvelope env in envelopes) {
      maxCursor++;
      final String fileName = '$_deltaPrefix${maxCursor}_${env.id}.json';
      final Map<String, Object?> jsonBody = <String, Object?>{
        'id': env.id,
        'cursor': maxCursor,
        'ciphertext_b64': base64Encode(env.ciphertext),
        'nonce_b64': base64Encode(env.nonce),
        'mac_b64': base64Encode(env.mac),
      };
      await uploadAppDataFile(
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(jsonBody))),
        mimeType: 'application/json',
      );
    }
  }

  @override
  Future<List<EncryptedSyncEnvelope>> pullDelta({
    required int sinceCursor,
  }) async {
    final List<_DriveFileMeta> files = await _listAppDataFiles(
      namePrefix: _deltaPrefix,
    );
    final List<EncryptedSyncEnvelope> out = <EncryptedSyncEnvelope>[];
    for (final _DriveFileMeta meta in files) {
      final int cursor = _parseCursor(meta.name);
      if (cursor <= sinceCursor) {
        continue;
      }
      final Uint8List raw = await _downloadById(meta.id);
      final Object? decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Map<String, Object?>) {
        continue;
      }
      out.add(
        EncryptedSyncEnvelope(
          id: (decoded['id'] as String?) ?? meta.name,
          cursor: (decoded['cursor'] as int?) ?? cursor,
          ciphertext: base64Decode(decoded['ciphertext_b64'] as String),
          nonce: base64Decode(decoded['nonce_b64'] as String),
          mac: base64Decode(decoded['mac_b64'] as String),
        ),
      );
    }
    out.sort((EncryptedSyncEnvelope a, EncryptedSyncEnvelope b) =>
        a.cursor.compareTo(b.cursor));
    return out;
  }

  @override
  Future<void> uploadEncryptedBlob(
    String remoteKey,
    Uint8List ciphertext,
  ) async {
    final String safeName = '$_blobPrefix${_sanitizeKey(remoteKey)}.enc';
    await uploadAppDataFile(
      fileName: safeName,
      bytes: ciphertext,
      mimeType: 'application/octet-stream',
    );
  }

  @override
  Future<Uint8List> downloadEncryptedBlob(String remoteKey) async {
    final String safeName = '$_blobPrefix${_sanitizeKey(remoteKey)}.enc';
    final Uint8List? bytes = await downloadAppDataFile(safeName);
    if (bytes == null) {
      throw StateError('Encrypted blob not found on Google Drive: $safeName');
    }
    return bytes;
  }

  /// Creates or overwrites a named ciphertext file inside Drive `appDataFolder`.
  Future<void> uploadAppDataFile({
    required String fileName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) async {
    final String token = await _accessTokenProvider();
    final _DriveFileMeta? existing = await _findExactFile(fileName);
    if (existing != null) {
      final Uri uri = Uri.parse(
        '$_driveUploadBase/${existing.id}?uploadType=media',
      );
      final DriveHttpResponse res = await _send(
        method: 'PATCH',
        uri: uri,
        headers: <String, String>{
          HttpHeaders.authorizationHeader: 'Bearer $token',
          HttpHeaders.contentTypeHeader: mimeType,
        },
        body: bytes,
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException(
          'Drive update failed (HTTP ${res.statusCode})',
          uri: uri,
        );
      }
      return;
    }

    const String boundary = 'vyaparvault_boundary_7f3a';
    final Map<String, Object?> metadata = <String, Object?>{
      'name': fileName,
      'parents': <String>['appDataFolder'],
    };
    final BytesBuilder payload = BytesBuilder(copy: false)
      ..add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Type: application/json; charset=UTF-8\r\n\r\n'
          '${jsonEncode(metadata)}\r\n'
          '--$boundary\r\n'
          'Content-Type: $mimeType\r\n\r\n',
        ),
      )
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--'));

    final Uri uri = Uri.parse('$_driveUploadBase?uploadType=multipart');
    final DriveHttpResponse res = await _send(
      method: 'POST',
      uri: uri,
      headers: <String, String>{
        HttpHeaders.authorizationHeader: 'Bearer $token',
        HttpHeaders.contentTypeHeader:
            'multipart/related; boundary=$boundary',
      },
      body: payload.takeBytes(),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException(
        'Drive upload failed (HTTP ${res.statusCode})',
        uri: uri,
      );
    }
  }

  /// Downloads a named file from Drive `appDataFolder`, or `null` if absent.
  Future<Uint8List?> downloadAppDataFile(String fileName) async {
    final _DriveFileMeta? meta = await _findExactFile(fileName);
    if (meta == null) {
      return null;
    }
    return _downloadById(meta.id);
  }

  Future<int> _findMaxDeltaCursor() async {
    final List<_DriveFileMeta> files = await _listAppDataFiles(
      namePrefix: _deltaPrefix,
    );
    int maxCursor = 0;
    for (final _DriveFileMeta f in files) {
      final int c = _parseCursor(f.name);
      if (c > maxCursor) {
        maxCursor = c;
      }
    }
    return maxCursor;
  }

  Future<_DriveFileMeta?> _findExactFile(String fileName) async {
    final List<_DriveFileMeta> files = await _listAppDataFiles(
      exactName: fileName,
    );
    return files.isEmpty ? null : files.first;
  }

  Future<List<_DriveFileMeta>> _listAppDataFiles({
    String? namePrefix,
    String? exactName,
  }) async {
    final String token = await _accessTokenProvider();
    final List<_DriveFileMeta> results = <_DriveFileMeta>[];
    String? pageToken;

    String? query;
    if (exactName != null) {
      final String escaped = exactName.replaceAll("'", r"\'");
      query = "name = '$escaped' and trashed = false";
    } else if (namePrefix != null) {
      final String escaped = namePrefix.replaceAll("'", r"\'");
      query = "name contains '$escaped' and trashed = false";
    }

    do {
      final Map<String, String> params = <String, String>{
        'spaces': 'appDataFolder',
        'pageSize': '100',
        'fields': 'nextPageToken,files(id,name)',
        'q': ?query,
        'pageToken': ?pageToken,
      };
      final Uri uri = Uri.parse(_driveFilesBase).replace(
        queryParameters: params,
      );
      final DriveHttpResponse res = await _send(
        method: 'GET',
        uri: uri,
        headers: <String, String>{
          HttpHeaders.authorizationHeader: 'Bearer $token',
        },
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException(
          'Drive list failed (HTTP ${res.statusCode})',
          uri: uri,
        );
      }
      final Object? decoded = jsonDecode(res.bodyText);
      if (decoded is Map<String, Object?>) {
        final Object? rawFiles = decoded['files'];
        if (rawFiles is List<Object?>) {
          for (final Object? item in rawFiles) {
            if (item is Map<String, Object?>) {
              final String id = (item['id'] as String?) ?? '';
              final String name = (item['name'] as String?) ?? '';
              if (id.isNotEmpty && name.isNotEmpty) {
                if (namePrefix == null || name.startsWith(namePrefix)) {
                  results.add(_DriveFileMeta(id: id, name: name));
                }
              }
            }
          }
        }
        pageToken = decoded['nextPageToken'] as String?;
      } else {
        pageToken = null;
      }
    } while (pageToken != null && pageToken.isNotEmpty);

    return results;
  }

  Future<Uint8List> _downloadById(String fileId) async {
    final String token = await _accessTokenProvider();
    final Uri uri = Uri.parse('$_driveFilesBase/$fileId?alt=media');
    final DriveHttpResponse res = await _send(
      method: 'GET',
      uri: uri,
      headers: <String, String>{
        HttpHeaders.authorizationHeader: 'Bearer $token',
      },
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException(
        'Drive download failed (HTTP ${res.statusCode})',
        uri: uri,
      );
    }
    return res.bodyBytes;
  }

  static int _parseCursor(String fileName) {
    final RegExpMatch? match = RegExp(
      r'^vyaparvault_delta_(\d+)_',
    ).firstMatch(fileName);
    return match == null ? 0 : (int.tryParse(match.group(1)!) ?? 0);
  }

  static String _sanitizeKey(String raw) =>
      raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

  static Future<DriveHttpResponse> _defaultSender({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    Uint8List? body,
  }) async {
    final HttpClient client = HttpClient();
    try {
      final HttpClientRequest req = await client.openUrl(method, uri);
      headers.forEach(req.headers.set);
      if (body != null) {
        req.add(body);
      }
      final HttpClientResponse res = await req.close();
      final BytesBuilder out = BytesBuilder(copy: false);
      await for (final List<int> chunk in res) {
        out.add(chunk);
      }
      return DriveHttpResponse(
        statusCode: res.statusCode,
        bodyBytes: out.takeBytes(),
      );
    } finally {
      client.close(force: true);
    }
  }
}

final class _DriveFileMeta {
  const _DriveFileMeta({required this.id, required this.name});

  final String id;
  final String name;
}
