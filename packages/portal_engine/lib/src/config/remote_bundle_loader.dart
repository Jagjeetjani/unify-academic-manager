import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import '../core/portal_bundle.dart';

/// Loads remote-updatable portal selector/header/holiday bundles from a free
/// static CDN (Cloudflare Pages / GitHub Raw) with optional Ed25519 signature verification.
class RemoteBundleLoader {
  RemoteBundleLoader({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 10),
                responseType: ResponseType.plain,
              ),
            );

  final Dio _dio;

  /// Verifies an Ed25519 detached signature (Base64) against raw UTF-8 JSON bytes.
  static Future<bool> verifySignature({
    required String rawJson,
    required String signatureBase64,
    required String publicKeyBase64,
  }) async {
    try {
      final algorithm = Ed25519();
      final pubKey = SimplePublicKey(
        base64Decode(publicKeyBase64),
        type: KeyPairType.ed25519,
      );
      final sig = Signature(
        base64Decode(signatureBase64),
        publicKey: pubKey,
      );
      return algorithm.verify(utf8.encode(rawJson), signature: sig);
    } catch (_) {
      return false;
    }
  }

  /// Fetches a remote bundle over HTTPS only. Returns `fallback` on any error
  /// or if signature verification fails when [ed25519PublicKeyBase64] is supplied.
  Future<PortalBundle> fetchOrFallback({
    required String bundleUrl,
    required PortalBundle fallback,
    String? signatureUrl,
    String? ed25519PublicKeyBase64,
  }) async {
    final uri = Uri.tryParse(bundleUrl);
    if (uri == null || uri.scheme != 'https') return fallback;
    try {
      final res = await _dio.get<String>(bundleUrl);
      final rawJson = res.data;
      if (rawJson == null || rawJson.trim().isEmpty) return fallback;

      if (ed25519PublicKeyBase64 != null &&
          ed25519PublicKeyBase64.isNotEmpty) {
        if (signatureUrl == null || !signatureUrl.startsWith('https://')) {
          return fallback;
        }
        final sigRes = await _dio.get<String>(signatureUrl);
        final sigB64 = sigRes.data?.trim() ?? '';
        final valid = await verifySignature(
          rawJson: rawJson,
          signatureBase64: sigB64,
          publicKeyBase64: ed25519PublicKeyBase64,
        );
        if (!valid) return fallback;
      }

      final candidate = PortalBundle.fromJsonString(rawJson);
      if (!candidate.baseUrl.startsWith('https://')) return fallback;
      if (candidate.bundleVersion < fallback.bundleVersion) return fallback;
      return candidate;
    } catch (_) {
      return fallback;
    }
  }
}
