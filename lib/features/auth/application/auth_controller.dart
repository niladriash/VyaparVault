import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/auth_config_store.dart';
import '../../../core/security/auth_method.dart';
import '../../../core/security/auth_service.dart';
import '../../../core/security/crypto_service.dart';
import '../../../core/security/session_guard.dart';

/// High-level authentication gate states.
enum AuthStatus { loading, setupRequired, locked, unlocked }

/// Immutable authentication UI state exposed by [AuthController].
final class AuthUiState {
  /// Creates an [AuthUiState].
  const AuthUiState({
    required this.status,
    this.isBusy = false,
    this.errorMessage,
    this.lockedUntilUtcMs,
    this.idleTimeoutMins = 15,
  });

  final AuthStatus status;
  final bool isBusy;
  final String? errorMessage;
  final int? lockedUntilUtcMs;
  final int idleTimeoutMins;

  AuthUiState copyWith({
    AuthStatus? status,
    bool? isBusy,
    String? errorMessage,
    bool clearError = false,
    int? lockedUntilUtcMs,
    bool clearLockout = false,
    int? idleTimeoutMins,
  }) => AuthUiState(
    status: status ?? this.status,
    isBusy: isBusy ?? this.isBusy,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    lockedUntilUtcMs: clearLockout
        ? null
        : (lockedUntilUtcMs ?? this.lockedUntilUtcMs),
    idleTimeoutMins: idleTimeoutMins ?? this.idleTimeoutMins,
  );
}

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
    );
  }

  /// Completes first-run setup and unlocks the active session.
  Future<void> setupPassword(String password, String confirmPassword) async {
    if (password != confirmPassword) {
      state = state.copyWith(errorMessage: 'Passwords do not match.');
      return;
    }
    final String? policyError = AuthService.validatePasswordPolicy(password);
    if (policyError != null) {
      state = state.copyWith(errorMessage: policyError);
      return;
    }

    state = state.copyWith(isBusy: true, clearError: true);
    try {
      final AuthUnlocked unlocked = await ref
          .read(authServiceProvider)
          .setupPassword(password, idleTimeoutMins: state.idleTimeoutMins);
      _activateUnlockedSession(unlocked);
    } catch (_) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Could not complete password setup.',
      );
    }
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
