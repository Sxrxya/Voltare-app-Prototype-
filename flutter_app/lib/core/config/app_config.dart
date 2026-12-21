import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Compile-time and runtime configuration for VOLTARE.
///
/// Supports two strictly isolated modes:
/// - `DEMO_MODE=true`: Isolated demo authentication, local persistent demo DB,
///   fixed OTP `123456`, and clearly labeled simulated service adapters.
/// - `DEMO_MODE=false`: Production mode. Demo credentials, fixed OTP codes, and
///   simulated adapters are disabled and rejected.
class AppConfig {
  const AppConfig._();

  static const bool demoMode = bool.fromEnvironment(
    'DEMO_MODE',
    defaultValue: true,
  );

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  static const String wixJobsCollection = String.fromEnvironment(
    'WIX_JOBS_COLLECTION',
    defaultValue: 'Jobswebsite',
  );

  static const String filloutAllowedDomainsRaw = String.fromEnvironment(
    'FILLOUT_ALLOWED_DOMAINS',
    defaultValue: 'forms.fillout.com,voltare.in,www.voltare.in',
  );

  static const String collegeAllowedDomainsRaw = String.fromEnvironment(
    'COLLEGE_ALLOWED_DOMAINS',
    defaultValue: '',
  );

  static const String firebaseApiKey = String.fromEnvironment(
    'FIREBASE_API_KEY',
    defaultValue: '',
  );
  static const String firebaseAppId = String.fromEnvironment(
    'FIREBASE_APP_ID',
    defaultValue: '',
  );
  static const String firebaseMessagingSenderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
    defaultValue: '',
  );
  static const String firebaseProjectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
    defaultValue: '',
  );
  static const String firebaseStorageBucket = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
    defaultValue: '',
  );
  static const String firebaseWebVapidKey = String.fromEnvironment(
    'FIREBASE_WEB_VAPID_KEY',
    defaultValue: '',
  );
  static const String appCheckRecaptchaSiteKey = String.fromEnvironment(
    'APP_CHECK_RECAPTCHA_SITE_KEY',
    defaultValue: '',
  );

  static const String teableBaseUrl = String.fromEnvironment(
    'TEABLE_BASE_URL',
    defaultValue: 'https://app.teable.io',
  );

  static bool get hasBackendUrl => apiBaseUrl.trim().isNotEmpty;

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get isWeb => kIsWeb;

  static bool get supportsGoogleSignIn =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  static bool get hasFirebaseWebOptions =>
      firebaseApiKey.isNotEmpty &&
      firebaseAppId.isNotEmpty &&
      firebaseMessagingSenderId.isNotEmpty &&
      firebaseProjectId.isNotEmpty;

  static bool get hasFirebaseWebVapidKey =>
      firebaseWebVapidKey.trim().isNotEmpty;

  static List<String> get allowedApplyDomains => filloutAllowedDomainsRaw
      .split(',')
      .map((e) => e.trim().toLowerCase())
      .where((e) => e.isNotEmpty)
      .toList();

  static List<String> get collegeAllowedDomains => collegeAllowedDomainsRaw
      .split(',')
      .map((e) => e.trim().toLowerCase())
      .where((e) => e.isNotEmpty)
      .toList();

  static bool isSafeApplyUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return false;
    }
    final host = uri.host.toLowerCase();
    return allowedApplyDomains.any(
      (domain) => host == domain || host.endsWith('.$domain'),
    );
  }
}
