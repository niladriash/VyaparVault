import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'google_oauth_models.dart';

export 'google_oauth_models.dart';

/// Windows Desktop OAuth 2.0 Authorization Code + PKCE loopback service.
///
/// Zero secrets are hardcoded in source control: supply Client ID via
/// `--dart-define=GOOGLE_OAUTH_CLIENT_ID=...` at build time OR enter it in the
/// Google Account dialog (saved to Windows Credential Manager).
final class WindowsGoogleOAuthService implements GoogleOAuthClient {
  /// Creates a [WindowsGoogleOAuthService].
  WindowsGoogleOAuthService({
    FlutterSecureStorage? storage,
    DateTime Function()? clock,
    Future<void> Function(Uri authUri)? browserLauncher,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _clock = clock ?? (() => DateTime.now().toUtc()),
       _browserLauncher = browserLauncher ?? _defaultBrowserLauncher;

  static const String _buildClientId = String.fromEnvironment(
    'GOOGLE_OAUTH_CLIENT_ID',
  );
  static const String _buildClientSecret = String.fromEnvironment(
    'GOOGLE_OAUTH_CLIENT_SECRET',
  );

  static const String _keyClientId = 'vyaparvault_google_client_id';
  static const String _keyClientSecret = 'vyaparvault_google_client_secret';
  static const String _keySession = 'vyaparvault_google_session_v1';

  static final Uri _authEndpoint = Uri.parse(
    'https://accounts.google.com/o/oauth2/v2/auth',
  );
  static final Uri _tokenEndpoint = Uri.parse(
    'https://oauth2.googleapis.com/token',
  );
  static final Uri _userInfoEndpoint = Uri.parse(
    'https://openidconnect.googleapis.com/v1/userinfo',
  );

  final FlutterSecureStorage _storage;
  final DateTime Function() _clock;
  final Future<void> Function(Uri authUri) _browserLauncher;

  @override
  Future<String> getClientId() async {
    final String? stored = await _storage.read(key: _keyClientId);
    if (stored != null && stored.trim().isNotEmpty) {
      return stored.trim();
    }
    return _buildClientId.trim();
  }

  Future<String?> _getClientSecret() async {
    final String? stored = await _storage.read(key: _keyClientSecret);
    if (stored != null && stored.trim().isNotEmpty) {
      return stored.trim();
    }
    final String fromEnv = _buildClientSecret.trim();
    return fromEnv.isEmpty ? null : fromEnv;
  }

  @override
  Future<bool> hasClientConfig() async => (await getClientId()).isNotEmpty;

  @override
  Future<void> saveClientConfig({
    required String clientId,
    String? clientSecret,
  }) async {
    final String trimmedId = clientId.trim();
    if (trimmedId.isEmpty) {
      throw const GoogleAuthException('Google OAuth Client ID cannot be empty.');
    }
    await _storage.write(key: _keyClientId, value: trimmedId);
    final String trimmedSecret = (clientSecret ?? '').trim();
    if (trimmedSecret.isNotEmpty) {
      await _storage.write(key: _keyClientSecret, value: trimmedSecret);
    } else {
      await _storage.delete(key: _keyClientSecret);
    }
  }

  @override
  Future<GoogleAccountSession?> readSession() async {
    final String? raw = await _storage.read(key: _keySession);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        return GoogleAccountSession.fromJson(decoded);
      }
    } catch (_) {
      // Ignore corrupt session entry.
    }
    return null;
  }

  @override
  Future<GoogleAccountSession> signIn({String? loginHint}) async {
    final String clientId = await getClientId();
    if (clientId.isEmpty) {
      throw const GoogleAuthException(
        'Google OAuth Client ID is not configured yet. '
        'Enter your free Desktop OAuth Client ID to connect Google.',
      );
    }
    final String? clientSecret = await _getClientSecret();
    final PkcePair pkce = await PkcePair.generate();

    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final String redirectUri = 'http://127.0.0.1:${server.port}/callback';

    try {
      final Map<String, String> query = <String, String>{
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'response_type': 'code',
        'scope': GoogleOAuthClient.scopes.join(' '),
        'code_challenge': pkce.challenge,
        'code_challenge_method': 'S256',
        'state': pkce.state,
        'access_type': 'offline',
        'prompt': 'consent select_account',
      };
      if (loginHint != null && loginHint.trim().isNotEmpty) {
        query['login_hint'] = loginHint.trim();
      }
      final Uri authUri = _authEndpoint.replace(queryParameters: query);

      final Completer<String> codeCompleter = Completer<String>();
      final StreamSubscription<HttpRequest> sub = server.listen((
        HttpRequest req,
      ) async {
        if (req.uri.path != '/callback') {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        final String? error = req.uri.queryParameters['error'];
        final String? state = req.uri.queryParameters['state'];
        final String? code = req.uri.queryParameters['code'];

        req.response.headers.contentType = ContentType.html;
        if (error != null) {
          req.response.write(
            '<html><body style="font-family:sans-serif;padding:40px">'
            '<h2>Google sign-in cancelled</h2>'
            '<p>You may close this tab and return to VyaparVault.</p>'
            '</body></html>',
          );
          await req.response.close();
          if (!codeCompleter.isCompleted) {
            codeCompleter.completeError(
              GoogleAuthException('Google sign-in was cancelled ($error).'),
            );
          }
          return;
        }
        if (state != pkce.state || code == null || code.isEmpty) {
          req.response.statusCode = HttpStatus.badRequest;
          req.response.write(
            '<html><body style="font-family:sans-serif;padding:40px">'
            '<h2>Invalid sign-in response</h2>'
            '<p>State check failed. Please retry from VyaparVault.</p>'
            '</body></html>',
          );
          await req.response.close();
          if (!codeCompleter.isCompleted) {
            codeCompleter.completeError(
              const GoogleAuthException(
                'OAuth state verification failed. Please retry sign-in.',
              ),
            );
          }
          return;
        }

        req.response.write(
          '<html><body style="font-family:sans-serif;padding:40px">'
          '<h2>Signed in to VyaparVault</h2>'
          '<p>You may close this browser tab and return to the app.</p>'
          '</body></html>',
        );
        await req.response.close();
        if (!codeCompleter.isCompleted) {
          codeCompleter.complete(code);
        }
      });

      await _browserLauncher(authUri);
      final String code = await codeCompleter.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () => throw const GoogleAuthException(
          'Google sign-in timed out. Please try again.',
        ),
      );
      await sub.cancel();

      final Map<String, String> tokenBody = <String, String>{
        'client_id': clientId,
        'code': code,
        'code_verifier': pkce.verifier,
        'grant_type': 'authorization_code',
        'redirect_uri': redirectUri,
        'client_secret': ?clientSecret,
      };
      final Map<String, Object?> tokens = await _postForm(
        _tokenEndpoint,
        tokenBody,
      );
      final String accessToken = (tokens['access_token'] as String?) ?? '';
      final String? refreshToken = tokens['refresh_token'] as String?;
      final int expiresIn = (tokens['expires_in'] as int?) ?? 3600;
      if (accessToken.isEmpty) {
        throw const GoogleAuthException(
          'Google did not return an access token.',
        );
      }

      final Map<String, Object?> profile = await _getJson(
        _userInfoEndpoint,
        accessToken,
      );
      final String subId = (profile['sub'] as String?) ?? '';
      final String email = (profile['email'] as String?) ?? '';
      final String name = (profile['name'] as String?) ?? email;
      if (subId.isEmpty || email.isEmpty) {
        throw const GoogleAuthException(
          'Could not read Google account identity.',
        );
      }

      final GoogleAccountSession session = GoogleAccountSession(
        sub: subId,
        email: email,
        name: name,
        accessToken: accessToken,
        expiresAtUtcMs: _clock().millisecondsSinceEpoch + (expiresIn * 1000),
        refreshToken: refreshToken,
      );
      await _storage.write(
        key: _keySession,
        value: jsonEncode(session.toJson()),
      );
      return session;
    } finally {
      await server.close(force: true);
    }
  }

  @override
  Future<String> getValidAccessToken() async {
    final GoogleAccountSession? session = await readSession();
    if (session == null) {
      throw const GoogleAuthException('Not signed in to Google.');
    }
    final int nowMs = _clock().millisecondsSinceEpoch;
    if (!session.isExpiredAt(nowMs) && session.accessToken.isNotEmpty) {
      return session.accessToken;
    }
    final String? refreshToken = session.refreshToken;
    if (refreshToken == null || refreshToken.isEmpty) {
      throw const GoogleAuthException(
        'Google session expired. Please sign in again.',
      );
    }
    final String clientId = await getClientId();
    final String? clientSecret = await _getClientSecret();
    final Map<String, Object?> refreshed = await _postForm(
      _tokenEndpoint,
      <String, String>{
        'client_id': clientId,
        'refresh_token': refreshToken,
        'grant_type': 'refresh_token',
        'client_secret': ?clientSecret,
      },
    );
    final String newToken = (refreshed['access_token'] as String?) ?? '';
    final int expiresIn = (refreshed['expires_in'] as int?) ?? 3600;
    if (newToken.isEmpty) {
      throw const GoogleAuthException(
        'Could not refresh Google session. Please sign in again.',
      );
    }
    final GoogleAccountSession updated = session.copyWith(
      accessToken: newToken,
      expiresAtUtcMs: nowMs + (expiresIn * 1000),
    );
    await _storage.write(
      key: _keySession,
      value: jsonEncode(updated.toJson()),
    );
    return newToken;
  }

  @override
  Future<void> signOut() async {
    await _storage.delete(key: _keySession);
  }

  static Future<void> _defaultBrowserLauncher(Uri uri) async {
    if (uri.scheme != 'https') {
      throw const GoogleAuthException('Only HTTPS OAuth URLs are allowed.');
    }
    if (Platform.isWindows) {
      final ProcessResult res = await Process.run('rundll32', <String>[
        'url.dll,FileProtocolHandler',
        uri.toString(),
      ]);
      if (res.exitCode != 0) {
        throw const GoogleAuthException('Could not open default web browser.');
      }
      return;
    }
    throw const GoogleAuthException(
      'Interactive Google OAuth loopback sign-in is currently enabled on Windows only.',
    );
  }

  Future<Map<String, Object?>> _postForm(
    Uri uri,
    Map<String, String> body,
  ) async {
    final HttpClient client = HttpClient();
    try {
      final HttpClientRequest req = await client.postUrl(uri);
      req.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
        charset: 'utf-8',
      );
      req.write(Uri(queryParameters: body).query);
      final HttpClientResponse res = await req.close();
      final String text = await utf8.decoder.bind(res).join();
      final Object? decoded = jsonDecode(text);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final String errDesc = decoded is Map<String, Object?>
            ? ((decoded['error_description'] ?? decoded['error'])?.toString() ??
                  'HTTP ${res.statusCode}')
            : 'HTTP ${res.statusCode}';
        throw GoogleAuthException('Google token error: $errDesc');
      }
      if (decoded is! Map<String, Object?>) {
        throw const GoogleAuthException('Invalid token response from Google.');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, Object?>> _getJson(Uri uri, String accessToken) async {
    final HttpClient client = HttpClient();
    try {
      final HttpClientRequest req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
      final HttpClientResponse res = await req.close();
      final String text = await utf8.decoder.bind(res).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw GoogleAuthException(
          'Google profile lookup failed (HTTP ${res.statusCode}).',
        );
      }
      final Object? decoded = jsonDecode(text);
      if (decoded is! Map<String, Object?>) {
        throw const GoogleAuthException('Invalid profile response from Google.');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }
}
