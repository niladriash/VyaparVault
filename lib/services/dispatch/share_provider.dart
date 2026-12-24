/// Outcome of a file-sharing or clipboard-staging operation.
final class ShareResult {
  /// Creates a [ShareResult].
  const ShareResult({required this.succeeded, this.message});

  /// Whether the share/copy operation completed successfully.
  final bool succeeded;

  /// Optional non-sensitive user-facing status message.
  final String? message;
}

/// Platform-agnostic contract for sharing generated PDFs (e.g., WhatsApp).
///
/// Windows `CF_HDROP` clipboard + `wa.me` and mobile/Linux adapters implement
/// this interface in later phases.
abstract interface class ShareProvider {
  /// Copies [filePath] into the OS clipboard as a file drop payload.
  Future<ShareResult> copyFileToClipboard(String filePath);

  /// Shares [filePath] directly via the platform share sheet or messaging app.
  Future<ShareResult> shareFile({
    required String filePath,
    String? recipientPhone,
    String? text,
  });
}
