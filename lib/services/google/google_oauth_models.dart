import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Authenticated Google account session metadata & short-lived access token.
///
/// The refresh token and client credentials are stored exclusively in OS
/// secure storage (`flutter_secure_storage`) and are never logged.
final class GoogleAccountSession {
  /// Creates a [GoogleAccountSession].
  const GoogleAccountSession({
    required this.sub,
    required this.email,
    required this.name,
    required this.accessToken,
    required this.expiresAtUtcMs,
    this.refreshToken,
  });

  /// Stable Google OpenID Connect subject identifier.
  final String sub;

  /// Verified Google account email address.
  final String email;

  /// Optional display name.
  final String name;

  /// Short-lived OAuth 2.0 bearer access token.
  final String accessToken;

  /// UTC epoch milliseconds when [accessToken] expires.
  final int expiresAtUtcMs;

  /// Long-lived OAuth 2.0 refresh token (kept in OS secure storage only).
  final String? refreshToken;

  /// Whether [accessToken] is expired (with a 60-second safety margin).
  bool isExpiredAt(int nowUtcMs) => nowUtcMs >= (expiresAtUtcMs - 60 * 1000);

  /// Returns a copy overriding token fields.
  GoogleAccountSession copyWith({
    String? accessToken,
    int? expiresAtUtcMs,
    String? refreshToken,
  }) => GoogleAccountSession(
    sub: sub,
    email: email,
    name: name,
    accessToken: accessToken ?? this.accessToken,
    expiresAtUtcMs: expiresAtUtcMs ?? this.expiresAtUtcMs,
    refreshToken: refreshToken ?? this.refreshToken,
  );

  /// Serializes this session into a JSON map for secure storage persistence.
  Map<String, Object?> toJson() => <String, Object?>{
    'sub': sub,
    'email': email,
    'name': name,
    'access_token': accessToken,
    'expires_at_utc_ms': expiresAtUtcMs,
    'refresh_token': refreshToken,
  };

  /// Reconstructs a [GoogleAccountSession] from persisted JSON.
  factory GoogleAccountSession.fromJson(Map<String, Object?> json) =>
      GoogleAccountSession(
        sub: (json['sub'] as String?) ?? '',
        email: (json['email'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        accessToken: (json['access_token'] as String?) ?? '',
        expiresAtUtcMs: (json['expires_at_utc_ms'] as int?) ?? 0,
        refreshToken: json['refresh_token'] as String?,
      );
}

/// Raised when Google OAuth configuration, user authorization, or token
/// exchange fails.
final class GoogleAuthException implements Exception {
  /// Creates a [GoogleAuthException].
  const GoogleAuthException(this.message);

  /// User-facing diagnostic description.
  final String message;

  @override
  String toString() => message;
}

/// Platform-agnostic contract for Google OAuth 2.0 + Drive `appDataFolder`.
///
/// Windows uses RFC 8252 loopback PKCE; future Android can implement native
/// Google Sign-In behind this exact interface.
abstract interface class GoogleOAuthClient {
  /// Required least-privilege scopes (hidden app-private Drive folder only).
  static const List<String> scopes = <String>[
    'openid',
    'email',
    'profile',
    'https://www.googleapis.com/auth/drive.appdata',
  ];

  /// Returns `true` when an OAuth Desktop Client ID is configured.
  Future<bool> hasClientConfig();

  /// Reads the currently configured Client ID (may be empty if unconfigured).
  Future<String> getClientId();

  /// Persists a user-supplied Desktop OAuth Client ID (and optional RFC 8252
  /// public Desktop client secret) into OS secure storage.
  Future<void> saveClientConfig({
    required String clientId,
    String? clientSecret,
  });

  /// Returns the cached session, or `null` if not signed in.
  Future<GoogleAccountSession?> readSession();

  /// Launches interactive Google OAuth 2.0 sign-in and persists the session.
  Future<GoogleAccountSession> signIn({String? loginHint});

  /// Returns a valid non-expired bearer access token, refreshing if needed.
  Future<String> getValidAccessToken();

  /// Clears stored tokens and disconnects the local Google session.
  Future<void> signOut();
}

/// Builds PKCE `code_verifier`, `S256` `code_challenge`, and CSRF `state`.
final class PkcePair {
  /// Creates a [PkcePair].
  const PkcePair({
    required this.verifier,
    required this.challenge,
    required this.state,
  });

  /// High-entropy code verifier kept local during authorization exchange.
  final String verifier;

  /// Base64url-encoded SHA-256 challenge sent in the authorization URL.
  final String challenge;

  /// CSRF state token validated on loopback callback.
  final String state;

  /// Generates a fresh cryptographically random PKCE pair.
  static Future<PkcePair> generate([Random? random]) async {
    final Random rng = random ?? Random.secure();
    String b64Url(int length) => base64UrlEncode(
      Uint8List.fromList(List<int>.generate(length, (_) => rng.nextInt(256))),
    ).replaceAll('=', '');

    final String verifier = b64Url(48);
    final Hash digest = await Sha256().hash(utf8.encode(verifier));
    final String challenge = base64UrlEncode(digest.bytes).replaceAll('=', '');
    final String state = b64Url(24);
    return PkcePair(verifier: verifier, challenge: challenge, state: state);
  }
}
