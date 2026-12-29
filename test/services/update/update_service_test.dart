import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/services/update/update_service.dart';

Future<String> _sha256Hex(List<int> bytes) async {
  final Hash hash = await Sha256().hash(bytes);
  return hash.bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
}

void main() {
  group('UpdateService', () {
    test('compares semantic versions accurately', () {
      expect(UpdateService.compareVersions('v1.0.2', '1.0.1'), greaterThan(0));
      expect(UpdateService.compareVersions('1.1.0', '1.0.9'), greaterThan(0));
      expect(UpdateService.compareVersions('2.0.0', '1.9.9'), greaterThan(0));
      expect(UpdateService.compareVersions('v1.0.1', '1.0.1'), 0);
      expect(UpdateService.compareVersions('1.0.0', '1.0.1'), lessThan(0));
      expect(UpdateService.compareVersions('1.0.1+2', '1.0.1'), 0);
    });

    test('parses latest GitHub release JSON and extracts installer/checksums', () {
      final String payload = jsonEncode(<String, Object?>{
        'tag_name': 'v1.2.0',
        'html_url': 'https://github.com/niladriash/VyaparVault/releases/tag/v1.2.0',
        'body': 'Added OTA updates.',
        'assets': <Map<String, Object?>>[
          <String, Object?>{
            'name': 'VyaparVault-Setup-1.2.0.exe',
            'browser_download_url':
                'https://github.com/niladriash/VyaparVault/releases/download/v1.2.0/VyaparVault-Setup-1.2.0.exe',
          },
          <String, Object?>{
            'name': 'SHA256SUMS.txt',
            'browser_download_url':
                'https://github.com/niladriash/VyaparVault/releases/download/v1.2.0/SHA256SUMS.txt',
          },
        ],
      });

      final ReleaseInfo? info = UpdateService.parseLatestReleaseJson(payload);
      expect(info, isNotNull);
      expect(info!.version, '1.2.0');
      expect(info.tagName, 'v1.2.0');
      expect(info.installerFileName, 'VyaparVault-Setup-1.2.0.exe');
      expect(info.checksumsUrl, isNotNull);
      expect(info.releaseNotes, 'Added OTA updates.');
    });

    test('checkForUpdate returns null when up to date and ReleaseInfo when newer', () async {
      String mockJson = jsonEncode(<String, Object?>{
        'tag_name': 'v1.0.1',
        'html_url': 'https://github.com/niladriash/VyaparVault/releases/tag/v1.0.1',
        'body': 'Current',
      });
      final UpdateService service = UpdateService(
        currentVersion: '1.0.1',
        textFetcher: (_) async => mockJson,
      );
      expect(await service.checkForUpdate(), isNull);

      mockJson = jsonEncode(<String, Object?>{
        'tag_name': 'v1.0.2',
        'html_url': 'https://github.com/niladriash/VyaparVault/releases/tag/v1.0.2',
        'body': 'Bug fixes',
      });
      final ReleaseInfo? update = await service.checkForUpdate();
      expect(update, isNotNull);
      expect(update!.tagName, 'v1.0.2');
    });

    test('extractExpectedSha256 matches target asset case-insensitively', () {
      const String sums =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef  other.exe\n'
          'ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789 *VyaparVault-Setup-1.2.0.exe\n';
      expect(
        UpdateService.extractExpectedSha256(sums, 'vyaparvault-setup-1.2.0.exe'),
        'abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789',
      );
      expect(UpdateService.extractExpectedSha256(sums, 'missing.exe'), isNull);
    });

    test('downloads, verifies SHA-256, writes file, and launches installer', () async {
      final Directory tmp = await Directory.systemTemp.createTemp('vv_upd_test_');
      addTearDown(() async {
        if (tmp.existsSync()) {
          await tmp.delete(recursive: true);
        }
      });

      final List<int> fakeExe = utf8.encode('MZ-FAKE-INSTALLER-PAYLOAD');
      final String validSha = await _sha256Hex(fakeExe);
      File? launchedFile;

      final ReleaseInfo release = ReleaseInfo(
        version: '1.2.0',
        tagName: 'v1.2.0',
        releaseNotes: 'Notes',
        htmlUrl: Uri.https('github.com', '/niladriash/VyaparVault/releases/tag/v1.2.0'),
        installerUrl: Uri.https(
          'github.com',
          '/niladriash/VyaparVault/releases/download/v1.2.0/VyaparVault-Setup-1.2.0.exe',
        ),
        installerFileName: 'VyaparVault-Setup-1.2.0.exe',
        checksumsUrl: Uri.https(
          'github.com',
          '/niladriash/VyaparVault/releases/download/v1.2.0/SHA256SUMS.txt',
        ),
      );

      int lastReceived = 0;
      final UpdateService service = UpdateService(
        textFetcher: (_) async => '$validSha  VyaparVault-Setup-1.2.0.exe\n',
        binaryDownloader: (Uri uri, {void Function(int received, int total)? onProgress}) async {
          onProgress?.call(fakeExe.length, fakeExe.length);
          return fakeExe;
        },
        installerLauncher: (File f) async {
          launchedFile = f;
        },
      );

      final File downloaded = await service.downloadAndVerifyInstaller(
        release: release,
        destinationDir: tmp,
        onProgress: (int received, int total) => lastReceived = received,
      );
      expect(downloaded.existsSync(), isTrue);
      expect(await downloaded.readAsBytes(), fakeExe);
      expect(lastReceived, fakeExe.length);

      await service.launchInstaller(downloaded);
      expect(launchedFile?.path, downloaded.path);
    });

    test('aborts with UpdateSecurityException on SHA-256 mismatch', () async {
      final Directory tmp = await Directory.systemTemp.createTemp('vv_upd_bad_');
      addTearDown(() async {
        if (tmp.existsSync()) {
          await tmp.delete(recursive: true);
        }
      });

      final ReleaseInfo release = ReleaseInfo(
        version: '1.2.0',
        tagName: 'v1.2.0',
        releaseNotes: 'Notes',
        htmlUrl: Uri.https('github.com', '/niladriash/VyaparVault/releases/tag/v1.2.0'),
        installerUrl: Uri.https(
          'github.com',
          '/niladriash/VyaparVault/releases/download/v1.2.0/VyaparVault-Setup-1.2.0.exe',
        ),
        installerFileName: 'VyaparVault-Setup-1.2.0.exe',
        checksumsUrl: Uri.https(
          'github.com',
          '/niladriash/VyaparVault/releases/download/v1.2.0/SHA256SUMS.txt',
        ),
      );

      final UpdateService service = UpdateService(
        textFetcher: (_) async => '${'f' * 64}  VyaparVault-Setup-1.2.0.exe\n',
        binaryDownloader: (Uri uri, {void Function(int received, int total)? onProgress}) async =>
            utf8.encode('TAMPERED'),
      );

      await expectLater(
        () => service.downloadAndVerifyInstaller(
          release: release,
          destinationDir: tmp,
        ),
        throwsA(isA<UpdateSecurityException>()),
      );
      expect(tmp.listSync(), isEmpty);
    });

    test('blocks non-HTTPS and untrusted download hosts', () async {
      final Directory tmp = await Directory.systemTemp.createTemp('vv_upd_host_');
      addTearDown(() async {
        if (tmp.existsSync()) {
          await tmp.delete(recursive: true);
        }
      });

      final UpdateService service = UpdateService();
      final ReleaseInfo untrustedHttp = ReleaseInfo(
        version: '1.2.0',
        tagName: 'v1.2.0',
        releaseNotes: '',
        htmlUrl: Uri.https('github.com', '/niladriash/VyaparVault'),
        installerUrl: Uri.http('github.com', '/evil.exe'),
        installerFileName: 'evil.exe',
      );
      final ReleaseInfo untrustedHost = ReleaseInfo(
        version: '1.2.0',
        tagName: 'v1.2.0',
        releaseNotes: '',
        htmlUrl: Uri.https('github.com', '/niladriash/VyaparVault'),
        installerUrl: Uri.https('evil.example.com', '/evil.exe'),
        installerFileName: 'evil.exe',
      );

      await expectLater(
        () => service.downloadAndVerifyInstaller(
          release: untrustedHttp,
          destinationDir: tmp,
        ),
        throwsA(isA<UpdateSecurityException>()),
      );
      await expectLater(
        () => service.downloadAndVerifyInstaller(
          release: untrustedHost,
          destinationDir: tmp,
        ),
        throwsA(isA<UpdateSecurityException>()),
      );
    });
  });
}
