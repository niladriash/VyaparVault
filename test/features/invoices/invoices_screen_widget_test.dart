import 'package:drift/native.dart';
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

    // Unsigned download available on DRAFT; DSC signing clearly optional.
    expect(find.byTooltip('Download PDF (Unsigned)'), findsOneWidget);
    expect(find.byTooltip('Download PDF'), findsOneWidget);
    expect(find.byTooltip('Sign with eMudhra DSC (Optional)'), findsOneWidget);
    expect(find.byTooltip('Delete draft'), findsOneWidget);
    expect(find.byTooltip('View invoice'), findsOneWidget);

    // Deleting draft removes only the DRAFT row; SIGNED stays immutable.
    await tester.tap(find.byTooltip('Delete draft'));
    await tester.pumpAndSettle();
    expect(find.text(draft.invNo), findsNothing);
    expect(find.text(signed.invNo), findsOneWidget);
  });
}
