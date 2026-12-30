import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/security/auth_config_store.dart';
import 'package:gst_billing_suite/core/security/auth_method.dart';
import 'package:gst_billing_suite/core/security/auth_service.dart';
import 'package:gst_billing_suite/core/security/crypto_service.dart';
import 'package:gst_billing_suite/services/google/google_oauth_service.dart';
import 'package:gst_billing_suite/services/sync/cloud_sync_provider.dart';
import 'package:gst_billing_suite/services/sync/google_drive_sync_provider.dart';

void main() {
  test('PkcePair generates valid S256 challenge matching verifier', () async {
    final PkcePair pair = await PkcePair.generate();
    expect(pair.verifier.length, greaterThanOrEqualTo(43));
    expect(pair.state.length, greaterThanOrEqualTo(24));

    final Hash digest = await Sha256().hash(utf8.encode(pair.verifier));
    final String expected = base64UrlEncode(digest.bytes).replaceAll('=', '');
    expect(pair.challenge, expected);
  });

  test(
    'GoogleDriveSyncProvider stores/pulls encrypted deltas, blobs, and recovery file in appDataFolder',
    () async {
      final Map<String, ({String name, Uint8List bytes})> fakeDrive =
          <String, ({String name, Uint8List bytes})>{};
      int idCounter = 0;

      Future<DriveHttpResponse> fakeSender({
        required String method,
        required Uri uri,
        required Map<String, String> headers,
        Uint8List? body,
      }) async {
        expect(headers['authorization'], 'Bearer test-token');

        if (method == 'GET' && uri.path == '/drive/v3/files') {
          expect(uri.queryParameters['spaces'], 'appDataFolder');
          final String q = uri.queryParameters['q'] ?? '';
          final List<Map<String, String>> files = fakeDrive.entries
              .where((MapEntry<String, ({String name, Uint8List bytes})> e) {
                if (q.contains("name = '")) {
                  final String exact = q
                      .split("name = '")[1]
                      .split("'")[0]
                      .replaceAll(r"\'", "'");
                  return e.value.name == exact;
                }
                if (q.contains("name contains '")) {
                  final String sub = q
                      .split("name contains '")[1]
                      .split("'")[0]
                      .replaceAll(r"\'", "'");
                  return e.value.name.contains(sub);
                }
                return true;
              })
              .map(
                (MapEntry<String, ({String name, Uint8List bytes})> e) =>
                    <String, String>{'id': e.key, 'name': e.value.name},
              )
              .toList();
          return DriveHttpResponse(
            statusCode: 200,
            bodyBytes: Uint8List.fromList(
              utf8.encode(jsonEncode(<String, Object?>{'files': files})),
            ),
          );
        }

        if (method == 'GET' && uri.queryParameters['alt'] == 'media') {
          final String id = uri.pathSegments.last;
          final ({String name, Uint8List bytes})? entry = fakeDrive[id];
          if (entry == null) {
            return DriveHttpResponse(statusCode: 404, bodyBytes: Uint8List(0));
          }
          return DriveHttpResponse(statusCode: 200, bodyBytes: entry.bytes);
        }

        if (method == 'POST' && uri.queryParameters['uploadType'] == 'multipart') {
          final String raw = latin1.decode(body!);
          final List<String> parts = raw.split('--vyaparvault_boundary_7f3a');
          final String metaJson = parts[1].split('\r\n\r\n')[1].trim();
          final Map<String, Object?> meta =
              jsonDecode(metaJson) as Map<String, Object?>;
          expect(meta['parents'], <String>['appDataFolder']);
          final String filePart = parts[2];
          final int headerEnd = filePart.indexOf('\r\n\r\n') + 4;
          final int bodyEnd = filePart.lastIndexOf('\r\n');
          final Uint8List content = Uint8List.fromList(
            latin1.encode(filePart.substring(headerEnd, bodyEnd)),
          );
          final String id = 'f_${++idCounter}';
          fakeDrive[id] = (name: meta['name'] as String, bytes: content);
          return DriveHttpResponse(
            statusCode: 200,
            bodyBytes: Uint8List.fromList(
              utf8.encode(jsonEncode(<String, Object?>{'id': id})),
            ),
          );
        }

        if (method == 'PATCH' && uri.queryParameters['uploadType'] == 'media') {
          final String id = uri.pathSegments.last;
          final ({String name, Uint8List bytes}) prev = fakeDrive[id]!;
          fakeDrive[id] = (name: prev.name, bytes: body!);
          return DriveHttpResponse(
            statusCode: 200,
            bodyBytes: Uint8List.fromList(utf8.encode('{"id":"$id"}')),
          );
        }

        throw StateError('Unexpected request: $method $uri');
      }

      final GoogleDriveSyncProvider drive = GoogleDriveSyncProvider(
        accessTokenProvider: () async => 'test-token',
        httpSender: fakeSender,
      );

      final Uint8List cipher = Uint8List.fromList(<int>[1, 2, 3, 4, 5]);
      final Uint8List nonce = Uint8List.fromList(List<int>.filled(12, 7));
      final Uint8List mac = Uint8List.fromList(List<int>.filled(16, 9));
      await drive.pushDelta(<EncryptedSyncEnvelope>[
        EncryptedSyncEnvelope(
          id: 'env-1',
          cursor: 0,
          ciphertext: cipher,
          nonce: nonce,
          mac: mac,
        ),
      ]);
      final List<EncryptedSyncEnvelope> pulled = await drive.pullDelta(
        sinceCursor: 0,
      );
      expect(pulled, hasLength(1));
      expect(pulled.first.id, 'env-1');
      expect(pulled.first.cursor, 1);
      expect(pulled.first.ciphertext, cipher);
      expect(await drive.pullDelta(sinceCursor: 1), isEmpty);

      final Uint8List blobCipher = Uint8List.fromList(<int>[99, 88, 77]);
      await drive.uploadEncryptedBlob('pdf/inv_1.pdf', blobCipher);
      expect(await drive.downloadEncryptedBlob('pdf/inv_1.pdf'), blobCipher);

      await drive.uploadAppDataFile(
        fileName: GoogleDriveSyncProvider.recoveryEnvelopeFileName,
        bytes: Uint8List.fromList(utf8.encode('{"v":1}')),
      );
      await drive.uploadAppDataFile(
        fileName: GoogleDriveSyncProvider.recoveryEnvelopeFileName,
        bytes: Uint8List.fromList(utf8.encode('{"v":2}')),
      );
      expect(
        utf8.decode(
          (await drive.downloadAppDataFile(
            GoogleDriveSyncProvider.recoveryEnvelopeFileName,
          ))!,
        ),
        '{"v":2}',
      );
    },
  );

  test(
    'Zero-knowledge Google enrollment & Recovery-Key password reset preserves DEK and rejects wrong account/key',
    () async {
      final InMemoryAuthConfigStore store = InMemoryAuthConfigStore();
      final CryptoService crypto = CryptoService(pbkdf2Iterations: 1000);
      final AuthService auth = AuthService(store: store, crypto: crypto);

      final AuthUnlocked initial = await auth.setupPassword('InitialPass#123');
      final Uint8List originalDek = Uint8List.fromList(initial.masterDek);

      final RecoveryEnvelopeResult enrolled = await auth.enrollGoogleRecovery(
        googleSub: 'google-sub-owner',
        googleEmail: 'owner@example.com',
        masterDek: originalDek,
      );

      final AuthConfigData saved = (await store.read())!;
      expect(saved.hasGoogleAccount, isTrue);
      expect(saved.isGuestMode, isFalse);
      // Plaintext recovery key must NEVER appear in persisted config or cloud envelope.
      expect(
        jsonEncode(saved.toJson()),
        isNot(contains(enrolled.recoveryKey)),
      );
      expect(
        enrolled.encryptedEnvelopeJson,
        isNot(contains(enrolled.recoveryKey)),
      );

      // Wrong Google account cannot reset.
      final AuthOutcome wrongSub = await auth.resetPasswordWithGoogleRecovery(
        verifiedGoogleSub: 'google-sub-attacker',
        recoveryKey: enrolled.recoveryKey,
        newPassword: 'NewStrongPass#456',
      );
      expect(wrongSub, isA<AuthFailed>());

      // Correct Google account WITHOUT valid Recovery Key cannot reset.
      final AuthOutcome wrongKey = await auth.resetPasswordWithGoogleRecovery(
        verifiedGoogleSub: 'google-sub-owner',
        recoveryKey: 'AAAA-BBBB-CCCC-DDDD-EEEE-FFFF',
        newPassword: 'NewStrongPass#456',
      );
      expect(wrongKey, isA<AuthFailed>());

      // Remote envelope belonging to another account is rejected.
      final AuthOutcome mismatchRemote = await auth
          .resetPasswordWithGoogleRecovery(
            verifiedGoogleSub: 'google-sub-owner',
            recoveryKey: enrolled.recoveryKey,
            newPassword: 'NewStrongPass#456',
            remoteEnvelopeJson: jsonEncode(<String, Object?>{
              'google_sub': 'other-sub',
            }),
          );
      expect(mismatchRemote, isA<AuthFailed>());

      // Valid Google identity + valid Recovery Key (lowercase, no dashes) succeeds & preserves DEK.
      final AuthOutcome reset = await auth.resetPasswordWithGoogleRecovery(
        verifiedGoogleSub: 'google-sub-owner',
        recoveryKey: enrolled.recoveryKey.toLowerCase().replaceAll('-', ' '),
        newPassword: 'NewStrongPass#456',
        remoteEnvelopeJson: enrolled.encryptedEnvelopeJson,
      );
      expect(reset, isA<AuthUnlocked>());
      expect((reset as AuthUnlocked).masterDek, originalDek);

      // Old password fails; new password unlocks exact same DEK.
      expect(await auth.loginWithPassword('InitialPass#123'), isA<AuthFailed>());
      final AuthOutcome unlockedNew = await auth.loginWithPassword(
        'NewStrongPass#456',
      );
      expect(unlockedNew, isA<AuthUnlocked>());
      expect((unlockedNew as AuthUnlocked).masterDek, originalDek);

      // Unlinking reverts to Offline Guest Mode while keeping password login intact.
      await auth.unlinkGoogleAccount();
      final AuthConfigData afterUnlink = (await store.read())!;
      expect(afterUnlink.hasGoogleAccount, isFalse);
      expect(afterUnlink.isGuestMode, isTrue);
      expect(
        await auth.loginWithPassword('NewStrongPass#456'),
        isA<AuthUnlocked>(),
      );
    },
  );
}
