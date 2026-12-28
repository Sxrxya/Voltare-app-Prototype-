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

  /// Demo by default while developing. A release build is always live unless it
  /// asks for demo mode by name, so a forgotten flag cannot ship demo accounts.
  static const bool demoMode = bool.fromEnvironment(
    'DEMO_MODE',
    defaultValue: !bool.fromEnvironment('dart.vm.product'),
  );

  /// Where "Contact Administrator" sends people.
  static const String supportEmail = String.fromEnvironment(
    'SUPPORT_EMAIL',
    defaultValue: 'connect@voltare.in',
  );

  /// True once the pages below are approved and online. Until then the app
  /// does not link to them.
  static const bool policyPagesPublished =
      bool.fromEnvironment('POLICY_PAGES_PUBLISHED');
  static const String privacyPolicyUrl = policyPagesPublished
      ? String.fromEnvironment(
          'PRIVACY_POLICY_URL',
          defaultValue: 'https://www.voltare.in/privacy-policy',
        )
      : '';
  static const String termsUrl = policyPagesPublished
      ? String.fromEnvironment(
          'TERMS_URL',
          defaultValue: 'https://www.voltare.in/terms-of-service',
        )
      : '';
  static const String accountDeletionUrl = policyPagesPublished
      ? String.fromEnvironment(
          'ACCOUNT_DELETION_URL',
          defaultValue: 'https://www.voltare.in/account-deletion',
        )
      : '';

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
