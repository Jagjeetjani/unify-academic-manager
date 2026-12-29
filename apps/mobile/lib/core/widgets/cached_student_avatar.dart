import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';

/// Shared memoized student profile avatar preventing inline `base64Decode`
/// work and texture flicker across `build()` calls, tab switches, and 3D flips.
class CachedStudentAvatar extends StatefulWidget {
  const CachedStudentAvatar({
    super.key,
    required this.name,
    this.photoBase64 = '',
    this.photoUrl = '',
    this.size = 44,
    this.fallbackBgColor = const Color(0x28FFFFFF),
    this.fontSize = 15,
  });

  final String name;
  final String photoBase64;
  final String photoUrl;
  final double size;
  final Color fallbackBgColor;
  final double fontSize;

  static const int _maxCacheEntries = 8;
  static final Map<String, MemoryImage> _memoryCache = {};

  /// Returns a stable memoized [MemoryImage] for [rawBase64], decoding once.
  static MemoryImage? imageProviderForBase64(String rawBase64) {
    final trimmed = rawBase64.trim();
    if (trimmed.isEmpty) return null;
    final cached = _memoryCache[trimmed];
    if (cached != null) return cached;
    try {
      final cleaned = trimmed.contains(',') ? trimmed.split(',').last : trimmed;
      final Uint8List bytes = base64Decode(cleaned);
      if (bytes.isEmpty) return null;
      if (_memoryCache.length >= _maxCacheEntries) {
        _memoryCache.remove(_memoryCache.keys.first);
      }
      final provider = MemoryImage(bytes);
      _memoryCache[trimmed] = provider;
      return provider;
    } catch (_) {
      return null;
    }
  }

  /// Idempotently precaches a student photo into Flutter's [ImageCache].
  static void precachePhoto(
    BuildContext context, {
    String photoBase64 = '',
    String photoUrl = '',
  }) {
    final mem = imageProviderForBase64(photoBase64);
    if (mem != null) {
      precacheImage(mem, context);
      return;
    }
    final url = photoUrl.trim();
    if (url.startsWith('https://')) {
      precacheImage(NetworkImage(url), context);
    }
  }

  /// Clears cached providers (useful on sign-out / tests).
  @visibleForTesting
  static void clearCache() => _memoryCache.clear();

  @visibleForTesting
  static int get cacheEntryCount => _memoryCache.length;

  @override
  State<CachedStudentAvatar> createState() => _CachedStudentAvatarState();
}

class _CachedStudentAvatarState extends State<CachedStudentAvatar> {
  ImageProvider? _provider;
  String _lastBase64 = '';
  String _lastUrl = '';

  @override
  void initState() {
    super.initState();
    _syncProvider();
  }

  @override
  void didUpdateWidget(covariant CachedStudentAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.photoBase64 != _lastBase64 || widget.photoUrl != _lastUrl) {
      _syncProvider();
    }
  }

  void _syncProvider() {
    _lastBase64 = widget.photoBase64;
    _lastUrl = widget.photoUrl;
    final mem = CachedStudentAvatar.imageProviderForBase64(widget.photoBase64);
    if (mem != null) {
      _provider = mem;
      return;
    }
    final url = widget.photoUrl.trim();
    if (url.startsWith('https://')) {
      _provider = NetworkImage(url);
      return;
    }
    _provider = null;
  }

  String _initials() {
    final parts = widget.name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'CU';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Widget _fallback() => CircleAvatar(
        radius: widget.size / 2,
        backgroundColor: widget.fallbackBgColor,
        child: Text(
          _initials(),
          style: TextStyle(
            color: Colors.white,
            fontSize: widget.fontSize,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    if (provider == null) return _fallback();
    return RepaintBoundary(
      child: ClipOval(
        child: Image(
          image: provider,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => _fallback(),
        ),
      ),
    );
  }
}
