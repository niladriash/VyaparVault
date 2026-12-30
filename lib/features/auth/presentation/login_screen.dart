import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_brand.dart';
import '../../../services/google/google_oauth_service.dart';
import '../../settings/presentation/theme_mode_toggle.dart';
import '../application/auth_controller.dart';
import 'google_account_dialog.dart';

/// Mode A password unlock screen.
class LoginScreen extends ConsumerStatefulWidget {
  /// Creates a [LoginScreen].
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final TextEditingController _passwordCtrl = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    await ref.read(authControllerProvider.notifier).login(_passwordCtrl.text);
  }

  Future<void> _forgotPasswordWithGoogle() async {
    final bool configured = await ensureGoogleClientConfigured(context, ref);
    if (!configured || !mounted) {
      return;
    }
    try {
      final GoogleAccountSession session = await ref
          .read(authControllerProvider.notifier)
          .verifyGoogleIdentityForUnlock();
      if (!mounted) {
        return;
      }
      await showGooglePasswordResetDialog(
        context,
        ref,
        verifiedSession: session,
      );
    } on GoogleAuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthUiState state = ref.watch(authControllerProvider);
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppBrand.name),
        actions: const <Widget>[ThemeModeMenuButton()],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Image.asset(
                      'assets/icon/app_icon.png',
                      width: 56,
                      height: 56,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Unlock Workspace',
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    state.hasGoogleAccount
                        ? 'Linked Google: ${state.googleEmail}\nEnter your Master Password to unlock.'
                        : 'Offline Guest Mode — enter your password to decrypt your local billing data.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _passwordCtrl,
                    autofocus: true,
                    obscureText: _obscure,
                    enabled: !state.isBusy,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: 'Password',
                      suffixIcon: ExcludeFocus(
                        child: IconButton(
                          tooltip: _obscure ? 'Show password' : 'Hide password',
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                    ),
                  ),
                  if (state.errorMessage != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(
                      state.errorMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: state.isBusy ? null : _submit,
                    child: state.isBusy
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Unlock'),
                  ),
                  if (state.hasGoogleAccount) ...<Widget>[
                    const SizedBox(height: 10),
                    TextButton.icon(
                      onPressed: state.isBusy
                          ? null
                          : _forgotPasswordWithGoogle,
                      icon: const Icon(Icons.lock_reset_outlined, size: 18),
                      label: const Text('Forgot password? Reset with Google'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
