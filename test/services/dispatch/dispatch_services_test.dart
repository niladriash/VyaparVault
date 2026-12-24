import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/data/models/company_record.dart';
import 'package:gst_billing_suite/data/models/invoice_record.dart';
import 'package:gst_billing_suite/features/workspace/application/smtp_secret_store.dart';
import 'package:gst_billing_suite/services/dispatch/email_service.dart';
import 'package:gst_billing_suite/services/dispatch/share_provider.dart';
import 'package:gst_billing_suite/services/dispatch/whatsapp_service.dart';
import 'package:gst_billing_suite/services/dispatch/windows_share_provider.dart';
import 'package:gst_billing_suite/services/dsc/windows_dsc_provider.dart';
import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';
import 'package:path/path.dart' as p;

CompanyRecord _company({String smtpHost = 'smtp.example.com'}) => CompanyRecord(
  id: 'co-1',
  updatedAtUtc: 1,
  syncVersion: 1,
  originDeviceId: 'dev-1',
  name: 'Test Seller',
  address: 'Howrah',
  stateName: 'West Bengal',
  stateCode: '19',
  gstin: '19ABCDE1234F1Z5',
  pan: 'ABCDE1234F',
  phone: '9876543210',
  email: 'seller@example.com',
  bankName: 'SBI',
  branchName: 'Howrah',
  accountNo: '123',
  ifsc: 'SBIN0001234',
  micr: '700002001',
  signatoryTitle: 'PARTNER',
  declaration: 'Decl',
  defaultEnclosures: 'PO',
  invPrefix: 'TS',
  currentFy: '26-27',
  smtpHost: smtpHost,
  smtpPort: 587,
  smtpUser: 'seller@example.com',
);

InvoiceRecord _invoice({InvoiceStatus status = InvoiceStatus.draft}) =>
    InvoiceRecord(
      id: 'inv-1',
      updatedAtUtc: 1,
      syncVersion: 1,
      originDeviceId: 'dev-1',
      companyId: 'co-1',
      invNo: 'TS/26-27/0001',
      invDate: '24.12.2026',
      placeOfSupply: '10',
      receiverId: 'r-1',
      receiverSnapshotJson: '{}',
      consigneeId: 'c-1',
      consigneeSnapshotJson: '{}',
      sellerSnapshotJson: '{}',
      grossPaise: 10000,
      fwdMode: 'FLAT',
      taxablePaise: 10000,
      taxType: 'IGST',
      gstBps: 1800,
      igstPaise: 1800,
      netPaise: 11800,
      status: status,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EmailService', () {
    test('pre-fills To, CC seller, Subject, Body, attachment, and TLS SMTP', () async {
      final Directory tmp = Directory.systemTemp.createTempSync('email_test_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final File pdf = File(p.join(tmp.path, 'inv.pdf'))
        ..writeAsBytesSync(<int>[1, 2, 3]);

      final InMemorySmtpSecretStore secretStore = InMemorySmtpSecretStore();
      await secretStore.savePassword('co-1', 'mock-smtp-secret');

      Message? capturedMessage;
      SmtpServer? capturedServer;
      final EmailService service = EmailService(
        secretStore: secretStore,
        sender: (Message msg, SmtpServer srv) async {
          capturedMessage = msg;
          capturedServer = srv;
        },
      );

      final EmailDispatchResult res = await service.sendInvoiceEmail(
        company: _company(),
        invoice: _invoice(),
        recipientEmail: 'buyer@example.com',
        pdfFile: pdf,
      );

      expect(res.toAddress, 'buyer@example.com');
      expect(res.ccAddress, 'seller@example.com');
      expect(capturedMessage?.recipients, contains('buyer@example.com'));
      expect(capturedMessage?.ccRecipients, contains('seller@example.com'));
      expect(capturedMessage?.subject, contains('TS/26-27/0001'));
      expect(capturedMessage?.text, contains('118.00'));
      expect(capturedMessage?.attachments, hasLength(1));
      expect(capturedServer?.allowInsecure, isFalse);
      expect(capturedServer?.ignoreBadCertificate, isFalse);
      expect(capturedServer?.password, 'mock-smtp-secret');
    });

    test('rejects invalid email, missing file, missing host, or missing password', () async {
      final InMemorySmtpSecretStore secretStore = InMemorySmtpSecretStore();
      final EmailService service = EmailService(
        secretStore: secretStore,
        sender: (Message _, SmtpServer _) async {},
      );
      final Directory tmp = Directory.systemTemp.createTempSync('email_err_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final File pdf = File(p.join(tmp.path, 'inv.pdf'))
        ..writeAsBytesSync(<int>[1]);

      await expectLater(
        service.sendInvoiceEmail(
          company: _company(),
          invoice: _invoice(),
          recipientEmail: 'bad-email',
          pdfFile: pdf,
        ),
        throwsArgumentError,
      );
      await expectLater(
        service.sendInvoiceEmail(
          company: _company(),
          invoice: _invoice(),
          recipientEmail: 'ok@example.com',
          pdfFile: File(p.join(tmp.path, 'missing.pdf')),
        ),
        throwsArgumentError,
      );
      await expectLater(
        service.sendInvoiceEmail(
          company: _company(smtpHost: ''),
          invoice: _invoice(),
          recipientEmail: 'ok@example.com',
          pdfFile: pdf,
        ),
        throwsStateError,
      );
      await expectLater(
        service.sendInvoiceEmail(
          company: _company(),
          invoice: _invoice(),
          recipientEmail: 'ok@example.com',
          pdfFile: pdf,
        ),
        throwsStateError,
      );
    });
  });

  group('WhatsAppService & WindowsShareProvider', () {
    test('copies PDF via CF_HDROP and opens wa.me URI with normalized phone', () async {
      const MethodChannel channel = MethodChannel(
        WindowsDscProvider.channelName,
      );
      String? copiedPath;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            if (call.method == 'copyFileToClipboard') {
              copiedPath =
                  (call.arguments as Map<Object?, Object?>)['filePath']
                      as String?;
              return true;
            }
            return false;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      Uri? launchedUri;
      final WindowsShareProvider share = WindowsShareProvider(
        dscBridge: WindowsDscProvider(channel: channel),
        uriLauncher: (Uri uri) async {
          launchedUri = uri;
          return true;
        },
      );
      final WhatsAppService wa = WhatsAppService(shareProvider: share);

      final ShareResult ok = await wa.shareInvoice(
        company: _company(),
        invoice: _invoice(),
        pdfPath: r'C:\temp\inv.pdf',
        recipientPhone: '+91 98765-43210',
      );
      expect(ok.succeeded, isTrue);
      expect(ok.message, 'PDF copied — press Ctrl+V in WhatsApp');
      expect(copiedPath, r'C:\temp\inv.pdf');
      expect(launchedUri?.scheme, 'https');
      expect(launchedUri?.host, 'wa.me');
      expect(launchedUri?.path, '/919876543210');

      final ShareResult invalid = await wa.shareInvoice(
        company: _company(),
        invoice: _invoice(),
        pdfPath: r'C:\temp\inv.pdf',
        recipientPhone: '12345',
      );
      expect(invalid.succeeded, isFalse);
    });
  });
}
