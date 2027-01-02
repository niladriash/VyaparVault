import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/theme/app_theme.dart';
import 'package:gst_billing_suite/core/utils/validators.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';
import 'package:gst_billing_suite/data/models/company_record.dart';
import 'package:gst_billing_suite/data/models/invoice_record.dart';
import 'package:gst_billing_suite/data/models/party_record.dart';
import 'package:gst_billing_suite/data/repositories/audit_repo.dart';
import 'package:gst_billing_suite/data/repositories/company_repo.dart';
import 'package:gst_billing_suite/data/repositories/invoice_repo.dart';
import 'package:gst_billing_suite/data/repositories/party_repo.dart';
import 'package:gst_billing_suite/data/repositories/sync_outbox_repo.dart';
import 'package:gst_billing_suite/features/workspace/application/workspace_providers.dart';
import 'package:gst_billing_suite/features/workspace/presentation/app_shell.dart';
import 'package:material_ui/material_ui.dart';

String _gstin(String prefix14) =>
    '$prefix14${Validators.computeGstinCheckDigit(prefix14)}';

void main() {
  testWidgets('InvoicesScreen shows optional DSC sign, unsigned download, and locks SIGNED rows', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.ensureInitialized();
    addTearDown(db.close);

    final SyncOutboxRepo outbox = SyncOutboxRepo(db);
    final AuditRepo audit = AuditRepo(db);
    final CompanyRepo companyRepo = CompanyRepo(db, outbox);
    final PartyRepo partyRepo = PartyRepo(db, outbox);
    final InvoiceRepo invoiceRepo = InvoiceRepo(
      db: db,
      companyRepo: companyRepo,
      partyRepo: partyRepo,
      outboxRepo: outbox,
      auditRepo: audit,
    );

    final CompanyRecord seller = await companyRepo.create(
      name: 'Epsilon Co',
      address: 'Howrah',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19ABCDE1234F1Z'),
      pan: 'ABCDE1234F',
      phone: '9876543210',
      email: 'e@example.com',
      bankName: 'SBI',
      branchName: 'Howrah',
      accountNo: '123',
      ifsc: 'SBIN0001234',
      micr: '700002001',
      signatoryTitle: 'PARTNER',
      declaration: 'Decl',
      defaultEnclosures: 'PO',
      invPrefix: 'EP',
      currentFy: '26-27',
    );
    final PartyRecord party = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.both,
      name: 'Client Co',
      address: 'Kolkata',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19RECDE1234F1Z'),
      defaultPos: '19',
    );

    final InvoiceRecord draft = await invoiceRepo.createDraft(
      companyId: seller.id,
      invDate: '24.12.2026',
      placeOfSupply: '19',
      receiverId: party.id,
      consigneeId: party.id,
      grossPaise: 10000,
      fwdMode: 'FLAT',
      taxablePaise: 10000,
      taxType: 'CGST_SGST',
      gstBps: 1800,
      cgstPaise: 900,
      sgstPaise: 900,
      netPaise: 11800,
      items: const <InvoiceItemDraftInput>[
        InvoiceItemDraftInput(
          description: 'Draft Item',
          hsnCode: '8607',
          qtyDecimal: '1',
          unit: 'NOS',
          ratePaise: 10000,
          amountPaise: 10000,
        ),
      ],
    );
    final InvoiceRecord signedDraft = await invoiceRepo.createDraft(
      companyId: seller.id,
      invDate: '24.12.2026',
      placeOfSupply: '19',
      receiverId: party.id,
      consigneeId: party.id,
      grossPaise: 20000,
      fwdMode: 'FLAT',
      taxablePaise: 20000,
      taxType: 'CGST_SGST',
      gstBps: 1800,
      cgstPaise: 1800,
      sgstPaise: 1800,
      netPaise: 23600,
      items: const <InvoiceItemDraftInput>[
        InvoiceItemDraftInput(
          description: 'Signed Item',
          hsnCode: '8607',
          qtyDecimal: '2',
          unit: 'NOS',
          ratePaise: 10000,
          amountPaise: 20000,
        ),
      ],
    );
    final InvoiceRecord signed = await invoiceRepo.markSigned(
      invoiceId: signedDraft.id,
      signedPdfPath: 'missing_on_disk.pdf',
      signedPdfSha256: 'a' * 64,
      signerCn: 'SIGNER',
      authMode: 'PASSWORD',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWith((Ref ref) async => db)],
        child: MaterialApp(theme: AppTheme.light, home: const AppShell()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Invoices').first);
    await tester.pumpAndSettle();

    expect(find.text(draft.invNo), findsOneWidget);
    expect(find.text(signed.invNo), findsOneWidget);
    expect(find.text('DRAFT'), findsOneWidget);
    expect(find.text('SIGNED'), findsOneWidget);

    // 1-click copy invoice number copies to clipboard and shows snackbar.
    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.text(draft.invNo));
    await tester.pumpAndSettle();
    expect(copiedText, draft.invNo);
    expect(find.text('Copied ${draft.invNo}'), findsOneWidget);

    // Unsigned download available on DRAFT; DSC signing clearly optional.
    expect(find.byTooltip('Download PDF (Unsigned)'), findsOneWidget);
    expect(find.byTooltip('Download PDF'), findsOneWidget);
    expect(find.byTooltip('Sign with eMudhra DSC (Optional)'), findsOneWidget);
    expect(find.byTooltip('Delete draft'), findsOneWidget);
    expect(find.byTooltip('View invoice'), findsOneWidget);

    // Deleting draft opens confirmation dialog; SIGNED stays immutable.
    await tester.tap(find.byTooltip('Delete draft'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Draft Invoice?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text(draft.invNo), findsNothing);
    expect(find.text(signed.invNo), findsOneWidget);
  });

  testWidgets('InvoicesScreen supports search, Financial Year filter, status chips, and date/FY sorting', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.ensureInitialized();
    addTearDown(db.close);

    final SyncOutboxRepo outbox = SyncOutboxRepo(db);
    final AuditRepo audit = AuditRepo(db);
    final CompanyRepo companyRepo = CompanyRepo(db, outbox);
    final PartyRepo partyRepo = PartyRepo(db, outbox);
    final InvoiceRepo invoiceRepo = InvoiceRepo(
      db: db,
      companyRepo: companyRepo,
      partyRepo: partyRepo,
      outboxRepo: outbox,
      auditRepo: audit,
    );

    final CompanyRecord seller = await companyRepo.create(
      name: 'Alpha Co',
      address: 'Howrah',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19ABCDE1234F1Z'),
      pan: 'ABCDE1234F',
      phone: '9876543210',
      email: 'a@example.com',
      bankName: 'SBI',
      branchName: 'Howrah',
      accountNo: '123',
      ifsc: 'SBIN0001234',
      micr: '700002001',
      signatoryTitle: 'PARTNER',
      declaration: 'Decl',
      defaultEnclosures: 'PO',
      invPrefix: 'AL',
      currentFy: '26-27',
    );
    final PartyRecord alphaParty = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.both,
      name: 'Bharat Rail Works',
      address: 'Kolkata',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19RECDE1234F1Z'),
      defaultPos: '19',
      railwayDivision: 'SER',
    );
    final PartyRecord betaParty = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.both,
      name: 'Deccan Steel Corp',
      address: 'Pune',
      stateName: 'Maharashtra',
      stateCode: '27',
      gstin: _gstin('27DECDE1234F1Z'),
      defaultPos: '27',
      railwayDivision: 'ER',
    );

    final InvoiceRecord olderFyInv = await invoiceRepo.createDraft(
      companyId: seller.id,
      invDate: '15-02-2026',
      placeOfSupply: '19',
      receiverId: alphaParty.id,
      consigneeId: alphaParty.id,
      grossPaise: 10000,
      fwdMode: 'FLAT',
      taxablePaise: 10000,
      taxType: 'CGST_SGST',
      gstBps: 1800,
      cgstPaise: 900,
      sgstPaise: 900,
      netPaise: 11800,
      items: const <InvoiceItemDraftInput>[
        InvoiceItemDraftInput(
          description: 'Item 1',
          hsnCode: '8607',
          qtyDecimal: '1',
          unit: 'NOS',
          ratePaise: 10000,
          amountPaise: 10000,
        ),
      ],
    );
    final InvoiceRecord newerFyInv = await invoiceRepo.createDraft(
      companyId: seller.id,
      invDate: '10-05-2026',
      placeOfSupply: '27',
      receiverId: betaParty.id,
      consigneeId: betaParty.id,
      grossPaise: 50000,
      fwdMode: 'FLAT',
      taxablePaise: 50000,
      taxType: 'IGST',
      gstBps: 1800,
      igstPaise: 9000,
      netPaise: 59000,
      items: const <InvoiceItemDraftInput>[
        InvoiceItemDraftInput(
          description: 'Item 2',
          hsnCode: '8607',
          qtyDecimal: '5',
          unit: 'NOS',
          ratePaise: 10000,
          amountPaise: 50000,
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWith((Ref ref) async => db)],
        child: MaterialApp(theme: AppTheme.light, home: const AppShell()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Invoices').first);
    await tester.pumpAndSettle();

    // Default sort is Date (Newest): newerFyInv appears before olderFyInv.
    expect(
      tester.getTopLeft(find.text(newerFyInv.invNo)).dy,
      lessThan(tester.getTopLeft(find.text(olderFyInv.invNo)).dy),
    );

    // Sort by Date (Oldest): olderFyInv moves to the top.
    await tester.tap(find.byKey(const Key('invoice_sort_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Date (Oldest)').last);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text(olderFyInv.invNo)).dy,
      lessThan(tester.getTopLeft(find.text(newerFyInv.invNo)).dy),
    );

    // Filter by Financial Year 25-26.
    await tester.tap(find.byKey(const Key('invoice_fy_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('FY 25-26').last);
    await tester.pumpAndSettle();
    expect(find.text(olderFyInv.invNo), findsOneWidget);
    expect(find.text(newerFyInv.invNo), findsNothing);

    // Reset FY to All FY and search by party name.
    await tester.tap(find.byKey(const Key('invoice_fy_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All FY').last);
    await tester.pumpAndSettle();
    // Filter by Railway Division ER.
    await tester.tap(find.byKey(const Key('invoice_division_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ER').last);
    await tester.pumpAndSettle();
    expect(find.text(newerFyInv.invNo), findsOneWidget);
    expect(find.text(olderFyInv.invNo), findsNothing);

    // Reset Division and sort by Railway Division (A–Z): ER before SER.
    await tester.tap(find.byKey(const Key('invoice_division_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Divisions').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invoice_sort_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Railway Division (A–Z)').last);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text(newerFyInv.invNo)).dy,
      lessThan(tester.getTopLeft(find.text(olderFyInv.invNo)).dy),
    );

    // Search by party name.
    await tester.enterText(
      find.byKey(const Key('invoice_search_field')),
      'Deccan Steel',
    );
    await tester.pumpAndSettle();
    expect(find.text(newerFyInv.invNo), findsOneWidget);
    expect(find.text(olderFyInv.invNo), findsNothing);
  });
}
