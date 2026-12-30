import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../services/google/google_oauth_service.dart';
import '../application/auth_controller.dart';

/// Prompts the user to configure their free Google Cloud Desktop OAuth Client ID
/// when not compiled via `--dart-define=GOOGLE_OAUTH_CLIENT_ID=...`.
///
/// Returns `true` when saved.
Future<bool> showGoogleClientConfigDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final GoogleOAuthClient oauth = ref.read(googleOAuthProvider);
  final TextEditingController clientIdCtrl = TextEditingController(
    text: await oauth.getClientId(),
  );
  final TextEditingController secretCtrl = TextEditingController();
  if (!context.mounted) {
    clientIdCtrl.dispose();
    secretCtrl.dispose();
    return false;
  }

  final bool? saved = await showDialog<bool>(
    context: context,
    builder: (BuildContext ctx) => AlertDialog(
      title: const Text('Configure Google OAuth (Free)'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Create a free Desktop App OAuth Client ID in Google Cloud Console '
              'with Google Drive API enabled (₹0 cost, no credit card needed). '
              'Credentials are stored only in Windows Credential Manager.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: clientIdCtrl,
              autofocus: true,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'OAuth Client ID *',
                hintText: 'xxxx.apps.googleusercontent.com',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: secretCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Desktop Client Secret (optional)',
                helperText: 'Leave blank if using PKCE-only public client.',
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            final String id = clientIdCtrl.text.trim();
            if (id.isEmpty) {
              return;
            }
            await oauth.saveClientConfig(
              clientId: id,
              clientSecret: secretCtrl.text,
            );
            if (ctx.mounted) {
              Navigator.of(ctx).pop(true);
            }
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
  clientIdCtrl.dispose();
  secretCtrl.dispose();
  return saved == true;
}

/// Ensures Google OAuth Client ID is present before starting sign-in.
Future<bool> ensureGoogleClientConfigured(
  BuildContext context,
  WidgetRef ref,
) async {
  if (await ref.read(googleOAuthProvider).hasClientConfig()) {
    return true;
  }
  if (!context.mounted) {
    return false;
  }
  return showGoogleClientConfigDialog(context, ref);
}

/// Displays the one-time zero-knowledge Recovery Key after linking Google.
Future<void> showRecoveryKeyOnceDialog(
  BuildContext context, {
  required String recoveryKey,
  required String googleEmail,
}) async {
  bool acknowledged = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext ctx) => StatefulBuilder(
      builder: (BuildContext ctx, StateSetter setLocal) => AlertDialog(
        title: const Row(
          children: <Widget>[
            Icon(Icons.key_outlined),
            SizedBox(width: 8),
            Text('Save Your Recovery Key'),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Linked to $googleEmail. All data synced to Google Drive is '
                'encrypted with your vault key — Google CANNOT view it.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Text(
                'If you ever forget your Master Password, use "Reset with Google" '
                'together with this one-time Recovery Key. Neither VyaparVault nor '
                'Google stores this key.',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainerLow,
                  border: Border.all(
                    color: Theme.of(ctx).colorScheme.outlineVariant,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: SelectableText(
                        recoveryKey,
                        style: const TextStyle(
                          fontFamily: 'Consolas',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy Recovery Key',
                      icon: const Icon(Icons.copy_outlined),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: recoveryKey));
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(content: Text('Recovery Key copied.')),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: acknowledged,
                onChanged: (bool? v) =>
                    setLocal(() => acknowledged = v ?? false),
                title: const Text('I have saved this Recovery Key safely.'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
        ),
        actions: <Widget>[
          FilledButton(
            onPressed: acknowledged ? () => Navigator.of(ctx).pop() : null,
            child: const Text('Done'),
          ),
        ],
      ),
    ),
  );
}

/// Modal dialog for resetting a forgotten password after Google verification.
Future<void> showGooglePasswordResetDialog(
  BuildContext context,
  WidgetRef ref, {
  required GoogleAccountSession verifiedSession,
}) async {
  final TextEditingController keyCtrl = TextEditingController();
  final TextEditingController newPwdCtrl = TextEditingController();
  final TextEditingController confirmCtrl = TextEditingController();
  String? error;
  bool busy = false;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext ctx) => StatefulBuilder(
      builder: (BuildContext ctx, StateSetter setLocal) => AlertDialog(
        title: const Text('Reset Master Password'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Verified Google account: ${verifiedSession.email}\n'
                'Enter your Recovery Key to unlock and set a new password.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: keyCtrl,
                autofocus: true,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Recovery Key *',
                  hintText: 'XXXX-XXXX-XXXX-XXXX-XXXX-XXXX',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newPwdCtrl,
                obscureText: true,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'New Master Password *',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirmCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm New Password *',
                ),
              ),
              if (error != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: busy ? null : () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setLocal(() {
                      busy = true;
                      error = null;
                    });
                    final String? err = await ref
                        .read(authControllerProvider.notifier)
                        .resetPasswordWithGoogle(
                          verifiedSession: verifiedSession,
                          recoveryKey: keyCtrl.text,
                          newPassword: newPwdCtrl.text,
                          confirmPassword: confirmCtrl.text,
                        );
                    if (!ctx.mounted) {
                      return;
                    }
                    if (err == null) {
                      Navigator.of(ctx).pop();
                    } else {
                      setLocal(() {
                        busy = false;
                        error = err;
                      });
                    }
                  },
            child: Text(busy ? 'Resetting...' : 'Reset & Unlock'),
          ),
        ],
      ),
    ),
  );

  keyCtrl.dispose();
  newPwdCtrl.dispose();
  confirmCtrl.dispose();
}

/// Settings card allowing Guest users to link Google anytime or linked users
/// to rotate their Recovery Key / return to offline Guest mode.
class GoogleAccountCard extends ConsumerStatefulWidget {
  const GoogleAccountCard({super.key});

  @override
  ConsumerState<GoogleAccountCard> createState() => _GoogleAccountCardState();
}

class _GoogleAccountCardState extends ConsumerState<GoogleAccountCard> {
  bool _busy = false;
  String? _status;
  bool _isError = false;

  Future<void> _linkOrRotate() async {
    final bool configured = await ensureGoogleClientConfigured(context, ref);
    if (!configured || !mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _status = null;
      _isError = false;
    });
    try {
      final String key = await ref
          .read(authControllerProvider.notifier)
          .linkOrRotateGoogleRecovery();
      final String email =
          ref.read(authControllerProvider).googleEmail ?? 'Google';
      if (!mounted) {
        return;
      }
      await showRecoveryKeyOnceDialog(
        context,
        recoveryKey: key,
        googleEmail: email,
      );
      setState(() => _status = 'Linked to $email with encrypted recovery.');
    } catch (e) {
      setState(() {
        _isError = true;
        _status = '$e';
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _unlink() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Switch to Offline Guest Mode?'),
        content: const Text(
          'Your local encrypted data remains safe and unlocks with your Master '
          'Password. Google Drive sync and Google password reset will be disabled '
          'until you link again.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Disconnect Google'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    await ref.read(authControllerProvider.notifier).unlinkGoogleAccount();
    if (mounted) {
      setState(() {
        _isError = false;
        _status = 'Switched to Offline Guest Mode.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthUiState auth = ref.watch(authControllerProvider);
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.cloud_done_outlined, color: colors.primary),
                const SizedBox(width: 8),
                Text(
                  'Google Account & Encrypted Recovery',
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              auth.hasGoogleAccount
                  ? 'Linked to ${auth.googleEmail}. Backups and deltas stored in '
                        'Google Drive appDataFolder are always encrypted locally '
                        '(AES-256-GCM) so Google cannot view your data.'
                  : 'Running in Offline Guest Mode. Optionally link a Google '
                        'account (free) for encrypted cross-device sync and '
                        'Recovery-Key password reset.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (_status != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _status!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _isError ? colors.error : colors.primary,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: _busy ? null : _linkOrRotate,
                  icon: Icon(
                    auth.hasGoogleAccount
                        ? Icons.key_outlined
                        : Icons.login_outlined,
                    size: 18,
                  ),
                  label: Text(
                    auth.hasGoogleAccount
                        ? 'Rotate Recovery Key'
                        : 'Link Google Account',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => showGoogleClientConfigDialog(context, ref),
                  icon: const Icon(Icons.tune_outlined, size: 18),
                  label: const Text('OAuth Client ID'),
                ),
                if (auth.hasGoogleAccount)
                  TextButton(
                    onPressed: _busy ? null : _unlink,
                    child: const Text('Switch to Guest (Offline)'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
