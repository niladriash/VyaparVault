import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/security/session_guard.dart';
import '../../../core/theme/theme_mode_provider.dart';
import '../../../data/db/app_database.dart';
import '../../../data/db/data_directory_migrator.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/invoice_record.dart';
import '../../../data/models/party_record.dart';
import '../../../data/models/product_record.dart';
import '../../../services/dsc/dsc_provider.dart';
import '../../../services/dsc/unsupported_dsc_provider.dart';
import '../../../services/dsc/windows_dsc_provider.dart';
import '../../../services/update/update_service.dart';
import '../../../data/repositories/audit_repo.dart';
import '../../../data/repositories/company_repo.dart';
import '../../../data/repositories/invoice_repo.dart';
import '../../../data/repositories/party_repo.dart';
import '../../../data/repositories/product_repo.dart';
import '../../../data/repositories/sync_outbox_repo.dart';
import '../../auth/application/auth_controller.dart';
import 'smtp_secret_store.dart';

/// Provides the OS-keychain SMTP secret store (overridable in tests).
final Provider<SmtpSecretStore> smtpSecretStoreProvider =
    Provider<SmtpSecretStore>((Ref ref) => SecureSmtpSecretStore());

/// Opens the encrypted [AppDatabase] for the currently unlocked session.
///
/// Overridable directly in widget/unit tests with an in-memory database.
final FutureProvider<AppDatabase?> appDatabaseProvider =
    FutureProvider<AppDatabase?>((Ref ref) async {
      final AuthUiState authState = ref.watch(authControllerProvider);
      if (authState.status != AuthStatus.unlocked) {
        return null;
      }
      final SessionGuard guard = ref.read(sessionGuardProvider);
      final dek = guard.activeDek;
      if (dek == null) {
        return null;
      }
      final Directory dir = await getApplicationSupportDirectory();
      await DataDirectoryMigrator.migrateLegacyIfNeeded(canonicalDir: dir);
      final File dbFile = File(
        p.join(dir.path, DataDirectoryMigrator.dbFileName),
      );
      await DataDirectoryMigrator.backupBeforeUpgradeIfNeeded(dbFile: dbFile);
      final AppDatabase db = AppDatabase.encrypted(
        file: dbFile,
        masterDek: dek,
      );
      await db.ensureInitialized();
      final String themeDb = await db.getThemeMode();
      ref.read(themeModeProvider.notifier).hydrateFromDb(themeDb);
      ref.onDispose(db.close);
      return db;
    });

/// Provides [SyncOutboxRepo] for the active database, or `null` when locked.
final Provider<SyncOutboxRepo?> syncOutboxRepoProvider =
    Provider<SyncOutboxRepo?>((Ref ref) {
      final AppDatabase? db = ref.watch(appDatabaseProvider).value;
      return db == null ? null : SyncOutboxRepo(db);
    });

/// Provides [AuditRepo] for the active database, or `null` when locked.
final Provider<AuditRepo?> auditRepoProvider = Provider<AuditRepo?>((Ref ref) {
  final AppDatabase? db = ref.watch(appDatabaseProvider).value;
  return db == null ? null : AuditRepo(db);
});

/// Provides [CompanyRepo] for the active database, or `null` when locked.
final Provider<CompanyRepo?> companyRepoProvider = Provider<CompanyRepo?>((
  Ref ref,
) {
  final AppDatabase? db = ref.watch(appDatabaseProvider).value;
  final SyncOutboxRepo? outbox = ref.watch(syncOutboxRepoProvider);
  if (db == null || outbox == null) {
    return null;
  }
  return CompanyRepo(db, outbox);
});

/// Provides [PartyRepo] for the active database, or `null` when locked.
final Provider<PartyRepo?> partyRepoProvider = Provider<PartyRepo?>((Ref ref) {
  final AppDatabase? db = ref.watch(appDatabaseProvider).value;
  final SyncOutboxRepo? outbox = ref.watch(syncOutboxRepoProvider);
  if (db == null || outbox == null) {
    return null;
  }
  return PartyRepo(db, outbox);
});

/// Provides [ProductRepo] for the active database, or `null` when locked.
final Provider<ProductRepo?> productRepoProvider = Provider<ProductRepo?>((
  Ref ref,
) {
  final AppDatabase? db = ref.watch(appDatabaseProvider).value;
  final SyncOutboxRepo? outbox = ref.watch(syncOutboxRepoProvider);
  if (db == null || outbox == null) {
    return null;
  }
  return ProductRepo(db, outbox);
});

/// Provides [InvoiceRepo] for the active database, or `null` when locked.
final Provider<InvoiceRepo?> invoiceRepoProvider = Provider<InvoiceRepo?>((
  Ref ref,
) {
  final AppDatabase? db = ref.watch(appDatabaseProvider).value;
  final CompanyRepo? companyRepo = ref.watch(companyRepoProvider);
  final PartyRepo? partyRepo = ref.watch(partyRepoProvider);
  final SyncOutboxRepo? outbox = ref.watch(syncOutboxRepoProvider);
  final AuditRepo? auditRepo = ref.watch(auditRepoProvider);
  if (db == null ||
      companyRepo == null ||
      partyRepo == null ||
      outbox == null ||
      auditRepo == null) {
    return null;
  }
  return InvoiceRepo(
    db: db,
    companyRepo: companyRepo,
    partyRepo: partyRepo,
    outboxRepo: outbox,
    auditRepo: auditRepo,
  );
});

/// Revision counter bumped when persisted data mutates so queries refresh.
final class DataRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  /// Increments the revision counter to invalidate dependent providers.
  void bump() => state = state + 1;
}

/// Provides the current mutation revision counter for workspace queries.
final NotifierProvider<DataRevisionNotifier, int> dataRevisionProvider =
    NotifierProvider<DataRevisionNotifier, int>(DataRevisionNotifier.new);

/// Tracks the currently selected active company ID.
final class ActiveCompanyIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  /// Sets the active company ID to [companyId].
  void select(String? companyId) => state = companyId;
}

/// Provides the selected active company ID, or `null` to use the default.
final NotifierProvider<ActiveCompanyIdNotifier, String?>
activeCompanyIdProvider =
    NotifierProvider<ActiveCompanyIdNotifier, String?>(
      ActiveCompanyIdNotifier.new,
    );

/// Lists all active companies ordered by name.
final FutureProvider<List<CompanyRecord>> companiesProvider =
    FutureProvider<List<CompanyRecord>>((Ref ref) async {
      ref.watch(dataRevisionProvider);
      final CompanyRepo? repo = ref.watch(companyRepoProvider);
      if (repo == null) {
        return const <CompanyRecord>[];
      }
      return repo.listActive();
    });

/// Resolves the active [CompanyRecord], falling back to the first company.
final Provider<CompanyRecord?> activeCompanyProvider =
    Provider<CompanyRecord?>((Ref ref) {
      final List<CompanyRecord> companies =
          ref.watch(companiesProvider).value ?? const <CompanyRecord>[];
      if (companies.isEmpty) {
        return null;
      }
      final String? selectedId = ref.watch(activeCompanyIdProvider);
      if (selectedId != null) {
        for (final CompanyRecord company in companies) {
          if (company.id == selectedId) {
            return company;
          }
        }
      }
      return companies.first;
    });

/// Lists parties visible to the currently active company.
final FutureProvider<List<PartyRecord>> activePartiesProvider =
    FutureProvider<List<PartyRecord>>((Ref ref) async {
      ref.watch(dataRevisionProvider);
      final PartyRepo? repo = ref.watch(partyRepoProvider);
      final CompanyRecord? company = ref.watch(activeCompanyProvider);
      if (repo == null || company == null) {
        return const <PartyRecord>[];
      }
      return repo.listForCompany(companyId: company.id);
    });

/// Lists products visible to the currently active company.
final FutureProvider<List<ProductRecord>> activeProductsProvider =
    FutureProvider<List<ProductRecord>>((Ref ref) async {
      ref.watch(dataRevisionProvider);
      final ProductRepo? repo = ref.watch(productRepoProvider);
      final CompanyRecord? company = ref.watch(activeCompanyProvider);
      if (repo == null || company == null) {
        return const <ProductRecord>[];
      }
      return repo.listForCompany(companyId: company.id);
    });

/// Lists invoices belonging to the currently active company.
final FutureProvider<List<InvoiceRecord>> activeInvoicesProvider =
    FutureProvider<List<InvoiceRecord>>((Ref ref) async {
      ref.watch(dataRevisionProvider);
      final InvoiceRepo? repo = ref.watch(invoiceRepoProvider);
      final CompanyRecord? company = ref.watch(activeCompanyProvider);
      if (repo == null || company == null) {
        return const <InvoiceRecord>[];
      }
      return repo.listByCompany(company.id);
    });

/// Platform-aware [DscProvider] (Windows CNG active; others fallback stub).
final Provider<DscProvider> dscProviderProvider = Provider<DscProvider>(
  (Ref ref) => Platform.isWindows
      ? WindowsDscProvider()
      : const UnsupportedDscProvider(),
);

/// GitHub Releases OTA [UpdateService] provider (overridable in tests).
final Provider<UpdateService> updateServiceProvider = Provider<UpdateService>(
  (Ref ref) => UpdateService(),
);
