# Changelog

All notable changes to **VyaparVault** are documented here. Release notes in GitHub Releases and the in-app **Software Updates** dialog are pulled directly from this file.

## [1.7.3] - 2027-01-02

### Improved
- **PDF Amount-in-Words Polish:** Hyphenated compound tens (`Forty-Four`, `Thirty-Three`, `Sixty-Nine`), natural phrasing (`and Fifty Paise Only`), dropped trailing period, unified `Rupees` prefix across both net & tax lines (`Tax Amount: Rupees ...`), tight `: ` colon spacing, and dynamic height measurement.
- **Global `Ctrl+N` Shortcut:** Opens a new GST Invoice draft from anywhere in the unlocked workspace (documented alongside `Ctrl+S` and `Ctrl+P` in the in-app User Guide).
- **1-Click Copy IRN:** Converted the `IRN` badge on invoice rows into an `ActionChip` to copy the 64-character IRN directly to the clipboard.
- **Consistent Copy Feedback & Empty-State Actions:** Standardized GSTIN copy snackbars to show the copied GSTIN with a 2-second auto-dismiss on Companies & Parties, and added **Clear Filters** / **Clear Search** buttons to Parties & Products empty states.
- **Zero Files >500 Lines:** Extracted `RecoveryEnvelopeResult` and `AuthAuditCallback` from `auth_service.dart` into `auth_recovery_models.dart` (`auth_service.dart` now `483` lines) — every Dart file under `lib/` is now `<= 500` lines.

## [1.7.2] - 2027-01-02

### Security & Stability
- **Windows CNG Thread Safety:** Marshaled detached `signDigest` completions back to the Flutter platform thread via `WM_APP + 101` (`DscCngBridge::kWmDscResult`) with mutex-guarded queue and `alive` guard.
- **Buffer Hygiene & Null Checks:** Added `SecureZeroMemory` for DPAPI output and signing digest copies, null-checked `SubjectPublicKeyInfo.Algorithm.pszObjId`, checked the second `CryptEncodeObjectEx` return value, and null-checked `flutter_controller_` on `WM_FONTCHANGE`.
- **PDF Resource Disposal:** Wrapped `PdfDocument.dispose()` inside `try/finally` across both invoice and letter PDF builders.

### Added & Improved
- **Invoice Builder Guardrails & Shortcuts:** Added `PopScope` unsaved-changes confirmation dialog, `Ctrl+S` save draft, `Ctrl+P` preview PDF, `selectionNonce` key refresh when re-selecting the same product, per-line `↻` description reset, and batch `Reset N to Master` button.
- **1-Click Copy HSN:** Converted HSN chip on Products screen into a copy-to-clipboard `ActionChip`.
- **Modularization (Zero Dart Files >500 Lines):** Extracted 12 focused single-responsibility modules across repositories, invoice/letter/workspace features, backup/export actions, Google OAuth models, and PDF footer helpers.
- **API Documentation (Stages 3–6):** Added Effective Dart `///` doc comments across `features/settings`, `features/workspace`, `features/invoices`, `features/auth`, `features/letters`, `data/db`, `data/repositories`, and `services/*`.

## [1.7.1] - 2026-12-31

### Added
- **1-Click Copy Invoice Number** on the Invoices list with clipboard confirmation snackbar and tooltip.
- **1-Click Copy GSTIN** on the Companies screen (matching Parties screen UX).

### Improved
- **Conditional `PO NO.` / `PO DATE` PDF Columns:** Hides empty PO columns independently and reallocates freed width to `DESCRIPTION` with dynamic `Total Qty` alignment.
- **`Product Name - (Specs)` PDF Descriptions:** Selecting a catalog item in Invoice Builder stores `displayName` (`Product Name - (Specs)`), and legacy multiline descriptions normalize automatically in PDF output.
- Refactored monolithic invoice screens, PDF builders, `InvoiceRepo`, `SyncEngine`, and `InvoiceBuilder` save helper into smaller single-responsibility modules (<600 lines per file), plus a CI warning for Dart files exceeding 500 lines.
- Added Effective Dart `///` API documentation and concise rationale comments across `core/widgets`, `data/models`, `features/companies`, `features/parties`, and `features/products`.

## [1.7.0] - 2026-12-31

### Highlights
- **Free Offline NIC e-Invoice (`v1.1`) & e-Way Bill JSON Workflow (₹0 Cost):**
  - Export single or bulk **e-Invoice JSON** (`einvoice1.gst.gov.in`) and **e-Way Bill JSON** (`ewaybillgst.gov.in`) with zero paid GSP APIs and zero floating-point math (`ExactJsonNumber` straight from `int` paise/`Decimal`).
  - **Pre-Export Validator Dialog:** Catches blocking errors and warnings before saving — GSTIN state-code match (except `96` SEZ/export), HSN/SAC digit rules, `Doc Date ≤ today`, max `1000` items, `≤ 2 MB` payload, and e-Way Bill Part-A/Road/Rail/Air/Ship/distance checks.
  - **1-Click Import NIC Signed JSON:** Imports `AckNo`, `AckDt` (`DD/MM/YYYY`), `Irn`, `SignedQRCode`, and optional `EwbNo` / `EwbDt` / `EwbValidTill` directly into a dedicated `invoice_einvoice_meta` overlay table — **never** weakens `SIGNED` invoice immutability triggers.
- **Optional `e-Invoice (>₹5 Cr)` UI Toggle:** Persistent switch on **Invoices** (default **OFF**) keeps `< ₹5 Cr` businesses uncluttered by hiding IRN import, filters, and e-Invoice export actions while keeping **e-Way Bill JSON** export always accessible (applies over ₹50,000) and preserving QR rendering on existing e-Invoices.
- **Larger Scannable QR Code on PDF:** Upgraded the vector QR box to `94pt` for reliable scanning of `~760`-character NIC `SignedQRCode` JWTs, with **`Digitally Signed by NIC-IRP`**, `AckDt`, and optional e-Way Bill details.

### Fixed
- **5 NIC e-Invoice Schema (`v1.1`) Bugs:**
  - `AssAmt` vs `TotAmt` mismatch when `FWD`/`FRT > 0` (emitted as separate taxable charge line / `OthChrg` so `TotItemVal` balances exactly).
  - `DocDtls.No` normalized to uppercase, max 16 chars, matching `^([A-Z1-9]{1}[A-Z0-9/-]{0,15})$`.
  - `Pin` validated to `100000–999999` (never emits `0`; omits optional missing `BuyerDtls.Pin`; warns on missing Seller/Ship PIN).
  - Enforced `minLength: 3` on `LglNm`, `Addr1`, `Addr2`, `Loc`, `PrdDesc`, and `Unit` (removed `'-'` fallback; omits short `Addr2`).
  - Normalized `UQC` units against NIC Master Codes (`KG → KGS`, fallback `OTH`).
- **Home Dashboard Quick Actions:** Corrected shifted tab indices and added quick chips for **Letters** and **How to Use**.

### Improved
- Updated the in-app **User Guide** with the step-by-step free portal flow (`Validate → Export JSON → Portal Bulk Upload → Download Signed JSON → Import Back → Print`).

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
