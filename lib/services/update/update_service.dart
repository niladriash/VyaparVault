import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;

import '../../core/constants/app_brand.dart';
import '../../core/security/crypto_service.dart';
import '../../core/utils/validators.dart';

/// Metadata describing an available GitHub release update.
final class ReleaseInfo {
  /// Creates a [ReleaseInfo].
  const ReleaseInfo({
    required this.version,
    required this.tagName,
    required this.releaseNotes,
    required this.htmlUrl,
    this.installerUrl,
    this.installerFileName,
    this.checksumsUrl,
  });

  final String version;
  final String tagName;
  final String releaseNotes;
  final Uri htmlUrl;
  final Uri? installerUrl;
  final String? installerFileName;
  final Uri? checksumsUrl;
}

/// Callback fetching UTF-8 body from an HTTPS URL (injectable for tests).
typedef ReleaseTextFetcher = Future<String> Function(Uri uri);

/// Callback downloading binary bytes with optional progress reporting.
typedef ReleaseBinaryDownloader = Future<List<int>> Function(
  Uri uri, {
  void Function(int received, int total)? onProgress,
});

/// Callback launching a downloaded installer executable (injectable for tests).
typedef InstallerLauncher = Future<void> Function(File installerFile);

/// Thrown when an update fails host validation or SHA-256 verification.
final class UpdateSecurityException implements Exception {
  /// Creates an [UpdateSecurityException].
  const UpdateSecurityException(this.message);

  final String message;

  @override
  String toString() => 'UpdateSecurityException: $message';
}

/// Secure GitHub Releases OTA updater for Windows.
///
/// - Enforces HTTPS and an explicit GitHub host allowlist.
/// - Verifies downloaded installer SHA-256 against `SHA256SUMS.txt` when
///   published alongside the release before launching the installer.
class UpdateService {
  /// Creates an [UpdateService].
  UpdateService({
    String? currentVersion,
    ReleaseTextFetcher? textFetcher,
    ReleaseBinaryDownloader? binaryDownloader,
    InstallerLauncher? installerLauncher,
  }) : currentVersion = currentVersion ?? AppBrand.version,
       _textFetcher = textFetcher ?? _defaultFetchText,
       _binaryDownloader = binaryDownloader ?? _defaultDownloadBinary,
       _installerLauncher = installerLauncher ?? _defaultLaunchInstaller;

  static const String repoOwner = 'niladriash';
  static const String repoName = 'VyaparVault';
  static final Uri latestReleaseApiUri = Uri.https(
    'api.github.com',
    '/repos/$repoOwner/$repoName/releases/latest',
  );
  static const Set<String> _allowedDownloadHosts = <String>{
    'github.com',
    'api.github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
  };
  static final Sha256 _sha256 = Sha256();

  final String currentVersion;
  final ReleaseTextFetcher _textFetcher;
  final ReleaseBinaryDownloader _binaryDownloader;
  final InstallerLauncher _installerLauncher;

  /// Compares two semantic version strings (`v1.0.2` vs `1.0.1`).
  ///
  /// Returns `> 0` if [a] is newer than [b], `0` if equal, `< 0` if older.
  static int compareVersions(String a, String b) {
    List<int> parse(String v) => v
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first
        .split('-')
        .first
        .split('.')
        .map((String seg) => int.tryParse(seg) ?? 0)
        .toList();

    final List<int> pa = parse(a);
    final List<int> pb = parse(b);
    final int len = pa.length > pb.length ? pa.length : pb.length;
    for (int i = 0; i < len; i++) {
      final int va = i < pa.length ? pa[i] : 0;
      final int vb = i < pb.length ? pb[i] : 0;
      if (va != vb) {
        return va.compareTo(vb);
      }
    }
    return 0;
  }

  /// Checks GitHub Releases for a version strictly newer than [currentVersion].
  ///
  /// Returns `null` when already up to date.
  Future<ReleaseInfo?> checkForUpdate() async {
    final String jsonBody = await _textFetcher(latestReleaseApiUri);
    final ReleaseInfo? latest = parseLatestReleaseJson(jsonBody);
    if (latest == null) {
      return null;
    }
    return compareVersions(latest.version, currentVersion) > 0 ? latest : null;
  }

  /// Parses GitHub's `/releases/latest` JSON payload into [ReleaseInfo].
  static ReleaseInfo? parseLatestReleaseJson(String jsonBody) {
    final Object? decoded = jsonDecode(jsonBody);
    if (decoded is! Map<String, Object?>) {
      return null;
    }
    final String? tagName = decoded['tag_name'] as String?;
    final String? htmlUrlStr = decoded['html_url'] as String?;
    if (tagName == null || tagName.trim().isEmpty || htmlUrlStr == null) {
      return null;
    }

    final String version = tagName.trim().replaceFirst(RegExp(r'^[vV]'), '');
    Uri? installerUrl;
    String? installerName;
    Uri? checksumsUrl;

    final Object? assets = decoded['assets'];
    if (assets is List<Object?>) {
      for (final Object? entry in assets) {
        if (entry is! Map<String, Object?>) {
          continue;
        }
        final String name = (entry['name'] as String?) ?? '';
        final String dl = (entry['browser_download_url'] as String?) ?? '';
        if (dl.isEmpty) {
          continue;
        }
        final Uri uri = Uri.parse(dl);
        if (name.toLowerCase().endsWith('.exe')) {
          installerUrl = uri;
          installerName = name;
        } else if (name.toUpperCase() == 'SHA256SUMS.TXT') {
          checksumsUrl = uri;
        }
      }
    }

    return ReleaseInfo(
      version: version,
      tagName: tagName.trim(),
      releaseNotes: ((decoded['body'] as String?) ?? '').trim(),
      htmlUrl: Uri.parse(htmlUrlStr),
      installerUrl: installerUrl,
      installerFileName: installerName,
      checksumsUrl: checksumsUrl,
    );
  }

  /// Parses a `SHA256SUMS.txt` file and returns the expected lowercase hex
  /// digest matching [targetFileName], or `null` if not listed.
  static String? extractExpectedSha256(
    String checksumsContent,
    String targetFileName,
  ) {
    final String target = targetFileName.trim().toLowerCase();
    for (final String rawLine in checksumsContent.split('\n')) {
      final String line = rawLine.trim();
      if (line.isEmpty) {
        continue;
      }
      final RegExpMatch? match = RegExp(
        r'^([0-9a-fA-F]{64})\s+\*?(.+)$',
      ).firstMatch(line);
      if (match != null && match.group(2)!.trim().toLowerCase() == target) {
        return match.group(1)!.toLowerCase();
      }
    }
    return null;
  }

  /// Downloads [release]'s installer into [destinationDir], verifies SHA-256
  /// against `SHA256SUMS.txt` (when available), and returns the verified [File].
  Future<File> downloadAndVerifyInstaller({
    required ReleaseInfo release,
    required Directory destinationDir,
    void Function(int received, int total)? onProgress,
  }) async {
    final Uri? installerUrl = release.installerUrl;
    final String? rawName = release.installerFileName;
    if (installerUrl == null || rawName == null) {
      throw StateError('Release ${release.tagName} has no Windows installer.');
    }
    _assertAllowedHttpsUri(installerUrl);

    String? expectedSha;
    if (release.checksumsUrl != null) {
      _assertAllowedHttpsUri(release.checksumsUrl!);
      final String sumsBody = await _textFetcher(release.checksumsUrl!);
      expectedSha = extractExpectedSha256(sumsBody, rawName);
    }

    final List<int> bytes = await _binaryDownloader(
      installerUrl,
      onProgress: onProgress,
    );

    if (expectedSha != null) {
      final Hash actualHash = await _sha256.hash(bytes);
      final String actualHex = _bytesToHex(actualHash.bytes);
      if (!CryptoService.constantTimeEquals(actualHex, expectedSha)) {
        throw const UpdateSecurityException(
          'Installer SHA-256 checksum mismatch. Download aborted.',
        );
      }
    }

    await destinationDir.create(recursive: true);
    final String safeStem = Validators.sanitizeInvoiceFilename(
      rawName.toLowerCase().endsWith('.exe')
          ? rawName.substring(0, rawName.length - 4)
          : rawName,
    );
    final File outFile = File(p.join(destinationDir.path, '$safeStem.exe'));
    await outFile.writeAsBytes(bytes, flush: true);
    return outFile;
  }

  /// Launches the verified installer executable so Windows completes the upgrade.
  Future<void> launchInstaller(File installerFile) {
    if (!installerFile.existsSync()) {
      throw ArgumentError('Installer file does not exist.');
    }
    return _installerLauncher(installerFile);
  }

  static void _assertAllowedHttpsUri(Uri uri) {
    if (uri.scheme != 'https' || !_allowedDownloadHosts.contains(uri.host)) {
      throw UpdateSecurityException('Blocked untrusted update URL: $uri');
    }
  }

  static Future<String> _defaultFetchText(Uri uri) async {
    _assertAllowedHttpsUri(uri);
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final HttpClientRequest req = await client.getUrl(uri);
      req.headers.set(
        HttpHeaders.userAgentHeader,
        'VyaparVault/${AppBrand.version}',
      );
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final HttpClientResponse res = await req.close();
      if (res.statusCode != HttpStatus.ok) {
        await res.drain<void>();
        throw HttpException('GitHub update check failed (HTTP ${res.statusCode}).');
      }
      return await utf8.decodeStream(res);
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<int>> _defaultDownloadBinary(
    Uri uri, {
    void Function(int received, int total)? onProgress,
  }) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      Uri current = uri;
      for (int hop = 0; hop <= 6; hop++) {
        _assertAllowedHttpsUri(current);
        final HttpClientRequest req = await client.getUrl(current);
        req.followRedirects = false;
        req.headers.set(
          HttpHeaders.userAgentHeader,
          'VyaparVault/${AppBrand.version}',
        );
        final HttpClientResponse res = await req.close();
        if (res.statusCode >= 300 && res.statusCode < 400) {
          final String? location = res.headers.value(
            HttpHeaders.locationHeader,
          );
          await res.drain<void>();
          if (location == null || location.isEmpty) {
            throw HttpException('Redirect missing Location header.');
          }
          current = current.resolve(location);
          continue;
        }
        if (res.statusCode != HttpStatus.ok) {
          await res.drain<void>();
          throw HttpException('Download failed (HTTP ${res.statusCode}).');
        }
        final int total = res.contentLength;
        int received = 0;
        final List<int> buffer = <int>[];
        await for (final List<int> chunk in res) {
          buffer.addAll(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
        }
        return buffer;
      }
      throw const HttpException('Too many redirects while downloading update.');
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _defaultLaunchInstaller(File installerFile) async {
    if (Platform.isWindows) {
      // Launch via Windows shell (`start`) so UAC elevation succeeds cleanly
      // and Inno Setup can close/restart the app without mutex conflicts.
      await Process.start(
        'cmd.exe',
        <String>['/c', 'start', '', installerFile.path],
        mode: ProcessStartMode.detached,
      );
      return;
    }
    await Process.start(
      installerFile.path,
      const <String>[],
      mode: ProcessStartMode.detached,
    );
  }

  static String _bytesToHex(List<int> bytes) {
    final StringBuffer out = StringBuffer();
    for (final int b in bytes) {
      out.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return out.toString();
  }
}
