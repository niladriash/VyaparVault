import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/auth_config_store.dart';
import '../../../core/security/auth_method.dart';
import '../../../core/security/auth_service.dart';
import '../../../core/security/crypto_service.dart';
import '../../../core/security/session_guard.dart';
import '../../../services/google/google_oauth_service.dart';
import '../../../services/sync/google_drive_sync_provider.dart';

/// High-level authentication gate states.
enum AuthStatus {
  /// Checking persisted authentication configuration on startup.
  loading,

  /// First-run master password setup is required before unlocking.
  setupRequired,

  /// Vault is configured and locked pending authentication.
  locked,

  /// Vault is unlocked with an active in-memory DEK.
  unlocked,
}

/// Immutable authentication UI state exposed by [AuthController].
final class AuthUiState {
  /// Creates an [AuthUiState].
  const AuthUiState({
    required this.status,
    this.isBusy = false,
    this.errorMessage,
    this.lockedUntilUtcMs,
    this.idleTimeoutMins = 15,
    this.googleEmail,
    this.isGuestMode = true,
    this.hasRecoveryEnvelope = false,
    this.pendingRecoveryKey,
    this.pendingQuickTour = false,
  });

  /// Current authentication gate state.
  final AuthStatus status;

  /// Whether an async auth or recovery operation is in progress.
  final bool isBusy;

  /// User-facing validation or authentication error message, if any.
  final String? errorMessage;

  /// Epoch millisecond timestamp until which login is locked out, if any.
  final int? lockedUntilUtcMs;

  /// Idle auto-lock timeout in minutes.
  final int idleTimeoutMins;

  /// Linked Google account email address, or `null` in Guest mode.
  final String? googleEmail;

  /// Whether the vault operates in offline Guest mode without Google link.
  final bool isGuestMode;

  /// Whether an encrypted Google Recovery Key envelope is enrolled.
  final bool hasRecoveryEnvelope;

  /// One-time in-memory Recovery Key shown immediately after Google Sign-Up.
  ///
  /// Never persisted to disk or logged.
  final String? pendingRecoveryKey;

  /// Whether the first-run Quick Tour should display automatically once.
  final bool pendingQuickTour;

  /// Whether a Google account email is currently linked.
  bool get hasGoogleAccount => googleEmail != null && googleEmail!.isNotEmpty;

  /// Returns a copy with the specified fields updated or explicitly cleared.
  AuthUiState copyWith({
    AuthStatus? status,
    bool? isBusy,
    String? errorMessage,
    bool clearError = false,
    int? lockedUntilUtcMs,
    bool clearLockout = false,
    int? idleTimeoutMins,
    String? googleEmail,
    bool clearGoogleEmail = false,
    bool? isGuestMode,
    bool? hasRecoveryEnvelope,
    String? pendingRecoveryKey,
    bool clearPendingRecoveryKey = false,
    bool? pendingQuickTour,
  }) => AuthUiState(
    status: status ?? this.status,
    isBusy: isBusy ?? this.isBusy,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    lockedUntilUtcMs: clearLockout
        ? null
        : (lockedUntilUtcMs ?? this.lockedUntilUtcMs),
    idleTimeoutMins: idleTimeoutMins ?? this.idleTimeoutMins,
    googleEmail: clearGoogleEmail ? null : (googleEmail ?? this.googleEmail),
    isGuestMode: isGuestMode ?? this.isGuestMode,
    hasRecoveryEnvelope: hasRecoveryEnvelope ?? this.hasRecoveryEnvelope,
    pendingRecoveryKey: clearPendingRecoveryKey
        ? null
        : (pendingRecoveryKey ?? this.pendingRecoveryKey),
    pendingQuickTour: pendingQuickTour ?? this.pendingQuickTour,
  );
}

/// Provides the active [GoogleOAuthClient] (overridable in tests / Android).
final Provider<GoogleOAuthClient> googleOAuthProvider =
    Provider<GoogleOAuthClient>((Ref ref) => WindowsGoogleOAuthService());

/// Provides the active [AuthConfigStore] (overridable in tests).
final Provider<AuthConfigStore> authConfigStoreProvider =
    Provider<AuthConfigStore>((Ref ref) => SecureStorageAuthConfigStore());

/// Provides the active [CryptoService] (overridable in tests).
final Provider<CryptoService> cryptoServiceProvider = Provider<CryptoService>(
  (Ref ref) => CryptoService(),
);

/// Provides the active [AuthService] (Mode A password auth).
final Provider<AuthService> authServiceProvider = Provider<AuthService>(
  (Ref ref) => AuthService(
    store: ref.watch(authConfigStoreProvider),
    crypto: ref.watch(cryptoServiceProvider),
  ),
);

/// Provides the active [SessionGuard] managing idle lock and DEK wiping.
final Provider<SessionGuard> sessionGuardProvider = Provider<SessionGuard>((
  Ref ref,
) {
  final SessionGuard guard = SessionGuard();
  ref.onDispose(guard.dispose);
  return guard;
});

/// Riverpod controller orchestrating first-run setup, password login,
/// password rotation, idle timeout updates, and manual/auto session lock.
final class AuthController extends Notifier<AuthUiState> {
  @override
  AuthUiState build() {
    Future<void>.microtask(initialize);
    return const AuthUiState(status: AuthStatus.loading);
  }

  /// Checks whether password setup has already been completed.
  Future<void> initialize() async {
    final AuthService auth = ref.read(authServiceProvider);
    final AuthConfigData? config = await auth.readConfig();
    if (config == null) {
      state = const AuthUiState(status: AuthStatus.setupRequired);
      return;
    }
    ref
        .read(sessionGuardProvider)
        .updateIdleTimeout(Duration(minutes: config.idleTimeoutMins));
    state = AuthUiState(
      status: AuthStatus.locked,
      idleTimeoutMins: config.idleTimeoutMins,
      lockedUntilUtcMs: config.lockedUntilUtc,
      googleEmail: config.googleEmail,
      isGuestMode: config.isGuestMode,
      hasRecoveryEnvelope: config.hasRecoveryEnvelope,
    );
  }

  /// Completes first-run setup and unlocks the active session.
  ///
  /// When [linkGoogle] is `true`, authenticates with Google and wraps the new
  /// Master DEK under a one-time zero-knowledge Recovery Key uploaded to Google
  /// Drive `appDataFolder`. Returns the Recovery Key (or `null` for Guest).
  Future<String?> setupPassword(
    String password,
    String confirmPassword, {
    bool linkGoogle = false,
  }) async {
    if (password != confirmPassword) {
      state = state.copyWith(errorMessage: 'Passwords do not match.');
      return null;
    }
    final String? policyError = AuthService.validatePasswordPolicy(password);
    if (policyError != null) {
      state = state.copyWith(errorMessage: policyError);
      return null;
    }

    state = state.copyWith(isBusy: true, clearError: true);
    try {
      GoogleAccountSession? googleSession;
      if (linkGoogle) {
        googleSession = await ref.read(googleOAuthProvider).signIn();
      }
      final AuthService auth = ref.read(authServiceProvider);
      final AuthUnlocked unlocked = await auth.setupPassword(
        password,
        idleTimeoutMins: state.idleTimeoutMins,
      );

      String? recoveryKey;
      if (googleSession != null) {
        final RecoveryEnvelopeResult enrolled = await auth.enrollGoogleRecovery(
          googleSub: googleSession.sub,
          googleEmail: googleSession.email,
          masterDek: unlocked.masterDek,
        );
        recoveryKey = enrolled.recoveryKey;
        try {
          await _uploadRecoveryEnvelope(enrolled.encryptedEnvelopeJson);
        } catch (_) {
          // Non-fatal during setup: local recovery envelope is already saved;
          // next Google Drive sync can re-upload it.
        }
        state = state.copyWith(
          googleEmail: googleSession.email,
          isGuestMode: false,
          hasRecoveryEnvelope: true,
          pendingRecoveryKey: recoveryKey,
        );
      }

      state = state.copyWith(pendingQuickTour: true);
      _activateUnlockedSession(unlocked);
      return recoveryKey;
    } on GoogleAuthException catch (e) {
      state = state.copyWith(isBusy: false, errorMessage: e.message);
      return null;
    } catch (_) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Could not complete password setup.',
      );
      return null;
    }
  }

  /// Links (or rotates Recovery Key for) a Google account on an unlocked vault.
  /// Returns the new one-time Recovery Key to show the user.
  Future<String> linkOrRotateGoogleRecovery() async {
    final Uint8List? dek = ref.read(sessionGuardProvider).activeDek;
    if (dek == null) {
      throw StateError('Unlock workspace before linking Google.');
    }
    final GoogleOAuthClient oauth = ref.read(googleOAuthProvider);
    final GoogleAccountSession session = await oauth.signIn(
      loginHint: state.googleEmail,
    );
    final RecoveryEnvelopeResult enrolled = await ref
        .read(authServiceProvider)
        .enrollGoogleRecovery(
          googleSub: session.sub,
          googleEmail: session.email,
          masterDek: dek,
        );
    try {
      await _uploadRecoveryEnvelope(enrolled.encryptedEnvelopeJson);
    } catch (_) {
      // Local recovery envelope is saved; user can retry upload via Sync.
    }
    state = state.copyWith(
      googleEmail: session.email,
      isGuestMode: false,
      hasRecoveryEnvelope: true,
    );
    return enrolled.recoveryKey;
  }

  /// Clears the one-time in-memory Recovery Key once acknowledged by the user.
  void clearPendingRecoveryKey() {
    state = state.copyWith(clearPendingRecoveryKey: true);
  }

  /// Marks the first-run Quick Tour as shown for this session.
  void clearPendingQuickTour() {
    state = state.copyWith(pendingQuickTour: false);
  }

  /// Unlinks Google and switches the vault back to Offline Guest Mode.
  Future<void> unlinkGoogleAccount() async {
    await ref.read(googleOAuthProvider).signOut();
    await ref.read(authServiceProvider).unlinkGoogleAccount();
    state = state.copyWith(
      clearGoogleEmail: true,
      isGuestMode: true,
      hasRecoveryEnvelope: false,
    );
  }

  /// Signs in with Google on the lock screen to verify identity (returns
  /// session email if matched, or throws [GoogleAuthException]).
  Future<GoogleAccountSession> verifyGoogleIdentityForUnlock() async {
    final GoogleOAuthClient oauth = ref.read(googleOAuthProvider);
    return oauth.signIn(loginHint: state.googleEmail);
  }

  /// Resets a forgotten password using a verified Google session AND the
  /// user's zero-knowledge Recovery Key.
  Future<String?> resetPasswordWithGoogle({
    required GoogleAccountSession verifiedSession,
    required String recoveryKey,
    required String newPassword,
    required String confirmPassword,
  }) async {
    if (newPassword != confirmPassword) {
      return 'New passwords do not match.';
    }
    state = state.copyWith(isBusy: true, clearError: true);
    try {
      String? remoteEnvelopeJson;
      try {
        final GoogleDriveSyncProvider drive = GoogleDriveSyncProvider(
          accessTokenProvider: () =>
              ref.read(googleOAuthProvider).getValidAccessToken(),
        );
        final Uint8List? remoteBytes = await drive.downloadAppDataFile(
          GoogleDriveSyncProvider.recoveryEnvelopeFileName,
        );
        if (remoteBytes != null && remoteBytes.isNotEmpty) {
          remoteEnvelopeJson = utf8.decode(remoteBytes);
        }
      } catch (_) {
        // Fallback to local encrypted recovery envelope if offline.
      }

      final AuthOutcome outcome = await ref
          .read(authServiceProvider)
          .resetPasswordWithGoogleRecovery(
            verifiedGoogleSub: verifiedSession.sub,
            recoveryKey: recoveryKey,
            newPassword: newPassword,
            remoteEnvelopeJson: remoteEnvelopeJson,
          );
      switch (outcome) {
        case AuthUnlocked():
          _activateUnlockedSession(outcome);
          return null;
        case AuthFailed():
          state = state.copyWith(isBusy: false, errorMessage: outcome.message);
          return outcome.message;
      }
    } catch (e) {
      final String msg = 'Password reset failed: $e';
      state = state.copyWith(isBusy: false, errorMessage: msg);
      return msg;
    }
  }

  Future<void> _uploadRecoveryEnvelope(String envelopeJson) async {
    final GoogleDriveSyncProvider drive = GoogleDriveSyncProvider(
      accessTokenProvider: () =>
          ref.read(googleOAuthProvider).getValidAccessToken(),
    );
    await drive.uploadAppDataFile(
      fileName: GoogleDriveSyncProvider.recoveryEnvelopeFileName,
      bytes: Uint8List.fromList(utf8.encode(envelopeJson)),
      mimeType: 'application/json',
    );
  }

  /// Attempts Mode A password login.
  Future<void> login(String password) async {
    state = state.copyWith(isBusy: true, clearError: true);
    final AuthOutcome outcome = await ref
        .read(authServiceProvider)
        .loginWithPassword(password);
    switch (outcome) {
      case AuthUnlocked():
        _activateUnlockedSession(outcome);
      case AuthFailed():
        state = state.copyWith(
          status: AuthStatus.locked,
          isBusy: false,
          errorMessage: outcome.message,
          lockedUntilUtcMs: outcome.lockedUntilUtcMs,
          clearLockout: outcome.lockedUntilUtcMs == null,
        );
    }
  }

  /// Changes the login password, re-wrapping the existing Master DEK.
  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    if (newPassword != confirmPassword) {
      return 'New passwords do not match.';
    }
    final String? policyError = AuthService.validatePasswordPolicy(newPassword);
    if (policyError != null) {
      return policyError;
    }
    final bool ok = await ref
        .read(authServiceProvider)
        .changePassword(
          currentPassword: currentPassword,
          newPassword: newPassword,
        );
    return ok ? null : 'Current password is incorrect.';
  }

  /// Updates the persisted idle auto-lock timeout in minutes.
  Future<void> updateIdleTimeout(int mins) async {
    await ref.read(authServiceProvider).setIdleTimeoutMins(mins);
    ref.read(sessionGuardProvider).updateIdleTimeout(Duration(minutes: mins));
    state = state.copyWith(idleTimeoutMins: mins);
  }

  /// Notifies [SessionGuard] of user activity.
  void recordActivity() {
    ref.read(sessionGuardProvider).recordActivity();
  }

  /// Immediately wipes the in-memory DEK buffer and locks the session.
  void lock() {
    ref.read(sessionGuardProvider).lock(notify: false);
    state = state.copyWith(
      status: AuthStatus.locked,
      isBusy: false,
      clearError: true,
    );
  }

  void _activateUnlockedSession(AuthUnlocked unlocked) {
    final SessionGuard guard = ref.read(sessionGuardProvider);
    guard.unlock(unlocked.masterDek);
    CryptoService.zeroBytes(unlocked.masterDek);
    state = state.copyWith(
      status: AuthStatus.unlocked,
      isBusy: false,
      clearError: true,
      clearLockout: true,
    );
  }
}

/// Application-wide authentication state provider.
final NotifierProvider<AuthController, AuthUiState> authControllerProvider =
    NotifierProvider<AuthController, AuthUiState>(AuthController.new);
