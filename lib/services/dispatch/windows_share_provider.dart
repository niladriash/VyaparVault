import 'dart:io';

import '../../core/utils/validators.dart';
import '../dsc/windows_dsc_provider.dart';
import 'share_provider.dart';

/// Callback launching an external HTTPS URI (injectable for tests).
typedef UriLauncher = Future<bool> Function(Uri uri);

/// Windows implementation of [ShareProvider] using `CF_HDROP` clipboard file
/// drop via `WindowsDscProvider` and `https://wa.me/91<phone>?text=...`.
final class WindowsShareProvider implements ShareProvider {
  /// Creates a [WindowsShareProvider].
  WindowsShareProvider({
    WindowsDscProvider? dscBridge,
    UriLauncher? uriLauncher,
  }) : _dscBridge = dscBridge ?? WindowsDscProvider(),
       _uriLauncher = uriLauncher ?? _defaultLaunch;

  final WindowsDscProvider _dscBridge;
  final UriLauncher _uriLauncher;

  @override
  Future<ShareResult> copyFileToClipboard(String filePath) async {
    final bool ok = await _dscBridge.copyFileToClipboard(filePath);
    return ShareResult(
      succeeded: ok,
      message: ok
          ? 'PDF copied — press Ctrl+V in WhatsApp'
          : 'Could not copy PDF to clipboard.',
    );
  }

  @override
  Future<ShareResult> shareFile({
    required String filePath,
    String? recipientPhone,
    String? text,
  }) async {
    final ShareResult copied = await copyFileToClipboard(filePath);
    if (!copied.succeeded) {
      return copied;
    }

    if (recipientPhone == null || recipientPhone.trim().isEmpty) {
      return copied;
    }

    final String? normalized = Validators.normalizeIndianPhone(recipientPhone);
    if (normalized == null) {
      return const ShareResult(
        succeeded: false,
        message: 'Invalid Indian mobile number for WhatsApp.',
      );
    }

    final Uri waUri = Uri.https('wa.me', '/91$normalized', <String, String>{
      if (text != null && text.trim().isNotEmpty) 'text': text.trim(),
    });
    final bool launched = await _uriLauncher(waUri);
    return ShareResult(
      succeeded: launched,
      message: launched
          ? 'PDF copied — press Ctrl+V in WhatsApp'
          : 'PDF copied, but WhatsApp could not be launched.',
    );
  }

  static Future<bool> _defaultLaunch(Uri uri) async {
    // Allow strictly https://wa.me/ URIs only.
    if (uri.scheme != 'https' || uri.host != 'wa.me') {
      return false;
    }
    final ProcessResult res = await Process.run('rundll32', <String>[
      'url.dll,FileProtocolHandler',
      uri.toString(),
    ]);
    return res.exitCode == 0;
  }
}
