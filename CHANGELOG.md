# Changelog

All notable changes to **VyaparVault** are documented here. Release notes in GitHub Releases and the in-app **Software Updates** dialog are pulled directly from this file.

## [1.6.0] - 2026-12-30

### Highlights
- **Invoice PDF Tally-Parity Pack (Groups 1–4, ₹0 Cost):**
  - **HSN/SAC Tax Summary Table** with exact `BigInt` integer-paise proportional allocation matching header totals to the exact paisa.
  - **Mixed Per-Line GST Rates** (e.g., `12%` and `18%` inside the same invoice) with automatic per-rate HSN breakdown rows.
  - **All 3 Statutory Copies Toggle** (`ORIGINAL FOR RECIPIENT`, `DUPLICATE FOR TRANSPORTER`, `TRIPLICATE FOR SUPPLIER`) with watermark rasterized once across all pages.
  - **Persistent `Company Watermark` & `Round-Off to ₹1` Toggles** on Invoices and Invoice Builder (exact `ROUND_HALF_UP` integer paise).
  - **Optional Trade & Dispatch Fields** (*Mode/Terms of Payment, Reference No. & Date, Dispatched Through, Destination, Terms of Delivery*) — hidden on PDFs when blank.
  - **Optional Free Manual e-Invoice Support (>₹5 Cr Turnover):** Paste `IRN`, `Ack No.`, `Ack Date`, and `Signed QR Code` from the free NIC portal to render a crisp offline vector QR code (ISO/IEC 18004) in the invoice header — completely hidden (`0px`) when blank.
  - Added **`E. & O.E.`**, **`Tax Amount (in words)`**, **`Total Qty`** row (when units match), **`A/c Holder`** bank row, and automatic **`UTGST`** label for UTs without legislature.
- **User Guide & First-Run Interactive Quick Tour:** New **`?`** help button opens the structured **User Guide & Help** screen (with keyboard shortcut reference & `Replay Quick Tour`). A 6-step Quick Tour launches automatically once after first-time install setup.
- **Structured Changelogs (GitHub & In-App):** GitHub Releases now pull human-readable notes from `CHANGELOG.md`, and **Software Updates** shows **`What's New in v<current>`** offline for the currently installed version.

### Fixed
- **Cross-Device Sync Line Items:** `SyncEngine` now syncs and hydrates `invoice_items` (including per-line `gst_bps`) alongside invoice headers while keeping `SIGNED` invoices immutable.
- **e-Invoice Layout Safety:** Adjusted minimum item-table height clamp so enabling every optional section simultaneously never overlaps the declaration/footer strip.

### Improved
- Added `autofocus` and `textInputAction: next` on Party Name in `PartyFormDialog`.
- Promoted already-locked `qr: ^3.0.3` to a direct dependency (zero extra downloads) for crisp vector QR rendering.

## [1.5.0] - 2026-12-30

### Highlights
- **Google Sign-Up, Encrypted Drive Sync & Guest Mode:** Optional free Google OAuth 2.0 (PKCE loopback) sign-in syncing client-side **AES-256-GCM** encrypted deltas and signed PDFs inside your hidden Google Drive `appDataFolder` (`drive.appdata` scope only — Google cannot view your data). Includes **Guest (Offline) Mode** for users without Google.
- **Zero-Knowledge Recovery-Key Password Reset:** One-time 24-character Recovery Key lets you reset a forgotten Master Password after verifying your linked Google account — never stored on Google or in plaintext locally.
- **True WYSIWYG Rich-Text Letter Editor:** Live bold, italic, underline, heading, and list formatting with zero raw markdown symbols, clean clipboard paste (`Ctrl+V`), and `Ctrl+B / I / U` shortcuts.
- **Fixed In-App Updater Loop:** App now cleanly releases its single-instance mutex before launching the installer, adds manual HTTPS redirect validation, displays the **full** non-truncated changelog, and shows live `MB / MB (%)` download progress.

### Added
- **Duplicate Invoice (`DRAFT` or `SIGNED`)** and **Duplicate Product** actions for fast repeat billing and drawing alterations.
- **Invoices Filtered Summary Bar** showing live exact-paise Net & GST totals plus a **Clear Filters** button.
- **Copy GSTIN** button and clear-search (`×`) buttons on Parties and Products screens.
- **Keyboard Navigation & Shortcuts:** `Ctrl+1–8` switches navigation tabs, `Ctrl+L` locks the workspace, `Tab` focus rings across forms, `Enter`/`Space` opens date pickers, and `autofocus` on dialogs & login.
- **Responsive Landing Page & Legal Docs:** Mobile/tablet/desktop resizing plus published Privacy Policy (`privacy.html`) and Terms of Service (`terms.html`).
- **GitHub Actions OAuth Secrets Injection:** Release workflow injects OAuth credentials securely via `--dart-define` with zero secrets committed to source control.

### Fixed
- **Home Dashboard FY KPI Totals:** Now filters `Total Billed` and `Total GST` strictly to the active company's current Financial Year instead of summing all-time invoices.
- **Update Dialog Overflow:** Made changelog viewer height responsive on smaller screens and `800×600` viewports.

### Improved
- **Calm, Modern Theme:** Refined Slate + Cobalt Material 3 light & dark palette with subtle borders and understated contrast.

## [1.4.0] - 2026-12-30

### Highlights
- **Official Company Letters:** Draft official letterhead letters with **Modern** and **Professional** monochrome B&W templates, rich-text formatting, `Pick Party` autofill, unselectable watermark, multi-page pagination, unsigned download, or optional eMudhra USB DSC signing.
- **Restore from Encrypted Backup (`.gstbak`):** Verified AES-256-GCM backup restore with automatic pre-restore safety snapshot before swapping the database.

## [1.3.2] - 2026-12-29

### Highlights
- **Unselectable Watermark:** Rasterized repeating Calibri company-name watermark to high-DPI transparent PNG so it cannot be selected or copied in PDF viewers.
- **Zero-Data-Loss Upgrade Safety:** Added single-instance mutex (`VyaparVaultSingleInstanceMutex`), `DataDirectoryMigrator`, and pre-upgrade automatic backups.
- **Quality of Life:** Added delete confirmation dialogs across drafts, companies, parties, and products.

## [1.3.1] - 2026-12-29

### Fixed
- Restored canonical `CompanyName = "VyaparVault"` in `Runner.rc` so `%APPDATA%\VyaparVault\VyaparVault\` stays consistent across upgrades.

## [1.3.0] - 2026-12-29

### Highlights
- **Editable Autofill Challan No.:** Auto-mirrors generated Invoice Number while staying manually editable.
- **Railway Division Filter & Sort:** Filter and sort invoices directly by Indian Railways division (`ER`, `SER`, etc.) and dedicated `PO DATE` PDF column.
- **Startup Auto-Update Check:** Silently checks GitHub Releases on launch and prompts for SHA-256 verified downloads.
