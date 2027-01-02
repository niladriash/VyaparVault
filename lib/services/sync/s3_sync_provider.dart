import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'cloud_sync_provider.dart';

/// S3 / Cloudflare R2-compatible HTTPS zero-knowledge [CloudSyncProvider].
///
/// Uses Bearer/object-prefix HTTPS calls so remote storage sees only opaque
/// AES-256-GCM ciphertext deltas and blobs.
final class S3SyncProvider implements CloudSyncProvider {
  /// Creates an [S3SyncProvider].
  ///
  /// Throws [ArgumentError] if [endpoint] is not HTTPS.
  S3SyncProvider({
    required Uri endpoint,
    required this.bucket,
    required this.accessToken,
    HttpClient? httpClient,
  }) : _endpoint = _requireHttps(endpoint),
       _httpClient = httpClient ?? HttpClient();

  final Uri _endpoint;

  /// Target S3 or R2 bucket name.
  final String bucket;

  /// Bearer access token used for authenticated HTTPS object requests.
  final String accessToken;
  final HttpClient _httpClient;

  static Uri _requireHttps(Uri uri) {
    if (uri.scheme != 'https' || uri.host.isEmpty) {
      throw ArgumentError.value(
        uri,
        'endpoint',
        'S3/R2 sync endpoint must use HTTPS.',
      );
    }
    return uri;
  }

  Uri _objectUri(String key) {
    final String base = _endpoint.toString().replaceFirst(RegExp(r'/+$'), '');
    final String cleanKey = key.replaceFirst(RegExp(r'^/+'), '');
    return Uri.parse('$base/$bucket/$cleanKey');
  }

  @override
  Future<void> pushDelta(List<EncryptedSyncEnvelope> envelopes) async {
    for (final EncryptedSyncEnvelope env in envelopes) {
      final int cursor = DateTime.now().toUtc().microsecondsSinceEpoch;
      final HttpClientRequest req = await _httpClient.putUrl(
        _objectUri('deltas/${cursor}_${env.id}.json'),
      );
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
      req.headers.contentType = ContentType.json;
      req.write(
        jsonEncode(<String, Object>{
          'id': env.id,
          'cursor': cursor,
          'ciphertext': base64Encode(env.ciphertext),
          'nonce': base64Encode(env.nonce),
          'mac': base64Encode(env.mac),
        }),
      );
      final HttpClientResponse res = await req.close();
      await res.drain<void>();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('S3 delta upload failed (${res.statusCode}).');
      }
    }
  }

  @override
  Future<List<EncryptedSyncEnvelope>> pullDelta({
    required int sinceCursor,
  }) async {
    final HttpClientRequest req = await _httpClient.getUrl(
      _objectUri('deltas/index.json'),
    );
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
    final HttpClientResponse res = await req.close();
    if (res.statusCode == HttpStatus.notFound) {
      await res.drain<void>();
      return const <EncryptedSyncEnvelope>[];
    }
    final String body = await utf8.decodeStream(res);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('S3 delta pull failed (${res.statusCode}).');
    }
    final Object? decoded = jsonDecode(body);
    if (decoded is! List<Object?>) {
      return const <EncryptedSyncEnvelope>[];
    }
    final List<EncryptedSyncEnvelope> out = <EncryptedSyncEnvelope>[];
    for (final Object? entry in decoded) {
      if (entry is! Map<String, Object?>) {
        continue;
      }
      final int cursor = (entry['cursor'] as int?) ?? 0;
      if (cursor <= sinceCursor) {
        continue;
      }
      out.add(
        EncryptedSyncEnvelope(
          id: entry['id'] as String,
          cursor: cursor,
          ciphertext: base64Decode(entry['ciphertext'] as String),
          nonce: base64Decode(entry['nonce'] as String),
          mac: base64Decode(entry['mac'] as String),
        ),
      );
    }
    return out;
  }

  @override
  Future<void> uploadEncryptedBlob(
    String remoteKey,
    Uint8List ciphertext,
  ) async {
    final HttpClientRequest req = await _httpClient.putUrl(
      _objectUri('blobs/$remoteKey'),
    );
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
    req.headers.contentType = ContentType.binary;
    req.add(ciphertext);
    final HttpClientResponse res = await req.close();
    await res.drain<void>();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('S3 blob upload failed (${res.statusCode}).');
    }
  }

  @override
  Future<Uint8List> downloadEncryptedBlob(String remoteKey) async {
    final HttpClientRequest req = await _httpClient.getUrl(
      _objectUri('blobs/$remoteKey'),
    );
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
    final HttpClientResponse res = await req.close();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      await res.drain<void>();
      throw HttpException('S3 blob download failed (${res.statusCode}).');
    }
    final BytesBuilder builder = BytesBuilder(copy: false);
    await for (final List<int> chunk in res) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }
}
