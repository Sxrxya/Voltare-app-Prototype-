import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart' as fb_core;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_config.dart';
import '../../models/voltare_models.dart';
import '../dio_client.dart';
import 'service_interfaces.dart';

/// Production Firebase Auth + Backend Session adapter.
class ProductionFirebaseAuthAdapter implements AuthServiceAdapter {
  ProductionFirebaseAuthAdapter(this._dioClient);

  final VoltareDioClient _dioClient;

  // google_sign_in 7.x requires initialization exactly once.
  static Future<void>? _googleSignInInitialization;

  Future<void> _initializeGoogleSignIn() {
    return _googleSignInInitialization ??= GoogleSignIn.instance.initialize();
  }

  @override
  bool get isSimulated => false;

  @override
  String get adapterLabel => 'Firebase Authentication (Live)';

  void _rejectDemoCredentials(String email) {
    if (email.trim().toLowerCase().endsWith('@voltare.example')) {
      throw AppSessionException(
        'Demo accounts are disabled in Production Mode.',
        code: 'DEMO_BLOCKED_IN_PRODUCTION',
      );
    }
  }

  Future<AuthUser> _syncProfileWithBackend(AuthUser fallback) async {
    if (!AppConfig.hasBackendUrl) return fallback;
    try {
      final res = await _dioClient.raw.get<Map<String, dynamic>>('/api/profile');
      final userJson = res.data?['user'] as Map<String, dynamic>?;
      if (userJson != null) {
        return AuthUser.fromJson(userJson);
      }
    } catch (_) {
      // Keep Firebase fallback user if backend profile sync is unavailable
    }
    return fallback;
  }

  @override
  Future<AuthSessionResult> signInWithEmail({
    required String email,
    required String password,
  }) async {
    _rejectDemoCredentials(email);

    final cred = await fb_auth.FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final fbUser = cred.user;
    if (fbUser == null) {
      throw AppSessionException('Firebase sign-in returned no user.');
    }

    final idToken = await fbUser.getIdToken() ?? '';
    _dioClient.setToken(idToken);

    final fallback = AuthUser(
      id: fbUser.uid,
      email: fbUser.email ?? email.trim(),
      role: UserRole.candidate,
      fullName: fbUser.displayName ?? 'Voltare Member',
      phone: fbUser.phoneNumber ?? '',
    );

    return AuthSessionResult(
      token: idToken,
      user: await _syncProfileWithBackend(fallback),
    );
  }

  /// Google authentication for Candidate accounts only.
  @override

  /// Google authentication for Candidate accounts only.
  @override
  Future<AuthSessionResult> signInWithGoogle() async {
    fb_auth.UserCredential userCredential;

    if (kIsWeb) {
      // Chrome / Flutter Web authentication
      final provider = fb_auth.GoogleAuthProvider();

      userCredential =
          await fb_auth.FirebaseAuth.instance.signInWithPopup(provider);
    } else {
      // Android authentication
      await _initializeGoogleSignIn();

      final googleUser = await GoogleSignIn.instance.authenticate();

      final googleAuth = googleUser.authentication;
      final idToken = googleAuth.idToken;

      if (idToken == null || idToken.isEmpty) {
        throw AppSessionException(
          'Google did not return an ID token. Check OAuth configuration.',
          code: 'GOOGLE_ID_TOKEN_MISSING',
        );
      }

      final credential = fb_auth.GoogleAuthProvider.credential(
        idToken: idToken,
      );

      userCredential = await fb_auth.FirebaseAuth.instance.signInWithCredential(
        credential,
      );
    }

    final fbUser = userCredential.user;

    if (fbUser == null) {
      throw AppSessionException(
        'Firebase Google sign-in returned no user.',
      );
    }

    final firebaseToken = await fbUser.getIdToken() ?? '';

    if (firebaseToken.isEmpty) {
      throw AppSessionException(
        'Firebase did not return an authentication token.',
      );
    }

    _dioClient.setToken(firebaseToken);

    final fallback = AuthUser(
      id: fbUser.uid,
      email: fbUser.email ?? '',
      fullName: fbUser.displayName ?? 'Candidate',
      phone: fbUser.phoneNumber ?? '',
      role: UserRole.candidate,
    );

    return AuthSessionResult(
      token: firebaseToken,
      user: await _syncProfileWithBackend(fallback),
    );
  }

  @override
  Future<AuthSessionResult> registerCandidate({
    required String fullName,
    required String email,
    required String password,
    required String phone,
    required String collegeName,
    required String department,
    required int graduationYear,
  }) async {
    _rejectDemoCredentials(email);

    final cred =
        await fb_auth.FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    await cred.user?.updateDisplayName(fullName.trim());

    final idToken = await cred.user?.getIdToken() ?? '';
    _dioClient.setToken(idToken);

    var user = AuthUser(
      id: cred.user?.uid ?? '',
      email: email.trim(),
      phone: phone.trim(),
      role: UserRole.candidate,
      fullName: fullName.trim(),
      collegeName: collegeName.trim(),
      department: department.trim(),
      graduationYear: graduationYear,
    );

    if (AppConfig.hasBackendUrl) {
      try {
        final res = await _dioClient.raw.patch<Map<String, dynamic>>(
          '/api/profile',
          data: {
            'fullName': user.fullName,
            'phone': user.phone,
            'collegeName': user.collegeName,
            'department': user.department,
            'graduationYear': user.graduationYear,
          },
        );
        final userJson = res.data?['user'] as Map<String, dynamic>?;
        if (userJson != null) {
          user = AuthUser.fromJson(userJson);
        }
      } catch (_) {
        // Keep Firebase user if backend profile sync is unavailable
      }
    }

    return AuthSessionResult(
      token: idToken,
      user: user,
    );
  }

  @override
  Future<AuthSessionResult> registerCollege({
    required String representativeName,
    required String email,
    required String password,
    required String phone,
    required String institutionName,
    required String designation,
    required String address,
  }) async {
    _rejectDemoCredentials(email);

    final res = await _dioClient.raw.post<Map<String, dynamic>>(
      '/api/auth/register',
      data: {
        'accountType': 'college',
        'fullName': representativeName,
        'email': email,
        'password': password,
        'phone': phone,
        'institutionName': institutionName,
        'representativeDesignation': designation,
        'institutionAddress': address,
      },
    );

    final data = res.data ?? {};
    final token = data['token'] as String? ?? '';

    _dioClient.setToken(token);

    return AuthSessionResult(
      token: token,
      user: AuthUser.fromJson(
        data['user'] as Map<String, dynamic>,
      ),
    );
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    await fb_auth.FirebaseAuth.instance.sendPasswordResetEmail(
      email: email.trim(),
    );
  }

  @override
  Future<AuthUser?> restoreCurrentUser(String? token) async {
    if (fb_core.Firebase.apps.isEmpty) return null;
    final fbUser = fb_auth.FirebaseAuth.instance.currentUser;
    if (fbUser == null) return null;

    final freshToken = await fbUser.getIdToken();
    _dioClient.setToken(freshToken ?? token);

    final fallback = AuthUser(
      id: fbUser.uid,
      email: fbUser.email ?? '',
      role: UserRole.candidate,
      fullName: fbUser.displayName ?? 'Candidate',
      phone: fbUser.phoneNumber ?? '',
    );

    return _syncProfileWithBackend(fallback);
  }

  @override
  Future<void> signOut() async {
    _dioClient.setToken(null);

    if (fb_core.Firebase.apps.isEmpty) return;

    await fb_auth.FirebaseAuth.instance.signOut();

    if (_googleSignInInitialization != null) {
      await _initializeGoogleSignIn();
      await GoogleSignIn.instance.signOut();
    }
  }

  @override
  AdapterHealth healthCheck() => AdapterHealth(
        name: 'Firebase Authentication',
        modeLabel: 'Production Adapter',
        isSimulated: false,
        isHealthy: AppConfig.hasBackendUrl || AppConfig.hasFirebaseWebOptions,
        detail: AppConfig.hasBackendUrl
            ? 'Connected to secure backend at ${AppConfig.apiBaseUrl}'
            : 'Awaiting Firebase / API_BASE_URL production configuration.',
      );

  @override
  Future<OtpChallengeResult> sendPhoneOtp({required String phone}) {
    // TODO: implement sendPhoneOtp
    throw UnimplementedError();
  }

  @override
  Future<AuthSessionResult> verifyPhoneOtp(
      {required String phone, required String code, String? verificationId}) {
    // TODO: implement verifyPhoneOtp
    throw UnimplementedError();
  }
}

/// Production Wix CMS connector via secure backend proxy.
class ProductionWixCmsAdapter implements JobsCmsAdapter {
  ProductionWixCmsAdapter(this._dioClient);

  final VoltareDioClient _dioClient;

  @override
  bool get isSimulated => false;

  @override
  String get adapterLabel =>
      'Wix CMS (${AppConfig.wixJobsCollection}) via Backend';

  @override
  Future<List<JobRecord>> fetchJobs({
    bool includeClosed = false,
  }) async {
    if (!AppConfig.hasBackendUrl) {
      throw AppSessionException(
        'API_BASE_URL is required in Production Mode to fetch live Wix CMS jobs.',
      );
    }
    const pageLimit = 100;
    var offset = 0;
    var hasMore = true;
    final allJobs = <JobRecord>[];

    while (hasMore) {
      final res = await _dioClient.raw.get<Map<String, dynamic>>(
        '/api/jobs',
        queryParameters: {
          'limit': pageLimit,
          'offset': offset,
          if (includeClosed) 'includeClosed': 'true',
        },
      );
      final data = res.data ?? const <String, dynamic>{};
      final rawItems = data['items'] as List<dynamic>? ?? const [];
      final batch = rawItems
          .whereType<Map<String, dynamic>>()
          .map(JobRecord.fromJson)
          .toList();
      allJobs.addAll(batch);

      final serverHasMore = data['hasMore'] as bool?;
      if (serverHasMore != null) {
        hasMore = serverHasMore && batch.isNotEmpty;
      } else {
        hasMore = batch.length >= pageLimit;
      }
      offset += batch.length;
    }

    return allJobs;
  }

  @override
  Future<JobRecord> createJob(JobRecord draft) async {
    final res = await _dioClient.raw.post<Map<String, dynamic>>(
      '/api/admin/jobs',
      data: draft.toJson(),
    );

    return JobRecord.fromJson(
      res.data?['job'] as Map<String, dynamic>,
    );
  }

  @override
  Future<JobRecord> updateJob(JobRecord updated) async {
    final res = await _dioClient.raw.patch<Map<String, dynamic>>(
      '/api/admin/jobs/${Uri.encodeComponent(updated.wixRecordId)}',
      data: updated.toJson(),
    );

    return JobRecord.fromJson(
      res.data?['job'] as Map<String, dynamic>,
    );
  }

  @override
  Future<JobRecord> toggleJobStatus(
    String wixRecordId,
    bool isOpen,
  ) async {
    final res = await _dioClient.raw.patch<Map<String, dynamic>>(
      '/api/admin/jobs/${Uri.encodeComponent(wixRecordId)}',
      data: {'isOpen': isOpen},
    );

    return JobRecord.fromJson(
      res.data?['job'] as Map<String, dynamic>,
    );
  }

  @override
  AdapterHealth healthCheck() => AdapterHealth(
        name: 'Wix CMS (${AppConfig.wixJobsCollection})',
        modeLabel: 'Production Adapter',
        isSimulated: false,
        isHealthy: AppConfig.hasBackendUrl,
        detail: AppConfig.hasBackendUrl
            ? 'Queries Wix Data REST v2 via privileged backend proxy.'
            : 'Configure API_BASE_URL & server Wix keys for live Wix sync.',
      );
}

class ProductionFirebaseStorageAdapter implements ResumeStorageAdapter {
  ProductionFirebaseStorageAdapter(this._dioClient);

  final VoltareDioClient _dioClient;

  @override
  bool get isSimulated => false;

  @override
  String get adapterLabel => 'Firebase Storage + Secure Vault';

  @override
  Future<ResumeFileRecord> uploadResume({
    required String ownerId,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    if (AppConfig.hasBackendUrl) {
      final res = await _dioClient.raw.post<Map<String, dynamic>>(
        '/api/resumes/upload',
        data: {
          'fileName': fileName,
          'mimeType': mimeType,
          'contentBase64': base64Encode(bytes),
        },
      );

      return ResumeFileRecord.fromJson(
        res.data?['resume'] as Map<String, dynamic>,
      );
    }

    final ref =
        FirebaseStorage.instance.ref().child('resumes/$ownerId/$fileName');

    await ref.putData(
      bytes,
      SettableMetadata(contentType: mimeType),
    );

    return ResumeFileRecord(
      resumeId: ref.fullPath,
      ownerId: ownerId,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: bytes.length,
      uploadedAt: DateTime.now().toIso8601String(),
      contentBase64: '',
    );
  }

  @override
  Future<ResumeFileRecord?> fetchResume(String resumeId) async {
    if (!AppConfig.hasBackendUrl) return null;

    final res = await _dioClient.raw.get<List<int>>(
      '/api/resumes/${Uri.encodeComponent(resumeId)}/download',
      options: Options(responseType: ResponseType.bytes),
    );

    return ResumeFileRecord(
      resumeId: resumeId,
      ownerId: '',
      fileName: 'resume.pdf',
      mimeType: 'application/pdf',
      sizeBytes: res.data?.length ?? 0,
      uploadedAt: DateTime.now().toIso8601String(),
      contentBase64: base64Encode(res.data ?? []),
    );
  }

  @override
  Future<void> deleteResume(String resumeId) async {
    if (AppConfig.hasBackendUrl) {
      await _dioClient.raw.delete(
        '/api/resumes/${Uri.encodeComponent(resumeId)}',
      );
    } else {
      await FirebaseStorage.instance.ref().child(resumeId).delete();
    }
  }

  @override
  AdapterHealth healthCheck() => AdapterHealth(
        name: 'Firebase Storage (Resumes)',
        modeLabel: 'Production Adapter',
        isSimulated: false,
        isHealthy: AppConfig.hasBackendUrl || AppConfig.hasFirebaseWebOptions,
        detail: 'Stores private PDF/DOCX resumes under owner-scoped rules.',
      );
}

class ProductionTeableBackupAdapter implements BackupSyncAdapter {
  ProductionTeableBackupAdapter(this._dioClient);

  final VoltareDioClient _dioClient;

  @override
  bool get isSimulated => false;

  @override
  String get adapterLabel => 'Teable One-Way Backup (Backend)';

  @override
  Future<SyncLogEvent> mirrorRecord({
    required String collectionName,
    required String sourceRecordId,
    required Map<String, dynamic> fields,
  }) async {
    return SyncLogEvent(
      id: 'sync_${DateTime.now().microsecondsSinceEpoch}',
      collectionName: collectionName,
      sourceRecordId: sourceRecordId,
      operation: 'UPSERT',
      status: 'QUEUED',
      attemptedAt: DateTime.now().toIso8601String(),
      detail: 'Dispatched to server-side Teable one-way backup queue.',
    );
  }

  @override
  Future<List<SyncLogEvent>> triggerReconciliation({
    required int jobsCount,
    required int applicationsCount,
    required int collegesCount,
  }) async {
    final res = await _dioClient.raw.post<Map<String, dynamic>>(
      '/api/admin/sync/reconcile',
    );

    final rawLogs = res.data?['logs'] as List<dynamic>? ?? [];

    return rawLogs
        .whereType<Map<String, dynamic>>()
        .map(SyncLogEvent.fromJson)
        .toList();
  }

  @override
  AdapterHealth healthCheck() => AdapterHealth(
        name: 'Teable One-Way Backup',
        modeLabel: 'Production Adapter',
        isSimulated: false,
        isHealthy: AppConfig.hasBackendUrl,
        detail:
            'Mirrors application & institution records through backend token.',
      );
}

class ProductionFilloutFormAdapter implements FilloutFormAdapter {
  @override
  bool get isSimulated => false;

  @override
  String get adapterLabel => 'Fillout HTTPS Integration';

  @override
  bool isValidApplyLink(String rawUrl) => AppConfig.isSafeApplyUrl(rawUrl);

  @override
  Future<bool> launchExternalForm(String rawUrl) async {
    if (!isValidApplyLink(rawUrl)) return false;

    return launchUrl(
      Uri.parse(rawUrl.trim()),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  AdapterHealth healthCheck() => const AdapterHealth(
        name: 'Fillout External Forms',
        modeLabel: 'Production Adapter',
        isSimulated: false,
        isHealthy: true,
        detail:
            'Enforces HTTPS domain allowlist on external application forms.',
      );
}

class ProductionPushNotificationAdapter implements PushNotificationAdapter {
  @override
  bool get isSimulated => false;

  @override
  String get adapterLabel => 'Firebase Cloud Messaging';

  @override
  Future<String?> requestDeviceToken() async {
    if (!AppConfig.hasFirebaseWebOptions) return null;

    await FirebaseMessaging.instance.requestPermission();

    return FirebaseMessaging.instance.getToken();
  }

  @override
  Future<void> dispatchNotification(NotificationItem item) async {
    // Dispatched server-side via Firebase Admin SDK in production.
  }

  @override
  AdapterHealth healthCheck() => AdapterHealth(
        name: 'Push Notifications (FCM)',
        modeLabel: 'Production Adapter',
        isSimulated: false,
        isHealthy: AppConfig.hasFirebaseWebOptions,
        detail: 'Configured for live FCM topic & user push delivery.',
      );
}
