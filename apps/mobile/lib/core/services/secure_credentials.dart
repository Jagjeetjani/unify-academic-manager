import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_db/local_db.dart';

/// Stores sensitive keys and credentials strictly in Android Keystore / iOS Keychain.
/// Zero hardcoded secrets anywhere in the app bundle.
class SecureCredentialsStore {
  SecureCredentialsStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  final FlutterSecureStorage _storage;

  static const _kDbKey = 'cupulse_db_aes256_key_v1';
  static const _kUid = 'cupulse_cuims_uid';
  static const _kPass = 'cupulse_cuims_pass';
  static const _kCookies = 'cupulse_cuims_cookies_v1';

  Future<Uint8List> getOrCreateDatabaseKey() async {
    final existing = await _storage.read(key: _kDbKey);
    if (existing != null && existing.isNotEmpty) {
      final decoded = FieldCipher.decodeKey(existing);
      if (decoded.length == 32) return decoded;
    }
    final fresh = FieldCipher.generateRandomKey();
    await _storage.write(key: _kDbKey, value: FieldCipher.encodeKey(fresh));
    return fresh;
  }

  Future<void> saveCuimsCredentials({
    required String uid,
    required String password,
  }) async {
    await _storage.write(key: _kUid, value: uid.trim());
    await _storage.write(key: _kPass, value: password);
  }

  Future<(String uid, String password)?> readCuimsCredentials() async {
    final uid = await _storage.read(key: _kUid);
    final pass = await _storage.read(key: _kPass);
    if (uid == null || uid.isEmpty || pass == null || pass.isEmpty) {
      return null;
    }
    return (uid, pass);
  }

  Future<void> clearCuimsCredentials() async {
    await _storage.delete(key: _kUid);
    await _storage.delete(key: _kPass);
    await _storage.delete(key: _kCookies);
  }

  Future<void> saveSessionCookies(String cookiesJson) async {
    await _storage.write(key: _kCookies, value: cookiesJson);
  }

  Future<String?> readSessionCookies() => _storage.read(key: _kCookies);

  Future<void> clearSessionCookies() => _storage.delete(key: _kCookies);
}
