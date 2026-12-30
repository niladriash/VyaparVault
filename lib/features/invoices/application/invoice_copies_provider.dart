import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Controls whether invoice PDFs render a single Original copy or all three
/// statutory GST copies (`ORIGINAL`, `DUPLICATE`, `TRIPLICATE`).
enum InvoiceCopyMode {
  /// Single page: `ORIGINAL FOR RECIPIENT`.
  single,

  /// Three pages: `ORIGINAL FOR RECIPIENT`, `DUPLICATE FOR TRANSPORTER`,
  /// and `TRIPLICATE FOR SUPPLIER`.
  triplicate;

  /// Copy header labels emitted for this mode.
  List<String> get labels => switch (this) {
    InvoiceCopyMode.single => const <String>['ORIGINAL FOR RECIPIENT'],
    InvoiceCopyMode.triplicate => const <String>[
      'ORIGINAL FOR RECIPIENT',
      'DUPLICATE FOR TRANSPORTER',
      'TRIPLICATE FOR SUPPLIER',
    ],
  };
}

/// Persists the user's preference for single vs. 3-copy invoice PDFs
/// (defaults to `InvoiceCopyMode.single`).
final class InvoiceCopyModeNotifier extends Notifier<InvoiceCopyMode> {
  static const String _storageKey = 'vyaparvault_invoice_copy_mode';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  InvoiceCopyMode build() {
    Future<void>.microtask(_hydrate);
    return InvoiceCopyMode.single;
  }

  Future<void> _hydrate() async {
    try {
      final String? raw = await _storage.read(key: _storageKey);
      if (raw == 'triplicate' && state != InvoiceCopyMode.triplicate) {
        state = InvoiceCopyMode.triplicate;
      } else if (raw == 'single' && state != InvoiceCopyMode.single) {
        state = InvoiceCopyMode.single;
      }
    } catch (_) {
      // Ignore storage unavailability in headless tests.
    }
  }

  /// Updates and persists the active [InvoiceCopyMode].
  Future<void> setMode(InvoiceCopyMode mode) async {
    state = mode;
    try {
      await _storage.write(key: _storageKey, value: mode.name);
    } catch (_) {
      // Ignore storage unavailability in headless tests.
    }
  }

  /// Convenience toggle between single Original and all 3 statutory copies.
  Future<void> setTriplicate(bool enabled) =>
      setMode(enabled ? InvoiceCopyMode.triplicate : InvoiceCopyMode.single);
}

/// Application-wide toggle controlling 1-copy vs. 3-copy Invoice PDF output.
final NotifierProvider<InvoiceCopyModeNotifier, InvoiceCopyMode>
invoiceCopyModeProvider =
    NotifierProvider<InvoiceCopyModeNotifier, InvoiceCopyMode>(
      InvoiceCopyModeNotifier.new,
    );
