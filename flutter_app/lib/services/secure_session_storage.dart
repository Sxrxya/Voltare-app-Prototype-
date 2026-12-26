import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/config/app_config.dart';

/// Stores sensitive session identifiers in platform-protected secure storage
/// instead of plain SharedPreferences.
class SecureSessionStorage {
  SecureSessionStorage._();
  static final SecureSessionStorage instance = SecureSessionStorage._();

  static const _sessionIdKey = 'voltare_active_session_id';
  static const _deviceIdKey = 'voltare_device_id';
  static const _collegeSignupKey = 'voltare_college_signup_uid';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Future<String?> readSessionId() async {
    if (AppConfig.demoMode) return null;
    try {
      return await _storage
          .read(key: _sessionIdKey)
          .timeout(const Duration(milliseconds: 300));
    } catch (_) {
      return null;
    }
  }

  Future<void> writeSessionId(String sessionId) async {
    if (AppConfig.demoMode) return;
    try {
      await _storage
          .write(key: _sessionIdKey, value: sessionId)
          .timeout(const Duration(milliseconds: 300));
    } catch (_) {}
  }

  Future<String> getOrCreateDeviceId() async {
    if (AppConfig.demoMode) return 'demo_device';
    try {
      final existing = await _storage
          .read(key: _deviceIdKey)
          .timeout(const Duration(milliseconds: 300));
      if (existing != null && existing.isNotEmpty) return existing;
      final generated = 'dev_${DateTime.now().microsecondsSinceEpoch}';
      await _storage
          .write(key: _deviceIdKey, value: generated)
          .timeout(const Duration(milliseconds: 300));
      return generated;
    } catch (_) {
      return 'dev_fallback';
    }
  }

  /// The account that started college registration on this device and has not
  /// submitted it yet. Restoring it must not turn it into a candidate.
  Future<String?> readCollegeSignup() async {
    try {
      return await _storage
          .read(key: _collegeSignupKey)
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      return null;
    }
  }

  Future<void> writeCollegeSignup(String? uid) async {
    try {
      await (uid == null
              ? _storage.delete(key: _collegeSignupKey)
              : _storage.write(key: _collegeSignupKey, value: uid))
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void> clearSession() async {
    if (AppConfig.demoMode) return;
    try {
      await _storage
          .delete(key: _sessionIdKey)
          .timeout(const Duration(milliseconds: 300));
    } catch (_) {}
  }
}
