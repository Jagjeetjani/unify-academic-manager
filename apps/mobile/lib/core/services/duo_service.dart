import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'duo_engine.dart';
import 'firebase_bootstrap.dart';

class DuoException implements Exception {
  const DuoException(this.message);
  final String message;

  @override
  String toString() => message;
}

class DuoPairingCode {
  const DuoPairingCode({required this.code, required this.expiresAt});
  final String code;
  final DateTime expiresAt;

  bool isExpiredAt(DateTime now) => !expiresAt.isAfter(now);
}

/// Persisted & in-memory Duo Mode v2 state (cached in `.unify_duo_cache.json`).
class DuoLinkState {
  const DuoLinkState({
    this.userKey = '',
    this.duoId,
    this.partnerKey,
    this.myProfile,
    this.partnerProfile,
    this.lastSyncedAt,
    this.activeCode,
    this.activeCodeExpiresAt,
    this.latestPing,
    this.focusSession,
    this.seenPingId,
    this.lastPingSentAt,
  });

  final String userKey;
  final String? duoId;
  final String? partnerKey;
  final DuoMemberProfile? myProfile;
  final DuoMemberProfile? partnerProfile;
  final DateTime? lastSyncedAt;
  final String? activeCode;
  final DateTime? activeCodeExpiresAt;
  final DuoPing? latestPing;
  final DuoFocusSession? focusSession;
  final String? seenPingId;
  final DateTime? lastPingSentAt;

  bool get isPaired =>
      duoId != null &&
      duoId!.isNotEmpty &&
      partnerKey != null &&
      partnerKey!.isNotEmpty &&
      partnerProfile != null;

  DuoPairingCode? get validActiveCode {
    if (activeCode == null ||
        activeCode!.length != 6 ||
        activeCodeExpiresAt == null) {
      return null;
    }
    final pc = DuoPairingCode(code: activeCode!, expiresAt: activeCodeExpiresAt!);
    return pc.isExpiredAt(DateTime.now()) ? null : pc;
  }

  /// Returns an incoming fresh (<15m) ping that has not been dismissed/seen yet.
  DuoPing? activeIncomingPingAt(DateTime now) {
    final p = latestPing;
    if (p == null) return null;
    if (!p.isIncomingFor(userKey)) return null;
    if (!p.isFreshAt(now)) return null;
    if (p.isAcknowledgedBy(userKey) || seenPingId == p.id) return null;
    return p;
  }

  DuoLinkState copyWith({
    String? userKey,
    String? duoId,
    String? partnerKey,
    DuoMemberProfile? myProfile,
    DuoMemberProfile? partnerProfile,
    DateTime? lastSyncedAt,
    String? activeCode,
    DateTime? activeCodeExpiresAt,
    DuoPing? latestPing,
    bool clearLatestPing = false,
    DuoFocusSession? focusSession,
    bool clearFocusSession = false,
    String? seenPingId,
    DateTime? lastPingSentAt,
  }) =>
      DuoLinkState(
        userKey: userKey ?? this.userKey,
        duoId: duoId ?? this.duoId,
        partnerKey: partnerKey ?? this.partnerKey,
        myProfile: myProfile ?? this.myProfile,
        partnerProfile: partnerProfile ?? this.partnerProfile,
        lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
        activeCode: activeCode ?? this.activeCode,
        activeCodeExpiresAt: activeCodeExpiresAt ?? this.activeCodeExpiresAt,
        latestPing: clearLatestPing ? null : (latestPing ?? this.latestPing),
        focusSession:
            clearFocusSession ? null : (focusSession ?? this.focusSession),
        seenPingId: seenPingId ?? this.seenPingId,
        lastPingSentAt: lastPingSentAt ?? this.lastPingSentAt,
      );

  Map<String, dynamic> toCacheJson() => {
        'userKey': userKey,
        if (duoId != null) 'duoId': duoId,
        if (partnerKey != null) 'partnerKey': partnerKey,
        if (myProfile != null) 'myProfile': myProfile!.toCacheJson(),
        if (partnerProfile != null)
          'partnerProfile': partnerProfile!.toCacheJson(),
        if (lastSyncedAt != null)
          'lastSyncedAtIso': lastSyncedAt!.toIso8601String(),
        if (activeCode != null) 'activeCode': activeCode,
        if (activeCodeExpiresAt != null)
          'activeCodeExpiresAtIso': activeCodeExpiresAt!.toIso8601String(),
        if (latestPing != null) 'latestPing': latestPing!.toFirestoreMap(),
        if (focusSession != null) 'focusSession': focusSession!.toFirestoreMap(),
        if (seenPingId != null) 'seenPingId': seenPingId,
        if (lastPingSentAt != null)
          'lastPingSentAtIso': lastPingSentAt!.toIso8601String(),
      };

  static DuoLinkState? tryParseCache(
    String raw, {
    required String expectedUserKey,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return null;
      final cachedKey = decoded['userKey']?.toString() ?? '';
      // Strictly isolate cache by hashed userKey so switching accounts on a
      // shared phone never leaks a previous user's Duo.
      if (cachedKey != expectedUserKey) return null;
      final partnerKey = decoded['partnerKey']?.toString();
      final myMap = decoded['myProfile'];
      final partnerMap = decoded['partnerProfile'];
      final pingMap = decoded['latestPing'];
      final focusMap = decoded['focusSession'];
      return DuoLinkState(
        userKey: cachedKey,
        duoId: decoded['duoId']?.toString(),
        partnerKey: partnerKey,
        myProfile: myMap is Map
            ? DuoMemberProfile.fromMap(
                Map<String, dynamic>.from(
                  myMap.map((k, v) => MapEntry(k.toString(), v)),
                ),
                userKey: cachedKey,
              )
            : null,
        partnerProfile: partnerMap is Map && partnerKey != null
            ? DuoMemberProfile.fromMap(
                Map<String, dynamic>.from(
                  partnerMap.map((k, v) => MapEntry(k.toString(), v)),
                ),
                userKey: partnerKey,
              )
            : null,
        lastSyncedAt: decoded['lastSyncedAtIso'] is String
            ? DateTime.tryParse(decoded['lastSyncedAtIso'] as String)
            : null,
        activeCode: decoded['activeCode']?.toString(),
        activeCodeExpiresAt: decoded['activeCodeExpiresAtIso'] is String
            ? DateTime.tryParse(decoded['activeCodeExpiresAtIso'] as String)
            : null,
        latestPing: pingMap is Map
            ? DuoPing.fromMap(
                Map<String, dynamic>.from(
                  pingMap.map((k, v) => MapEntry(k.toString(), v)),
                ),
              )
            : null,
        focusSession: focusMap is Map
            ? DuoFocusSession.fromMap(
                Map<String, dynamic>.from(
                  focusMap.map((k, v) => MapEntry(k.toString(), v)),
                ),
              )
            : null,
        seenPingId: decoded['seenPingId']?.toString(),
        lastPingSentAt: decoded['lastPingSentAtIso'] is String
            ? DateTime.tryParse(decoded['lastPingSentAtIso'] as String)
            : null,
      );
    } catch (_) {
      return null;
    }
  }
}

class DuoRemoteLink {
  const DuoRemoteLink({required this.duoId, required this.partnerKey});
  final String duoId;
  final String partnerKey;
}

class DuoRemoteDoc {
  const DuoRemoteDoc({
    required this.duoId,
    required this.memberKeys,
    required this.members,
    this.latestPing,
    this.focusSession,
  });

  final String duoId;
  final List<String> memberKeys;
  final Map<String, DuoMemberProfile> members;
  final DuoPing? latestPing;
  final DuoFocusSession? focusSession;
}

/// Abstract backend so unit tests verify transactions, 1-to-1 lock, hash-gated
/// writes, privacy stripping, ping cooldowns, focus sessions, and logout
/// isolation without touching live Firestore.
abstract class DuoRemoteBackend {
  Future<DuoRemoteLink?> getLink(String userKey);
  Future<DuoRemoteDoc?> getDuo(String duoId);
  Future<void> updateMemberInDuo(
    String duoId,
    String userKey,
    DuoMemberProfile profile,
  );
  Future<void> updateLatestPing(String duoId, DuoPing ping) async {}
  Future<void> updateFocusSession(String duoId, DuoFocusSession session) async {}
  Stream<DuoRemoteDoc?>? watchDuo(String duoId) => null;
  Future<DuoPairingCode> createPairCode(
    String userKey,
    DuoMemberProfile profile,
  );
  Future<DuoRemoteDoc> redeemPairCode(
    String code,
    String myKey,
    DuoMemberProfile myProfile,
  );
  Future<void> unlinkDuo(String myKey);
}

class FirestoreDuoBackend implements DuoRemoteBackend {
  FirestoreDuoBackend({FirebaseFirestore? firestore}) : _fsOverride = firestore;

  final FirebaseFirestore? _fsOverride;

  FirebaseFirestore get _fs => _fsOverride ?? FirebaseFirestore.instance;

  static const Duration codeTtl = Duration(minutes: 10);

  static String _randomSixDigits() {
    final rng = Random.secure();
    final n = rng.nextInt(1000000);
    return n.toString().padLeft(6, '0');
  }

  static String _buildDuoId(String keyA, String keyB) {
    final pair = [keyA, keyB]..sort();
    final suffix = Random.secure().nextInt(0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return '${pair[0].substring(0, 8)}_${pair[1].substring(0, 8)}_$suffix';
  }

  static DateTime? _readTimestamp(Object? v) {
    if (v is Timestamp) return v.toDate();
    if (v is DateTime) return v;
    return null;
  }

  @override
  Future<DuoRemoteLink?> getLink(String userKey) async {
    final snap = await _fs.collection('duo_links').doc(userKey).get();
    if (!snap.exists) return null;
    final data = snap.data();
    if (data == null) return null;
    final duoId = data['duoId']?.toString().trim() ?? '';
    final partnerKey = data['partnerKey']?.toString().trim() ?? '';
    if (duoId.isEmpty || partnerKey.isEmpty) return null;
    return DuoRemoteLink(duoId: duoId, partnerKey: partnerKey);
  }

  DuoRemoteDoc? _parseDuoDoc(String duoId, Map<String, dynamic>? data) {
    if (data == null) return null;
    final keys = (data['memberKeys'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    final rawMembers = data['members'];
    if (keys.length != 2 || rawMembers is! Map) return null;
    final members = <String, DuoMemberProfile>{};
    for (final k in keys) {
      final entry = rawMembers[k];
      if (entry is Map) {
        members[k] = DuoMemberProfile.fromMap(
          Map<String, dynamic>.from(
            entry.map((ek, ev) => MapEntry(ek.toString(), ev)),
          ),
          userKey: k,
          updatedAtOverride: _readTimestamp(entry['updatedAt']),
        );
      }
    }
    final rawPing = data['latestPing'];
    final rawFocus = data['focusSession'];
    return DuoRemoteDoc(
      duoId: duoId,
      memberKeys: keys,
      members: members,
      latestPing: rawPing is Map
          ? DuoPing.fromMap(
              Map<String, dynamic>.from(
                rawPing.map((k, v) => MapEntry(k.toString(), v)),
              ),
            )
          : null,
      focusSession: rawFocus is Map
          ? DuoFocusSession.fromMap(
              Map<String, dynamic>.from(
                rawFocus.map((k, v) => MapEntry(k.toString(), v)),
              ),
            )
          : null,
    );
  }

  @override
  Future<DuoRemoteDoc?> getDuo(String duoId) async {
    final snap = await _fs.collection('duos').doc(duoId).get();
    if (!snap.exists) return null;
    return _parseDuoDoc(duoId, snap.data());
  }

  @override
  Stream<DuoRemoteDoc?>? watchDuo(String duoId) => _fs
      .collection('duos')
      .doc(duoId)
      .snapshots()
      .map((snap) => snap.exists ? _parseDuoDoc(duoId, snap.data()) : null);

  @override
  Future<void> updateMemberInDuo(
    String duoId,
    String userKey,
    DuoMemberProfile profile,
  ) async {
    await _fs.collection('duos').doc(duoId).update({
      'members.$userKey': profile.toFirestoreMap(
        updatedAtValue: FieldValue.serverTimestamp(),
      ),
    });
  }

  @override
  Future<void> updateLatestPing(String duoId, DuoPing ping) async {
    await _fs.collection('duos').doc(duoId).update({
      'latestPing': ping.toFirestoreMap(),
    });
  }

  @override
  Future<void> updateFocusSession(String duoId, DuoFocusSession session) async {
    await _fs.collection('duos').doc(duoId).update({
      'focusSession': session.toFirestoreMap(),
    });
  }

  @override
  Future<DuoPairingCode> createPairCode(
    String userKey,
    DuoMemberProfile profile,
  ) async {
    final existingLink = await getLink(userKey);
    if (existingLink != null) {
      throw const DuoException('Already paired. Unlink your current Duo first.');
    }

    for (var attempt = 0; attempt < 3; attempt++) {
      final code = _randomSixDigits();
      final docRef = _fs.collection('duo_codes').doc(code);
      final now = DateTime.now();
      final expiresAt = now.add(codeTtl);
      final placed = await _fs.runTransaction<bool>((tx) async {
        final existing = await tx.get(docRef);
        if (existing.exists) {
          final exp = _readTimestamp(existing.data()?['expiresAt']);
          if (exp != null && exp.isAfter(now)) {
            return false; // Collision with active code; retry.
          }
        }
        tx.set(docRef, {
          'creatorKey': userKey,
          'expiresAt': Timestamp.fromDate(expiresAt),
          'creatorProfile': profile.toFirestoreMap(
            updatedAtValue: FieldValue.serverTimestamp(),
          ),
        });
        return true;
      });
      if (placed) {
        return DuoPairingCode(code: code, expiresAt: expiresAt);
      }
    }
    throw const DuoException('Could not generate a unique code. Try again.');
  }

  @override
  Future<DuoRemoteDoc> redeemPairCode(
    String code,
    String myKey,
    DuoMemberProfile myProfile,
  ) async {
    final cleanCode = code.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(cleanCode)) {
      throw const DuoException('Enter a valid 6-digit pairing code.');
    }
    final codeRef = _fs.collection('duo_codes').doc(cleanCode);
    final myLinkRef = _fs.collection('duo_links').doc(myKey);
    final now = DateTime.now();

    return _fs.runTransaction<DuoRemoteDoc>((tx) async {
      final codeSnap = await tx.get(codeRef);
      if (!codeSnap.exists) {
        throw const DuoException('Code not found or already used.');
      }
      final codeData = codeSnap.data()!;
      final expiresAt = _readTimestamp(codeData['expiresAt']);
      if (expiresAt == null || !expiresAt.isAfter(now)) {
        throw const DuoException('This code has expired. Generate a new one.');
      }
      final creatorKey = codeData['creatorKey']?.toString().trim() ?? '';
      if (creatorKey.length != 64) {
        throw const DuoException('Invalid pairing code payload.');
      }
      if (creatorKey == myKey) {
        throw const DuoException('You cannot pair with yourself.');
      }
      final rawCreatorProfile = codeData['creatorProfile'];
      if (rawCreatorProfile is! Map) {
        throw const DuoException('Invalid creator profile in pairing code.');
      }

      final creatorLinkRef = _fs.collection('duo_links').doc(creatorKey);
      final creatorLinkSnap = await tx.get(creatorLinkRef);
      final myLinkSnap = await tx.get(myLinkRef);
      if (creatorLinkSnap.exists) {
        throw const DuoException('Your partner is already paired.');
      }
      if (myLinkSnap.exists) {
        throw const DuoException('You are already paired. Unlink first.');
      }

      final creatorProfile = DuoMemberProfile.fromMap(
        Map<String, dynamic>.from(
          rawCreatorProfile.map((k, v) => MapEntry(k.toString(), v)),
        ),
        userKey: creatorKey,
        updatedAtOverride: now,
      );
      final duoId = _buildDuoId(creatorKey, myKey);
      final duoRef = _fs.collection('duos').doc(duoId);
      final memberKeys = [creatorKey, myKey];

      tx.set(duoRef, {
        'memberKeys': memberKeys,
        'members': {
          creatorKey: creatorProfile.toFirestoreMap(
            updatedAtValue: FieldValue.serverTimestamp(),
          ),
          myKey: myProfile.toFirestoreMap(
            updatedAtValue: FieldValue.serverTimestamp(),
          ),
        },
      });
      tx.set(creatorLinkRef, {
        'duoId': duoId,
        'partnerKey': myKey,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.set(myLinkRef, {
        'duoId': duoId,
        'partnerKey': creatorKey,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.delete(codeRef);

      return DuoRemoteDoc(
        duoId: duoId,
        memberKeys: memberKeys,
        members: {
          creatorKey: creatorProfile,
          myKey: myProfile,
        },
      );
    });
  }

  @override
  Future<void> unlinkDuo(String myKey) async {
    final myLinkRef = _fs.collection('duo_links').doc(myKey);
    await _fs.runTransaction<void>((tx) async {
      final myLinkSnap = await tx.get(myLinkRef);
      if (!myLinkSnap.exists) return;
      final data = myLinkSnap.data();
      final duoId = data?['duoId']?.toString().trim() ?? '';
      final partnerKey = data?['partnerKey']?.toString().trim() ?? '';
      if (duoId.isNotEmpty) {
        tx.delete(_fs.collection('duos').doc(duoId));
      }
      if (partnerKey.isNotEmpty) {
        tx.delete(_fs.collection('duo_links').doc(partnerKey));
      }
      tx.delete(myLinkRef);
    });
  }
}

/// Manages local `.unify_duo_cache.json` cache (strictly outside SQLite) and
/// throttled, hash-gated Firestore sync for Duo Mode v1.
class DuoService {
  DuoService({
    DuoRemoteBackend? backend,
    File? cacheFile,
    bool Function()? isCloudAvailable,
  })  : _backend = backend ?? FirestoreDuoBackend(),
        _cacheFile = cacheFile,
        _isCloudAvailable =
            isCloudAvailable ?? (() => FirebaseBootstrap.isAvailable);

  static const String cacheFileName = '.unify_duo_cache.json';
  static const Duration syncThrottle = Duration(minutes: 15);

  final DuoRemoteBackend _backend;
  File? _cacheFile;
  final bool Function() _isCloudAvailable;

  void attachDocumentsDirectory(String dirPath) {
    _cacheFile = File(p.join(dirPath, cacheFileName));
  }

  Future<DuoLinkState> loadCached(String userKey) async {
    if (userKey.isEmpty) return const DuoLinkState();
    try {
      final f = _cacheFile;
      if (f == null || !await f.exists()) {
        return DuoLinkState(userKey: userKey);
      }
      final parsed = DuoLinkState.tryParseCache(
        await f.readAsString(),
        expectedUserKey: userKey,
      );
      return parsed ?? DuoLinkState(userKey: userKey);
    } catch (_) {
      return DuoLinkState(userKey: userKey);
    }
  }

  Future<void> _saveCache(DuoLinkState state) async {
    try {
      final f = _cacheFile;
      if (f == null) return;
      await f.writeAsString(jsonEncode(state.toCacheJson()), flush: true);
    } catch (_) {}
  }

  /// Wipes ONLY local `.unify_duo_cache.json` without touching Firestore.
  /// Always called on sign-out so shared devices never cross-contaminate Duos.
  Future<void> clearLocalCacheOnly() async {
    try {
      final f = _cacheFile;
      if (f != null && await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  Future<DuoLinkState> syncDuoState(
    String userKey,
    DuoMemberProfile myProfile, {
    bool force = false,
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final cached = await loadCached(userKey);
    if (!_isCloudAvailable()) {
      return cached;
    }

    if (!force &&
        cached.lastSyncedAt != null &&
        now.difference(cached.lastSyncedAt!) < syncThrottle) {
      // Even when throttled on reads, push immediately if my schedule/profile changed.
      if (cached.isPaired &&
          (cached.myProfile == null || myProfile.hasMaterialDiff(cached.myProfile!))) {
        try {
          await _backend.updateMemberInDuo(cached.duoId!, userKey, myProfile);
          final updated = cached.copyWith(
            myProfile: myProfile,
            lastSyncedAt: cached.lastSyncedAt,
          );
          await _saveCache(updated);
          return updated;
        } catch (e) {
          if (kDebugMode) {
            debugPrint('[DuoService] hash-gated push skipped: $e');
          }
        }
      }
      return cached;
    }

    final link = await _backend.getLink(userKey);
    if (link == null) {
      // Cleanly clear stale local pairing when partner unlinked remotely.
      final freshUnpaired = DuoLinkState(
        userKey: userKey,
        myProfile: myProfile,
        lastSyncedAt: now,
        activeCode: cached.validActiveCode?.code,
        activeCodeExpiresAt: cached.validActiveCode?.expiresAt,
      );
      if (cached.isPaired) {
        await clearLocalCacheOnly();
      }
      await _saveCache(freshUnpaired);
      return freshUnpaired;
    }

    final duoDoc = await _backend.getDuo(link.duoId);
    if (duoDoc == null) {
      await clearLocalCacheOnly();
      final cleared = DuoLinkState(
        userKey: userKey,
        myProfile: myProfile,
        lastSyncedAt: now,
      );
      await _saveCache(cleared);
      return cleared;
    }

    final remoteMy = duoDoc.members[userKey];
    var effectiveMy = remoteMy ?? myProfile;
    if (remoteMy == null || myProfile.hasMaterialDiff(remoteMy)) {
      await _backend.updateMemberInDuo(link.duoId, userKey, myProfile);
      effectiveMy = myProfile;
    }
    final nextState = DuoLinkState(
      userKey: userKey,
      duoId: link.duoId,
      partnerKey: link.partnerKey,
      myProfile: effectiveMy,
      partnerProfile: duoDoc.members[link.partnerKey],
      lastSyncedAt: now,
      latestPing: duoDoc.latestPing,
      focusSession: duoDoc.focusSession,
      seenPingId: cached.seenPingId,
      lastPingSentAt: cached.lastPingSentAt,
    );
    await _saveCache(nextState);
    return nextState;
  }

  Stream<DuoRemoteDoc?>? watchDuo(String duoId) =>
      _isCloudAvailable() ? _backend.watchDuo(duoId) : null;

  Future<DuoLinkState> applyRemoteDocSnapshot(
    String userKey,
    DuoRemoteDoc? doc, {
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final cached = await loadCached(userKey);
    if (doc == null) {
      await clearLocalCacheOnly();
      return DuoLinkState(userKey: userKey);
    }
    final partnerKey = doc.memberKeys.firstWhere(
      (k) => k != userKey,
      orElse: () => cached.partnerKey ?? '',
    );
    final next = DuoLinkState(
      userKey: userKey,
      duoId: doc.duoId,
      partnerKey: partnerKey.isEmpty ? cached.partnerKey : partnerKey,
      myProfile: doc.members[userKey] ?? cached.myProfile,
      partnerProfile: partnerKey.isNotEmpty
          ? (doc.members[partnerKey] ?? cached.partnerProfile)
          : cached.partnerProfile,
      lastSyncedAt: now,
      latestPing: doc.latestPing,
      focusSession: doc.focusSession,
      seenPingId: cached.seenPingId,
      lastPingSentAt: cached.lastPingSentAt,
    );
    await _saveCache(next);
    return next;
  }

  Future<DuoLinkState> sendPing(
    String userKey,
    DuoPingType type, {
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final cached = await loadCached(userKey);
    if (!cached.isPaired) {
      throw const DuoException('Pair with a partner first to send pings.');
    }
    final cooldown = DuoPing.remainingCooldownSeconds(
      lastSentAt: cached.lastPingSentAt,
      now: now,
    );
    if (cooldown > 0) {
      throw DuoException('Wait ${cooldown}s before sending another ping.');
    }
    final ping = DuoPing(
      id: '${now.toUtc().millisecondsSinceEpoch}',
      type: type,
      fromKey: userKey,
      sentAt: now.toUtc(),
      ackBy: null,
    );
    if (_isCloudAvailable()) {
      await _backend.updateLatestPing(cached.duoId!, ping);
    }
    final next = cached.copyWith(
      latestPing: ping,
      lastPingSentAt: now,
    );
    await _saveCache(next);
    return next;
  }

  Future<DuoLinkState> acknowledgePing(
    String userKey,
    String pingId,
  ) async {
    final cached = await loadCached(userKey);
    final currentPing = cached.latestPing;
    if (currentPing == null || currentPing.id != pingId) {
      final updated = cached.copyWith(seenPingId: pingId);
      await _saveCache(updated);
      return updated;
    }
    final acked = currentPing.copyWith(ackBy: userKey);
    if (cached.isPaired && _isCloudAvailable()) {
      try {
        await _backend.updateLatestPing(cached.duoId!, acked);
      } catch (_) {}
    }
    final next = cached.copyWith(
      latestPing: acked,
      seenPingId: pingId,
    );
    await _saveCache(next);
    return next;
  }

  Future<DuoLinkState> markPingSeenLocally(
    String userKey,
    String pingId,
  ) async {
    final cached = await loadCached(userKey);
    if (cached.seenPingId == pingId) return cached;
    final next = cached.copyWith(seenPingId: pingId);
    await _saveCache(next);
    return next;
  }

  Future<DuoLinkState> updateFocusSession(
    String userKey,
    DuoFocusSession session,
  ) async {
    final cached = await loadCached(userKey);
    if (!cached.isPaired) {
      throw const DuoException('Pair with a partner first to start a timer.');
    }
    if (_isCloudAvailable()) {
      await _backend.updateFocusSession(cached.duoId!, session);
    }
    final next = cached.copyWith(focusSession: session);
    await _saveCache(next);
    return next;
  }

  Future<DuoLinkState> generatePairCode(
    String userKey,
    DuoMemberProfile myProfile,
  ) async {
    if (!_isCloudAvailable()) {
      throw const DuoException('Duo sync is unavailable right now.');
    }
    final code = await _backend.createPairCode(userKey, myProfile);
    final next = DuoLinkState(
      userKey: userKey,
      myProfile: myProfile,
      activeCode: code.code,
      activeCodeExpiresAt: code.expiresAt,
    );
    await _saveCache(next);
    return next;
  }

  Future<DuoLinkState> redeemPairCode(
    String code,
    String myKey,
    DuoMemberProfile myProfile,
  ) async {
    if (!_isCloudAvailable()) {
      throw const DuoException('Duo sync is unavailable right now.');
    }
    final doc = await _backend.redeemPairCode(code, myKey, myProfile);
    final partnerKey = doc.memberKeys.firstWhere((k) => k != myKey);
    final next = DuoLinkState(
      userKey: myKey,
      duoId: doc.duoId,
      partnerKey: partnerKey,
      myProfile: doc.members[myKey] ?? myProfile,
      partnerProfile: doc.members[partnerKey],
      lastSyncedAt: DateTime.now(),
    );
    await _saveCache(next);
    return next;
  }

  Future<DuoLinkState> updateMyProfile(
    String userKey,
    DuoMemberProfile myProfile,
  ) async {
    final cached = await loadCached(userKey);
    if (cached.isPaired && _isCloudAvailable()) {
      if (cached.myProfile == null || myProfile.hasMaterialDiff(cached.myProfile!)) {
        await _backend.updateMemberInDuo(cached.duoId!, userKey, myProfile);
      }
    }
    final next = cached.copyWith(
      myProfile: myProfile,
    );
    await _saveCache(next);
    return next;
  }

  Future<DuoLinkState> unlinkDuo(String myKey) async {
    if (!_isCloudAvailable()) {
      throw const DuoException('Connect to the internet to unlink Duo.');
    }
    await _backend.unlinkDuo(myKey);
    await clearLocalCacheOnly();
    return DuoLinkState(userKey: myKey);
  }
}
