import 'dart:convert';
import 'dart:typed_data';

import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_config.dart';
import '../../data/demo_database.dart';
import '../../models/voltare_models.dart';
import '../college_email_validator.dart';
import 'service_interfaces.dart';

class DemoAuthAdapter implements AuthServiceAdapter {
  DemoAuthAdapter(this._db);

  final DemoDatabase _db;
  PendingCollegeAuth? _pendingCollege;
  String? _pendingCollegePassword;

  @override
  bool get isSimulated => true;

  @override
  String get adapterLabel => 'Simulated Auth (Demo Mode)';

  @override
  Future<AuthSessionResult> signInWithEmail({
    required String email,
    required String password,
  }) async {
    await _db.ensureInitialized();
    final user = _db.authenticateEmail(email, password);
    final token = 'demo:${user.id}';
    await _db.saveActiveSessionUserId(user.id);
    return AuthSessionResult(token: token, user: user);
  }

  @override
  Future<AuthSessionResult> signInWithAdminEmail({
    String? authenticatorCode,
    required String email,
    required String password,
  }) async {
    final result = await signInWithEmail(email: email, password: password);
    if (result.user.role != UserRole.superAdmin) {
      await signOut();
      throw AppSessionException(
        'This account is not an administrator.',
        code: 'ADMIN_ACCESS_DENIED',
      );
    }
    return result;
  }

  @override
  Future<AuthSessionResult> signInWithGoogle() async {
    throw AppSessionException(
      'Google Sign-In is available only in Production Mode.',
      code: 'GOOGLE_SIGNIN_DISABLED_IN_DEMO',
    );
  }

  @override
  Future<OtpChallengeResult> sendPhoneOtp({
    required String phone,
  }) async {
    await _db.ensureInitialized();
    final cleaned = phone.replaceAll(RegExp(r'\s+'), '');

    if (cleaned.length < 10) {
      throw AppSessionException(
        'Enter a valid phone number with country code.',
      );
    }

    final user = _db.findOrDefaultUserByPhone(cleaned);
    final masked =
        '${cleaned.substring(0, 4)} ••••• ${cleaned.substring(cleaned.length - 3)}';

    return OtpChallengeResult(
      maskedContact: masked,
      verificationId: 'demo_otp_${user.id}',
      demoHint:
          'Demo OTP active: enter ${DemoDatabase.demoOtpCode} (signs in as ${user.fullName})',
    );
  }

  @override
  Future<AuthSessionResult> verifyPhoneOtp({
    required String phone,
    required String code,
    String? verificationId,
  }) async {
    await _db.ensureInitialized();

    if (code.trim() != DemoDatabase.demoOtpCode) {
      throw AppSessionException(
        'Invalid verification code. Use Demo OTP ${DemoDatabase.demoOtpCode}.',
        code: 'INVALID_OTP',
      );
    }

    final user = _db.findOrDefaultUserByPhone(phone);
    await _db.saveActiveSessionUserId(user.id);

    return AuthSessionResult(
      token: 'demo:${user.id}',
      user: user,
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
    final user = await _db.registerCandidate(
      fullName: fullName,
      email: email,
      password: password,
      phone: phone,
      collegeName: collegeName,
      department: department,
      graduationYear: graduationYear,
    );

    await _db.saveActiveSessionUserId(user.id);

    return AuthSessionResult(
      token: 'demo:${user.id}',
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
    final check = validateCollegeEmail(email);
    if (!check.isValid) {
      throw AppSessionException(
        check.message ?? kInvalidCollegeEmailMessage,
        code: check.errorCode ?? 'INVALID_COLLEGE_EMAIL',
      );
    }

    final user = await _db.registerCollege(
      representativeName: representativeName,
      email: email,
      password: password,
      phone: phone,
      institutionName: institutionName,
      designation: designation,
      address: address,
    );

    await _db.saveActiveSessionUserId(user.id);

    return AuthSessionResult(
      token: 'demo:${user.id}',
      user: user,
    );
  }

  @override
  Future<CollegeAuthOutcome> signInCollegeWithEmail({
    required String email,
    required String password,
  }) async {
    final result = await signInWithEmail(email: email, password: password);
    if (result.user.role != UserRole.college) {
      await signOut();
      throw AppSessionException(
        'This account is not registered as a College account.',
        code: 'ROLE_MISMATCH',
      );
    }
    return CollegeAuthOutcome.authenticated(result);
  }

  @override
  Future<CollegeAuthOutcome> signInCollegeWithGoogle() async {
    throw AppSessionException(
      'College Google Sign-In is available only in Production Mode.',
      code: 'GOOGLE_SIGNIN_DISABLED_IN_DEMO',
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
    final check = validateCollegeEmail(email);
    if (!check.isValid) {
      throw AppSessionException(
        check.message ?? kInvalidCollegeEmailMessage,
        code: check.errorCode ?? 'INVALID_COLLEGE_EMAIL',
      );
    }
    final pending = PendingCollegeAuth(
      email: email.trim(),
      emailVerified: false,
      provider: 'password',
      representativeName: representativeName.trim(),
      phone: phone.trim(),
      institutionName: institutionName.trim(),
      designation: designation.trim(),
      address: address.trim(),
    );
    _pendingCollege = pending;
    _pendingCollegePassword = password;
    return CollegeAuthOutcome.pending(pending);
  }

  @override
  Future<void> resendCollegeVerificationEmail() async {
    if (_pendingCollege == null) {
      throw AppSessionException('No pending college registration found.');
    }
  }

  @override
  Future<CollegeAuthOutcome> completeCollegeRegistration({
    required String representativeName,
    required String phone,
    required String institutionName,
    required String designation,
    required String address,
  }) async {
    final pending = _pendingCollege;
    final password = _pendingCollegePassword;
    if (pending == null || password == null) {
      throw AppSessionException('No pending college registration found.');
    }
    final result = await registerCollege(
      representativeName: representativeName,
      email: pending.email,
      password: password,
      phone: phone,
      institutionName: institutionName,
      designation: designation,
      address: address,
    );
    _pendingCollege = null;
    _pendingCollegePassword = null;
    return CollegeAuthOutcome.authenticated(result);
  }

  @override
  Future<void> cancelPendingCollegeRegistration() async {
    _pendingCollege = null;
    _pendingCollegePassword = null;
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    await _db.ensureInitialized();
  }

  @override
  Future<AuthUser?> restoreCurrentUser(String? token) async {
    await _db.ensureInitialized();

    final uid = token != null && token.startsWith('demo:')
        ? token.substring(5)
        : await _db.readActiveSessionUserId();

    if (uid == null) return null;

    return _db.findUserById(uid);
  }

  @override
  Future<void> signOut() async {
    await _db.saveActiveSessionUserId(null);
  }

  @override
  AdapterHealth healthCheck() => const AdapterHealth(
        name: 'Firebase Authentication',
        modeLabel: 'Simulated (Demo Mode)',
        isSimulated: true,
        isHealthy: true,
        detail:
            'Using isolated demo credentials and demo OTP (123456). Disabled automatically when DEMO_MODE=false.',
      );
}

class DemoWixCmsAdapter implements JobsCmsAdapter {
  DemoWixCmsAdapter(this._db);

  final DemoDatabase _db;

  @override
  bool get isSimulated => true;

  @override
  String get adapterLabel =>
      'Simulated Wix CMS (${AppConfig.wixJobsCollection})';

  @override
  Future<List<JobRecord>> fetchJobs({
    bool includeClosed = false,
    bool inlineErrors = false,
  }) async {
    await _db.ensureInitialized();

    return includeClosed ? _db.jobs : _db.jobs.where((j) => j.isOpen).toList();
  }

  @override
  Future<JobRecord> createJob(JobRecord draft) => _db.createJob(draft);

  @override
  Future<JobRecord> updateJob(JobRecord updated) => _db.updateJob(updated);

  @override
  Future<JobRecord> toggleJobStatus(
    String wixRecordId,
    bool isOpen,
  ) async {
    final existing = _db.jobs.firstWhere((j) => j.wixRecordId == wixRecordId);

    return _db.updateJob(existing.copyWith(isOpen: isOpen));
  }

  @override
  AdapterHealth healthCheck() => AdapterHealth(
        name: 'Wix CMS (${AppConfig.wixJobsCollection})',
        modeLabel: 'Simulated (Demo Mode)',
        isSimulated: true,
        isHealthy: true,
        detail:
            'Serving ${_db.jobs.length} persistent demo roles stored locally on device.',
      );
}

class DemoResumeStorageAdapter implements ResumeStorageAdapter {
  DemoResumeStorageAdapter(this._db);

  final DemoDatabase _db;

  @override
  bool get isSimulated => true;

  @override
  String get adapterLabel => 'Simulated Firebase Storage';

  @override
  Future<ResumeFileRecord> uploadResume({
    required String ownerId,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final record = ResumeFileRecord(
      resumeId: 'res_${DateTime.now().millisecondsSinceEpoch}',
      ownerId: ownerId,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: bytes.length,
      uploadedAt: DateTime.now().toIso8601String(),
      contentBase64: base64Encode(bytes),
    );

    return _db.saveResume(record);
  }

  @override
  Future<ResumeFileRecord?> fetchResume(String resumeId) async {
    await _db.ensureInitialized();
    return _db.getResume(resumeId);
  }

  @override
  Future<void> deleteResume(String resumeId) async {
    // Owner verified in notifier/db.
    await _db.ensureInitialized();
  }

  @override
  AdapterHealth healthCheck() => const AdapterHealth(
        name: 'Firebase Storage (Resumes)',
        modeLabel: 'Simulated (Demo Mode)',
        isSimulated: true,
        isHealthy: true,
        detail:
            'Storing PDF/DOCX resume metadata & bytes locally in demo vault.',
      );
}

class DemoTeableBackupAdapter implements BackupSyncAdapter {
  DemoTeableBackupAdapter(this._db);

  final DemoDatabase _db;

  @override
  bool get isSimulated => true;

  @override
  String get adapterLabel => 'Simulated Teable Backup';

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
      status: 'SIMULATED',
      attemptedAt: DateTime.now().toIso8601String(),
      detail: 'Simulated Teable backup archived record locally.',
    );
  }

  @override
  Future<List<SyncLogEvent>> triggerReconciliation({
    required int jobsCount,
    required int applicationsCount,
    required int collegesCount,
  }) {
    return _db.triggerReconciliation();
  }

  @override
  AdapterHealth healthCheck() => AdapterHealth(
        name: 'Teable One-Way Backup',
        modeLabel: 'Simulated (Demo Mode)',
        isSimulated: true,
        isHealthy: true,
        detail:
            'Recording sync audit events locally (${_db.syncLogs.length} journal entries).',
      );
}

class DemoFilloutFormAdapter implements FilloutFormAdapter {
  @override
  bool get isSimulated => true;

  @override
  String get adapterLabel => 'Simulated Fillout Adapter';

  @override
  bool isValidApplyLink(String rawUrl) => AppConfig.isSafeApplyUrl(rawUrl);

  @override
  Future<bool> launchExternalForm(String rawUrl) async {
    if (!isValidApplyLink(rawUrl)) return false;

    final uri = Uri.parse(rawUrl.trim());

    return launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  AdapterHealth healthCheck() => const AdapterHealth(
        name: 'Fillout External Forms',
        modeLabel: 'Simulated (Demo Mode)',
        isSimulated: true,
        isHealthy: true,
        detail:
            'Validates HTTPS Fillout apply URLs and supports simulated external confirmation.',
      );
}

class DemoPushNotificationAdapter implements PushNotificationAdapter {
  @override
  bool get isSimulated => true;

  @override
  String get adapterLabel => 'Simulated Push Notifications';

  @override
  Stream<String> get onTokenRefresh => const Stream<String>.empty();

  @override
  Future<String?> requestDeviceToken() async => 'demo-fcm-device-token';

  @override
  Future<void> dispatchNotification(NotificationItem item) async {
    // Dispatched directly into persistent local notification stream.
  }

  @override
  AdapterHealth healthCheck() => const AdapterHealth(
        name: 'Push Notifications (FCM)',
        modeLabel: 'Simulated (Demo Mode)',
        isSimulated: true,
        isHealthy: true,
        detail: 'Delivers instant in-app alerts across role dashboards.',
      );
}
