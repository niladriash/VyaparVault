import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_brand.dart';
import '../../workspace/presentation/quick_tour_dialog.dart';

/// In-app user guide covering billing workflows, toggles, and shortcuts.
///
/// Explains optional e-Invoice/DSC signing, encrypted backups, Google Drive
/// E2EE sync, and keyboard shortcuts.
class UserGuideScreen extends StatelessWidget {
  /// Creates a [UserGuideScreen].
  const UserGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('User Guide & Help'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.tonalIcon(
              onPressed: () => QuickTourDialog.show(context),
              icon: const Icon(Icons.play_arrow_outlined, size: 18),
              label: const Text('Replay Quick Tour'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: <Widget>[
                  Icon(Icons.menu_book_outlined, size: 32, color: colors.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Getting Started with ${AppBrand.name}',
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Everything is encrypted offline on your PC. Follow the steps below to start billing in under 2 minutes.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const _GuideSection(
            icon: Icons.business_outlined,
            title: '1. Companies, Parties & Products',
            bullets: <String>[
              'Companies: Add your GSTIN, bank details, invoice prefix, and current FY (e.g., 26-27). Switch active companies anytime from the top bar.',
              'Parties: Add Receivers (Billed To) and Consignees (Shipped To). Type a 6-digit PIN code to auto-fetch city & state. Link a default Receiver to any Consignee to auto-fill invoices.',
              'Railway Divisions: Optionally tag a party with ER, SER, ECR, etc. — invoice numbers auto-format as PREFIX/DIV/FY/NO.',
              'Products: Use Product Name + optional Specs / Drawing Alteration (prints as "Product Name - (Specs)"). Use Duplicate to quickly create drawing variants.',
            ],
          ),
          const SizedBox(height: 12),
          const _GuideSection(
            icon: Icons.receipt_long_outlined,
            title: '2. Creating & Exporting Invoices',
            bullets: <String>[
              'Exact integer-paise GST math: zero floating-point rounding drift across IGST, CGST + SGST/UTGST, per-unit or flat Forwarding, and Freight.',
              'Per-line GST %: Leave blank to inherit the invoice GST rate, or set different rates per line (e.g., 12% and 18% in the same invoice). The HSN/SAC table updates automatically.',
              'PDF Toggles (Invoices & Builder): Company Watermark, All 3 Copies (Original / Duplicate / Triplicate), and Round-Off to ₹1.',
              'Optional Sections: Trade & Dispatch Details and e-Invoice (IRN / Ack / offline Vector QR) stay hidden on PDFs when left blank — ideal for < ₹5 Cr turnover.',
              'Repeat Bills: Click Duplicate on any Draft or Signed invoice to start a fresh draft with today\'s date without touching the original.',
            ],
          ),
          const SizedBox(height: 12),
          const _GuideSection(
            icon: Icons.draw_outlined,
            title: '3. Digital Signatures, Email & WhatsApp',
            bullets: <String>[
              'eMudhra USB DSC (Optional): Download unsigned PDFs anytime. Insert a Class 3 token only when you want to cryptographically sign and lock an invoice.',
              'Email (SMTP): Configure your mail server inside Companies. App Passwords are stored exclusively in Windows Credential Manager.',
              'WhatsApp: Clicking Share stages the PDF on your clipboard (CF_HDROP) and opens WhatsApp — simply press Ctrl+V to attach.',
            ],
          ),
          const SizedBox(height: 12),
          const _GuideSection(
            icon: Icons.qr_code_2_outlined,
            title: '3b. Free e-Invoice & e-Way Bill Flow (100% Free, Zero API Cost)',
            bullets: <String>[
              '1. Validate & Export JSON: Click { } on an invoice (or bulk export in Backup tab). VyaparVault validates Doc No., GSTIN/State Code, PINs, HSN/SAC digits, dates, item count (≤1000), JSON size (≤2 MB), and e-Way Bill transport rules before saving.',
              '2. Bulk Upload: Sign in at einvoice1.gst.gov.in (or ewaybillgst.gov.in) and upload the exported .json file under Bulk Upload.',
              '3. Download Signed JSON: Download the portal\'s signed response JSON containing IRN, Ack No., Ack Date, SignedQRCode, and optional E-Way Bill details.',
              '4. Import Signed JSON: Click "Import Signed JSON" on the Invoices screen (or in the row { } menu). VyaparVault matches by Invoice No. and saves metadata safely without altering immutable SIGNED invoice rows.',
              '5. Print / Share: Preview or download the PDF — VyaparVault prints "Digitally Signed by NIC-IRP", the Ack timestamp, optional EWB details, and a large 94pt crisp vector QR code.',
            ],
          ),
          const SizedBox(height: 12),
          const _GuideSection(
            icon: Icons.mail_outline,
            title: '4. Official Company Letters',
            bullets: <String>[
              'Draft letters with the WYSIWYG rich-text editor (Bold, Italic, Underline, Heading, Bullet & Numbered lists). Ctrl+V pastes clipboard text cleanly.',
              'Switch between Modern and Professional monochrome B&W letterhead templates, toggle the unselectable watermark, and pick any saved Party as recipient.',
              'Download PDF to print, sign & stamp manually — or sign with eMudhra USB DSC.',
            ],
          ),
          const SizedBox(height: 12),
          const _GuideSection(
            icon: Icons.cloud_done_outlined,
            title: '5. Backups, Restore & Encrypted Google Sync',
            bullets: <String>[
              'Backups (.gstbak): Export AES-256-GCM encrypted backups from the Backup tab and restore anytime (an automatic safety snapshot is saved first).',
              'GSTR-1 Export: Generate monthly B2B and HSN .xlsx workbooks directly from the Backup tab.',
              'Google Drive Sync (Optional, ₹0): Link Google in Security or Sync tab to store AES-256-GCM ciphertext in your hidden Drive appDataFolder. Save your one-time Recovery Key — neither Google nor VyaparVault stores it.',
              'Guest Mode: Never need Google? Keep using VyaparVault 100% offline forever.',
            ],
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.keyboard_outlined, color: colors.primary),
                      const SizedBox(width: 8),
                      Text(
                        'Keyboard Shortcuts',
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const _ShortcutRow(keys: 'Ctrl + 1 .. 8', action: 'Switch navigation tabs (Home → Sync)'),
                  const _ShortcutRow(keys: 'Ctrl + N', action: 'New GST Invoice draft from anywhere'),
                  const _ShortcutRow(keys: 'Ctrl + S', action: 'Save draft inside Invoice Builder'),
                  const _ShortcutRow(keys: 'Ctrl + P', action: 'Preview PDF inside Invoice Builder'),
                  const _ShortcutRow(keys: 'Ctrl + L', action: 'Lock workspace immediately'),
                  const _ShortcutRow(keys: 'Tab / Shift+Tab', action: 'Move forward / back across fields & controls'),
                  const _ShortcutRow(keys: 'Enter / Space', action: 'Open focused date picker or submit dialog'),
                  const _ShortcutRow(keys: 'Ctrl + B / I / U', action: 'Bold / Italic / Underline in Letter editor'),
                  const _ShortcutRow(keys: 'Ctrl + V', action: 'Paste clean plain text in Letter editor'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideSection extends StatelessWidget {
  const _GuideSection({
    required this.icon,
    required this.title,
    required this.bullets,
  });

  final IconData icon;
  final String title;
  final List<String> bullets;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, color: colors.primary),
                const SizedBox(width: 8),
                Text(title, style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 10),
            for (final String b in bullets)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 6, right: 8),
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        b,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({required this.keys, required this.action});

  final String keys;
  final String action;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 145,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border.all(color: colors.outlineVariant),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  keys,
                  style: const TextStyle(
                    fontFamily: 'Consolas',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              action,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
