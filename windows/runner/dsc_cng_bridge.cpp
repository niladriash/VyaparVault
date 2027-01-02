#include "dsc_cng_bridge.h"

#include <windows.h>
#include <wincrypt.h>
#include <ncrypt.h>
#include <shlobj.h>

#include <algorithm>
#include <cstdint>
#include <iomanip>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

namespace {

// App-specific DPAPI entropy (not a secret on its own; binds blobs to this app).
constexpr const char* kDpapiEntropy = "GST_BILLING_SUITE_DEK_V1";

std::string BytesToHex(const BYTE* data, DWORD len) {
  std::ostringstream oss;
  oss << std::hex << std::uppercase << std::setfill('0');
  for (DWORD i = 0; i < len; ++i) {
    oss << std::setw(2) << static_cast<int>(data[i]);
  }
  return oss.str();
}

std::vector<BYTE> HexToBytes(const std::string& hex) {
  std::vector<BYTE> out;
  if (hex.size() % 2 != 0) return out;
  out.reserve(hex.size() / 2);
  try {
    for (size_t i = 0; i < hex.size(); i += 2) {
      out.push_back(static_cast<BYTE>(std::stoul(hex.substr(i, 2), nullptr, 16)));
    }
  } catch (...) {
    out.clear();
  }
  return out;
}

std::string WideToUtf8(const std::wstring& w) {
  if (w.empty()) return {};
  int len = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, nullptr, 0, nullptr, nullptr);
  if (len <= 1) return {};
  std::string out(len - 1, '\0');
  WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, out.data(), len, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty()) return {};
  int len = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, nullptr, 0);
  if (len <= 0) return {};
  std::wstring out(len, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, out.data(), len);
  return out;
}

int64_t FileTimeToUnixMs(const FILETIME& ft) {
  ULARGE_INTEGER uli;
  uli.LowPart = ft.dwLowDateTime;
  uli.HighPart = ft.dwHighDateTime;
  constexpr uint64_t kEpochDiff = 116444736000000000ULL;
  if (uli.QuadPart < kEpochDiff) return 0;
  return static_cast<int64_t>((uli.QuadPart - kEpochDiff) / 10000ULL);
}

std::string GetCertDisplayName(PCCERT_CONTEXT ctx, DWORD flags) {
  DWORD chars = CertGetNameStringW(ctx, CERT_NAME_SIMPLE_DISPLAY_TYPE, flags, nullptr, nullptr, 0);
  if (chars <= 1) return {};
  std::wstring buf(chars - 1, L'\0');
  CertGetNameStringW(ctx, CERT_NAME_SIMPLE_DISPLAY_TYPE, flags, nullptr, buf.data(), chars);
  return WideToUtf8(buf);
}

flutter::EncodableValue ListCertificates() {
  flutter::EncodableList list;
  HCERTSTORE store = CertOpenStore(
      CERT_STORE_PROV_SYSTEM_W, 0, NULL,
      CERT_SYSTEM_STORE_CURRENT_USER | CERT_STORE_READONLY_FLAG, L"MY");
  if (!store) return flutter::EncodableValue(list);

  FILETIME now_ft;
  GetSystemTimeAsFileTime(&now_ft);

  PCCERT_CONTEXT cert = nullptr;
  while ((cert = CertEnumCertificatesInStore(store, cert)) != nullptr) {
    // Skip expired or not-yet-valid certificates.
    if (CertVerifyTimeValidity(&now_ft, cert->pCertInfo) != 0) continue;

    // Require an associated private key (hardware token or software store).
    DWORD prov_size = 0;
    BOOL has_key =
        CertGetCertificateContextProperty(cert, CERT_KEY_PROV_INFO_PROP_ID, nullptr, &prov_size) ||
        CertGetCertificateContextProperty(cert, CERT_NCRYPT_KEY_HANDLE_PROP_ID, nullptr, &prov_size);
    if (!has_key) continue;

    // SHA-1 thumbprint
    BYTE hash[20] = {};
    DWORD hash_len = sizeof(hash);
    if (!CertGetCertificateContextProperty(cert, CERT_SHA1_HASH_PROP_ID, hash, &hash_len)) continue;

    // SubjectPublicKeyInfo DER (for independent public-key verification in Dart)
    DWORD spki_len = 0;
    std::vector<uint8_t> spki_der;
    if (CryptEncodeObjectEx(X509_ASN_ENCODING, X509_PUBLIC_KEY_INFO,
                            &cert->pCertInfo->SubjectPublicKeyInfo, 0, nullptr, nullptr, &spki_len)) {
      spki_der.resize(spki_len);
      if (!CryptEncodeObjectEx(X509_ASN_ENCODING, X509_PUBLIC_KEY_INFO,
                               &cert->pCertInfo->SubjectPublicKeyInfo, 0, nullptr, spki_der.data(), &spki_len)) {
        spki_der.clear();
      } else {
        spki_der.resize(spki_len);
      }
    }

    std::vector<uint8_t> cert_der(cert->pbCertEncoded, cert->pbCertEncoded + cert->cbCertEncoded);

    // Reverse serial number bytes to standard big-endian hex.
    std::vector<BYTE> serial_be(
        cert->pCertInfo->SerialNumber.pbData,
        cert->pCertInfo->SerialNumber.pbData + cert->pCertInfo->SerialNumber.cbData);
    std::reverse(serial_be.begin(), serial_be.end());

    flutter::EncodableMap item;
    item[flutter::EncodableValue("thumbprint")] = flutter::EncodableValue(BytesToHex(hash, hash_len));
    item[flutter::EncodableValue("subjectCn")] = flutter::EncodableValue(GetCertDisplayName(cert, 0));
    item[flutter::EncodableValue("issuerCn")] =
        flutter::EncodableValue(GetCertDisplayName(cert, CERT_NAME_ISSUER_FLAG));
    item[flutter::EncodableValue("serialHex")] =
        flutter::EncodableValue(BytesToHex(serial_be.data(), static_cast<DWORD>(serial_be.size())));
    item[flutter::EncodableValue("notAfterMs")] =
        flutter::EncodableValue(FileTimeToUnixMs(cert->pCertInfo->NotAfter));
    const char* alg_oid = cert->pCertInfo->SubjectPublicKeyInfo.Algorithm.pszObjId;
    item[flutter::EncodableValue("keyAlgOid")] =
        flutter::EncodableValue(std::string(alg_oid ? alg_oid : ""));
    item[flutter::EncodableValue("certDer")] = flutter::EncodableValue(cert_der);
    item[flutter::EncodableValue("spkiDer")] = flutter::EncodableValue(spki_der);
    list.push_back(flutter::EncodableValue(item));
  }

  CertCloseStore(store, 0);
  return flutter::EncodableValue(list);
}

bool SignDigestWithToken(const std::string& thumbprint_hex,
                         const std::vector<uint8_t>& sha256_digest,
                         std::vector<uint8_t>& out_sig,
                         std::string& out_error) {
  if (sha256_digest.size() != 32) {
    out_error = "Digest must be exactly 32 bytes (SHA-256).";
    return false;
  }

  std::vector<BYTE> thumb_bytes = HexToBytes(thumbprint_hex);
  if (thumb_bytes.size() != 20) {
    out_error = "Invalid certificate thumbprint.";
    return false;
  }

  HCERTSTORE store = CertOpenStore(
      CERT_STORE_PROV_SYSTEM_W, 0, NULL,
      CERT_SYSTEM_STORE_CURRENT_USER | CERT_STORE_READONLY_FLAG, L"MY");
  if (!store) {
    out_error = "Failed to open Windows MY certificate store.";
    return false;
  }

  CRYPT_HASH_BLOB blob{static_cast<DWORD>(thumb_bytes.size()), thumb_bytes.data()};
  PCCERT_CONTEXT cert = CertFindCertificateInStore(
      store, X509_ASN_ENCODING | PKCS_7_ASN_ENCODING, 0, CERT_FIND_SHA1_HASH, &blob, nullptr);
  if (!cert) {
    CertCloseStore(store, 0);
    out_error = "Certificate not found. Ensure eMudhra USB token is plugged in.";
    return false;
  }

  HCRYPTPROV_OR_NCRYPT_KEY_HANDLE key_handle = 0;
  DWORD key_spec = 0;
  BOOL caller_free = FALSE;

  BOOL acquired = CryptAcquireCertificatePrivateKey(
      cert,
      CRYPT_ACQUIRE_PREFER_NCRYPT_KEY_FLAG | CRYPT_ACQUIRE_ALLOW_NCRYPT_KEY_FLAG,
      nullptr, &key_handle, &key_spec, &caller_free);

  if (!acquired) {
    DWORD err = GetLastError();
    CertFreeCertificateContext(cert);
    CertCloseStore(store, 0);
    out_error = "CryptAcquireCertificatePrivateKey failed. Win32 error: " + std::to_string(err);
    return false;
  }

  bool ok = false;

  if (key_spec == CERT_NCRYPT_KEY_SPEC) {
    // --- PATH A: Modern CNG KSP (RSA-2048/4096 & ECDSA P-384) ---
    NCRYPT_KEY_HANDLE ncrypt_key = static_cast<NCRYPT_KEY_HANDLE>(key_handle);

    wchar_t alg_group[64] = {};
    DWORD alg_len = 0;
    NCryptGetProperty(ncrypt_key, NCRYPT_ALGORITHM_GROUP_PROPERTY,
                      reinterpret_cast<PBYTE>(alg_group), sizeof(alg_group), &alg_len, 0);

    bool is_rsa = (wcscmp(alg_group, NCRYPT_RSA_ALGORITHM_GROUP) == 0);
    BCRYPT_PKCS1_PADDING_INFO rsa_pad{BCRYPT_SHA256_ALGORITHM};
    void* pad_ptr = is_rsa ? static_cast<void*>(&rsa_pad) : nullptr;
    DWORD flags = is_rsa ? BCRYPT_PAD_PKCS1 : 0;

    DWORD sig_len = 0;
    SECURITY_STATUS st = NCryptSignHash(
        ncrypt_key, pad_ptr,
        const_cast<PBYTE>(sha256_digest.data()), static_cast<DWORD>(sha256_digest.size()),
        nullptr, 0, &sig_len, flags);

    if (st == ERROR_SUCCESS && sig_len > 0) {
      out_sig.resize(sig_len);
      st = NCryptSignHash(
          ncrypt_key, pad_ptr,
          const_cast<PBYTE>(sha256_digest.data()), static_cast<DWORD>(sha256_digest.size()),
          out_sig.data(), sig_len, &sig_len, flags);
      if (st == ERROR_SUCCESS) {
        out_sig.resize(sig_len);
        ok = true;
      }
    }
    if (!ok) {
      out_error = "NCryptSignHash failed (cancelled PIN or token error). Status: " + std::to_string(st);
    }
    if (caller_free) NCryptFreeObject(ncrypt_key);
  } else {
    // --- PATH B: Legacy CryptoAPI CSP (common on ePass2003 / ProxKey drivers) ---
    HCRYPTPROV csp = static_cast<HCRYPTPROV>(key_handle);
    HCRYPTHASH hhash = 0;
    if (CryptCreateHash(csp, CALG_SHA_256, 0, 0, &hhash)) {
      if (CryptSetHashParam(hhash, HP_HASHVAL, sha256_digest.data(), 0)) {
        DWORD sig_len = 0;
        if (CryptSignHashW(hhash, key_spec, nullptr, 0, nullptr, &sig_len) && sig_len > 0) {
          out_sig.resize(sig_len);
          if (CryptSignHashW(hhash, key_spec, nullptr, 0, out_sig.data(), &sig_len)) {
            out_sig.resize(sig_len);
            // CryptoAPI returns RSA signatures in little-endian; convert to big-endian for CMS/PDF.
            std::reverse(out_sig.begin(), out_sig.end());
            ok = true;
          }
        }
      }
      CryptDestroyHash(hhash);
    }
    if (!ok) {
      out_error = "CryptSignHash failed. Win32 error: " + std::to_string(GetLastError());
    }
    if (caller_free) CryptReleaseContext(csp, 0);
  }

  CertFreeCertificateContext(cert);
  CertCloseStore(store, 0);
  return ok;
}

bool DpapiTransform(bool protect, const std::vector<uint8_t>& input, std::vector<uint8_t>& output) {
  DATA_BLOB in_blob{static_cast<DWORD>(input.size()), const_cast<BYTE*>(input.data())};
  DATA_BLOB entropy{static_cast<DWORD>(strlen(kDpapiEntropy)),
                    reinterpret_cast<BYTE*>(const_cast<char*>(kDpapiEntropy))};
  DATA_BLOB out_blob{0, nullptr};

  BOOL res = protect
      ? CryptProtectData(&in_blob, L"GSTBillingDEK", &entropy, nullptr, nullptr,
                         CRYPTPROTECT_UI_FORBIDDEN, &out_blob)
      : CryptUnprotectData(&in_blob, nullptr, &entropy, nullptr, nullptr,
                           CRYPTPROTECT_UI_FORBIDDEN, &out_blob);

  if (!res) return false;
  output.assign(out_blob.pbData, out_blob.pbData + out_blob.cbData);
  SecureZeroMemory(out_blob.pbData, out_blob.cbData);
  LocalFree(out_blob.pbData);
  return true;
}

bool CopyFileToClipboardDrop(const std::string& utf8_path) {
  std::wstring wpath = Utf8ToWide(utf8_path);
  if (wpath.empty()) return false;

  // DROPFILES expects double-null-terminated wide string immediately after the header.
  const size_t bytes_needed = sizeof(DROPFILES) + (wpath.size() + 2) * sizeof(wchar_t);
  HGLOBAL hmem = GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, bytes_needed);
  if (!hmem) return false;

  void* ptr = GlobalLock(hmem);
  if (!ptr) {
    GlobalFree(hmem);
    return false;
  }

  auto* df = static_cast<DROPFILES*>(ptr);
  df->pFiles = sizeof(DROPFILES);
  df->fWide = TRUE;
  memcpy(static_cast<BYTE*>(ptr) + sizeof(DROPFILES), wpath.c_str(), wpath.size() * sizeof(wchar_t));
  GlobalUnlock(hmem);

  if (!OpenClipboard(nullptr)) {
    GlobalFree(hmem);
    return false;
  }
  EmptyClipboard();
  if (!SetClipboardData(CF_HDROP, hmem)) {
    CloseClipboard();
    GlobalFree(hmem);
    return false;
  }
  CloseClipboard();
  return true;
}

}  // namespace

DscCngBridge::DscCngBridge(flutter::BinaryMessenger* messenger, HWND hwnd)
    : state_(std::make_shared<SharedState>()) {
  state_->hwnd = hwnd;
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "gst_billing/dsc", &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) { HandleMethodCall(call, std::move(result)); });
}

DscCngBridge::~DscCngBridge() {
  state_->alive.store(false, std::memory_order_release);
  std::lock_guard<std::mutex> lock(state_->mutex);
  std::queue<std::function<void()>> empty;
  state_->pending.swap(empty);
  state_->hwnd = nullptr;
}

void DscCngBridge::DrainPendingResults() {
  std::queue<std::function<void()>> local;
  {
    std::lock_guard<std::mutex> lock(state_->mutex);
    local.swap(state_->pending);
  }
  while (!local.empty()) {
    auto fn = std::move(local.front());
    local.pop();
    if (fn) fn();
  }
}

void DscCngBridge::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto& method = call.method_name();

  if (method == "listCertificates") {
    result->Success(ListCertificates());
    return;
  }

  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  if (!args) {
    result->Error("BAD_ARGS", "Expected map arguments.");
    return;
  }

  if (method == "signDigest") {
    auto t_it = args->find(flutter::EncodableValue("thumbprint"));
    auto d_it = args->find(flutter::EncodableValue("digest"));
    if (t_it == args->end() || d_it == args->end()) {
      result->Error("BAD_ARGS", "Missing thumbprint or digest.");
      return;
    }
    const auto* thumb = std::get_if<std::string>(&t_it->second);
    const auto* digest = std::get_if<std::vector<uint8_t>>(&d_it->second);
    if (!thumb || !digest) {
      result->Error("BAD_ARGS", "Invalid argument types.");
      return;
    }

    // Run blocking hardware PIN / signing call off the UI thread, then marshal
    // MethodResult completion back onto the Flutter platform thread.
    std::string thumb_copy = *thumb;
    std::vector<uint8_t> digest_copy = *digest;
    auto shared_result = std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(std::move(result));
    auto state = state_;
    std::thread([thumb_copy = std::move(thumb_copy),
                 digest_copy = std::move(digest_copy),
                 shared_result = std::move(shared_result),
                 state = std::move(state)]() mutable {
      std::vector<uint8_t> sig;
      std::string err;
      const bool ok = SignDigestWithToken(thumb_copy, digest_copy, sig, err);
      if (!digest_copy.empty()) {
        SecureZeroMemory(digest_copy.data(), digest_copy.size());
      }
      HWND target = nullptr;
      {
        std::lock_guard<std::mutex> lock(state->mutex);
        if (!state->alive.load(std::memory_order_acquire)) {
          return;
        }
        state->pending.push(
            [ok, sig = std::move(sig), err = std::move(err),
             shared_result = std::move(shared_result)]() mutable {
              if (ok) {
                shared_result->Success(flutter::EncodableValue(sig));
              } else {
                shared_result->Error("SIGN_FAILED", err);
              }
            });
        target = state->hwnd;
      }
      if (target) {
        PostMessageW(target, DscCngBridge::kWmDscResult, 0, 0);
      }
    }).detach();
    return;
  }

  if (method == "dpapiProtect" || method == "dpapiUnprotect") {
    auto b_it = args->find(flutter::EncodableValue("bytes"));
    const auto* bytes = (b_it != args->end()) ? std::get_if<std::vector<uint8_t>>(&b_it->second) : nullptr;
    if (!bytes) {
      result->Error("BAD_ARGS", "Missing bytes.");
      return;
    }
    std::vector<uint8_t> out;
    if (DpapiTransform(method == "dpapiProtect", *bytes, out)) {
      result->Success(flutter::EncodableValue(out));
    } else {
      result->Error("DPAPI_FAILED", "Windows DPAPI operation failed.");
    }
    if (!out.empty()) {
      SecureZeroMemory(out.data(), out.size());
    }
    return;
  }

  if (method == "copyFileToClipboard") {
    auto p_it = args->find(flutter::EncodableValue("filePath"));
    const auto* path = (p_it != args->end()) ? std::get_if<std::string>(&p_it->second) : nullptr;
    if (!path) {
      result->Error("BAD_ARGS", "Missing filePath.");
      return;
    }
    result->Success(flutter::EncodableValue(CopyFileToClipboardDrop(*path)));
    return;
  }

  result->NotImplemented();
}
