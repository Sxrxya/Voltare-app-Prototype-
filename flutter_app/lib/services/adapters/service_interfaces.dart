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

/// Someone signed in who still has to send their college's details.
class PendingCollegeAuth {
  const PendingCollegeAuth({
    required this.email,
    this.representativeName = '',
  });

  final String email;
  final String representativeName;
}

/// Raised when a sign-in needs a decision from the person before going on.
abstract class AccountChoiceCode {
  /// No VOLTARE account exists yet: ask whether to open a candidate or a
  /// college one, so that a wrong login tab never decides it.
  static const newAccount = 'ACCOUNT_TYPE_REQUIRED';

  /// The College tab was used with an email that has a candidate account.
  static const candidateAccount = 'CANDIDATE_ACCOUNT';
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
    required CandidateDetails details,
    required String email,
    required String password,
  });

  /// What is already known about the signed-in candidate.
  Future<Map<String, dynamic>> loadCandidateDetails();

  /// Saves the answers the candidate ID is made from and returns the account.
  Future<AuthUser> saveCandidateDetails(CandidateDetails details);

  Future<CollegeAuthOutcome> signInCollegeWithEmail({
    required String email,
    required String password,
  });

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

  /// Opens the signed-in person's candidate account, creating it if needed.
  Future<AuthSessionResult> continueAsCandidate();

  /// Lets a new sign-in send college details instead.
  Future<PendingCollegeAuth> continueAsCollege();

  /// Asks an administrator to turn a candidate account into a college one.
  Future<void> requestCollegeAccount(String institutionName);

  /// Whether the signed-in person confirms their identity with a password.
  bool get signsInWithPassword;

  /// Signs the current person in again before something irreversible.
  Future<void> confirmIdentity({String? password});

  /// The administrator as the server sees them now, for example after they
  /// opened the link that confirms their email address.
  Future<AuthUser> reloadAdmin();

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
