import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists whether generated Invoice PDFs apply exact integer-paise
/// Round-Off to the nearest ₹1 (`ROUND_HALF_UP`). Defaults to `false`.
final class InvoiceRoundOffNotifier extends Notifier<bool> {
  static const String _storageKey = 'vyaparvault_invoice_round_off_enabled';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  bool build() {
    Future<void>.microtask(_hydrate);
    return false;
  }

  Future<void> _hydrate() async {
    try {
      final String? raw = await _storage.read(key: _storageKey);
      if (raw == 'true' && !state) {
        state = true;
      } else if (raw == 'false' && state) {
        state = false;
      }
    } catch (_) {
      // Ignore storage unavailability in headless tests.
    }
  }

  /// Updates and persists the Round-Off preference.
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

/// Application-wide toggle controlling optional Round-Off to nearest ₹1 on
/// Invoice PDFs.
final NotifierProvider<InvoiceRoundOffNotifier, bool>
invoiceRoundOffProvider = NotifierProvider<InvoiceRoundOffNotifier, bool>(
  InvoiceRoundOffNotifier.new,
);
