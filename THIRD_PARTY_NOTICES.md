# Third-Party Notices

VyaparVault is licensed under the **Apache License, Version 2.0** (see [LICENSE](LICENSE)).
The following third-party libraries and components are used by VyaparVault under their own respective licenses:

| Component | License / Terms | Notes |
| :--- | :--- | :--- |
| **Flutter & Dart SDK** | BSD-3-Clause | UI framework and runtime by Google |
| **`syncfusion_flutter_pdf`** | Syncfusion Community / Commercial License | NOT covered by VyaparVault's Apache-2.0 license. Free under Syncfusion Community License eligibility terms; commercial use outside eligibility requires a Syncfusion license. See https://www.syncfusion.com/sales/communitylicense |
| **`SQLite3MultipleCiphers`** (via `sqlite3` native build hook) | MIT | AES-256 database encryption engine by Ulrich Telle |
| **`sqlite3` / `drift`** | MIT | Local SQLite bindings and typed database library |
| **`flutter_riverpod`** | MIT | State management |
| **`decimal`** | Apache-2.0 | Exact decimal arithmetic |
| **`cryptography`** | Apache-2.0 | PBKDF2-HMAC-SHA256, HKDF-SHA256, AES-256-GCM |
| **`printing` / `pdf`** | Apache-2.0 | Print preview and print spooling |
| **`flutter_secure_storage`** | BSD-3-Clause | OS keychain secret storage (Windows Credential Manager) |
| **`mailer`** | MIT | TLS SMTP email dispatch |
| **`share_plus`** | BSD-3-Clause | Platform share abstractions |
| **`file_picker`** | MIT | Native OS save/open file dialogs |
| **`excel`** | MIT | GSTR-1 `.xlsx` workbook export |
| **`uuid`** | MIT | UUID utilities |
| **`path` / `path_provider`** | BSD-3-Clause | Cross-platform path helpers |

Full license texts for bundled Flutter and Dart packages can be inspected inside the application under **Settings → Security & Appearance → Open-Source Licenses**.

## System Fonts Notice

On Windows, generated PDFs dynamically load the user's locally installed **Calibri** system font (`C:\Windows\Fonts\calibri.ttf` / `calibrib.ttf`) at runtime and fall back to PDF standard **Helvetica** when unavailable. No proprietary font files are bundled or redistributed in this repository.
