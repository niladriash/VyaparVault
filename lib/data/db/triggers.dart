/// Static SQLite trigger definitions enforcing immutability at DB level.
///
/// Guarantees that `SIGNED` invoices, their line items, and append-only audit
/// log entries cannot be mutated or deleted even if application guards are
/// bypassed.
abstract final class DbTriggers {
  /// Ordered `CREATE TRIGGER` statements enforcing DB-level immutability.
  static const List<String> createStatements = <String>[
    '''
CREATE TRIGGER IF NOT EXISTS trg_invoices_immutable_update
BEFORE UPDATE ON invoices
WHEN OLD.status = 'SIGNED'
BEGIN
  SELECT RAISE(ABORT, 'Signed invoice immutable');
END''',
    '''
CREATE TRIGGER IF NOT EXISTS trg_invoices_immutable_delete
BEFORE DELETE ON invoices
WHEN OLD.status = 'SIGNED'
BEGIN
  SELECT RAISE(ABORT, 'Signed invoice immutable');
END''',
    '''
CREATE TRIGGER IF NOT EXISTS trg_invoice_items_immutable_insert
BEFORE INSERT ON invoice_items
WHEN (SELECT status FROM invoices WHERE id = NEW.invoice_id) = 'SIGNED'
BEGIN
  SELECT RAISE(ABORT, 'Signed invoice items immutable');
END''',
    '''
CREATE TRIGGER IF NOT EXISTS trg_invoice_items_immutable_update
BEFORE UPDATE ON invoice_items
WHEN (SELECT status FROM invoices WHERE id = OLD.invoice_id) = 'SIGNED'
  OR (SELECT status FROM invoices WHERE id = NEW.invoice_id) = 'SIGNED'
BEGIN
  SELECT RAISE(ABORT, 'Signed invoice items immutable');
END''',
    '''
CREATE TRIGGER IF NOT EXISTS trg_invoice_items_immutable_delete
BEFORE DELETE ON invoice_items
WHEN (SELECT status FROM invoices WHERE id = OLD.invoice_id) = 'SIGNED'
BEGIN
  SELECT RAISE(ABORT, 'Signed invoice items immutable');
END''',
    '''
CREATE TRIGGER IF NOT EXISTS trg_audit_logs_immutable_update
BEFORE UPDATE ON audit_logs
BEGIN
  SELECT RAISE(ABORT, 'Audit log append-only');
END''',
    '''
CREATE TRIGGER IF NOT EXISTS trg_audit_logs_immutable_delete
BEFORE DELETE ON audit_logs
BEGIN
  SELECT RAISE(ABORT, 'Audit log append-only');
END''',
  ];
}
