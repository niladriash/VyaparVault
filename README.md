# VyaparVault

[![License: Apache-2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)
[![Website](https://img.shields.io/badge/Website-VyaparVault-2563eb.svg)](https://niladriash.github.io/VyaparVault/)

**Offline-First Encrypted GST Billing for Windows**

VyaparVault is a privacy-first, desktop GST Tax Invoice application built with **Flutter**, **Riverpod**, and **AES-256 encrypted SQLite (`SQLite3MultipleCiphers`)**. Designed for Indian B2B, industrial, and railway suppliers, it enforces exact integer-paise/`Decimal` tax calculations, exact A4 invoice PDF generation, **optional** hardware eMudhra USB DSC signing, direct TLS SMTP & WhatsApp dispatch, encrypted `.gstbak` backups, monthly GSTR-1 `.xlsx` exports, and opt-in zero-knowledge E2EE cloud sync.

---

## Key Features

- **Exact GST Math Engine (Zero Floating-Point)**
  - Pure `int` paise, `BigInt`, and `Decimal` arithmetic (`ROUND_HALF_UP`).
  - Complete catalog of all 38 GST state codes (`01`–`38`) with legacy code tracking (`25`, `28`).
  - 15-character GSTIN validation (format + state code + official mod-36 check digit), PAN, IFSC, email, and Indian mobile validation.
  - Indian digit grouping (`1,75,500.00`) and Lakh/Crore words for net amount, unit rates, and quantities.
  - Per-unit or flat Forwarding (`FWD`), Freight (`FRT`), auto-detected `IGST` vs `CGST + SGST` with manual override.
- **Multi-Company & Master Data Management**
  - Manage multiple seller profiles with an active company switcher in the app bar.
  - Isolated per-company or shared (`NULL`-scoped) Receiver/Consignee parties and Product catalogs.
  - Consignee → `default_receiver_id` auto-fill link for fast repeat invoicing.
  - Atomic financial-year invoice series numbering with optional per-device series tag (prevents offline collisions).
- **Exact A4 Tax Invoice PDF & Optional Digital Signing**
  - Reproduces a crisp 7-band B2B A4 GST Tax Invoice (`210mm × 297mm`, black ink on white paper regardless of UI theme).
  - **Download unsigned PDFs anytime** — digital signing is strictly optional and at the user's discretion.
  - **Optional eMudhra USB DSC signing** via native Windows CNG/CryptoAPI C++ bridge (`ncrypt.h` / `wincrypt.h`) supporting RSA-2048/4096 and ECDSA P-384 with background worker threading (never freezes UI during OS PIN dialog).
  - Optional RFC 3161 TSA timestamp server support and visible signature box inside the signatory block.
  - Immutable `SIGNED` invoices enforced at **UI**, **repository**, and **SQLite trigger** levels with frozen seller/receiver/consignee JSON snapshots.
- **In-App Dispatch, Backups & GSTR-1 Export**
  - **Email:** Direct TLS SMTP (`mailer`, `allowInsecure: false`, `ignoreBadCertificate: false`) with App Passwords stored exclusively in Windows Credential Manager (`flutter_secure_storage`).
  - **WhatsApp:** Stages the PDF via native Windows `CF_HDROP` clipboard drop and launches `https://wa.me/91<phone>?text=...` for one-paste sharing.
  - **Encrypted Backups & Restore:** AES-256-GCM + PBKDF2-HMAC-SHA256 `.gstbak` export and one-click verified restore (saves a safety snapshot before swapping the DB atomically).
  - **Official Company Letterhead (Modern & Professional):** Rich-text editor (bold, italic, underline, headings, lists), `Pick Party` autofill, unselectable watermark, multi-page pagination, unsigned download for manual sign/stamp, or optional eMudhra USB DSC signing.
  - **GSTR-1 Export:** Monthly `B2B` and `HSN` summary `.xlsx` workbook generation.
  - **Free Offline NIC e-Invoice (`v1.1`) & e-Way Bill JSON:** Single and bulk export for manual government portal upload (`einvoice1.gst.gov.in` & `ewaybillgst.gov.in`) with zero paid GSP APIs, schema-checked pre-export validator, exact decimal serialization, and 1-click **Import Signed JSON** stored in an immutable overlay table (`invoice_einvoice_meta`). Renders a `94pt` vector QR code (`Digitally Signed by NIC-IRP` + `AckDt`) on PDFs. Gated behind an optional **`e-Invoice (>₹5 Cr)`** toggle (default OFF; e-Way Bill stays always accessible).
- **Zero-Knowledge Google Sign-In, Recovery & Multi-Device Cloud Sync (Opt-In)**
  - **Guest (Offline) Mode:** No Google account required — run 100% offline with local encrypted SQLite.
  - **Google Sign-Up / Link (OAuth 2.0 + PKCE):** Windows RFC 8252 loopback flow storing tokens exclusively in Windows Credential Manager (`flutter_secure_storage`) with least-privilege `drive.appdata` scope (hidden app-private folder only — cannot read personal Drive files).
  - **Always Encrypted (AES-256-GCM):** Sync deltas, signed PDF blobs, and the wrapped DEK recovery file are encrypted client-side before leaving the device. Neither Google nor the maintainer can view your data.
  - **Recovery-Key Password Reset:** Links a one-time 24-char CSPRNG Recovery Key (never stored or uploaded) so **"Forgot password? Reset with Google"** verifies account ownership + Recovery Key to restore access to the exact same Master DEK with zero data loss.
  - **Pluggable Providers:** `GoogleDriveSyncProvider`, `WebDavSyncProvider` (Nextcloud), `S3SyncProvider` (Cloudflare R2 / Backblaze B2), and `LocalNoopSyncProvider` behind `CloudSyncProvider` for seamless future mobile (Android) sync.
  - Strict conflict policy: `SIGNED` invoices are append-only and never overwritten; master records resolve via Last-Write-Wins (`updated_at_utc`) with conflicts logged in the append-only SHA-256 audit chain.
- **Zero-Knowledge Google Sync:** Optional Google Drive `appDataFolder` sync with `drive.appdata` least-privilege scope, client-side AES-256-GCM encryption, and Recovery-Key password reset. No Google OAuth secrets are committed to source control (injected via `--dart-define` or user-configured in Windows Credential Manager).
- **Modern Adaptive UI**
  - Material 3 Light, Dark, and System themes (defaults to system preference, persisted in `device_meta.theme_mode`).
  - Zero hardcoded colors in UI widgets; all surfaces consume `ColorScheme` tokens.

---

## Architecture

VyaparVault uses a clean, modular, feature-and-layer architecture with OS-specific APIs isolated behind Dart interfaces so future platforms (Linux, Android) plug in without refactoring domain or UI logic.

```mermaid
flowchart TD
    UI["Presentation Layer<br/>(Auth, Invoices, Companies, Parties, Products, Settings)"]
    State["Application / State Layer<br/>(Riverpod Notifiers & Providers)"]
    Domain["Pure Domain Engine<br/>(GstCalculator, IndianCurrency, IndianWords, Validators, UuidV7)"]
    Security["Security Core<br/>(CryptoService, AuthService, SessionGuard, AuthMethod)"]
    Data["Data Layer<br/>(Drift AppDatabase + Triggers + Sync-Ready Repositories)"]
    DB["SQLite3MultipleCiphers<br/>(AES-256-CBC + HMAC-SHA512)"]
    Services["Service Layer<br/>(PdfInvoiceBuilder, PdfExportService, PdfSignerService, Email, WhatsApp, Backup, GSTR-1, SyncEngine)"]
    Adapters["Platform Adapters<br/>(WindowsDscProvider, WindowsShareProvider, GoogleOAuth/Drive, WebDAV, S3)"]
    Native["Windows Native Runner<br/>(dsc_cng_bridge.cpp: CNG/CryptoAPI, DPAPI, CF_HDROP)"]

    UI --> State
    State --> Domain
    State --> Security
    State --> Data
    State --> Services
    Data --> DB
    Services --> Domain
    Services --> Data
    Services --> Adapters
    Adapters --> Native
```

### Layer Breakdown

```text
lib/
├── main.dart                     # App entrypoint (ProviderScope)
├── app.dart                      # Root MaterialApp, Light/Dark theme, AuthGate
├── core/
│   ├── constants/
│   │   ├── app_brand.dart        # Centralized VyaparVault brand metadata
│   │   └── indian_states.dart    # All 38 GST state codes (01–38)
│   ├── security/
│   │   ├── auth_config_store.dart# OS keychain store + SQLite mirror
│   │   ├── auth_method.dart      # Pluggable auth strategy interface
│   │   ├── auth_service.dart     # Mode A password auth + exponential lockout
│   │   ├── crypto_service.dart   # PBKDF2-HMAC-SHA256, AES-256-GCM DEK wrapping
│   │   └── session_guard.dart    # Idle auto-lock & in-memory DEK zeroing
│   ├── theme/
│   │   ├── app_theme.dart        # Material 3 Light & Dark ThemeData
│   │   └── theme_mode_provider.dart
│   └── utils/
│       ├── gst_calculator.dart   # Exact Decimal/paise GST computation
│       ├── indian_currency.dart  # Indian digit grouping & rounding
│       ├── indian_words.dart     # Lakh/Crore currency, rate, and qty words
│       ├── uuid_v7.dart          # RFC 9562 time-ordered CSPRNG UUIDv7
│       └── validators.dart       # GSTIN mod-36, PAN, IFSC, email, phone, filename sanitizer
├── data/
│   ├── db/
│   │   ├── app_database.dart     # Encrypted Drift database & migrations
│   │   ├── tables.dart           # Static DDL for 10 sync-ready tables
│   │   └── triggers.dart         # Immutability triggers (SIGNED invoices & audit_logs)
│   ├── models/                   # Immutable record DTOs with toJson/toInvoiceSnapshot
│   └── repositories/             # Company, Party, Product, Invoice, Audit, SyncOutbox
├── services/
│   ├── dsc/                      # DscProvider, WindowsDscProvider, UnsupportedDscProvider
│   ├── pdf/                      # PdfInvoiceBuilder, PdfExportService, PdfSignerService
│   ├── dispatch/                 # EmailService, ShareProvider, WindowsShareProvider, WhatsAppService
│   ├── export/                   # BackupService (.gstbak), GstrExportService (.xlsx), NIC e-Invoice/e-Way Bill JSON, Validator & Importer
│   ├── google/                   # GoogleOAuthClient, WindowsGoogleOAuthService (PKCE loopback)
│   └── sync/                     # CloudSyncProvider, SyncCrypto, SyncEngine, Google Drive, WebDAV, S3/R2
└── features/
    ├── auth/                     # First-run setup (Guest/Google), Login, Recovery-Key Reset, AuthController
    ├── workspace/                # AppShell (NavigationRail + Company switcher), SmtpSecretStore
    ├── companies/                # Multi-company CRUD + SMTP settings
    ├── parties/                  # Receiver/Consignee CRUD + default receiver link
    ├── products/                 # Product catalog CRUD (exact integer paise)
    ├── invoices/                 # Invoice list, builder, print preview, optional DSC sign
    └── settings/                 # Security & theme settings, Backup/GSTR-1, Cloud Sync

windows/runner/
└── dsc_cng_bridge.{h,cpp}        # Native Windows CNG/CryptoAPI, DPAPI & CF_HDROP bridge

packaging/windows/
└── installer.iss                 # Inno Setup 6 single-file Windows x64 installer script
```

---

## Security Model

| Layer | Control |
| :--- | :--- |
| **Database at Rest** | `SQLite3MultipleCiphers` configured with `sqlcipher` v4 scheme (AES-256-CBC + HMAC-SHA512), keyed by a random 256-bit Master DEK. First 16 bytes never contain plaintext `SQLite format 3`. |
| **Authentication** | Password policy (≥ 10 chars), PBKDF2-HMAC-SHA256 (`600,000` iterations) + 32-byte random salt, constant-time verifier check, AES-256-GCM DEK wrapping, persisted exponential lockout (`5 failures → 30s`, `10+ → 5m`). |
| **Session Hygiene** | Configurable idle auto-lock (default 15m). Locking or disposing `SessionGuard` overwrites the in-memory Master DEK buffer with zeros. |
| **Secrets Storage** | SMTP App Passwords, auth envelopes, and cloud sync tokens are stored exclusively in OS keychain (`flutter_secure_storage` / Windows Credential Manager) — never in SQLite or `sync_outbox`. |
| **Immutability** | `SIGNED` invoices and their line items are blocked from `INSERT`/`UPDATE`/`DELETE` by both repository guards and SQLite `BEFORE` triggers. |
| **Audit Trail** | Append-only `audit_logs` table with SHA-256 hash chaining (`prev_hash → row_hash`), protected by DB triggers and verifiable via `AuditRepo.verifyChain()`. |
| **File Safety** | All exported/signed invoice filenames pass through `Validators.sanitizeInvoiceFilename` to block path traversal (`..`, `/`, `\`), reserved chars, and Windows device names (`CON`, `LPT1`, etc.). |
| **SQL Safety** | All DDL statements are compile-time constants; all DML queries use Drift parameterized `Variable` bindings. |
| **Zero-Knowledge Sync** | Sync Key derived via HKDF-SHA256 from Master DEK; all deltas and PDF blobs are encrypted client-side with AES-256-GCM before leaving the device over strict HTTPS. |
| **Backups** | `.gstbak` containers use AES-256-GCM + PBKDF2-HMAC-SHA256, verified by SHA-256 before atomic rename restore. |

---

## Tech Stack

- **Framework:** Flutter (Windows Desktop), Dart
- **State Management:** `flutter_riverpod`
- **Database:** `drift` + `sqlite3` (native build hooks with `source: sqlite3mc`)
- **Currency & Tax Math:** `decimal` + integer paise (`int`/`BigInt`)
- **PDF & Printing:** `syncfusion_flutter_pdf` (`IPdfExternalSigner`) + `printing`
- **Cryptography & Storage:** `cryptography`, `flutter_secure_storage`
- **Dispatch & Export:** `mailer`, `share_plus`, `file_picker`, `excel`
- **Native Windows Bridge:** C++ (`crypt32`, `ncrypt`, `CF_HDROP` clipboard)

---

## Getting Started (Windows)

### Prerequisites
- Flutter SDK (stable) with Windows desktop support enabled
- Visual Studio 2022+ with **Desktop development with C++** workload
- **Windows Developer Mode** enabled (`start ms-settings:developers`) for plugin symlinks
- *(Optional, for installer packaging)* [Inno Setup 6](https://jrsoftware.org/isinfo.php)

### Run Locally

```powershell
git clone https://github.com/niladriash/VyaparVault.git
cd VyaparVault
flutter pub get
flutter run -d windows
```

### Verify Quality Gates

```powershell
flutter analyze --fatal-infos --fatal-warnings
flutter test --coverage
flutter build windows --debug
```

### Build Obfuscated Release & Installer

```powershell
flutter build windows --release --obfuscate --split-debug-info=build/symbols/windows
"C:\Program Files (x86)\Inno Setup 6\ISCC.exe" packaging\windows\installer.iss
```

The installer outputs to `dist\windows\VyaparVaultSetup_v1.7.1_x64.exe`.

> **Note:** On uninstall, encrypted databases and signed PDF artifacts are intentionally preserved so financial records are never accidentally deleted.

---

## Important Notes

- **Optional Digital Signing:** Invoices can always be downloaded, printed, emailed, or shared on WhatsApp **without** a digital signature. Connecting an eMudhra USB token is strictly optional.
- **Hardware Token Verification:** For final production validation of signed PDFs, verify the signed output in Adobe Acrobat Reader to confirm the green **"Signature Valid"** badge using your enrolled Class 3 DSC token.
- **Platform Roadmap:** Windows (`.exe`) is the active target. OS-specific boundaries (`DscProvider`, `ShareProvider`, `CloudSyncProvider`) are already decoupled to support future Linux (`.AppImage`/`.deb` + PKCS#11) and Android (`.apk` + biometric auth) builds.
- **Notice:** `VyaparVault` relies on `syncfusion_flutter_pdf` and `SQLite3MultipleCiphers`; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for details.

---

## Author

Created and maintained by **Niladri Ash** ([@niladriash](https://github.com/niladriash)) — Cyber Security Enthusiast.

---

## License

```text
Copyright 2026 Niladri Ash (@niladriash)

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
```

See [LICENSE](LICENSE) for the full Apache-2.0 text.
Third-party dependency licenses (including `syncfusion_flutter_pdf` and `SQLite3MultipleCiphers`) are documented in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and viewable in-app under **Settings → Security & Appearance → Open-Source Licenses**.
