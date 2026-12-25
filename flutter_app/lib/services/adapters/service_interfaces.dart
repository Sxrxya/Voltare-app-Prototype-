import 'dart:typed_data';
import 'dart:async';

import '../../models/voltare_models.dart';

class OtpChallengeResult {
  const OtpChallengeResult({
    required this.maskedContact,
    this.verificationId,
    this.demoHint,
  });

  final String maskedContact;
  final String? verificationId;
  final String? demoHint;
}

class AuthSessionResult {
  const AuthSessionResult({
    required this.token,
    required this.user,
  });

  final String token;
  final AuthUser user;
}

class PendingCollegeAuth {
  const PendingCollegeAuth({
    required this.email,
    required this.emailVerified,
    required this.provider,
    this.representativeName = '',
    this.phone = '',
    this.institutionName = '',
    this.designation = 'Training & Placement Officer',
    this.address = '',
  });

  final String email;
  final bool emailVerified;
  final String provider; // 'password' | 'google'
  final String representativeName;
  final String phone;
  final String institutionName;
  final String designation;
  final String address;

  PendingCollegeAuth copyWith({
    bool? emailVerified,
    String? representativeName,
    String? phone,
    String? institutionName,
    String? designation,
    String? address,
  }) {
    return PendingCollegeAuth(
      email: email,
      emailVerified: emailVerified ?? this.emailVerified,
      provider: provider,
      representativeName: representativeName ?? this.representativeName,
      phone: phone ?? this.phone,
      institutionName: institutionName ?? this.institutionName,
      designation: designation ?? this.designation,
      address: address ?? this.address,
    );
  }
}

class CollegeAuthOutcome {
  const CollegeAuthOutcome.authenticated(this.session) : pending = null;
  const CollegeAuthOutcome.pending(this.pending) : session = null;

  final AuthSessionResult? session;
  final PendingCollegeAuth? pending;

  bool get isAuthenticated => session != null;
}

/// Authentication contract shared by Demo and Production adapters.
abstract class AuthServiceAdapter {
  bool get isSimulated;
  String get adapterLabel;

  Future<AuthSessionResult> signInWithEmail({
    required String email,
    required String password,
  });

  Future<AuthSessionResult> signInWithAdminEmail({
    String? authenticatorCode,
    required String email,
    required String password,
  });

  Future<AuthSessionResult> signInWithGoogle();

  Future<OtpChallengeResult> sendPhoneOtp({
    required String phone,
  });

  Future<AuthSessionResult> verifyPhoneOtp({
    required String phone,
    required String code,
    String? verificationId,
  });

  Future<AuthSessionResult> registerCandidate({
    required String fullName,
    required String email,
    required String password,
    required String phone,
    required String collegeName,
    required String department,
    required int graduationYear,
  });

  Future<AuthSessionResult> registerCollege({
    required String representativeName,
    required String email,
    required String password,
    required String phone,
    required String institutionName,
    required String designation,
    required String address,
  });

  Future<CollegeAuthOutcome> signInCollegeWithEmail({
    required String email,
    required String password,
  });

  Future<CollegeAuthOutcome> signInCollegeWithGoogle();

  Future<CollegeAuthOutcome> startCollegeRegistration({
    required String representativeName,
    required String email,
    required String password,
    required String phone,
    required String institutionName,
    required String designation,
    required String address,
  });

  Future<void> resendCollegeVerificationEmail();

  Future<CollegeAuthOutcome> completeCollegeRegistration({
    required String representativeName,
    required String phone,
    required String institutionName,
    required String designation,
    required String address,
  });

  Future<void> cancelPendingCollegeRegistration();

  Future<void> requestPasswordReset(String email);
  Future<AuthUser?> restoreCurrentUser(String? token);
  Future<void> signOut();
  AdapterHealth healthCheck();
}

abstract class JobsCmsAdapter {
  bool get isSimulated;
  String get adapterLabel;

  Future<List<JobRecord>> fetchJobs({
    bool includeClosed = false,
    bool inlineErrors = false,
  });
  Future<JobRecord> createJob(JobRecord draft);
  Future<JobRecord> updateJob(JobRecord updated);
  Future<JobRecord> toggleJobStatus(String wixRecordId, bool isOpen);
  AdapterHealth healthCheck();
}

abstract class ResumeStorageAdapter {
  bool get isSimulated;
  String get adapterLabel;

  Future<ResumeFileRecord> uploadResume({
    required String ownerId,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  });

  Future<ResumeFileRecord?> fetchResume(String resumeId);
  Future<void> deleteResume(String resumeId);
  AdapterHealth healthCheck();
}

abstract class BackupSyncAdapter {
  bool get isSimulated;
  String get adapterLabel;

  Future<SyncLogEvent> mirrorRecord({
    required String collectionName,
    required String sourceRecordId,
    required Map<String, dynamic> fields,
  });

  Future<List<SyncLogEvent>> triggerReconciliation({
    required int jobsCount,
    required int applicationsCount,
    required int collegesCount,
  });

  AdapterHealth healthCheck();
}

abstract class FilloutFormAdapter {
  bool get isSimulated;
  String get adapterLabel;

  bool isValidApplyLink(String rawUrl);
  Future<bool> launchExternalForm(String rawUrl);
  AdapterHealth healthCheck();
}

abstract class PushNotificationAdapter {
  bool get isSimulated;
  String get adapterLabel;
  Stream<String> get onTokenRefresh;

  Future<String?> requestDeviceToken();
  Future<void> dispatchNotification(NotificationItem item);
  AdapterHealth healthCheck();
}

abstract interface class FcmTokenRegistrationClient {
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
  });

  Future<void> removeDeviceToken({required String token});
}
