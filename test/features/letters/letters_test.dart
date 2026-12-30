import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/theme/app_theme.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';
import 'package:gst_billing_suite/data/models/company_record.dart';
import 'package:gst_billing_suite/features/letters/domain/rich_text_parser.dart';
import 'package:gst_billing_suite/features/letters/presentation/rich_text_editing_controller.dart';
import 'package:gst_billing_suite/features/settings/presentation/backup_export_screen.dart';
import 'package:gst_billing_suite/features/workspace/application/workspace_providers.dart';
import 'package:gst_billing_suite/features/workspace/presentation/app_shell.dart';
import 'package:gst_billing_suite/services/dsc/dsc_provider.dart';
import 'package:gst_billing_suite/services/pdf/pdf_letter_builder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

final class _NoCertDsc implements DscProvider {
  @override
  bool get isSupported => true;

  @override
  Future<List<DscCertificate>> listCertificates() async =>
      const <DscCertificate>[];

  @override
  Future<Uint8List> signDigest({
    required String thumbprint,
    required Uint8List digest,
  }) async => Uint8List.fromList(List<int>.filled(64, 1));
}

CompanyRecord _sampleCompany() => const CompanyRecord(
  id: 'co-1',
  updatedAtUtc: 1,
  syncVersion: 1,
  originDeviceId: 'dev-1',
  name: 'Bharat Precision Works',
  address: '42 Industrial Estate, Howrah - 711101',
  stateName: 'West Bengal',
  stateCode: '19',
  gstin: '19ABCDE1234F1Z5',
  pan: 'ABCDE1234F',
  phone: '9830012345',
  email: 'info@bharat.example',
  bankName: 'SBI',
  branchName: 'Howrah',
  accountNo: '123456',
  ifsc: 'SBIN0001234',
  micr: '700002001',
  signatoryTitle: 'PARTNER',
  declaration: 'Declaration',
  defaultEnclosures: 'PO',
  invPrefix: 'BP',
  currentFy: '26-27',
);

void main() {
  test('RichTextParser handles headings, inline styles, lists, and unclosed markers', () {
    final List<LetterBlock> blocks = RichTextParser.parse(
      '## Key Points\n'
      'This is **bold**, *italic*, and __underlined__ with *unclosed.\n'
      '- First bullet\n'
      '1. First item\n'
      '\n'
      'Final line',
    );
    expect(blocks, hasLength(6));
    expect(blocks[0].kind, LetterBlockKind.heading);
    expect(blocks[0].plainText, 'Key Points');
    expect(blocks[1].spans.any((s) => s.bold && s.text == 'bold'), isTrue);
    expect(blocks[1].spans.any((s) => s.italic && s.text == 'italic'), isTrue);
    expect(
      blocks[1].spans.any((s) => s.underline && s.text == 'underlined'),
      isTrue,
    );
    expect(blocks[2].kind, LetterBlockKind.bullet);
    expect(blocks[3].kind, LetterBlockKind.numbered);
    expect(blocks[3].listPrefix, '1.');
    expect(blocks[4].kind, LetterBlockKind.spacer);
    expect(blocks[5].kind, LetterBlockKind.paragraph);
  });

  test('PdfLetterBuilder renders letterhead, DD/MM/YYYY date, unselectable watermark, and paginates', () async {
    final String longBody = List<String>.generate(
      45,
      (int i) =>
          'Paragraph ${i + 1}: **Confirmed** delivery schedule under *Eastern Railway* contract.',
    ).join('\n\n');

    final BuiltLetterPdf built = await PdfLetterBuilder.build(
      LetterDocumentInput(
        company: _sampleCompany(),
        refNo: 'BP/LTR/26-27/001',
        date: '30-12-2026',
        recipientBlock: 'Senior Materials Manager\nJamalpur Workshop',
        subject: 'Extension of Delivery Period',
        body: '## Summary\n$longBody',
        enclosures: 'Copy of PO',
        includeWatermark: true,
      ),
    );

    expect(latin1.decode(built.bytes.sublist(0, 5)), '%PDF-');
    expect(built.pageCount, greaterThan(1));
    expect(built.signaturePageIndex, built.pageCount - 1);

    final PdfDocument parsed = PdfDocument(inputBytes: built.bytes);
    final String text = PdfTextExtractor(parsed)
        .extractText()
        .replaceAll(RegExp(r'\s+'), ' ');
    parsed.dispose();

    expect(text, contains('BHARAT PRECISION WORKS'));
    expect(text, contains('30/12/2026'));
    expect(text, contains('Extension of Delivery Period'));
    expect(text, contains('ENCLOSURES Copy of PO'));
    // Unselectable watermark: uppercase company name appears only in page
    // headers (once per page) + "For ..." signatory line (pageCount + 1).
    expect(
      RegExp('BHARAT PRECISION WORKS').allMatches(text).length,
      built.pageCount + 1,
    );

    // Classic Professional template also renders cleanly with classic labels.
    final BuiltLetterPdf professional = await PdfLetterBuilder.build(
      LetterDocumentInput(
        company: _sampleCompany(),
        refNo: 'BP/LTR/26-27/002',
        date: '30/12/2026',
        recipientBlock: 'Senior Materials Manager',
        subject: 'Classic Template Check',
        body: 'Body text with **bold**.',
        enclosures: 'PO Copy',
        template: LetterTemplate.professional,
      ),
    );
    final PdfDocument proDoc = PdfDocument(inputBytes: professional.bytes);
    final String proText = PdfTextExtractor(proDoc)
        .extractText()
        .replaceAll(RegExp(r'\s+'), ' ');
    proDoc.dispose();
    expect(proText, contains('Sub: Classic Template Check'));
    expect(proText, contains('Encl: PO Copy'));
    expect(proText, contains('Ref: BP/LTR/26-27/002'));

    await expectLater(
      PdfLetterBuilder.signWithDsc(
        built: built,
        dscProvider: _NoCertDsc(),
        certificate: DscCertificate(
          thumbprint: 'AA',
          subjectCommonName: 'TEST',
          serialNumber: '01',
          spkiBase64: '',
          notAfterUtc: DateTime.utc(2027),
        ),
        subject: 'Test',
      ),
      throwsArgumentError,
    );
  });

  test('RichTextEditingController hides raw markers, toggles styles, and pastes cleanly', () {
    final RichTextEditingController ctrl = RichTextEditingController();
    ctrl.loadFromMarkup('## Heading\nHello **bold** world');

    // Zero raw markdown syntax characters visible to the user.
    expect(ctrl.text, 'Heading\nHello bold world');
    expect(ctrl.text, isNot(contains('**')));
    expect(ctrl.text, isNot(contains('##')));
    expect(ctrl.runs.any((r) => r.bold && ctrl.text.substring(r.start, r.end) == 'bold'), isTrue);

    // Toggle italic on "world".
    final int worldStart = ctrl.text.indexOf('world');
    ctrl.selection = TextSelection(baseOffset: worldStart, extentOffset: worldStart + 5);
    ctrl.toggleItalic();
    expect(ctrl.runs.any((r) => r.italic && ctrl.text.substring(r.start, r.end) == 'world'), isTrue);

    // Paste plain clipboard text before "bold" -> shifts style runs accurately.
    final int boldStart = ctrl.text.indexOf('bold');
    ctrl.selection = TextSelection.collapsed(offset: boldStart);
    ctrl.insertPlainText('very ');
    expect(ctrl.text, 'Heading\nHello very bold world');
    expect(ctrl.runs.any((r) => r.bold && ctrl.text.substring(r.start, r.end) == 'bold'), isTrue);
    expect(ctrl.toMarkup(), '## Heading\nHello very **bold** *world*');
    ctrl.dispose();
  });

  testWidgets('BackupExportScreen renders Restore from Backup card', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: BackupExportScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Restore from Backup (.gstbak)'), findsOneWidget);
    expect(find.text('Select & Restore Backup'), findsOneWidget);
    expect(find.text('Export Encrypted Backup'), findsOneWidget);
  });

  testWidgets('AppShell navigates to Letters screen with toolbar and actions', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.ensureInitialized();
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWith((Ref ref) async => db)],
        child: MaterialApp(theme: AppTheme.light, home: const AppShell()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Letters'));
    await tester.pumpAndSettle();

    expect(
      find.text('Add a company first to draft official letterhead letters.'),
      findsOneWidget,
    );
  });
}
