import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import '../core/portal_bundle.dart';

class RemoteBundleFetchResult {
  const RemoteBundleFetchResult({
    required this.bundle,
    required this.didUpdate,
    required this.usedFallback,
    this.error,
  });

  final PortalBundle bundle;
  final bool didUpdate;
  final bool usedFallback;
  final String? error;
}

/// Loads remote-updatable portal selector/header/holiday bundles from a free
/// static CDN (Cloudflare Pages / GitHub Raw) with optional Ed25519 signature verification
/// and strict baseUrl host allowlisting.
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

  /// Fetches and validates a remote bundle, returning explicit outcome metadata
  /// so callers never mistake a fallback for a successful update.
  Future<RemoteBundleFetchResult> fetch({
    required String bundleUrl,
    required PortalBundle fallback,
    String? signatureUrl,
    String? ed25519PublicKeyBase64,
    Set<String>? allowedBaseUrlHosts,
  }) async {
    final uri = Uri.tryParse(bundleUrl.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return RemoteBundleFetchResult(
        bundle: fallback,
        didUpdate: false,
        usedFallback: true,
        error: 'Bundle URL must be a valid HTTPS URL.',
      );
    }
    try {
      final res = await _dio.get<String>(uri.toString());
      final rawJson = res.data;
      if (rawJson == null || rawJson.trim().isEmpty) {
        return RemoteBundleFetchResult(
          bundle: fallback,
          didUpdate: false,
          usedFallback: true,
          error: 'Remote bundle response was empty.',
        );
      }

      if (ed25519PublicKeyBase64 != null &&
          ed25519PublicKeyBase64.isNotEmpty) {
        final sigUri =
            signatureUrl == null ? null : Uri.tryParse(signatureUrl.trim());
        if (sigUri == null || sigUri.scheme != 'https' || sigUri.host.isEmpty) {
          return RemoteBundleFetchResult(
            bundle: fallback,
            didUpdate: false,
            usedFallback: true,
            error: 'Signature URL missing for signed bundle verification.',
          );
        }
        final sigRes = await _dio.get<String>(sigUri.toString());
        final sigB64 = sigRes.data?.trim() ?? '';
        final valid = await verifySignature(
          rawJson: rawJson,
          signatureBase64: sigB64,
          publicKeyBase64: ed25519PublicKeyBase64,
        );
        if (!valid) {
          return RemoteBundleFetchResult(
            bundle: fallback,
            didUpdate: false,
            usedFallback: true,
            error: 'Bundle signature verification failed.',
          );
        }
      }

      final candidate = PortalBundle.fromJsonString(rawJson);
      final baseUri = Uri.tryParse(candidate.baseUrl);
      if (baseUri == null || baseUri.scheme != 'https' || baseUri.host.isEmpty) {
        return RemoteBundleFetchResult(
          bundle: fallback,
          didUpdate: false,
          usedFallback: true,
          error: 'Bundle baseUrl must use HTTPS.',
        );
      }
      if (allowedBaseUrlHosts != null &&
          !allowedBaseUrlHosts
              .map((h) => h.toLowerCase())
              .contains(baseUri.host.toLowerCase())) {
        return RemoteBundleFetchResult(
          bundle: fallback,
          didUpdate: false,
          usedFallback: true,
          error: 'Bundle baseUrl host "${baseUri.host}" is not allowlisted.',
        );
      }
      if (candidate.bundleVersion < fallback.bundleVersion) {
        return RemoteBundleFetchResult(
          bundle: fallback,
          didUpdate: false,
          usedFallback: true,
          error: 'Remote bundle version (${candidate.bundleVersion}) is older than current (${fallback.bundleVersion}).',
        );
      }
      return RemoteBundleFetchResult(
        bundle: candidate,
        didUpdate: candidate.bundleVersion >= fallback.bundleVersion,
        usedFallback: false,
      );
    } catch (e) {
      return RemoteBundleFetchResult(
        bundle: fallback,
        didUpdate: false,
        usedFallback: true,
        error: 'Failed to load remote bundle: $e',
      );
    }
  }

  /// Convenience wrapper returning only the resulting [PortalBundle].
  Future<PortalBundle> fetchOrFallback({
    required String bundleUrl,
    required PortalBundle fallback,
    String? signatureUrl,
    String? ed25519PublicKeyBase64,
    Set<String>? allowedBaseUrlHosts,
  }) async =>
      (await fetch(
        bundleUrl: bundleUrl,
        fallback: fallback,
        signatureUrl: signatureUrl,
        ed25519PublicKeyBase64: ed25519PublicKeyBase64,
        allowedBaseUrlHosts: allowedBaseUrlHosts,
      ))
          .bundle;
}
