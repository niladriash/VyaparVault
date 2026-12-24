import 'dart:convert';

import 'package:flutter/services.dart';

import 'dsc_provider.dart';

/// Windows CNG / CryptoAPI implementation of [DscProvider] communicating with
/// `windows/runner/dsc_cng_bridge.cpp` over `MethodChannel('gst_billing/dsc')`.
final class WindowsDscProvider implements DscProvider {
  /// Creates a [WindowsDscProvider] backed by [channel].
  WindowsDscProvider({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  /// Native MethodChannel identifier shared with `DscCngBridge`.
  static const String channelName = 'gst_billing/dsc';

  final MethodChannel _channel;

  @override
  bool get isSupported => true;

  @override
  Future<List<DscCertificate>> listCertificates() async {
    final List<Object?> raw =
        await _channel.invokeMethod<List<Object?>>('listCertificates') ??
        const <Object?>[];
    final List<DscCertificate> certs = <DscCertificate>[];
    for (final Object? entry in raw) {
      if (entry is! Map<Object?, Object?>) {
        continue;
      }
      final String thumbprint = entry['thumbprint'] as String? ?? '';
      final String subjectCn = entry['subjectCn'] as String? ?? '';
      final String serialHex = entry['serialHex'] as String? ?? '';
      final int notAfterMs = entry['notAfterMs'] as int? ?? 0;
      final Uint8List spkiDer =
          entry['spkiDer'] as Uint8List? ?? Uint8List(0);
      final Uint8List? certDer = entry['certDer'] as Uint8List?;
      certs.add(
        DscCertificate(
          thumbprint: thumbprint,
          subjectCommonName: subjectCn,
          serialNumber: serialHex,
          spkiBase64: base64Encode(spkiDer),
          notAfterUtc: DateTime.fromMillisecondsSinceEpoch(
            notAfterMs,
            isUtc: true,
          ),
          certDer: certDer,
        ),
      );
    }
    return certs;
  }

  @override
  Future<Uint8List> signDigest({
    required String thumbprint,
    required Uint8List digest,
  }) async {
    if (digest.length != 32) {
      throw ArgumentError.value(
        digest.length,
        'digest',
        'SHA-256 digest must be exactly 32 bytes.',
      );
    }
    final Uint8List? signature = await _channel.invokeMethod<Uint8List>(
      'signDigest',
      <String, Object>{'thumbprint': thumbprint, 'digest': digest},
    );
    if (signature == null || signature.isEmpty) {
      throw StateError('Windows DSC bridge returned an empty signature.');
    }
    return signature;
  }

  /// Protects [bytes] using Windows DPAPI (`CRYPTPROTECT_UI_FORBIDDEN`).
  Future<Uint8List> dpapiProtect(Uint8List bytes) async {
    final Uint8List? protectedBytes = await _channel.invokeMethod<Uint8List>(
      'dpapiProtect',
      <String, Object>{'bytes': bytes},
    );
    if (protectedBytes == null) {
      throw StateError('Windows DPAPI protect returned null.');
    }
    return protectedBytes;
  }

  /// Unprotects [bytes] previously encrypted by [dpapiProtect].
  Future<Uint8List> dpapiUnprotect(Uint8List bytes) async {
    final Uint8List? plain = await _channel.invokeMethod<Uint8List>(
      'dpapiUnprotect',
      <String, Object>{'bytes': bytes},
    );
    if (plain == null) {
      throw StateError('Windows DPAPI unprotect returned null.');
    }
    return plain;
  }

  /// Copies [filePath] onto the Windows clipboard as a `CF_HDROP` file object.
  Future<bool> copyFileToClipboard(String filePath) async =>
      await _channel.invokeMethod<bool>(
        'copyFileToClipboard',
        <String, Object>{'filePath': filePath},
      ) ??
      false;
}
