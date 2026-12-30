import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/presentation/google_account_dialog.dart';
import 'credits_card.dart';
import 'software_update_card.dart';
import 'theme_mode_toggle.dart';

/// Security and appearance settings screen (Password change, Idle Timeout, Theme).
class SecuritySettingsScreen extends ConsumerStatefulWidget {
  /// Creates a [SecuritySettingsScreen].
  const SecuritySettingsScreen({super.key});

  @override
  ConsumerState<SecuritySettingsScreen> createState() =>
      _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState
    extends ConsumerState<SecuritySettingsScreen> {
  static const List<int> _timeoutOptions = <int>[5, 15, 30, 60];

  final TextEditingController _currentCtrl = TextEditingController();
  final TextEditingController _newCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  String? _statusMessage;
  bool _isError = false;
  bool _saving = false;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _changePassword() async {
    setState(() {
      _saving = true;
      _statusMessage = null;
      _isError = false;
    });
    final String? error = await ref
        .read(authControllerProvider.notifier)
        .changePassword(
          currentPassword: _currentCtrl.text,
          newPassword: _newCtrl.text,
          confirmPassword: _confirmCtrl.text,
        );
    if (!mounted) {
      return;
    }
    setState(() {
      _saving = false;
      _isError = error != null;
      _statusMessage = error ?? 'Password updated successfully.';
      if (error == null) {
        _currentCtrl.clear();
        _newCtrl.clear();
        _confirmCtrl.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AuthUiState authState = ref.watch(authControllerProvider);
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Security & Appearance')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Appearance', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  const ThemeModeToggle(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Idle Auto-Lock', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    initialValue: _timeoutOptions.contains(
                      authState.idleTimeoutMins,
                    )
                        ? authState.idleTimeoutMins
                        : 15,
                    decoration: const InputDecoration(
                      labelText: 'Auto-lock after inactivity',
                    ),
                    items: _timeoutOptions
                        .map(
                          (int mins) => DropdownMenuItem<int>(
                            value: mins,
                            child: Text('$mins minutes'),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: (int? value) {
                      if (value != null) {
                        ref
                            .read(authControllerProvider.notifier)
                            .updateIdleTimeout(value);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {
                      ref.read(authControllerProvider.notifier).lock();
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.lock_outline),
                    label: const Text('Lock Now'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text('Change Password', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _currentCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Current password',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _newCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'New password (min 10 characters)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _confirmCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Confirm new password',
                    ),
                  ),
                  if (_statusMessage != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(
                      _statusMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: _isError ? colors.error : colors.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _saving ? null : _changePassword,
                    child: const Text('Update Password'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const GoogleAccountCard(),
          const SizedBox(height: 16),
          const SoftwareUpdateCard(),
          const SizedBox(height: 16),
          const CreditsCard(),
        ],
      ),
    );
  }
}
