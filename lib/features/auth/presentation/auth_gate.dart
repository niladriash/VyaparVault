import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/auth_controller.dart';
import 'first_run_setup_screen.dart';
import 'login_screen.dart';

/// Routes between first-run setup, password login, and the unlocked workspace
/// while forwarding user activity to [SessionGuard].
class AuthGate extends ConsumerWidget {
  /// Creates an [AuthGate] wrapping [child].
  const AuthGate({required this.child, super.key});

  /// Protected workspace widget rendered only when authenticated.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthUiState state = ref.watch(authControllerProvider);

    return switch (state.status) {
      AuthStatus.loading => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      AuthStatus.setupRequired => const FirstRunSetupScreen(),
      AuthStatus.locked => const LoginScreen(),
      AuthStatus.unlocked => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) =>
            ref.read(authControllerProvider.notifier).recordActivity(),
        child: child,
      ),
    };
  }
}
