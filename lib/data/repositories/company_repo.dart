import 'package:drift/drift.dart';

import '../../core/utils/uuid_v7.dart';
import '../db/app_database.dart';
import '../db/tables.dart';
import '../models/audit_and_sync_records.dart';
import '../models/company_record.dart';
import 'sync_outbox_repo.dart';

/// Repository for multi-company profiles and atomic FY invoice series counters.
class CompanyRepo {
  /// Creates a [CompanyRepo] backed by [db] and [outbox].
  CompanyRepo(this._db, this._outbox);

  final AppDatabase _db;
  final SyncOutboxRepo _outbox;

  /// Creates a new company profile and enqueues a `sync_outbox` `UPSERT`.
  Future<CompanyRecord> create({
    String? id,
    required String name,
    required String address,
    required String stateName,
    required String stateCode,
    required String gstin,
    required String pan,
    required String phone,
    required String email,
    required String bankName,
    required String branchName,
    required String accountNo,
    required String ifsc,
    required String micr,
    required String signatoryTitle,
    required String declaration,
    required String defaultEnclosures,
    required String invPrefix,
    String deviceSeriesTag = '',
    int nextSeq = 1,
    required String currentFy,
    String smtpHost = '',
    int smtpPort = 587,
    String smtpUser = '',
  }) async {
    return _db.transaction(() async {
      final String deviceId = await _db.getDeviceId();
      final int now = _db.nowUtcMs();
      final CompanyRecord record = CompanyRecord(
        id: id ?? UuidV7.generate(),
        updatedAtUtc: now,
        syncVersion: 1,
        originDeviceId: deviceId,
        name: name,
        address: address,
        stateName: stateName,
        stateCode: stateCode,
        gstin: gstin,
        pan: pan,
        phone: phone,
        email: email,
        bankName: bankName,
        branchName: branchName,
        accountNo: accountNo,
        ifsc: ifsc,
        micr: micr,
        signatoryTitle: signatoryTitle,
        declaration: declaration,
        defaultEnclosures: defaultEnclosures,
        invPrefix: invPrefix,
        deviceSeriesTag: deviceSeriesTag,
        nextSeq: nextSeq,
        currentFy: currentFy,
        smtpHost: smtpHost,
        smtpPort: smtpPort,
        smtpUser: smtpUser,
      );

      await _db.customInsert(
        'INSERT INTO companies ('
        'id, updated_at_utc, sync_version, origin_device_id, deleted_at_utc, '
        'name, address, state_name, state_code, gstin, pan, phone, email, '
        'bank_name, branch_name, account_no, ifsc, micr, signatory_title, '
        'declaration, default_enclosures, inv_prefix, device_series_tag, '
        'next_seq, current_fy, smtp_host, smtp_port, smtp_user'
        ') VALUES (?, ?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        variables: <Variable<Object>>[
          Variable.withString(record.id),
          Variable.withInt(record.updatedAtUtc),
          Variable.withInt(record.syncVersion),
          Variable.withString(record.originDeviceId),
          Variable.withString(record.name),
          Variable.withString(record.address),
          Variable.withString(record.stateName),
          Variable.withString(record.stateCode),
          Variable.withString(record.gstin),
          Variable.withString(record.pan),
          Variable.withString(record.phone),
          Variable.withString(record.email),
          Variable.withString(record.bankName),
          Variable.withString(record.branchName),
          Variable.withString(record.accountNo),
          Variable.withString(record.ifsc),
          Variable.withString(record.micr),
          Variable.withString(record.signatoryTitle),
          Variable.withString(record.declaration),
          Variable.withString(record.defaultEnclosures),
          Variable.withString(record.invPrefix),
          Variable.withString(record.deviceSeriesTag),
          Variable.withInt(record.nextSeq),
          Variable.withString(record.currentFy),
          Variable.withString(record.smtpHost),
          Variable.withInt(record.smtpPort),
          Variable.withString(record.smtpUser),
        ],
      );

      await _outbox.enqueue(
        entityType: DbTables.companies,
        entityId: record.id,
        op: SyncOp.upsert,
        payload: record.toJson(),
        createdUtc: now,
      );
      return record;
    });
  }

  /// Updates an existing company profile and enqueues a `sync_outbox` `UPSERT`.
  Future<CompanyRecord> update(CompanyRecord company) async {
    return _db.transaction(() async {
      final int now = _db.nowUtcMs();
      final int nextVersion = company.syncVersion + 1;
      final CompanyRecord updated = CompanyRecord(
        id: company.id,
        updatedAtUtc: now,
        syncVersion: nextVersion,
        originDeviceId: company.originDeviceId,
        deletedAtUtc: company.deletedAtUtc,
        name: company.name,
        address: company.address,
        stateName: company.stateName,
        stateCode: company.stateCode,
        gstin: company.gstin,
        pan: company.pan,
        phone: company.phone,
        email: company.email,
        bankName: company.bankName,
        branchName: company.branchName,
        accountNo: company.accountNo,
        ifsc: company.ifsc,
        micr: company.micr,
        signatoryTitle: company.signatoryTitle,
        declaration: company.declaration,
        defaultEnclosures: company.defaultEnclosures,
        invPrefix: company.invPrefix,
        deviceSeriesTag: company.deviceSeriesTag,
        nextSeq: company.nextSeq,
        currentFy: company.currentFy,
        smtpHost: company.smtpHost,
        smtpPort: company.smtpPort,
        smtpUser: company.smtpUser,
      );

      await _db.customUpdate(
        'UPDATE companies SET '
        'updated_at_utc = ?, sync_version = ?, name = ?, address = ?, '
        'state_name = ?, state_code = ?, gstin = ?, pan = ?, phone = ?, email = ?, '
        'bank_name = ?, branch_name = ?, account_no = ?, ifsc = ?, micr = ?, '
        'signatory_title = ?, declaration = ?, default_enclosures = ?, '
        'inv_prefix = ?, device_series_tag = ?, next_seq = ?, current_fy = ?, '
        'smtp_host = ?, smtp_port = ?, smtp_user = ? '
        'WHERE id = ? AND deleted_at_utc IS NULL',
        variables: <Variable<Object>>[
          Variable.withInt(updated.updatedAtUtc),
          Variable.withInt(updated.syncVersion),
          Variable.withString(updated.name),
          Variable.withString(updated.address),
          Variable.withString(updated.stateName),
          Variable.withString(updated.stateCode),
          Variable.withString(updated.gstin),
          Variable.withString(updated.pan),
          Variable.withString(updated.phone),
          Variable.withString(updated.email),
          Variable.withString(updated.bankName),
          Variable.withString(updated.branchName),
          Variable.withString(updated.accountNo),
          Variable.withString(updated.ifsc),
          Variable.withString(updated.micr),
          Variable.withString(updated.signatoryTitle),
          Variable.withString(updated.declaration),
          Variable.withString(updated.defaultEnclosures),
          Variable.withString(updated.invPrefix),
          Variable.withString(updated.deviceSeriesTag),
          Variable.withInt(updated.nextSeq),
          Variable.withString(updated.currentFy),
          Variable.withString(updated.smtpHost),
          Variable.withInt(updated.smtpPort),
          Variable.withString(updated.smtpUser),
          Variable.withString(updated.id),
        ],
      );

      await _outbox.enqueue(
        entityType: DbTables.companies,
        entityId: updated.id,
        op: SyncOp.upsert,
        payload: updated.toJson(),
        createdUtc: now,
      );
      return updated;
    });
  }

  /// Soft-deletes a company profile and enqueues a `sync_outbox` `DELETE`.
  Future<void> softDelete(String id) async {
    await _db.transaction(() async {
      final int now = _db.nowUtcMs();
      await _db.customUpdate(
        'UPDATE companies SET deleted_at_utc = ?, updated_at_utc = ?, sync_version = sync_version + 1 '
        'WHERE id = ? AND deleted_at_utc IS NULL',
        variables: <Variable<Object>>[
          Variable.withInt(now),
          Variable.withInt(now),
          Variable.withString(id),
        ],
      );
      await _outbox.enqueue(
        entityType: DbTables.companies,
        entityId: id,
        op: SyncOp.delete,
        payload: <String, Object?>{'id': id, 'deleted_at_utc': now},
        createdUtc: now,
      );
    });
  }

  /// Atomically allocates and formats the next invoice number for [companyId].
  ///
  /// When [financialYear] differs from `current_fy`, resets sequence to `1`
  /// for the new financial year.
  Future<String> allocateNextInvoiceNumber({
    required String companyId,
    required String financialYear,
    String railwayDivision = '',
    int padWidth = 4,
  }) async {
    return _db.transaction(() async {
      final CompanyRecord? company = await getById(companyId);
      if (company == null) {
        throw StateError('Company not found for invoice numbering.');
      }

      final bool fyChanged = company.currentFy != financialYear;
      final int issuedSeq = fyChanged ? 1 : company.nextSeq;
      final int nextSeq = issuedSeq + 1;
      final int now = _db.nowUtcMs();

      await _db.customUpdate(
        'UPDATE companies SET current_fy = ?, next_seq = ?, updated_at_utc = ?, sync_version = sync_version + 1 '
        'WHERE id = ? AND deleted_at_utc IS NULL',
        variables: <Variable<Object>>[
          Variable.withString(financialYear),
          Variable.withInt(nextSeq),
          Variable.withInt(now),
          Variable.withString(companyId),
        ],
      );

      final CompanyRecord? refreshed = await getById(companyId);
      if (refreshed != null) {
        await _outbox.enqueue(
          entityType: DbTables.companies,
          entityId: refreshed.id,
          op: SyncOp.upsert,
          payload: refreshed.toJson(),
          createdUtc: now,
        );
      }

      return formatInvoiceNumber(
        prefix: company.invPrefix,
        railwayDivision: railwayDivision,
        financialYear: financialYear,
        deviceSeriesTag: company.deviceSeriesTag,
        sequence: issuedSeq,
        padWidth: padWidth,
      );
    });
  }

  /// Fetches a company by [id] (active only unless [includeDeleted] is `true`).
  Future<CompanyRecord?> getById(
    String id, {
    bool includeDeleted = false,
  }) async {
    final String query = includeDeleted
        ? 'SELECT * FROM companies WHERE id = ? LIMIT 1'
        : 'SELECT * FROM companies WHERE id = ? AND deleted_at_utc IS NULL LIMIT 1';
    final List<QueryRow> rows = await _db.customSelect(
      query,
      variables: <Variable<Object>>[Variable.withString(id)],
    ).get();
    return rows.isEmpty ? null : _mapRow(rows.first);
  }

  /// Lists all non-deleted companies sorted by name.
  Future<List<CompanyRecord>> listActive() async {
    final List<QueryRow> rows = await _db.customSelect(
      'SELECT * FROM companies WHERE deleted_at_utc IS NULL ORDER BY name ASC',
    ).get();
    return rows.map(_mapRow).toList(growable: false);
  }

  /// Formats an invoice number with optional Railway Division and device tag.
  ///
  /// - With division: `PREFIX/DIV/FY/SERIAL` (avoids duplicating `DIV` if
  ///   `prefix` already ends with `/DIV`).
  /// - Without division: `PREFIX/FY/SERIAL`.
  static String formatInvoiceNumber({
    required String prefix,
    required String financialYear,
    required String deviceSeriesTag,
    required int sequence,
    String railwayDivision = '',
    int padWidth = 4,
  }) {
    final String cleanPrefix = prefix.trim().replaceAll(RegExp(r'/+$'), '');
    final String cleanDiv = railwayDivision
        .trim()
        .replaceAll(RegExp(r'/+'), '')
        .toUpperCase();
    final String padded = sequence.toString().padLeft(padWidth, '0');
    final String tag = deviceSeriesTag.trim();
    final String serial = tag.isEmpty ? padded : '$tag-$padded';

    if (cleanDiv.isEmpty ||
        cleanPrefix.toUpperCase().endsWith('/$cleanDiv') ||
        cleanPrefix.toUpperCase() == cleanDiv) {
      return '$cleanPrefix/$financialYear/$serial';
    }
    return '$cleanPrefix/$cleanDiv/$financialYear/$serial';
  }

  static CompanyRecord _mapRow(QueryRow row) => CompanyRecord(
    id: row.read<String>('id'),
    updatedAtUtc: row.read<int>('updated_at_utc'),
    syncVersion: row.read<int>('sync_version'),
    originDeviceId: row.read<String>('origin_device_id'),
    deletedAtUtc: row.readNullable<int>('deleted_at_utc'),
    name: row.read<String>('name'),
    address: row.read<String>('address'),
    stateName: row.read<String>('state_name'),
    stateCode: row.read<String>('state_code'),
    gstin: row.read<String>('gstin'),
    pan: row.read<String>('pan'),
    phone: row.read<String>('phone'),
    email: row.read<String>('email'),
    bankName: row.read<String>('bank_name'),
    branchName: row.read<String>('branch_name'),
    accountNo: row.read<String>('account_no'),
    ifsc: row.read<String>('ifsc'),
    micr: row.read<String>('micr'),
    signatoryTitle: row.read<String>('signatory_title'),
    declaration: row.read<String>('declaration'),
    defaultEnclosures: row.read<String>('default_enclosures'),
    invPrefix: row.read<String>('inv_prefix'),
    deviceSeriesTag: row.read<String>('device_series_tag'),
    nextSeq: row.read<int>('next_seq'),
    currentFy: row.read<String>('current_fy'),
    smtpHost: row.read<String>('smtp_host'),
    smtpPort: row.read<int>('smtp_port'),
    smtpUser: row.read<String>('smtp_user'),
  );
}
