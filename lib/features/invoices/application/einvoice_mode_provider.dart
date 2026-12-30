import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists whether optional **e-Invoice (>₹5 Cr turnover)** UI controls are
/// shown across Invoices, Builder, and Backup/Export screens.
///
/// Defaults to `false` so `< ₹5 Cr` businesses get a calm, uncluttered UI.
/// e-Way Bill JSON export stays available regardless (applies over ₹50,000).
final class EinvoiceModeNotifier extends Notifier<bool> {
  static const String _storageKey = 'vyaparvault_einvoice_mode_enabled';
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

  /// Enables or disables optional e-Invoice (>₹5 Cr) controls and persists it.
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

/// Application-wide toggle for optional e-Invoice (`>₹5 Cr` turnover) UI.
final NotifierProvider<EinvoiceModeNotifier, bool> einvoiceModeProvider =
    NotifierProvider<EinvoiceModeNotifier, bool>(EinvoiceModeNotifier.new);
