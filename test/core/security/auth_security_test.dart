import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/security/auth_config_store.dart';
import 'package:gst_billing_suite/core/security/auth_method.dart';
import 'package:gst_billing_suite/core/security/auth_service.dart';
import 'package:gst_billing_suite/core/security/crypto_service.dart';
import 'package:gst_billing_suite/core/security/session_guard.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';

void main() {
  group('CryptoService', () {
    test('defaults to 600,000 PBKDF2 iterations and wraps/unwraps DEK', () async {
      final CryptoService prodCrypto = CryptoService();
      expect(prodCrypto.pbkdf2Iterations, 600000);
      expect(() => CryptoService(pbkdf2Iterations: 0), throwsArgumentError);

      final CryptoService crypto = CryptoService(pbkdf2Iterations: 1000);
      final Uint8List dek = crypto.generateMasterDek();
      final Uint8List salt = crypto.generateSalt();
      expect(dek.length, 32);
      expect(salt.length, 32);

      final Uint8List kek = await crypto.deriveKek(
        password: 'StrongPassword#2026',
        salt: salt,
      );
      final Uint8List wrongKek = await crypto.deriveKek(
        password: 'WrongPassword#2026',
        salt: salt,
      );
      final String hash = await crypto.computeVerifierHash(kek);
      expect(hash.length, 64);

      final String envelope = await crypto.wrapDek(dek: dek, kek: kek);
      final Uint8List unwrapped = await crypto.unwrapDek(
        envelopeJson: envelope,
        kek: kek,
      );
      expect(unwrapped, equals(dek));

      // Wrong key fails AES-256-GCM authentication.
      await expectLater(
        crypto.unwrapDek(envelopeJson: envelope, kek: wrongKek),
        throwsA(anything),
      );

      // Invalid key lengths & malformed envelopes rejected.
      await expectLater(
        crypto.wrapDek(dek: Uint8List(16), kek: kek),
        throwsArgumentError,
      );
      await expectLater(
        crypto.wrapDek(dek: dek, kek: Uint8List(16)),
        throwsArgumentError,
      );
      await expectLater(
        crypto.unwrapDek(envelopeJson: envelope, kek: Uint8List(16)),
        throwsArgumentError,
      );
      await expectLater(
        crypto.unwrapDek(envelopeJson: '[]', kek: kek),
        throwsFormatException,
      );
      await expectLater(
        crypto.unwrapDek(envelopeJson: '{"v":2}', kek: kek),
        throwsFormatException,
      );

      expect(CryptoService.constantTimeEquals('abc', 'abc'), isTrue);
      expect(CryptoService.constantTimeEquals('abc', 'abd'), isFalse);
      expect(CryptoService.constantTimeEquals('abc', 'ab'), isFalse);

      CryptoService.zeroBytes(unwrapped);
      expect(unwrapped.every((int b) => b == 0), isTrue);
    });
  });

  group('AuthService (Mode A Password Login)', () {
    late DateTime fakeNow;
    late InMemoryAuthConfigStore store;
    late List<String> auditEvents;
    late AuthService auth;

    setUp(() {
      fakeNow = DateTime.utc(2026, 12, 24, 10, 0, 0);
      store = InMemoryAuthConfigStore();
      auditEvents = <String>[];
      auth = AuthService(
        store: store,
        crypto: CryptoService(pbkdf2Iterations: 1000),
        clock: () => fakeNow,
        onAuditEvent: (
          String eventType,
          String authMode,
          Map<String, Object?> meta,
        ) async {
          expect(authMode, 'PASSWORD');
          auditEvents.add('$eventType:$meta');
        },
      );
    });

    test('enforces password policy, setup, login, and password change', () async {
      expect(auth.modeId, 'PASSWORD');
      expect(auth.displayName, 'Password');
      expect(await auth.isConfigured(), isFalse);
      expect(await auth.unlock('anything123'), isA<AuthFailed>());

      await expectLater(
        auth.setupPassword('short'),
        throwsArgumentError,
      );

      final AuthUnlocked setup = await auth.setupPassword('ValidPass#123');
      final Uint8List originalDek = Uint8List.fromList(setup.masterDek);
      expect(await auth.isConfigured(), isTrue);

      await expectLater(
        auth.setupPassword('AnotherPass#123'),
        throwsStateError,
      );

      final AuthOutcome ok = await auth.unlock('ValidPass#123');
      expect(ok, isA<AuthUnlocked>());
      expect((ok as AuthUnlocked).masterDek, equals(originalDek));

      // Change password rejects wrong current or weak new password.
      await expectLater(
        auth.changePassword(currentPassword: 'ValidPass#123', newPassword: '123'),
        throwsArgumentError,
      );
      expect(
        await auth.changePassword(
          currentPassword: 'WrongPassword#',
          newPassword: 'NewValidPass#456',
        ),
        isFalse,
      );

      expect(
        await auth.changePassword(
          currentPassword: 'ValidPass#123',
          newPassword: 'NewValidPass#456',
        ),
        isTrue,
      );
      expect(await auth.loginWithPassword('ValidPass#123'), isA<AuthFailed>());
      final AuthUnlocked afterChange =
          (await auth.loginWithPassword('NewValidPass#456')) as AuthUnlocked;
      expect(afterChange.masterDek, equals(originalDek));

      // Audit logs never contain raw passwords.
      for (final String entry in auditEvents) {
        expect(entry, isNot(contains('ValidPass#123')));
        expect(entry, isNot(contains('NewValidPass#456')));
      }

      // Idle timeout update & bounds check.
      await auth.setIdleTimeoutMins(30);
      expect((await auth.readConfig())?.idleTimeoutMins, 30);
      await expectLater(auth.setIdleTimeoutMins(0), throwsArgumentError);
      await expectLater(auth.setIdleTimeoutMins(121), throwsArgumentError);
    });

    test('enforces exponential lockout: 5 failures -> 30s, 10 failures -> 5m', () async {
      await auth.setupPassword('CorrectPass#99');

      for (int i = 1; i <= 4; i++) {
        final AuthFailed fail =
            (await auth.loginWithPassword('WrongPass#$i')) as AuthFailed;
        expect(fail.failedAttempts, i);
        expect(fail.lockedUntilUtcMs, isNull);
      }

      // 5th failure locks for 30 seconds.
      final AuthFailed lock30 =
          (await auth.loginWithPassword('WrongPass#5')) as AuthFailed;
      expect(lock30.failedAttempts, 5);
      expect(lock30.lockedUntilUtcMs, isNotNull);

      // Even correct password is blocked while locked.
      final AuthFailed blocked =
          (await auth.loginWithPassword('CorrectPass#99')) as AuthFailed;
      expect(blocked.message, contains('Try again'));

      // Failures 6..9 each re-trigger a 30s lockout until success resets count.
      fakeNow = fakeNow.add(const Duration(seconds: 31));
      for (int i = 6; i <= 9; i++) {
        final AuthFailed fail =
            (await auth.loginWithPassword('WrongPass#$i')) as AuthFailed;
        expect(fail.failedAttempts, i);
        expect(fail.lockedUntilUtcMs, isNotNull);
        fakeNow = fakeNow.add(const Duration(seconds: 31));
      }

      // 10th failure locks for 5 minutes (300s).
      final AuthFailed lock300 =
          (await auth.loginWithPassword('WrongPass#10')) as AuthFailed;
      expect(lock300.failedAttempts, 10);
      expect(lock300.message, contains('300s'));

      // Advance 5m1s; correct password unlocks and resets counter.
      fakeNow = fakeNow.add(const Duration(minutes: 5, seconds: 1));
      final AuthUnlocked recovered =
          (await auth.loginWithPassword('CorrectPass#99')) as AuthUnlocked;
      expect(recovered.authMode, 'PASSWORD');
      expect((await auth.readConfig())?.failedAttempts, 0);
    });

    test('DbAuthConfigMirror persists config inside SQLite auth_config', () async {
      await auth.setupPassword('MirrorPass#123');
      final AuthConfigData config = (await auth.readConfig())!;
      final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.ensureInitialized();
      await DbAuthConfigMirror.sync(db, config);
      final row = await db
          .customSelect('SELECT id, pwd_hash, idle_timeout_mins FROM auth_config')
          .getSingle();
      expect(row.read<int>('id'), 1);
      expect(row.read<String>('pwd_hash'), config.pwdHash);
      expect(row.read<int>('idle_timeout_mins'), 15);
      await db.close();
    });
  });

  group('SessionGuard', () {
    test('auto-locks after idle timeout and zeroes DEK buffer in memory', () async {
      bool lockedCallbackFired = false;
      final SessionGuard guard = SessionGuard(
        idleTimeout: const Duration(milliseconds: 60),
        onLocked: () => lockedCallbackFired = true,
      );
      addTearDown(guard.dispose);

      final Uint8List sourceDek = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      guard.unlock(sourceDek);
      final Uint8List liveRef = guard.activeDek!;
      expect(guard.isUnlocked, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 30));
      guard.recordActivity();
      expect(guard.isUnlocked, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(guard.isUnlocked, isFalse);
      expect(guard.activeDek, isNull);
      expect(lockedCallbackFired, isTrue);
      // Buffer referenced prior to lock must be completely zeroed.
      expect(liveRef.every((int b) => b == 0), isTrue);

      expect(
        () => guard.updateIdleTimeout(Duration.zero),
        throwsArgumentError,
      );
    });
  });

  group('AuthConfigData & SecureStorageAuthConfigStore', () {
    test('round-trips AuthConfigData via JSON and preserves DSC fields', () {
      const AuthConfigData original = AuthConfigData(
        pwdHash: 'hash123',
        pwdSaltB64: 'salt123',
        pwdWrappedDek: 'env123',
        kdfIterations: 600000,
        dscEnrolled: true,
        dscThumbprint: 'AABB',
        dscCn: 'SIGNER CN',
        dscSpkiB64: 'SPKI',
        dscNotAfter: 1800000000000,
        dscWrappedDekRef: 'ref1',
        failedAttempts: 2,
        lockedUntilUtc: 1700000000000,
        idleTimeoutMins: 30,
        linuxPkcs11LibPath: '/usr/lib/pkcs11.so',
      );
      final AuthConfigData roundTripped = AuthConfigData.fromJson(
        original.toJson(),
      );
      expect(roundTripped.pwdHash, original.pwdHash);
      expect(roundTripped.pwdSaltB64, original.pwdSaltB64);
      expect(roundTripped.pwdWrappedDek, original.pwdWrappedDek);
      expect(roundTripped.kdfIterations, 600000);
      expect(roundTripped.dscEnrolled, isTrue);
      expect(roundTripped.dscThumbprint, 'AABB');
      expect(roundTripped.dscCn, 'SIGNER CN');
      expect(roundTripped.dscSpkiB64, 'SPKI');
      expect(roundTripped.dscNotAfter, 1800000000000);
      expect(roundTripped.dscWrappedDekRef, 'ref1');
      expect(roundTripped.failedAttempts, 2);
      expect(roundTripped.lockedUntilUtc, 1700000000000);
      expect(roundTripped.idleTimeoutMins, 30);
      expect(roundTripped.linuxPkcs11LibPath, '/usr/lib/pkcs11.so');

      final AuthConfigData cleared = original.copyWith(
        failedAttempts: 0,
        clearLockout: true,
      );
      expect(cleared.lockedUntilUtc, isNull);
      expect(cleared.failedAttempts, 0);
    });

    test('SecureStorageAuthConfigStore reads, writes, and handles empty/bad JSON', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const MethodChannel channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final Map<String, String> backing = <String, String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            final Map<Object?, Object?> args =
                call.arguments as Map<Object?, Object?>;
            final String key = args['key'] as String;
            if (call.method == 'read') {
              return backing[key];
            }
            if (call.method == 'write') {
              backing[key] = args['value'] as String;
              return null;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final SecureStorageAuthConfigStore store = SecureStorageAuthConfigStore();
      expect(await store.read(), isNull);

      backing['gst_billing_auth_config_v1'] = '[]';
      expect(await store.read(), isNull);

      const AuthConfigData sample = AuthConfigData(
        pwdHash: 'h',
        pwdSaltB64: 's',
        pwdWrappedDek: 'w',
      );
      await store.write(sample);
      final AuthConfigData? loaded = await store.read();
      expect(loaded?.pwdHash, 'h');
      expect(loaded?.idleTimeoutMins, 15);
    });
  });
}
