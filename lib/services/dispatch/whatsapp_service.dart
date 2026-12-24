import '../../core/utils/indian_currency.dart';
import '../../data/models/company_record.dart';
import '../../data/models/invoice_record.dart';
import 'share_provider.dart';

/// Platform-agnostic WhatsApp invoice sharing helper built on [ShareProvider].
class WhatsAppService {
  /// Creates a [WhatsAppService] backed by [shareProvider].
  const WhatsAppService({required this._shareProvider});

  final ShareProvider _shareProvider;

  /// Stages [pdfPath] and opens WhatsApp chat for [recipientPhone] with a
  /// pre-filled invoice summary message.
  Future<ShareResult> shareInvoice({
    required CompanyRecord company,
    required InvoiceRecord invoice,
    required String pdfPath,
    required String recipientPhone,
  }) {
    final String message =
        'GST Tax Invoice ${invoice.invNo} dated ${invoice.invDate} '
        'from ${company.name} for Rs. '
        '${IndianCurrency.formatPaise(invoice.netPaise)}.';
    return _shareProvider.shareFile(
      filePath: pdfPath,
      recipientPhone: recipientPhone,
      text: message,
    );
  }
}
