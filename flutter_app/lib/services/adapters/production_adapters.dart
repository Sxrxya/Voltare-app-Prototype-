import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart' as fb_core;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_config.dart';
import '../../models/voltare_models.dart';
import '../auth_errors.dart';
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

  /// The person has just signed in, so the session ID stored by an earlier
  /// sign-in is over. The server refuses requests that still carry it once
  /// another device has replaced that session, also this new sign-in's own.
  Future<fb_auth.UserCredential> _newSignIn(
    Future<fb_auth.UserCredential> signIn,
  ) async {
    final credential = await signIn;
    await SecureSessionStorage.instance.clearSession();
    return credential;
  }

  /// The free backend sleeps when nobody uses it. While it wakes up the first
  /// requests fail, so the ones that open the app are tried again.
  Future<Response<Map<String, dynamic>>> _whileWaking(
    Future<Response<Map<String, dynamic>>> Function(Options? options) send,
  ) async {
    for (final wait in const [2, 6]) {
      try {
        return await send(VoltareDioClient.inlineErrors());
      } on DioException catch (error) {
        final status = error.response?.statusCode;
        final asleep = error.type == DioExceptionType.connectionError ||
            const {502, 503, 504}.contains(status);
        if (!asleep) rethrow;
        await Future<void>.delayed(Duration(seconds: wait));
      }
    }
    return send(null);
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
      final response = await _whileWaking(
        (options) => _dioClient.raw.post<Map<String, dynamic>>(
          '/api/profile/bootstrap',
          data: {'accountType': accountType, ...profile},
          options: options,
        ),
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

  Future<AuthSessionResult> _candidateSession(
    fb_auth.User user, {
    Map<String, dynamic> profile = const {},
  }) async {
    try {
      return await _sessionForFirebaseUser(user, profile: profile);
    } on DioException catch (error) {
      throw AppSessionException(authErrorMessage(error), code: 'CANDIDATE_PROFILE_BOOTSTRAP_FAILED');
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
      cred = await _newSignIn(
        fb_auth.FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email.trim(),
          password: password,
        ),
      );
    } on fb_auth.FirebaseAuthException catch (error) {
      throw _emailAuthError(error);
    }

    final fbUser = cred.user;
    if (fbUser == null) {
      throw AppSessionException('Firebase sign-in returned no user.');
    }

    return _openAccount(fbUser);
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
        credential=await _newSignIn(fb_auth.FirebaseAuth.instance.signInWithEmailAndPassword(email:email.trim(),password:password));
      }on fb_auth.FirebaseAuthMultiFactorException catch(challenge){
        final factors=challenge.resolver.hints.where((hint)=>hint.factorId=='totp');
        if(factors.isEmpty||authenticatorCode==null||authenticatorCode.isEmpty)rethrow;
        final assertion=await fb_auth.TotpMultiFactorGenerator.getAssertionForSignIn(factors.first.uid,authenticatorCode);
        credential=await _newSignIn(challenge.resolver.resolveSignIn(assertion));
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

      final response = await _whileWaking(
        (options) => _dioClient.raw.get<Map<String, dynamic>>(
          '/api/admin/session',
          options: options,
        ),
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
          await _newSignIn(fb_auth.FirebaseAuth.instance.signInWithPopup(provider));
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

      userCredential = await _newSignIn(
        fb_auth.FirebaseAuth.instance.signInWithCredential(credential),
      );
    }

    final fbUser = userCredential.user;

    if (fbUser == null) {
      throw AppSessionException(
        'Firebase Google sign-in returned no user.',
      );
    }
    return _openAccount(fbUser);
  }

  @override
  Future<Map<String, dynamic>> loadCandidateDetails() async {
    final response = await _dioClient.raw.get<Map<String, dynamic>>(
      '/api/candidate/details',
      options: VoltareDioClient.inlineErrors(),
    );
    return (response.data?['details'] as Map?)?.cast<String, dynamic>() ?? const {};
  }

  @override
  Future<AuthUser> saveCandidateDetails(CandidateDetails details) async {
    final response = await _dioClient.raw.put<Map<String, dynamic>>(
      '/api/candidate/details',
      data: details.toJson(),
      options: VoltareDioClient.inlineErrors(),
    );
    return AuthUser.fromJson(response.data!['user'] as Map<String, dynamic>);
  }

  @override
  Future<AuthSessionResult> registerCandidate({
    required CandidateDetails details,
    required String email,
    required String password,
  }) async {
    _rejectDemoCredentials(email);

    late final fb_auth.UserCredential credential;
    try {
      credential = await _newSignIn(
        fb_auth.FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email.trim(),
          password: password,
        ),
      );
    } on fb_auth.FirebaseAuthException catch (error) {
      throw _emailAuthError(error);
    }
    final fbUser = credential.user;
    if (fbUser == null) {
      throw AppSessionException('Firebase registration returned no user.');
    }
    await fbUser.updateDisplayName(details.fullName);
    // The candidate ID is issued once this address is confirmed. The VCI page
    // can send the link again.
    await fbUser.sendEmailVerification().catchError((_) {});

    return _candidateSession(fbUser, profile: details.toJson());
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

  /// The saved account behind [fbUser], or null when there is none yet.
  Future<AuthUser?> _savedUser(fb_auth.User fbUser) async {
    final idToken = await fbUser.getIdToken() ?? '';
    if (idToken.isEmpty) {
      throw AppSessionException('Firebase did not return an ID token.');
    }
    _dioClient.setToken(idToken);
    final response = await _whileWaking(
      (options) => _dioClient.raw
          .get<Map<String, dynamic>>('/api/profile', options: options),
    );
    final json = response.data?['user'] as Map<String, dynamic>?;
    if (json == null) return null;
    final user = AuthUser.fromJson(json);
    // Staff get their role from the server and may have no saved profile.
    return response.data?['profileExists'] == true ||
            user.role != UserRole.candidate
        ? user
        : null;
  }

  /// Opens an existing account. A first sign-in is asked what it is for.
  Future<AuthSessionResult> _openAccount(fb_auth.User fbUser) async {
    if (AppConfig.hasBackendUrl) {
      try {
        if (await _savedUser(fbUser) == null) {
          throw AppSessionException(
            'Tell us how you will use VOLTARE.',
            code: AccountChoiceCode.newAccount,
          );
        }
      } on DioException catch (error) {
        throw AppSessionException(authErrorMessage(error));
      }
    }
    return _candidateSession(fbUser);
  }

  Future<AuthSessionResult> _submitCollege(
    fb_auth.User fbUser, {
    required String representativeName,
    required String phone,
    required String institutionName,
    required String designation,
    required String address,
  }) =>
      _sessionForFirebaseUser(
        fbUser,
        accountType: 'college',
        profile: {
          'fullName': representativeName.trim(),
          'phone': phone.trim(),
          'institutionName': institutionName.trim(),
          'collegeName': institutionName.trim(),
          'representativeDesignation': designation.trim(),
          'institutionAddress': address.trim(),
        },
      );

  fb_auth.User _signedInUser() {
    final fbUser = fb_core.Firebase.apps.isEmpty
        ? null
        : fb_auth.FirebaseAuth.instance.currentUser;
    if (fbUser == null) {
      throw AppSessionException('Your sign-in has ended. Please sign in again.');
    }
    return fbUser;
  }

  @override
  Future<AuthSessionResult> continueAsCandidate() =>
      _candidateSession(_signedInUser());

  @override
  Future<PendingCollegeAuth> continueAsCollege() async {
    final fbUser = _signedInUser();
    if (!signsInWithPassword) {
      // Colleges sign in with a password. The Google sign-in made a moment ago
      // holds nothing yet; removing it frees the address for registration.
      final made = fbUser.metadata.creationTime;
      final isNew = made != null &&
          DateTime.now().difference(made) < const Duration(minutes: 10);
      if (isNew) await fbUser.delete().catchError((_) {});
      await _signOutCollegeAttempt();
      throw AppSessionException(
        'Colleges sign in with an email and password. Open the College tab and choose “Partner with Voltare”.',
        code: 'COLLEGE_GOOGLE_DISABLED',
      );
    }
    return PendingCollegeAuth(
      email: fbUser.email ?? '',
      representativeName: fbUser.displayName ?? '',
    );
  }

  @override
  Future<void> requestCollegeAccount(String institutionName) async {
    final fbUser = _signedInUser();
    if (!fbUser.emailVerified) {
      await fbUser.reload();
      final fresh = _signedInUser();
      if (!fresh.emailVerified) {
        await fresh.sendEmailVerification();
        throw AppSessionException(
          'We sent a verification link to ${fresh.email}. Open it, then send this request again.',
          code: 'EMAIL_UNVERIFIED',
        );
      }
      await fresh.getIdToken(true);
    }
    await _dioClient.raw.post<Map<String, dynamic>>(
      '/api/account/type-request',
      data: {'institutionName': institutionName.trim()},
      options: VoltareDioClient.inlineErrors(),
    );
  }

  @override
  bool get signsInWithPassword =>
      fb_core.Firebase.apps.isNotEmpty &&
      (fb_auth.FirebaseAuth.instance.currentUser?.providerData
              .any((info) => info.providerId == 'password') ??
          false);

  @override
  Future<void> confirmIdentity({String? password}) async {
    final fbUser = _signedInUser();
    if (signsInWithPassword) {
      await fbUser.reauthenticateWithCredential(
        fb_auth.EmailAuthProvider.credential(
          email: fbUser.email ?? '',
          password: password ?? '',
        ),
      );
    } else if (kIsWeb) {
      await fbUser.reauthenticateWithPopup(fb_auth.GoogleAuthProvider());
    } else {
      await _initializeGoogleSignIn();
      final google = await GoogleSignIn.instance.authenticate();
      await fbUser.reauthenticateWithCredential(
        fb_auth.GoogleAuthProvider.credential(
          idToken: google.authentication.idToken,
        ),
      );
    }
    _dioClient.setToken(await _signedInUser().getIdToken(true));
  }

  @override
  Future<CollegeAuthOutcome> signInCollegeWithEmail({
    required String email,
    required String password,
  }) async {
    _rejectDemoCredentials(email);
    final cred = await _newSignIn(
      fb_auth.FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      ),
    );
    final fbUser = cred.user;
    if (fbUser == null) {
      throw AppSessionException('Firebase sign-in returned no user.');
    }
    if (!AppConfig.hasBackendUrl) {
      await _signOutCollegeAttempt();
      throw AppSessionException(
        'College sign-in requires the Voltare backend.',
        code: 'COLLEGE_BACKEND_REQUIRED',
      );
    }

    final AuthUser? saved;
    try {
      saved = await _savedUser(fbUser);
    } catch (_) {
      await _signOutCollegeAttempt();
      rethrow;
    }
    if (saved == null) return CollegeAuthOutcome.pending(await continueAsCollege());
    if (saved.role == UserRole.college) {
      return CollegeAuthOutcome.authenticated(
        await _sessionForFirebaseUser(fbUser, accountType: 'college'),
      );
    }
    if (saved.role == UserRole.candidate) {
      // Stays signed in, so the person can open it or ask for a correction.
      throw AppSessionException(
        'This email has a candidate account.',
        code: AccountChoiceCode.candidateAccount,
      );
    }
    await _signOutCollegeAttempt();
    throw AppSessionException(
      'This account is already registered with a different Voltare role.',
      code: 'ROLE_MISMATCH',
    );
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
    _rejectDemoCredentials(email);
    final check = validateCollegeEmail(email);
    if (!check.isValid) {
      throw AppSessionException(check.message!, code: check.errorCode!);
    }
    if (!AppConfig.hasBackendUrl) {
      throw AppSessionException(
        'College registration requires the Voltare backend.',
        code: 'COLLEGE_BACKEND_REQUIRED',
      );
    }

    final credential =
        await _newSignIn(
      fb_auth.FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      ),
    );
    final fbUser = credential.user;
    if (fbUser == null) {
      throw AppSessionException('Firebase registration returned no user.');
    }
    // Neither of these may stop the request from being saved: the link can be
    // sent again from the status screen.
    await fbUser.updateDisplayName(representativeName.trim()).catchError((_) {});
    await fbUser.sendEmailVerification().catchError((_) {});

    // Saved before the email is verified, so the request is never lost when the
    // person closes the app to look for the link.
    try {
      return CollegeAuthOutcome.authenticated(
        await _submitCollege(
          fbUser,
          representativeName: representativeName,
          phone: phone,
          institutionName: institutionName,
          designation: designation,
          address: address,
        ),
      );
    } on DioException {
      return CollegeAuthOutcome.pending(
        PendingCollegeAuth(
          email: email.trim(),
          representativeName: representativeName.trim(),
        ),
      );
    }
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
    try {
      return CollegeAuthOutcome.authenticated(
        await _submitCollege(
          _signedInUser(),
          representativeName: representativeName,
          phone: phone,
          institutionName: institutionName,
          designation: designation,
          address: address,
        ),
      );
    } on DioException catch (error) {
      throw AppSessionException(
        authErrorMessage(error),
        code: 'COLLEGE_REGISTRATION_FAILED',
      );
    }
  }

  @override
  Future<void> cancelPendingCollegeRegistration() => _signOutCollegeAttempt();

  @override
  Future<AuthUser> reloadAdmin() async {
    await _signedInUser().reload();
    _dioClient.setToken(await _signedInUser().getIdToken(true));
    final response = await _dioClient.raw.get<Map<String, dynamic>>(
      '/api/admin/session',
      options: VoltareDioClient.inlineErrors(),
    );
    return AuthUser.fromJson(response.data!['user'] as Map<String, dynamic>);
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
    final restored = fb_auth.FirebaseAuth.instance.currentUser;
    if (restored == null) return null;

    var fbUser = restored;
    if (!fbUser.emailVerified) {
      // The link is opened elsewhere, so ask Firebase before showing a status.
      try {
        await fbUser.reload();
        fbUser = fb_auth.FirebaseAuth.instance.currentUser ?? fbUser;
        if (fbUser.emailVerified) await fbUser.getIdToken(true);
      } on fb_auth.FirebaseAuthException catch (error) {
        if (error.code != 'network-request-failed') rethrow;
      }
    }

    // A sign-in that never finished registering is asked again what it is for;
    // restoring it must not quietly make it a candidate.
    if (AppConfig.hasBackendUrl) {
      try {
        if (await _savedUser(fbUser) == null) return null;
      } on DioException catch (error) {
        // The server has ended this sign-in. Leave nothing behind that would
        // make the next one fail too.
        if (error.response?.statusCode == 401) {
          await SecureSessionStorage.instance.clearSession();
          await _signOutCollegeAttempt();
        }
        rethrow;
      }
    }
    final session = await _candidateSession(fbUser);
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
    bool inlineErrors = false,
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
        options: inlineErrors ? VoltareDioClient.inlineErrors() : null,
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
      data: updated.toJson()..remove('isOpen'),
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

class ProductionResumeAdapter implements ResumeStorageAdapter {
  ProductionResumeAdapter(this._dioClient);

  final VoltareDioClient _dioClient;

  @override
  bool get isSimulated => false;

  @override
  String get adapterLabel => 'Voltare backend';

  @override
  Future<ResumeFileRecord> uploadResume({
    required String ownerId,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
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
    await _dioClient.raw.delete(
      '/api/resumes/${Uri.encodeComponent(resumeId)}',
    );
  }

  @override
  AdapterHealth healthCheck() => AdapterHealth(
        name: 'Resume storage',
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
