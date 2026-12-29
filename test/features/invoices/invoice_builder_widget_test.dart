import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/theme/app_theme.dart';
import 'package:gst_billing_suite/core/utils/validators.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';
import 'package:gst_billing_suite/data/models/company_record.dart';
import 'package:gst_billing_suite/data/models/invoice_record.dart';
import 'package:gst_billing_suite/data/models/party_record.dart';
import 'package:gst_billing_suite/data/models/product_record.dart';
import 'package:gst_billing_suite/data/repositories/audit_repo.dart';
import 'package:gst_billing_suite/data/repositories/company_repo.dart';
import 'package:gst_billing_suite/data/repositories/invoice_repo.dart';
import 'package:gst_billing_suite/data/repositories/party_repo.dart';
import 'package:gst_billing_suite/data/repositories/product_repo.dart';
import 'package:gst_billing_suite/data/repositories/sync_outbox_repo.dart';
import 'package:gst_billing_suite/features/invoices/presentation/invoice_builder_screen.dart';
import 'package:gst_billing_suite/features/workspace/application/workspace_providers.dart';
import 'package:material_ui/material_ui.dart';

String _gstin(String prefix14) =>
    '$prefix14${Validators.computeGstinCheckDigit(prefix14)}';

void main() {
  late AppDatabase db;
  late CompanyRepo companyRepo;
  late PartyRepo partyRepo;
  late ProductRepo productRepo;
  late InvoiceRepo invoiceRepo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.ensureInitialized();
    final SyncOutboxRepo outbox = SyncOutboxRepo(db);
    final AuditRepo audit = AuditRepo(db);
    companyRepo = CompanyRepo(db, outbox);
    partyRepo = PartyRepo(db, outbox);
    productRepo = ProductRepo(db, outbox);
    invoiceRepo = InvoiceRepo(
      db: db,
      companyRepo: companyRepo,
      partyRepo: partyRepo,
      outboxRepo: outbox,
      auditRepo: audit,
    );
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('Consignee auto-fills receiver, saves custom item to master, computes GST', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final CompanyRecord seller = await companyRepo.create(
      name: 'Seller Co',
      address: 'Howrah',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19ABCDE1234F1Z'),
      pan: 'ABCDE1234F',
      phone: '9876543210',
      email: 's@example.com',
      bankName: 'SBI',
      branchName: 'Main',
      accountNo: '123',
      ifsc: 'SBIN0001234',
      micr: '700002001',
      signatoryTitle: 'PARTNER',
      declaration: 'Decl',
      defaultEnclosures: 'P O & G.C.',
      invPrefix: 'SC/ER',
      currentFy: '26-27',
    );
    final PartyRecord receiver = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.receiver,
      name: 'Linked Receiver',
      address: '42 Park Street, Kolkata',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19RECDE1234F1Z'),
      defaultPos: '19',
      phone: '9830011223',
      email: 'billing@linked.example',
    );
    final PartyRecord consignee = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.consignee,
      name: 'Bihar Depot',
      address: '10 Station Road, Patna',
      stateName: 'Bihar',
      stateCode: '10',
      gstin: _gstin('10CONDE1234F1Z'),
      defaultPos: '10',
      phone: '9431099887',
      email: 'depot@bihar.example',
      defaultReceiverId: receiver.id,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWith((Ref ref) async => db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: InvoiceBuilderScreen(
            company: seller,
            parties: <PartyRecord>[receiver, consignee],
            products: const <ProductRecord>[],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Pick consignee -> default receiver auto-fills & full read-only cards appear.
    await tester.tap(find.byKey(const Key('consignee_picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bihar Depot (10)').last);
    await tester.pumpAndSettle();
    expect(find.text('Linked Receiver (19)'), findsOneWidget);
    expect(find.text('10 Station Road, Patna'), findsOneWidget);
    expect(find.text('9431099887'), findsOneWidget);
    expect(find.text('depot@bihar.example'), findsOneWidget);
    expect(find.text('42 Park Street, Kolkata'), findsOneWidget);
    expect(find.text('9830011223'), findsOneWidget);
    expect(find.text('billing@linked.example'), findsOneWidget);

    // Challan No. autofills from upcoming invoice number and stays editable.
    final TextField challanField = tester.widget<TextField>(
      find.byKey(const Key('challan_no_field')),
    );
    expect(challanField.controller!.text, 'SC/ER/26-27/0001');
    expect(challanField.readOnly, isFalse);

    // Date fields default to DD/MM/YYYY.
    final TextField invDateField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('invoice_date_field')),
        matching: find.byType(TextField),
      ),
    );
    expect(invDateField.readOnly, isTrue);
    expect(invDateField.controller!.text, matches(RegExp(r'^\d{2}/\d{2}/\d{4}$')));

    // Fill custom item and tick "Save to Product Master".
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Product Name *'),
      'Custom Shaft Assembly',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'HSN'),
      '8483',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Qty'),
      '10',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Rate (Rs.)'),
      '100.00',
    );
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();

    // Verify live inter-state IGST math (10 * 100 = 1000, IGST 18% = 180, Net = 1180).
    expect(find.text('Rs. 1,000.00'), findsWidgets);
    expect(find.text('Rs. 180.00'), findsOneWidget);
    expect(find.text('Rs. 1,180.00'), findsOneWidget);

    await tester.tap(find.text('Save Draft'));
    await tester.pumpAndSettle();

    final List<InvoiceRecord> savedInvoices = await invoiceRepo.listByCompany(
      seller.id,
    );
    expect(savedInvoices, hasLength(1));
    expect(savedInvoices.single.receiverId, receiver.id);
    expect(savedInvoices.single.taxType, 'IGST');
    expect(savedInvoices.single.netPaise, 118000);

    final List<ProductRecord> savedProducts = await productRepo.listForCompany(
      companyId: seller.id,
    );
    expect(savedProducts, hasLength(1));
    expect(savedProducts.single.shortName, 'Custom Shaft Assembly');
  });

  testWidgets('Signed invoice renders strictly read-only', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final CompanyRecord seller = await companyRepo.create(
      name: 'Seller Co',
      address: 'Howrah',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19ABCDE1234F1Z'),
      pan: 'ABCDE1234F',
      phone: '9876543210',
      email: 's@example.com',
      bankName: 'SBI',
      branchName: 'Main',
      accountNo: '123',
      ifsc: 'SBIN0001234',
      micr: '700002001',
      signatoryTitle: 'PARTNER',
      declaration: 'Decl',
      defaultEnclosures: 'P O & G.C.',
      invPrefix: 'SC/ER',
      currentFy: '26-27',
    );
    final PartyRecord party = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.both,
      name: 'Party A',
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
          description: 'Locked Item',
          hsnCode: '8607',
          qtyDecimal: '1',
          unit: 'NOS',
          ratePaise: 10000,
          amountPaise: 10000,
        ),
      ],
    );
    final InvoiceRecord signed = await invoiceRepo.markSigned(
      invoiceId: draft.id,
      signedPdfPath: 'signed.pdf',
      signedPdfSha256: 'a' * 64,
      signerCn: 'TEST CN',
      authMode: 'PASSWORD',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWith((Ref ref) async => db)],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: InvoiceBuilderScreen(
            company: seller,
            parties: <PartyRecord>[party],
            products: const <ProductRecord>[],
            existing: signed,
            existingItems: await invoiceRepo.getItems(signed.id),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('SIGNED - Read Only'), findsOneWidget);
    expect(find.text('Frozen Snapshot'), findsNWidgets(2));
    expect(find.text('Save Draft'), findsNothing);
    expect(find.text('Add Line'), findsNothing);
    expect(find.text('Save to Product Master'), findsNothing);
  });
}
