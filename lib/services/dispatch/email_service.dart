import 'dart:io';

import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';

import '../../core/utils/indian_currency.dart';
import '../../core/utils/validators.dart';
import '../../data/models/company_record.dart';
import '../../data/models/invoice_record.dart';
import '../../features/workspace/application/smtp_secret_store.dart';

/// Injectable SMTP sender matching `mailer`'s [send] signature.
typedef SmtpSendCallback = Future<void> Function(
  Message message,
  SmtpServer server,
);

/// Result of preparing and sending an invoice email via SMTP.
final class EmailDispatchResult {
  /// Creates an [EmailDispatchResult].
  const EmailDispatchResult({
    required this.toAddress,
    required this.ccAddress,
    required this.subject,
    required this.attachmentPath,
  });

  final String toAddress;
  final String ccAddress;
  final String subject;
  final String attachmentPath;
}

/// Direct in-app TLS SMTP invoice dispatcher backed by `mailer`.
///
/// Reads SMTP App Passwords exclusively from [SmtpSecretStore] keyed by
/// `company.id` and never logs credentials or full email payloads.
class EmailService {
  /// Creates an [EmailService].
  EmailService({required this._secretStore, SmtpSendCallback? sender})
    : _sender = sender ?? _defaultSend;

  final SmtpSecretStore _secretStore;
  final SmtpSendCallback _sender;

  /// Sends [invoice] with [pdfFile] attached to [recipientEmail], CCing the
  /// seller company email.
  Future<EmailDispatchResult> sendInvoiceEmail({
    required CompanyRecord company,
    required InvoiceRecord invoice,
    required String recipientEmail,
    required File pdfFile,
    String? customSubject,
    String? customBody,
  }) async {
    final String to = recipientEmail.trim();
    if (!Validators.isValidEmail(to)) {
      throw ArgumentError.value(
        recipientEmail,
        'recipientEmail',
        'Invalid recipient email address.',
      );
    }
    if (!pdfFile.existsSync()) {
      throw ArgumentError.value(
        pdfFile.path,
        'pdfFile',
        'Invoice PDF attachment does not exist.',
      );
    }
    if (company.smtpHost.trim().isEmpty || company.smtpUser.trim().isEmpty) {
      throw StateError(
        'SMTP host and username must be configured in Company Settings.',
      );
    }
    final String? smtpPassword = await _secretStore.readPassword(company.id);
    if (smtpPassword == null || smtpPassword.isEmpty) {
      throw StateError(
        'SMTP App Password is missing. Set it in Company Settings.',
      );
    }

    final String statusTag = invoice.status == InvoiceStatus.signed
        ? 'Signed'
        : 'Copy';
    final String subject = (customSubject != null && customSubject.isNotEmpty)
        ? customSubject
        : 'GST Tax Invoice ${invoice.invNo} ($statusTag) - ${company.name}';
    final String body = (customBody != null && customBody.isNotEmpty)
        ? customBody
        : 'Dear Sir/Madam,\n\n'
              'Please find attached GST Tax Invoice ${invoice.invNo} '
              'dated ${invoice.invDate} for Rs. '
              '${IndianCurrency.formatPaise(invoice.netPaise)}.\n\n'
              'Regards,\n${company.name}';

    final Message message = Message()
      ..from = Address(company.email, company.name)
      ..recipients.add(to)
      ..subject = subject
      ..text = body
      ..attachments.add(FileAttachment(pdfFile));

    if (Validators.isValidEmail(company.email)) {
      message.ccRecipients.add(company.email.trim());
    }

    final SmtpServer server = SmtpServer(
      company.smtpHost.trim(),
      port: company.smtpPort,
      ssl: company.smtpPort == 465,
      allowInsecure: false,
      ignoreBadCertificate: false,
      username: company.smtpUser.trim(),
      password: smtpPassword,
    );

    await _sender(message, server);

    return EmailDispatchResult(
      toAddress: to,
      ccAddress: company.email.trim(),
      subject: subject,
      attachmentPath: pdfFile.path,
    );
  }

  static Future<void> _defaultSend(Message message, SmtpServer server) async {
    await send(message, server);
  }
}
