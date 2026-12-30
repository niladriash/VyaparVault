import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists the user's preference for including the diagonal Company Name
/// watermark on generated Invoice PDFs (defaults to `true`).
final class InvoiceWatermarkNotifier extends Notifier<bool> {
  static const String _storageKey = 'vyaparvault_invoice_watermark_enabled';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  bool build() {
    Future<void>.microtask(_hydrate);
    return true;
  }

  Future<void> _hydrate() async {
    try {
      final String? raw = await _storage.read(key: _storageKey);
      if (raw == 'false' && state) {
        state = false;
      } else if (raw == 'true' && !state) {
        state = true;
      }
    } catch (_) {
      // Ignore storage unavailability in headless tests.
    }
  }

  /// Updates the invoice watermark preference and persists it locally.
  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    try {
      await _storage.write(
        key: _storageKey,
        value: enabled ? 'true' : 'false',
      );
    } catch (_) {
      // Ignore storage unavailability in headless tests.
    }
  }
}

/// Application-wide toggle controlling the repeating Company Name watermark
/// on Invoice PDFs (preview, unsigned download, email, WhatsApp, and signing).
final NotifierProvider<InvoiceWatermarkNotifier, bool>
invoiceWatermarkProvider = NotifierProvider<InvoiceWatermarkNotifier, bool>(
  InvoiceWatermarkNotifier.new,
);
