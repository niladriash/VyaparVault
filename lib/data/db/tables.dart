/// Static SQLite DDL definitions for the sync-ready GST Billing Suite schema.
///
/// All statements are compile-time constants — zero string-concatenated SQL.
/// Every business table includes `id` (UUIDv7 TEXT PK), `updated_at_utc`,
/// `sync_version`, `origin_device_id`, and `deleted_at_utc`.
abstract final class DbTables {
  /// Table name for local device metadata and UI preferences.
  static const String deviceMeta = 'device_meta';
  /// Table name for authentication hashes, lockouts, and wrapped keys.
  static const String authConfig = 'auth_config';
  /// Table name for seller company profiles and invoice series counters.
  static const String companies = 'companies';
  /// Table name for receiver and consignee party master records.
  static const String parties = 'parties';
  /// Table name for product catalog master records.
  static const String products = 'products';
  /// Table name for GST invoice headers and frozen party snapshots.
  static const String invoices = 'invoices';
  /// Table name for invoice line items.
  static const String invoiceItems = 'invoice_items';
  /// Table name for mutable NIC e-Invoice / e-Way Bill overlay metadata.
  static const String invoiceEinvoiceMeta = 'invoice_einvoice_meta';
  /// Table name for append-only hash-chained audit logs.
  static const String auditLogs = 'audit_logs';
  /// Table name for pending E2EE sync delta entries.
  static const String syncOutbox = 'sync_outbox';
  /// Table name for signed PDF blob sync tracking records.
  static const String blobManifest = 'blob_manifest';

  /// Ordered `CREATE TABLE` and `CREATE INDEX` statements for schema setup.
  static const List<String> createStatements = <String>[
    '''
CREATE TABLE IF NOT EXISTS device_meta (
  device_id TEXT PRIMARY KEY NOT NULL,
  schema_version INTEGER NOT NULL DEFAULT 1,
  last_sync_cursor INTEGER NOT NULL DEFAULT 0,
  theme_mode TEXT NOT NULL DEFAULT 'SYSTEM' CHECK (theme_mode IN ('SYSTEM', 'LIGHT', 'DARK'))
)''',
    '''
CREATE TABLE IF NOT EXISTS auth_config (
  id INTEGER PRIMARY KEY NOT NULL CHECK (id = 1),
  pwd_hash TEXT NOT NULL,
  pwd_salt TEXT NOT NULL,
  pwd_wrapped_dek TEXT NOT NULL,
  dsc_enrolled INTEGER NOT NULL DEFAULT 0 CHECK (dsc_enrolled IN (0, 1)),
  dsc_thumbprint TEXT,
  dsc_cn TEXT,
  dsc_spki_b64 TEXT,
  dsc_not_after INTEGER,
  dsc_wrapped_dek_ref TEXT,
  failed_attempts INTEGER NOT NULL DEFAULT 0,
  locked_until_utc INTEGER,
  idle_timeout_mins INTEGER NOT NULL DEFAULT 15,
  linux_pkcs11_lib_path TEXT
)''',
    '''
CREATE TABLE IF NOT EXISTS companies (
  id TEXT PRIMARY KEY NOT NULL,
  updated_at_utc INTEGER NOT NULL,
  sync_version INTEGER NOT NULL DEFAULT 1,
  origin_device_id TEXT NOT NULL,
  deleted_at_utc INTEGER,
  name TEXT NOT NULL,
  address TEXT NOT NULL,
  state_name TEXT NOT NULL,
  state_code TEXT NOT NULL,
  gstin TEXT NOT NULL,
  pan TEXT NOT NULL,
  phone TEXT NOT NULL,
  email TEXT NOT NULL,
  bank_name TEXT NOT NULL,
  branch_name TEXT NOT NULL,
  account_no TEXT NOT NULL,
  ifsc TEXT NOT NULL,
  micr TEXT NOT NULL,
  signatory_title TEXT NOT NULL,
  declaration TEXT NOT NULL,
  default_enclosures TEXT NOT NULL,
  inv_prefix TEXT NOT NULL,
  device_series_tag TEXT NOT NULL DEFAULT '',
  next_seq INTEGER NOT NULL DEFAULT 1 CHECK (next_seq >= 1),
  current_fy TEXT NOT NULL,
  smtp_host TEXT NOT NULL DEFAULT '',
  smtp_port INTEGER NOT NULL DEFAULT 587,
  smtp_user TEXT NOT NULL DEFAULT ''
)''',
    '''
CREATE TABLE IF NOT EXISTS parties (
  id TEXT PRIMARY KEY NOT NULL,
  updated_at_utc INTEGER NOT NULL,
  sync_version INTEGER NOT NULL DEFAULT 1,
  origin_device_id TEXT NOT NULL,
  deleted_at_utc INTEGER,
  company_id TEXT REFERENCES companies(id) ON DELETE RESTRICT,
  role TEXT NOT NULL CHECK (role IN ('RECEIVER', 'CONSIGNEE', 'BOTH')),
  name TEXT NOT NULL,
  address TEXT NOT NULL,
  state_name TEXT NOT NULL,
  state_code TEXT NOT NULL,
  gstin TEXT NOT NULL,
  default_pos TEXT NOT NULL,
  phone TEXT NOT NULL DEFAULT '',
  email TEXT NOT NULL DEFAULT '',
  default_receiver_id TEXT REFERENCES parties(id) ON DELETE SET NULL,
  railway_division TEXT NOT NULL DEFAULT ''
)''',
    '''
CREATE TABLE IF NOT EXISTS products (
  id TEXT PRIMARY KEY NOT NULL,
  updated_at_utc INTEGER NOT NULL,
  sync_version INTEGER NOT NULL DEFAULT 1,
  origin_device_id TEXT NOT NULL,
  deleted_at_utc INTEGER,
  company_id TEXT REFERENCES companies(id) ON DELETE RESTRICT,
  short_name TEXT NOT NULL,
  specs TEXT NOT NULL DEFAULT '',
  full_description TEXT NOT NULL,
  hsn_code TEXT NOT NULL,
  default_unit TEXT NOT NULL,
  default_rate_paise INTEGER NOT NULL CHECK (default_rate_paise >= 0),
  default_gst_bps INTEGER NOT NULL CHECK (default_gst_bps >= 0 AND default_gst_bps <= 10000),
  default_fwd_paise INTEGER NOT NULL DEFAULT 0 CHECK (default_fwd_paise >= 0)
)''',
    '''
CREATE TABLE IF NOT EXISTS invoices (
  id TEXT PRIMARY KEY NOT NULL,
  updated_at_utc INTEGER NOT NULL,
  sync_version INTEGER NOT NULL DEFAULT 1,
  origin_device_id TEXT NOT NULL,
  deleted_at_utc INTEGER,
  company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
  inv_no TEXT NOT NULL,
  inv_date TEXT NOT NULL,
  challan_no TEXT NOT NULL DEFAULT '',
  challan_date TEXT NOT NULL DEFAULT '',
  vehicle_no TEXT NOT NULL DEFAULT '',
  supply_dt TEXT NOT NULL DEFAULT '',
  place_of_supply TEXT NOT NULL,
  receiver_id TEXT NOT NULL REFERENCES parties(id) ON DELETE RESTRICT,
  receiver_snapshot_json TEXT NOT NULL,
  consignee_id TEXT NOT NULL REFERENCES parties(id) ON DELETE RESTRICT,
  consignee_snapshot_json TEXT NOT NULL,
  seller_snapshot_json TEXT NOT NULL,
  gross_paise INTEGER NOT NULL CHECK (gross_paise >= 0),
  fwd_mode TEXT NOT NULL CHECK (fwd_mode IN ('PER_UNIT', 'FLAT')),
  fwd_rate_paise INTEGER NOT NULL DEFAULT 0 CHECK (fwd_rate_paise >= 0),
  fwd_total_paise INTEGER NOT NULL DEFAULT 0 CHECK (fwd_total_paise >= 0),
  frt_paise INTEGER NOT NULL DEFAULT 0 CHECK (frt_paise >= 0),
  taxable_paise INTEGER NOT NULL CHECK (taxable_paise >= 0),
  tax_type TEXT NOT NULL CHECK (tax_type IN ('IGST', 'CGST_SGST')),
  gst_bps INTEGER NOT NULL CHECK (gst_bps >= 0 AND gst_bps <= 10000),
  cgst_paise INTEGER NOT NULL DEFAULT 0 CHECK (cgst_paise >= 0),
  sgst_paise INTEGER NOT NULL DEFAULT 0 CHECK (sgst_paise >= 0),
  igst_paise INTEGER NOT NULL DEFAULT 0 CHECK (igst_paise >= 0),
  net_paise INTEGER NOT NULL CHECK (net_paise >= 0),
  packing_note TEXT NOT NULL DEFAULT '',
  enclosures TEXT NOT NULL DEFAULT '',
  payment_terms TEXT NOT NULL DEFAULT '',
  reference_no_date TEXT NOT NULL DEFAULT '',
  dispatched_through TEXT NOT NULL DEFAULT '',
  destination TEXT NOT NULL DEFAULT '',
  delivery_terms TEXT NOT NULL DEFAULT '',
  irn TEXT NOT NULL DEFAULT '',
  ack_no TEXT NOT NULL DEFAULT '',
  ack_date TEXT NOT NULL DEFAULT '',
  signed_qr_code TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT', 'SIGNED')),
  signed_pdf_path TEXT,
  signed_pdf_sha256 TEXT,
  signed_at_utc INTEGER,
  signer_cn TEXT,
  UNIQUE(company_id, inv_no)
)''',
    '''
CREATE TABLE IF NOT EXISTS invoice_items (
  id TEXT PRIMARY KEY NOT NULL,
  updated_at_utc INTEGER NOT NULL,
  sync_version INTEGER NOT NULL DEFAULT 1,
  origin_device_id TEXT NOT NULL,
  deleted_at_utc INTEGER,
  invoice_id TEXT NOT NULL REFERENCES invoices(id) ON DELETE CASCADE,
  sl_no INTEGER NOT NULL CHECK (sl_no >= 1),
  product_id TEXT REFERENCES products(id) ON DELETE SET NULL,
  order_no_date TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL,
  hsn_code TEXT NOT NULL,
  qty_decimal TEXT NOT NULL,
  unit TEXT NOT NULL,
  rate_paise INTEGER NOT NULL CHECK (rate_paise >= 0),
  amount_paise INTEGER NOT NULL CHECK (amount_paise >= 0),
  gst_bps INTEGER CHECK (gst_bps IS NULL OR (gst_bps >= 0 AND gst_bps <= 10000))
)''',
    '''
CREATE TABLE IF NOT EXISTS invoice_einvoice_meta (
  invoice_id TEXT PRIMARY KEY NOT NULL REFERENCES invoices(id) ON DELETE CASCADE,
  irn TEXT NOT NULL DEFAULT '',
  ack_no TEXT NOT NULL DEFAULT '',
  ack_date TEXT NOT NULL DEFAULT '',
  signed_qr_code TEXT NOT NULL DEFAULT '',
  ewb_no TEXT NOT NULL DEFAULT '',
  ewb_dt TEXT NOT NULL DEFAULT '',
  ewb_valid_till TEXT NOT NULL DEFAULT '',
  updated_at_utc INTEGER NOT NULL
)''',
    '''
CREATE TABLE IF NOT EXISTS audit_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  event_type TEXT NOT NULL,
  auth_mode TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  meta_json TEXT NOT NULL,
  created_utc INTEGER NOT NULL,
  prev_hash TEXT NOT NULL,
  row_hash TEXT NOT NULL
)''',
    '''
CREATE TABLE IF NOT EXISTS sync_outbox (
  id TEXT PRIMARY KEY NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  op TEXT NOT NULL CHECK (op IN ('UPSERT', 'DELETE')),
  payload_json TEXT NOT NULL,
  created_utc INTEGER NOT NULL,
  synced_at_utc INTEGER
)''',
    '''
CREATE TABLE IF NOT EXISTS blob_manifest (
  id TEXT PRIMARY KEY NOT NULL,
  invoice_id TEXT NOT NULL REFERENCES invoices(id) ON DELETE RESTRICT,
  file_sha256 TEXT NOT NULL,
  local_path TEXT NOT NULL,
  remote_key TEXT,
  sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY' CHECK (sync_status IN ('LOCAL_ONLY', 'PENDING', 'SYNCED'))
)''',
    'CREATE INDEX IF NOT EXISTS idx_parties_company ON parties(company_id, deleted_at_utc)',
    'CREATE INDEX IF NOT EXISTS idx_products_company ON products(company_id, deleted_at_utc)',
    'CREATE INDEX IF NOT EXISTS idx_invoices_company_status ON invoices(company_id, status, deleted_at_utc)',
    'CREATE INDEX IF NOT EXISTS idx_invoice_items_invoice ON invoice_items(invoice_id, deleted_at_utc)',
    'CREATE INDEX IF NOT EXISTS idx_sync_outbox_pending ON sync_outbox(synced_at_utc, created_utc)',
    'CREATE INDEX IF NOT EXISTS idx_blob_manifest_invoice ON blob_manifest(invoice_id)',
  ];
}
