import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/theme/app_theme.dart';
import 'package:gst_billing_suite/core/utils/validators.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';
import 'package:gst_billing_suite/data/models/company_record.dart';
import 'package:gst_billing_suite/data/models/party_record.dart';
import 'package:gst_billing_suite/data/models/product_record.dart';
import 'package:gst_billing_suite/data/repositories/company_repo.dart';
import 'package:gst_billing_suite/data/repositories/party_repo.dart';
import 'package:gst_billing_suite/data/repositories/product_repo.dart';
import 'package:gst_billing_suite/data/repositories/sync_outbox_repo.dart';
import 'package:gst_billing_suite/features/workspace/application/smtp_secret_store.dart';
import 'package:gst_billing_suite/features/workspace/application/workspace_providers.dart';
import 'package:gst_billing_suite/features/workspace/presentation/app_shell.dart';
import 'package:material_ui/material_ui.dart';

String _validGstin(String prefix14) =>
    '$prefix14${Validators.computeGstinCheckDigit(prefix14)}';

void main() {
  late AppDatabase db;
  late SyncOutboxRepo outbox;
  late CompanyRepo companyRepo;
  late PartyRepo partyRepo;
  late ProductRepo productRepo;
  late InMemorySmtpSecretStore smtpStore;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.ensureInitialized();
    outbox = SyncOutboxRepo(db);
    companyRepo = CompanyRepo(db, outbox);
    partyRepo = PartyRepo(db, outbox);
    productRepo = ProductRepo(db, outbox);
    smtpStore = InMemorySmtpSecretStore();
  });

  tearDown(() async {
    await db.close();
  });

  Widget wrapShell() => ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWith((Ref ref) async => db),
      smtpSecretStoreProvider.overrideWithValue(smtpStore),
    ],
    child: MaterialApp(theme: AppTheme.light, home: const AppShell()),
  );

  testWidgets('Multi-company switcher isolates parties and products', (
    WidgetTester tester,
  ) async {
    final CompanyRecord alpha = await companyRepo.create(
      name: 'Alpha Industries',
      address: 'Kolkata',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _validGstin('19ABCDE1234F1Z'),
      pan: 'ABCDE1234F',
      phone: '9876543210',
      email: 'alpha@example.com',
      bankName: 'SBI',
      branchName: 'Main',
      accountNo: '111122223333',
      ifsc: 'SBIN0001234',
      micr: '700002001',
      signatoryTitle: 'PARTNER',
      declaration: 'Decl',
      defaultEnclosures: 'PO',
      invPrefix: 'AL',
      currentFy: '26-27',
    );
    final CompanyRecord beta = await companyRepo.create(
      name: 'Beta Works',
      address: 'Mumbai',
      stateName: 'Maharashtra',
      stateCode: '27',
      gstin: _validGstin('27ABCDE5678G1Z'),
      pan: 'ABCDE5678G',
      phone: '9876543211',
      email: 'beta@example.com',
      bankName: 'HDFC',
      branchName: 'Fort',
      accountNo: '444455556666',
      ifsc: 'HDFC0001234',
      micr: '400240001',
      signatoryTitle: 'DIRECTOR',
      declaration: 'Decl',
      defaultEnclosures: 'PO',
      invPrefix: 'BT',
      currentFy: '26-27',
    );

    final PartyRecord sharedReceiver = await partyRepo.create(
      companyId: null,
      role: PartyRole.receiver,
      name: 'Shared Rail HQ',
      address: 'Kolkata',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _validGstin('19ZZZZZ9999Z1Z'),
      defaultPos: '19',
    );
    await partyRepo.create(
      companyId: alpha.id,
      role: PartyRole.consignee,
      name: 'Alpha Depot',
      address: 'Patna',
      stateName: 'Bihar',
      stateCode: '10',
      gstin: _validGstin('10AAAAA0000A1Z'),
      defaultPos: '10',
      defaultReceiverId: sharedReceiver.id,
    );
    await partyRepo.create(
      companyId: beta.id,
      role: PartyRole.consignee,
      name: 'Beta Depot',
      address: 'Pune',
      stateName: 'Maharashtra',
      stateCode: '27',
      gstin: _validGstin('27BBBBB0000B1Z'),
      defaultPos: '27',
    );

    await productRepo.create(
      companyId: alpha.id,
      shortName: 'Alpha Brake Shoe',
      fullDescription: 'IRS Drawing A',
      hsnCode: '8607',
      defaultUnit: 'NOS',
      defaultRatePaise: 9000,
      defaultGstBps: 1800,
      defaultFwdPaise: 450,
    );
    await productRepo.create(
      companyId: beta.id,
      shortName: 'Beta Bolt M12',
      fullDescription: 'Steel Bolt',
      hsnCode: '7318',
      defaultUnit: 'NOS',
      defaultRatePaise: 1500,
      defaultGstBps: 1800,
    );

    await tester.pumpWidget(wrapShell());
    await tester.pumpAndSettle();

    // Navigate to Parties tab while Alpha Industries is active.
    await tester.tap(find.text('Parties').first);
    await tester.pumpAndSettle();
    expect(find.text('Alpha Depot'), findsOneWidget);
    expect(find.text('Shared Rail HQ'), findsOneWidget);
    expect(find.text('Beta Depot'), findsNothing);
    // Default receiver link shown on Alpha Depot.
    expect(find.textContaining('Default Receiver: Shared Rail HQ'), findsOneWidget);

    // Search filters parties instantly.
    await tester.enterText(
      find.widgetWithText(TextField, 'Search name or GSTIN...'),
      'shared',
    );
    await tester.pumpAndSettle();
    expect(find.text('Shared Rail HQ'), findsOneWidget);
    expect(find.text('Alpha Depot'), findsNothing);

    // Clear search and switch active company to Beta Works.
    await tester.enterText(
      find.widgetWithText(TextField, 'Search name or GSTIN...'),
      '',
    );
    await tester.tap(find.byKey(const Key('active_company_switcher')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(beta.name).last);
    await tester.pumpAndSettle();

    expect(find.text('Beta Depot'), findsOneWidget);
    expect(find.text('Shared Rail HQ'), findsOneWidget);
    expect(find.text('Alpha Depot'), findsNothing);

    // Verify Products isolation after switching to Beta.
    await tester.tap(find.text('Products').first);
    await tester.pumpAndSettle();
    expect(find.text('Beta Bolt M12'), findsOneWidget);
    expect(find.text('Alpha Brake Shoe'), findsNothing);

    // Verify 1-click Copy GSTIN on Companies screen.
    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText =
              (call.arguments as Map<Object?, Object?>)['text'] as String?;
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
    await tester.tap(find.text('Companies').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Copy GSTIN').first);
    await tester.pumpAndSettle();
    expect(copiedText, anyOf(alpha.gstin, beta.gstin));
    expect(find.text('Copied GSTIN $copiedText'), findsOneWidget);
  });

  testWidgets('Company form saves SMTP password exclusively in SmtpSecretStore', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(wrapShell());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Companies'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Company'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Company Name *'),
      'Secure Seller',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Address *'),
      '10 Park Street',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'GSTIN *'),
      _validGstin('19ABCDE1234F1Z'),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'PAN *'),
      'ABCDE1234F',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Phone *'),
      '9876543210',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email *'),
      'billing@secure.example',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'SMTP App Password'),
      'super-secret-smtp-token',
    );
    await tester.tap(find.text('Create Company'));
    await tester.pumpAndSettle();

    final List<CompanyRecord> companies = await companyRepo.listActive();
    expect(companies, hasLength(1));
    expect(
      await smtpStore.readPassword(companies.first.id),
      'super-secret-smtp-token',
    );
    // Secret must never appear in sync_outbox payloads.
    final pending = await outbox.listPending();
    for (final entry in pending) {
      expect(entry.payloadJson, isNot(contains('super-secret-smtp-token')));
    }
  });

  testWidgets('Product CRUD creates, searches, edits, and deletes exact paise', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final CompanyRecord seller = await companyRepo.create(
      name: 'Gamma Corp',
      address: 'Howrah',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _validGstin('19ABCDE1234F1Z'),
      pan: 'ABCDE1234F',
      phone: '9876543210',
      email: 'g@example.com',
      bankName: 'SBI',
      branchName: 'Howrah',
      accountNo: '123456',
      ifsc: 'SBIN0001234',
      micr: '700002001',
      signatoryTitle: 'PARTNER',
      declaration: 'Decl',
      defaultEnclosures: 'PO',
      invPrefix: 'GM',
      currentFy: '26-27',
    );

    await tester.pumpWidget(wrapShell());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Products').first);
    await tester.pumpAndSettle();

    // Create product.
    await tester.tap(find.text('Add Product'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Product Name *'),
      'Composite Block',
    );
    await tester.enterText(
      find.widgetWithText(
        TextFormField,
        'Specs / Drawing Alteration (optional)',
      ),
      'IRS Spec 123',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'HSN Code *'),
      '8607',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Default Rate (Rs.) *'),
      '90.00',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'FWD / Unit (Rs.)'),
      '4.50',
    );
    await tester.tap(find.text('Create Product'));
    await tester.pumpAndSettle();

    expect(find.text('Composite Block - (IRS Spec 123)'), findsOneWidget);
    expect(find.textContaining('Rate: Rs. 90.00 / NOS'), findsOneWidget);
    final List<ProductRecord> saved = await productRepo.listForCompany(
      companyId: seller.id,
    );
    expect(saved.single.defaultRatePaise, 9000);
    expect(saved.single.defaultFwdPaise, 450);
    expect(saved.single.defaultGstBps, 1800);

    // Edit product.
    await tester.tap(find.byTooltip('Edit product'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Default Rate (Rs.) *'),
      '95.50',
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Rate: Rs. 95.50 / NOS'), findsOneWidget);

    // Delete product (confirm dialog).
    await tester.tap(find.byTooltip('Delete product'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Product?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No matching products.'), findsOneWidget);
  });

  testWidgets('Party CRUD creates receiver, linked consignee, filters by role, edits, deletes', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await companyRepo.create(
      name: 'Delta Corp',
      address: 'Howrah',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _validGstin('19ABCDE1234F1Z'),
      pan: 'ABCDE1234F',
      phone: '9876543210',
      email: 'd@example.com',
      bankName: 'SBI',
      branchName: 'Howrah',
      accountNo: '123456',
      ifsc: 'SBIN0001234',
      micr: '700002001',
      signatoryTitle: 'PARTNER',
      declaration: 'Decl',
      defaultEnclosures: 'PO',
      invPrefix: 'DL',
      currentFy: '26-27',
    );

    await tester.pumpWidget(wrapShell());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parties').first);
    await tester.pumpAndSettle();

    // Add Receiver.
    await tester.tap(find.text('Add Party'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Consignee (Shipped To)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receiver (Billed To)').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Party Name *'),
      'Main Receiver HQ',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Address *'),
      'Kolkata',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'GSTIN *'),
      _validGstin('19RECDE1234F1Z'),
    );
    await tester.tap(find.text('Create Party'));
    await tester.pumpAndSettle();
    expect(find.text('Main Receiver HQ'), findsOneWidget);

    // Add Consignee linked to Receiver.
    await tester.tap(find.text('Add Party'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Party Name *'),
      'Linked Consignee',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Address *'),
      'Patna',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'GSTIN *'),
      _validGstin('10CONDE1234F1Z'),
    );
    await tester.tap(find.text('None').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Main Receiver HQ').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Party'));
    await tester.pumpAndSettle();
    expect(find.text('Linked Consignee'), findsOneWidget);
    expect(find.textContaining('Default Receiver: Main Receiver HQ'), findsOneWidget);

    // Role filter chips isolate Receiver vs Consignee.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Receiver'));
    await tester.pumpAndSettle();
    expect(find.text('Main Receiver HQ'), findsOneWidget);
    expect(find.text('Linked Consignee'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Consignee'));
    await tester.pumpAndSettle();
    expect(find.text('Linked Consignee'), findsOneWidget);
    expect(find.text('Main Receiver HQ'), findsNothing);

    // Edit & Delete consignee.
    await tester.tap(find.byTooltip('Edit party'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Party Name *'),
      'Renamed Consignee',
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.text('Renamed Consignee'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete party'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Party?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No matching parties.'), findsOneWidget);
  });
}
