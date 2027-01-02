import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'cloud_sync_provider.dart';

/// WebDAV / Nextcloud zero-knowledge [CloudSyncProvider] using `dart:io`
/// [HttpClient] over strict HTTPS (no unapproved HTTP packages required).
final class WebDavSyncProvider implements CloudSyncProvider {
  /// Creates a [WebDavSyncProvider].
  ///
  /// Throws [ArgumentError] if [baseUrl] is not HTTPS.
  WebDavSyncProvider({
    required Uri baseUrl,
    required this.username,
    required this.password,
    HttpClient? httpClient,
  }) : _baseUrl = _requireHttps(baseUrl),
       _httpClient = httpClient ?? HttpClient();

  final Uri _baseUrl;

  /// Username for HTTPS Basic authentication.
  final String username;

  /// App password for HTTPS Basic authentication.
  final String password;
  final HttpClient _httpClient;

  static Uri _requireHttps(Uri uri) {
    if (uri.scheme != 'https' || uri.host.isEmpty) {
      throw ArgumentError.value(
        uri,
        'baseUrl',
        'WebDAV sync endpoint must use HTTPS.',
      );
    }
    return uri;
  }

  String get _basicAuthHeader =>
      'Basic ${base64Encode(utf8.encode('$username:$password'))}';

  Uri _resolvePath(String relative) {
    final String base = _baseUrl.toString().replaceFirst(RegExp(r'/+$'), '');
    final String clean = relative.replaceFirst(RegExp(r'^/+'), '');
    return Uri.parse('$base/$clean');
  }

  @override
  Future<void> pushDelta(List<EncryptedSyncEnvelope> envelopes) async {
    for (final EncryptedSyncEnvelope env in envelopes) {
      final int cursor = DateTime.now().toUtc().microsecondsSinceEpoch;
      final Uri uri = _resolvePath('deltas/${cursor}_${env.id}.json');
      final HttpClientRequest req = await _httpClient.putUrl(uri);
      req.headers.set(HttpHeaders.authorizationHeader, _basicAuthHeader);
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
        throw HttpException('WebDAV delta upload failed (${res.statusCode}).');
      }
    }
  }

  @override
  Future<List<EncryptedSyncEnvelope>> pullDelta({
    required int sinceCursor,
  }) async {
    final Uri indexUri = _resolvePath('deltas/index.json');
    final HttpClientRequest req = await _httpClient.getUrl(indexUri);
    req.headers.set(HttpHeaders.authorizationHeader, _basicAuthHeader);
    final HttpClientResponse res = await req.close();
    if (res.statusCode == HttpStatus.notFound) {
      await res.drain<void>();
      return const <EncryptedSyncEnvelope>[];
    }
    final String body = await utf8.decodeStream(res);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('WebDAV delta index failed (${res.statusCode}).');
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
    final Uri uri = _resolvePath('blobs/$remoteKey');
    final HttpClientRequest req = await _httpClient.putUrl(uri);
    req.headers.set(HttpHeaders.authorizationHeader, _basicAuthHeader);
    req.headers.contentType = ContentType.binary;
    req.add(ciphertext);
    final HttpClientResponse res = await req.close();
    await res.drain<void>();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('WebDAV blob upload failed (${res.statusCode}).');
    }
  }

  @override
  Future<Uint8List> downloadEncryptedBlob(String remoteKey) async {
    final Uri uri = _resolvePath('blobs/$remoteKey');
    final HttpClientRequest req = await _httpClient.getUrl(uri);
    req.headers.set(HttpHeaders.authorizationHeader, _basicAuthHeader);
    final HttpClientResponse res = await req.close();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      await res.drain<void>();
      throw HttpException('WebDAV blob download failed (${res.statusCode}).');
    }
    final BytesBuilder builder = BytesBuilder(copy: false);
    await for (final List<int> chunk in res) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }
}
