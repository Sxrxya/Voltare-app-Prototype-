import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart' as fb_core;
import 'package:firebase_storage/firebase_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_config.dart';
import '../../models/voltare_models.dart';
import '../college_email_validator.dart';
import '../dio_client.dart';
import '../fcm_notification_service.dart';
import '../secure_session_storage.dart';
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

  Future<AuthSessionResult> _sessionForFirebaseUser(
    fb_auth.User fbUser, {
    String accountType = 'candidate',
    Map<String, dynamic> profile = const {},
  }) async {
    final idToken = await fbUser.getIdToken() ?? '';
    if (idToken.isEmpty) {
      throw AppSessionException('Firebase did not return an ID token.');
    }
    _dioClient.setToken(idToken);

    if (AppConfig.hasBackendUrl) {
      final response = await _dioClient.raw.post<Map<String, dynamic>>(
        '/api/profile/bootstrap',
        data: {'accountType': accountType, ...profile},
      );
      final userJson = response.data?['user'] as Map<String, dynamic>?;
      if (userJson == null) {
        throw AppSessionException('The backend returned no user profile.');
      }
      await _establishDurableSession();
      return AuthSessionResult(
        token: idToken,
        user: AuthUser.fromJson(userJson),
      );
    }

    return AuthSessionResult(
      token: idToken,
      user: AuthUser(
        id: fbUser.uid,
        email: fbUser.email ?? '',
        role: accountType == 'college' ? UserRole.college : UserRole.candidate,
        fullName: profile['fullName'] as String? ??
            fbUser.displayName ??
            'Voltare User',
        phone: profile['phone'] as String? ?? fbUser.phoneNumber ?? '',
        collegeId: accountType == 'college' ? fbUser.uid : null,
        collegeName: (profile['collegeName'] as String?) ??
            profile['institutionName'] as String?,
        collegeVerified: accountType != 'college',
        department: profile['department'] as String?,
        graduationYear: profile['graduationYear'] as int?,
      ),
    );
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

  AppSessionException _emailAuthError(fb_auth.FirebaseAuthException error) {
    final message = switch (error.code) {
      'user-not-found' => 'No account was found for that email.',
      'wrong-password' || 'invalid-credential' =>
        'The email or password is incorrect.',
      'email-already-in-use' => 'An account already exists for that email. Sign in instead.',
      'invalid-email' => 'Enter a valid email address.',
      'operation-not-allowed' => 'Email and password sign-in is disabled for this app.',
      'network-request-failed' => 'Could not reach Firebase. Check your internet connection and try again.',
      'too-many-requests' => 'Too many attempts. Wait a moment and try again.',
      _ => 'Firebase authentication failed. Please try again.',
    };
    return AppSessionException(message, code: error.code);
  }

  Future<AuthSessionResult> _candidateEmailSession(
    fb_auth.User user, {
    Map<String, dynamic> profile = const {},
  }) async {
    try {
      return await _sessionForFirebaseUser(user, profile: profile);
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      final detail = error.response?.data;
      final safeMessage = status == null
          ? 'Could not reach the Voltare profile service. Check your connection and try again.'
          : (detail is Map<String, dynamic> && detail['error'] == 'INVALID_PROFILE'
              ? 'Your Candidate account was created, but its profile details could not be saved. Please try again or contact support.'
              : 'Firebase authentication succeeded, but your Candidate profile could not be loaded. Please try again.');
      throw AppSessionException(safeMessage, code: 'CANDIDATE_PROFILE_BOOTSTRAP_FAILED');
    } on AppSessionException catch (error) {
      throw AppSessionException(
        'Firebase authentication succeeded, but your Candidate profile could not be loaded. Please try again.',
        code: error.code == 'CANDIDATE_PROFILE_BOOTSTRAP_FAILED'
            ? error.code
            : 'CANDIDATE_PROFILE_BOOTSTRAP_FAILED',
      );
    }
  }

  Future<void> _establishDurableSession() async {
    try {
      final deviceId = await SecureSessionStorage.instance.getOrCreateDeviceId();
      final res = await _dioClient.raw.post<Map<String, dynamic>>(
        '/api/auth/session',
        data: {
          'deviceId': deviceId,
          'platform': kIsWeb ? 'web' : 'android',
          'forceReplace': true,
        },
      );
      final sessionId = res.data?['sessionId'] as String?;
      if (sessionId != null && sessionId.isNotEmpty) {
        await SecureSessionStorage.instance.writeSessionId(sessionId);
      }
    } catch (_) {
      // Session registration is best-effort if endpoint is rolling out
    }
  }

  @override
  Future<AuthSessionResult> signInWithEmail({
    required String email,
    required String password,
  }) async {
    _rejectDemoCredentials(email);

    late final fb_auth.UserCredential cred;
    try {
      cred = await fb_auth.FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on fb_auth.FirebaseAuthException catch (error) {
      throw _emailAuthError(error);
    }

    final fbUser = cred.user;
    if (fbUser == null) {
      throw AppSessionException('Firebase sign-in returned no user.');
    }

    return _candidateEmailSession(fbUser);
  }

  @override
  Future<AuthSessionResult> signInWithAdminEmail({
    String? authenticatorCode,
    required String email,
    required String password,
  }) async {
    _rejectDemoCredentials(email);
    if (!AppConfig.hasBackendUrl) {
      throw AppSessionException(
        'Admin login requires the secure Voltare backend.',
        code: 'ADMIN_BACKEND_REQUIRED',
      );
    }

    try {
      late final fb_auth.UserCredential credential;
      try{
        credential=await fb_auth.FirebaseAuth.instance.signInWithEmailAndPassword(email:email.trim(),password:password);
      }on fb_auth.FirebaseAuthMultiFactorException catch(challenge){
        final factors=challenge.resolver.hints.where((hint)=>hint.factorId=='totp');
        if(factors.isEmpty||authenticatorCode==null||authenticatorCode.isEmpty)rethrow;
        final assertion=await fb_auth.TotpMultiFactorGenerator.getAssertionForSignIn(factors.first.uid,authenticatorCode);
        credential=await challenge.resolver.resolveSignIn(assertion);
      }
      final fbUser = credential.user;
      if (fbUser == null) {
        throw AppSessionException('Firebase sign-in returned no user.');
      }

      final idToken = await fbUser.getIdToken() ?? '';
      if (idToken.isEmpty) {
        throw AppSessionException('Firebase did not return an ID token.');
      }
      _dioClient.setToken(idToken);

      final response = await _dioClient.raw.get<Map<String, dynamic>>(
        '/api/admin/session',
      );
      final userJson = response.data?['user'] as Map<String, dynamic>?;
      if (userJson == null ||
          AuthUser.fromJson(userJson).role != UserRole.superAdmin) {
        throw AppSessionException(
          'This account is not authorized for administrator access.',
          code: 'ADMIN_ACCESS_DENIED',
        );
      }
      await _establishDurableSession();
      return AuthSessionResult(
        token: idToken,
        user: AuthUser.fromJson(userJson),
      );
    } on fb_auth.FirebaseAuthMultiFactorException {
      throw AppSessionException(
        'Multi-factor authentication is required. Enter your authenticator code to continue.',
        code: 'MFA_REQUIRED',
      );
    } catch (error) {
      _dioClient.setToken(null);
      var signOutFailed = false;
      try {
        await fb_auth.FirebaseAuth.instance.signOut();
      } catch (_) {
        signOutFailed = true;
      }
      if (signOutFailed) {
        throw AppSessionException(
          'Admin access failed. Firebase could not sign out; please sign out manually.',
        );
      }
      rethrow;
    }
  }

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
    return _sessionForFirebaseUser(fbUser);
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

    late final fb_auth.UserCredential credential;
    try {
      credential = await fb_auth.FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on fb_auth.FirebaseAuthException catch (error) {
      throw _emailAuthError(error);
    }
    final fbUser = credential.user;
    if (fbUser == null) {
      throw AppSessionException('Firebase registration returned no user.');
    }
    await fbUser.updateDisplayName(fullName.trim());

    return _candidateEmailSession(
      fbUser,
      profile: {
        'fullName': fullName.trim(),
        'phone': phone.trim(),
        'collegeName': collegeName.trim(),
        'department': department.trim(),
        'graduationYear': graduationYear,
      },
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
    throw AppSessionException(
      kCollegeEmailNotVerifiedMessage,
      code: 'COLLEGE_EMAIL_NOT_VERIFIED',
    );
  }

  Future<void> _signOutCollegeAttempt() async {
    _dioClient.setToken(null);
    if (fb_core.Firebase.apps.isEmpty) return;
    await fb_auth.FirebaseAuth.instance.signOut();
    if (_googleSignInInitialization != null) {
      await _initializeGoogleSignIn();
      await GoogleSignIn.instance.signOut();
    }
  }

  Future<void> _validateCollegeEmailOrThrow(String email) async {
    _rejectDemoCredentials(email);
    final localCheck = validateCollegeEmail(email);
    if (!localCheck.isValid) {
      throw AppSessionException(
        localCheck.message ?? kInvalidCollegeEmailMessage,
        code: localCheck.errorCode ?? 'INVALID_COLLEGE_EMAIL',
      );
    }
    if (!AppConfig.hasBackendUrl) {
      throw AppSessionException(
        'College registration requires the Voltare backend to verify the organisation email domain.',
        code: 'COLLEGE_BACKEND_REQUIRED',
      );
    }
    try {
      final response = await _dioClient.raw.post<Map<String, dynamic>>(
        '/api/college/validate-email',
        data: {'email': email.trim()},
      );
      if (response.data?['allowed'] != true) {
        throw AppSessionException(
          kCollegeDomainNotAllowlistedMessage,
          code: 'COLLEGE_DOMAIN_NOT_ALLOWLISTED',
        );
      }
    } on DioException catch (error) {
      final body = error.response?.data;
      if (body is Map<String, dynamic>) {
        final message = body['message'] as String?;
        final code = body['error'] as String?;
        if (message != null && message.isNotEmpty) {
          throw AppSessionException(
            message,
            code: code ?? 'COLLEGE_EMAIL_CHECK_FAILED',
          );
        }
      }
      throw AppSessionException(
        'Unable to verify the organisation email domain with the Voltare backend.',
        code: 'COLLEGE_EMAIL_CHECK_FAILED',
      );
    }
  }

  Future<fb_auth.User> _authenticateWithGoogleAccount({
    bool promptSelectAccount = false,
  }) async {
    fb_auth.UserCredential userCredential;

    if (kIsWeb) {
      final provider = fb_auth.GoogleAuthProvider();
      if (promptSelectAccount) {
        provider.setCustomParameters({'prompt': 'select_account'});
      }
      userCredential =
          await fb_auth.FirebaseAuth.instance.signInWithPopup(provider);
    } else {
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
      throw AppSessionException('Firebase Google sign-in returned no user.');
    }
    return fbUser;
  }

  Future<CollegeAuthOutcome> _resolveCollegeFirebaseUser(
    fb_auth.User fbUser, {
    required String provider,
  }) async {
    final email = (fbUser.email ?? '').trim();
    if (email.isEmpty) {
      await _signOutCollegeAttempt();
      throw AppSessionException(
        kInvalidCollegeEmailMessage,
        code: 'INVALID_COLLEGE_EMAIL',
      );
    }
    try {
      _rejectDemoCredentials(email);
    } catch (_) {
      await _signOutCollegeAttempt();
      rethrow;
    }

    if (!fbUser.emailVerified) {
      if (provider == 'google') {
        await _signOutCollegeAttempt();
        throw AppSessionException(
          kCollegeEmailNotVerifiedMessage,
          code: 'COLLEGE_EMAIL_NOT_VERIFIED',
        );
      }
      return CollegeAuthOutcome.pending(
        PendingCollegeAuth(
          email: email,
          emailVerified: false,
          provider: provider,
          representativeName: fbUser.displayName ?? '',
        ),
      );
    }

    if (!AppConfig.hasBackendUrl) {
      await _signOutCollegeAttempt();
      throw AppSessionException(
        'College sign-in requires the Voltare backend.',
        code: 'COLLEGE_BACKEND_REQUIRED',
      );
    }

    final idToken = await fbUser.getIdToken(true) ?? '';
    if (idToken.isEmpty) {
      await _signOutCollegeAttempt();
      throw AppSessionException('Firebase did not return an ID token.');
    }
    _dioClient.setToken(idToken);

    try {
      final response = await _dioClient.raw.get<Map<String, dynamic>>(
        '/api/profile',
      );
      final profileExists = response.data?['profileExists'] == true;
      final userJson = response.data?['user'] as Map<String, dynamic>?;
      if (profileExists && userJson != null) {
        final user = AuthUser.fromJson(userJson);
        if (user.role != UserRole.college) {
          throw AppSessionException(
            'This account is already registered with a different Voltare role.',
            code: 'ROLE_MISMATCH',
          );
        }
        return CollegeAuthOutcome.authenticated(
          AuthSessionResult(token: idToken, user: user),
        );
      }

      await _validateCollegeEmailOrThrow(email);
      return CollegeAuthOutcome.pending(
        PendingCollegeAuth(
          email: email,
          emailVerified: true,
          provider: provider,
          representativeName: fbUser.displayName ?? '',
        ),
      );
    } catch (_) {
      await _signOutCollegeAttempt();
      rethrow;
    }
  }

  @override
  Future<CollegeAuthOutcome> signInCollegeWithEmail({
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
    return _resolveCollegeFirebaseUser(fbUser, provider: 'password');
  }

  @override
  Future<CollegeAuthOutcome> signInCollegeWithGoogle() async {
    final fbUser = await _authenticateWithGoogleAccount(
      promptSelectAccount: true,
    );
    return _resolveCollegeFirebaseUser(fbUser, provider: 'google');
  }

  @override
  Future<CollegeAuthOutcome> startCollegeRegistration({
    required String representativeName,
    required String email,
    required String password,
    required String phone,
    required String institutionName,
    required String designation,
    required String address,
  }) async {
    await _validateCollegeEmailOrThrow(email);

    final credential =
        await fb_auth.FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final fbUser = credential.user;
    if (fbUser == null) {
      throw AppSessionException('Firebase registration returned no user.');
    }
    await fbUser.updateDisplayName(representativeName.trim());
    await fbUser.sendEmailVerification();

    return CollegeAuthOutcome.pending(
      PendingCollegeAuth(
        email: email.trim(),
        emailVerified: false,
        provider: 'password',
        representativeName: representativeName.trim(),
        phone: phone.trim(),
        institutionName: institutionName.trim(),
        designation: designation.trim(),
        address: address.trim(),
      ),
    );
  }

  @override
  Future<void> resendCollegeVerificationEmail() async {
    final fbUser = fb_auth.FirebaseAuth.instance.currentUser;
    if (fbUser == null) {
      throw AppSessionException(
        'Sign in with your college email to resend the verification link.',
      );
    }
    await fbUser.sendEmailVerification();
  }

  @override
  Future<CollegeAuthOutcome> completeCollegeRegistration({
    required String representativeName,
    required String phone,
    required String institutionName,
    required String designation,
    required String address,
  }) async {
    var fbUser = fb_auth.FirebaseAuth.instance.currentUser;
    if (fbUser == null) {
      throw AppSessionException(
        'No verified college session found. Please sign in again.',
      );
    }
    await fbUser.reload();
    fbUser = fb_auth.FirebaseAuth.instance.currentUser;
    if (fbUser == null || !fbUser.emailVerified) {
      throw AppSessionException(
        kCollegeEmailNotVerifiedMessage,
        code: 'COLLEGE_EMAIL_NOT_VERIFIED',
      );
    }

    final email = (fbUser.email ?? '').trim();
    await _validateCollegeEmailOrThrow(email);

    final idToken = await fbUser.getIdToken(true) ?? '';
    if (idToken.isEmpty) {
      throw AppSessionException('Firebase did not return an ID token.');
    }
    _dioClient.setToken(idToken);

    try {
      final response = await _dioClient.raw.post<Map<String, dynamic>>(
        '/api/profile/bootstrap',
        data: {
          'accountType': 'college',
          'fullName': representativeName.trim(),
          'phone': phone.trim(),
          'institutionName': institutionName.trim(),
          'representativeDesignation': designation.trim(),
          'institutionAddress': address.trim(),
        },
      );
      final userJson = response.data?['user'] as Map<String, dynamic>?;
      if (userJson == null) {
        throw AppSessionException('The backend returned no user profile.');
      }
      return CollegeAuthOutcome.authenticated(
        AuthSessionResult(
          token: idToken,
          user: AuthUser.fromJson(userJson),
        ),
      );
    } on DioException catch (error) {
      final body = error.response?.data;
      if (body is Map<String, dynamic>) {
        final message = body['message'] as String?;
        final code = body['error'] as String?;
        if (message != null && message.isNotEmpty) {
          throw AppSessionException(
            message,
            code: code ?? 'COLLEGE_REGISTRATION_FAILED',
          );
        }
      }
      rethrow;
    }
  }

  @override
  Future<void> cancelPendingCollegeRegistration() => _signOutCollegeAttempt();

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

    final idToken = await fbUser.getIdToken() ?? token ?? '';
    if (idToken.isEmpty) return null;
    _dioClient.setToken(idToken);

    // Bootstrap is idempotent by Firebase UID: existing profiles are returned
    // untouched, while interrupted registrations can recover a missing profile.
    final session = await _candidateEmailSession(fbUser);
    return session.user;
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
  Stream<String> get onTokenRefresh =>
      FcmNotificationService.instance.onTokenRefresh;

  @override
  Future<String?> requestDeviceToken() =>
      FcmNotificationService.instance.getDeviceToken();

  @override
  Future<void> dispatchNotification(NotificationItem item) async {
    throw UnsupportedError(
      'Push delivery is server-side; no backend dispatch endpoint is configured.',
    );
  }

  @override
  AdapterHealth healthCheck() => AdapterHealth(
        name: 'Push Notifications (FCM)',
        modeLabel: 'Production Adapter',
        isSimulated: false,
        isHealthy: AppConfig.isAndroid && fb_core.Firebase.apps.isNotEmpty,
        detail: AppConfig.isAndroid && fb_core.Firebase.apps.isNotEmpty
            ? 'Firebase is initialized for Android FCM.'
            : 'Android Firebase initialization is required for FCM.',
      );
}
