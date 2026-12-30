import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_brand.dart';
import '../../../core/security/auth_service.dart';
import '../../settings/presentation/theme_mode_toggle.dart';
import '../application/auth_controller.dart';
import 'google_account_dialog.dart';

/// First-run setup screen supporting either **Google Sign-Up** (with
/// zero-knowledge encrypted Drive sync & Recovery-Key reset) or **Guest /
/// Offline Mode** (local password only, no Google account needed).
class FirstRunSetupScreen extends ConsumerStatefulWidget {
  /// Creates a [FirstRunSetupScreen].
  const FirstRunSetupScreen({super.key});

  @override
  ConsumerState<FirstRunSetupScreen> createState() =>
      _FirstRunSetupScreenState();
}

class _FirstRunSetupScreenState extends ConsumerState<FirstRunSetupScreen> {
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  bool _obscure = true;
  bool _useGoogle = false;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_useGoogle) {
      final bool configured = await ensureGoogleClientConfigured(context, ref);
      if (!configured || !mounted) {
        return;
      }
    }
    await ref
        .read(authControllerProvider.notifier)
        .setupPassword(
          _passwordCtrl.text,
          _confirmCtrl.text,
          linkGoogle: _useGoogle,
        );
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
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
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
                      'Welcome to ${AppBrand.name}',
                      style: theme.textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _useGoogle
                          ? 'Sign up with Google for encrypted Drive sync & '
                                'Recovery-Key reset. Google cannot read your data.'
                          : 'Use offline as a Guest — all invoices stay encrypted '
                                'on this PC. You can link Google anytime later.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    SegmentedButton<bool>(
                      segments: const <ButtonSegment<bool>>[
                        ButtonSegment<bool>(
                          value: false,
                          icon: Icon(Icons.laptop_outlined, size: 18),
                          label: Text('Guest (Offline)'),
                        ),
                        ButtonSegment<bool>(
                          value: true,
                          icon: Icon(Icons.cloud_outlined, size: 18),
                          label: Text('Google (Encrypted)'),
                        ),
                      ],
                      selected: <bool>{_useGoogle},
                      onSelectionChanged: state.isBusy
                          ? null
                          : (Set<bool> s) => setState(() => _useGoogle = s.first),
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      controller: _passwordCtrl,
                      autofocus: true,
                      obscureText: _obscure,
                      enabled: !state.isBusy,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText:
                            'Master Password (min ${AuthService.minPasswordLength} chars)',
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
                    const SizedBox(height: 12),
                    TextField(
                      controller: _confirmCtrl,
                      obscureText: _obscure,
                      enabled: !state.isBusy,
                      onSubmitted: (_) => _submit(),
                      decoration: const InputDecoration(
                        labelText: 'Confirm password',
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
                    FilledButton.icon(
                      onPressed: state.isBusy ? null : _submit,
                      icon: state.isBusy
                          ? const SizedBox(
                              height: 16,
                              width: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              _useGoogle
                                  ? Icons.login_outlined
                                  : Icons.lock_open_outlined,
                              size: 18,
                            ),
                      label: Text(
                        _useGoogle
                            ? 'Sign Up with Google & Create Vault'
                            : 'Continue as Guest (Offline)',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
