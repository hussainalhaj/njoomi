import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const secureStorage = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

/// Keeps the Supabase session (access + refresh token) in Android Keystore-backed
/// encrypted storage instead of plain shared preferences.
class SecureSessionStorage extends LocalStorage {
  static const _key = 'njoomi_session';

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async => (await secureStorage.read(key: _key)) != null;

  @override
  Future<String?> accessToken() => secureStorage.read(key: _key);

  @override
  Future<void> removePersistedSession() => secureStorage.delete(key: _key);

  @override
  Future<void> persistSession(String persistSessionString) =>
      secureStorage.write(key: _key, value: persistSessionString);
}

/// The paired child-device session is parked here while a parent signs in on a
/// shared device, and restored when the parent leaves admin mode.
class ParkedChildSession {
  static const _key = 'njoomi_parked_child_refresh';
  static Future<void> park(String refreshToken) => secureStorage.write(key: _key, value: refreshToken);
  static Future<String?> read() => secureStorage.read(key: _key);
  static Future<void> clear() => secureStorage.delete(key: _key);
}

/// A parent who turned on biometric sign-in and then signed out: the session stays in
/// encrypted storage and the sign-in screen offers "Sign in with fingerprint / face".
/// "Use another account", a password sign-in, pairing a child device or deleting the
/// account forget it for real.
class QuickSignIn {
  static const _key = 'njoomi_quick_signin';
  static Future<void> remember(String userId, String email) =>
      secureStorage.write(key: _key, value: jsonEncode({'id': userId, 'email': email}));
  static Future<({String id, String email})?> read() async {
    try {
      final v = await secureStorage.read(key: _key);
      if (v == null) return null;
      final m = jsonDecode(v) as Map;
      return (id: m['id'] as String, email: m['email'] as String);
    } catch (_) {
      return null;
    }
  }
  static Future<void> clear() => secureStorage.delete(key: _key);
}
