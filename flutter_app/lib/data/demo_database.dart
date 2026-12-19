import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/config/app_config.dart';
import '../models/voltare_models.dart';

class DemoAccountCredential {
  const DemoAccountCredential({
    required this.user,
    required this.password,
    required this.subtitle,
  });

  final AuthUser user;
  final String password;
  final String subtitle;
}

/// Persistent local Demo Database stored via SharedPreferences so changes made
/// by Super Admin, Recruiter, College, or Candidate survive app restarts and stay
/// strictly isolated inside `DEMO_MODE=true`.
class DemoDatabase {
  DemoDatabase._();

  static final DemoDatabase instance = DemoDatabase._();

  static const String _storageKey = 'voltare_demo_database_v1';
  static const String _sessionUserKey = 'voltare_demo_session_uid_v1';
  static const String demoPassword = String.fromEnvironment(
    'DEMO_SHARED_PASSWORD',
    defaultValue: 'Voltare@Demo2026',
  );
  static const String demoOtpCode = '123456';

  bool _initialized = false;
  SharedPreferences? _prefs;

  List<DemoAccountCredential> _accounts = [];
  List<CollegeOrgRecord> _colleges = [];
  List<JobRecord> _jobs = [];
  List<ApplicationRecord> _applications = [];
  List<StudentRecord> _students = [];
  List<CampusDrive> _drives = [];
  List<NotificationItem> _notifications = [];
  List<SyncLogEvent> _syncLogs = [];
  Map<String, ResumeFileRecord> _resumes = {};

  void _assertDemoMode() {
    if (!AppConfig.demoMode) {
      throw AppSessionException(
        'Demo database is disabled in Production Mode.',
        code: 'DEMO_BLOCKED_IN_PRODUCTION',
      );
    }
  }

  Future<void> ensureInitialized() async {
    _assertDemoMode();
    if (_initialized) return;
    _prefs ??= await SharedPreferences.getInstance();
    final saved = _prefs?.getString(_storageKey);
    if (saved != null && saved.isNotEmpty) {
      try {
        final decoded = jsonDecode(saved) as Map<String, dynamic>;
        _hydrateFromMap(decoded);
        _initialized = true;
        return;
      } catch (_) {
        // Fall through to fresh seed if stored JSON is corrupted
      }
    }
    await resetToSeed();
    _initialized = true;
  }

  Future<void> resetToSeed() async {
    _assertDemoMode();
    _prefs = await SharedPreferences.getInstance();
    await _prefs?.remove(_sessionUserKey);
    _seedInitialData();
    _initialized = true;
    await _persist();
  }

  Future<void> saveActiveSessionUserId(String? uid) async {
    _assertDemoMode();
    _prefs ??= await SharedPreferences.getInstance();
    if (uid == null || uid.isEmpty) {
      await _prefs?.remove(_sessionUserKey);
    } else {
      await _prefs?.setString(_sessionUserKey, uid);
    }
  }

  Future<String?> readActiveSessionUserId() async {
    _assertDemoMode();
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs?.getString(_sessionUserKey);
  }

  List<DemoAccountCredential> get demoQuickAccounts {
    _assertDemoMode();
    return List.unmodifiable(_accounts.take(4));
  }

  List<CollegeOrgRecord> get colleges => List.unmodifiable(_colleges);
  List<JobRecord> get jobs => List.unmodifiable(_jobs);
  List<ApplicationRecord> get applications => List.unmodifiable(_applications);
  List<StudentRecord> get students => List.unmodifiable(_students);
  List<CampusDrive> get drives => List.unmodifiable(_drives);
  List<NotificationItem> get notifications => List.unmodifiable(_notifications);
  List<SyncLogEvent> get syncLogs => List.unmodifiable(_syncLogs);

  AuthUser? findUserById(String id) {
    _assertDemoMode();
    for (final a in _accounts) {
      if (a.user.id == id) return _syncCollegeFlag(a.user);
    }
    return null;
  }

  AuthUser authenticateEmail(String email, String password) {
    _assertDemoMode();
    final cleanEmail = email.trim().toLowerCase();
    for (final acct in _accounts) {
      if (acct.user.email.toLowerCase() == cleanEmail &&
          acct.password == password) {
        return _syncCollegeFlag(acct.user);
      }
    }
    throw AppSessionException(
      'Invalid email or password. Tap any demo role card below or check credentials.',
      code: 'INVALID_CREDENTIALS',
    );
  }

  AuthUser findOrDefaultUserByPhone(String phone) {
    _assertDemoMode();
    final normalized = phone.replaceAll(RegExp(r'\s+'), '');
    for (final acct in _accounts) {
      if (acct.user.phone.replaceAll(RegExp(r'\s+'), '') == normalized) {
        return _syncCollegeFlag(acct.user);
      }
    }
    return _syncCollegeFlag(
      _accounts.firstWhere((a) => a.user.role == UserRole.candidate).user,
    );
  }

  Future<AuthUser> registerCandidate({
    required String fullName,
    required String email,
    required String password,
    required String phone,
    required String collegeName,
    required String department,
    required int graduationYear,
  }) async {
    _assertDemoMode();
    await ensureInitialized();
    final cleanEmail = email.trim().toLowerCase();
    if (_accounts.any((a) => a.user.email.toLowerCase() == cleanEmail)) {
      throw AppSessionException(
        'An account with this email already exists.',
        code: 'EMAIL_EXISTS',
      );
    }

    final user = AuthUser(
      id: 'usr_cand_${DateTime.now().millisecondsSinceEpoch}',
      email: cleanEmail,
      phone: phone.trim(),
      role: UserRole.candidate,
      fullName: fullName.trim(),
      collegeId: 'col_stxaviers',
      collegeName: collegeName.trim().isEmpty
          ? "St. Xavier's Institute of Technology"
          : collegeName.trim(),
      department: department.trim().isEmpty ? 'CSE' : department.trim(),
      graduationYear: graduationYear,
      isDemoAccount: true,
    );
    _accounts.add(
      DemoAccountCredential(
        user: user,
        password: password,
        subtitle: '${user.fullName} · ${user.department}',
      ),
    );
    await _appendSyncLog(
      collection: 'Candidates',
      recordId: user.id,
      operation: 'UPSERT',
      detail: 'Simulated backup recorded candidate registration for ${user.email}.',
    );
    await _persist();
    return user;
  }

  Future<AuthUser> registerCollege({
    required String representativeName,
    required String email,
    required String password,
    required String phone,
    required String institutionName,
    required String designation,
    required String address,
  }) async {
    _assertDemoMode();
    await ensureInitialized();
    final cleanEmail = email.trim().toLowerCase();
    if (_accounts.any((a) => a.user.email.toLowerCase() == cleanEmail)) {
      throw AppSessionException(
        'An account with this email already exists.',
        code: 'EMAIL_EXISTS',
      );
    }

    final collegeId = 'col_${DateTime.now().millisecondsSinceEpoch}';
    final org = CollegeOrgRecord(
      collegeId: collegeId,
      institutionName: institutionName.trim(),
      officialEmail: cleanEmail,
      contactNumber: phone.trim(),
      representativeName: representativeName.trim(),
      representativeDesignation:
          designation.trim().isEmpty ? 'Placement Officer' : designation.trim(),
      institutionAddress:
          address.trim().isEmpty ? 'Campus Address Provided' : address.trim(),
      verificationStatus: 'pending',
      createdAt: DateTime.now().toIso8601String(),
    );
    _colleges.insert(0, org);

    final user = AuthUser(
      id: 'usr_col_${DateTime.now().millisecondsSinceEpoch}',
      email: cleanEmail,
      phone: phone.trim(),
      role: UserRole.college,
      fullName: representativeName.trim(),
      collegeId: collegeId,
      collegeName: org.institutionName,
      collegeVerified: false,
      collegeApprovalStatus: 'pending',
      isDemoAccount: true,
    );
    _accounts.add(
      DemoAccountCredential(
        user: user,
        password: password,
        subtitle: '${user.fullName} · ${org.institutionName}',
      ),
    );

    _notifications.insert(
      0,
      NotificationItem(
        id: 'notif_${DateTime.now().millisecondsSinceEpoch}',
        recipientUserId: 'usr_super_admin',
        type: 'COLLEGE_VERIFICATION',
        title: 'New Institution Approval Pending',
        message: '${org.institutionName} submitted registration credentials.',
        relatedRoute: 'colleges',
        read: false,
        createdAt: DateTime.now().toIso8601String(),
      ),
    );
    await _appendSyncLog(
      collection: 'Colleges',
      recordId: collegeId,
      operation: 'UPSERT',
      detail: 'Simulated backup recorded pending institution ${org.institutionName}.',
    );
    await _persist();
    return user;
  }

  Future<AuthUser> updateUserProfile(AuthUser updatedUser) async {
    _assertDemoMode();
    await ensureInitialized();
    final idx = _accounts.indexWhere((a) => a.user.id == updatedUser.id);
    if (idx != -1) {
      final old = _accounts[idx];
      _accounts[idx] = DemoAccountCredential(
        user: updatedUser,
        password: old.password,
        subtitle: old.subtitle,
      );
    }
    await _appendSyncLog(
      collection: 'Candidates',
      recordId: updatedUser.id,
      operation: 'UPSERT',
      detail: 'Simulated backup updated profile for ${updatedUser.fullName}.',
    );
    await _persist();
    return updatedUser;
  }

  Future<ResumeFileRecord> saveResume(ResumeFileRecord record) async {
    _assertDemoMode();
    await ensureInitialized();
    _resumes[record.resumeId] = record;
    final idx = _accounts.indexWhere((a) => a.user.id == record.ownerId);
    if (idx != -1) {
      final old = _accounts[idx];
      _accounts[idx] = DemoAccountCredential(
        user: old.user.copyWith(
          resumeId: record.resumeId,
          resumeName: record.fileName,
        ),
        password: old.password,
        subtitle: old.subtitle,
      );
    }
    await _persist();
    return record;
  }

  ResumeFileRecord? getResume(String resumeId) {
    _assertDemoMode();
    return _resumes[resumeId];
  }

  Future<void> deleteResume(String resumeId, String ownerId) async {
    _assertDemoMode();
    await ensureInitialized();
    _resumes.remove(resumeId);
    final idx = _accounts.indexWhere((a) => a.user.id == ownerId);
    if (idx != -1) {
      final old = _accounts[idx];
      if (old.user.resumeId == resumeId) {
        _accounts[idx] = DemoAccountCredential(
          user: old.user.copyWith(clearResume: true),
          password: old.password,
          subtitle: old.subtitle,
        );
      }
    }
    await _persist();
  }

  Future<JobRecord> createJob(JobRecord draft) async {
    _assertDemoMode();
    await ensureInitialized();
    final now = DateTime.now().toIso8601String();
    final seq = 108 + _jobs.length;
    final record = JobRecord(
      wixRecordId: draft.wixRecordId.isEmpty
          ? 'wix_job_${DateTime.now().millisecondsSinceEpoch}'
          : draft.wixRecordId,
      jobId: draft.jobId.isEmpty ? 'VOL-2026-$seq' : draft.jobId,
      jobTitle: draft.jobTitle,
      companyName: draft.companyName,
      domain: draft.domain,
      location: draft.location,
      jobType: draft.jobType,
      compensation: draft.compensation,
      experience: draft.experience,
      summary: draft.summary,
      sections: draft.sections,
      applyLink: draft.applyLink,
      isApplyLinkValid: AppConfig.isSafeApplyUrl(draft.applyLink),
      isOpen: draft.isOpen,
      closingDate: draft.closingDate,
      postedAt: now,
      source: 'demo_wix_cms',
      createdByUserId: draft.createdByUserId,
    );
    _jobs.insert(0, record);

    if (record.isOpen) {
      for (final acct in _accounts) {
        if (acct.user.role == UserRole.candidate) {
          _notifications.insert(
            0,
            NotificationItem(
              id: 'notif_${DateTime.now().microsecondsSinceEpoch}',
              recipientUserId: acct.user.id,
              type: 'NEW_JOB',
              title: 'New Opportunity: ${record.jobTitle}',
              message:
                  '${record.companyName} published ${record.jobId} in ${record.location}.',
              relatedRoute: 'jobs',
              read: false,
              createdAt: now,
            ),
          );
        }
      }
    }

    await _appendSyncLog(
      collection: 'Jobswebsite',
      recordId: record.wixRecordId,
      operation: 'UPSERT',
      detail: 'Published "${record.jobTitle}" (${record.jobId}) to shared job catalog.',
    );
    await _persist();
    return record;
  }

  Future<JobRecord> updateJob(JobRecord updated) async {
    _assertDemoMode();
    await ensureInitialized();
    final idx = _jobs.indexWhere((j) => j.wixRecordId == updated.wixRecordId);
    if (idx == -1) {
      throw AppSessionException('Job record not found.', code: 'JOB_NOT_FOUND');
    }
    final sanitized = updated.copyWith(
      isApplyLinkValid: AppConfig.isSafeApplyUrl(updated.applyLink),
    );
    _jobs[idx] = sanitized;
    await _appendSyncLog(
      collection: 'Jobswebsite',
      recordId: sanitized.wixRecordId,
      operation: 'UPSERT',
      detail:
          'Updated "${sanitized.jobTitle}" (${sanitized.isOpen ? 'Open' : 'Closed'}).',
    );
    await _persist();
    return sanitized;
  }

  Future<ApplicationRecord> submitApplication({
    required AuthUser candidate,
    required JobRecord job,
    required String submissionSource,
  }) async {
    _assertDemoMode();
    await ensureInitialized();
    if (!job.isOpen) {
      throw AppSessionException(
        'This position is closed and no longer accepting applications.',
        code: 'JOB_CLOSED',
      );
    }
    if (_applications.any(
      (a) =>
          a.candidateId == candidate.id && a.wixJobRecordId == job.wixRecordId,
    )) {
      throw AppSessionException(
        'You have already applied to this position.',
        code: 'DUPLICATE_APPLICATION',
      );
    }
    if ((candidate.resumeName ?? '').isEmpty) {
      throw AppSessionException(
        'Please attach a PDF or DOCX resume before submitting.',
        code: 'RESUME_REQUIRED',
      );
    }

    final now = DateTime.now().toIso8601String();
    final app = ApplicationRecord(
      applicationId: 'app_${DateTime.now().millisecondsSinceEpoch}',
      candidateId: candidate.id,
      candidateName: candidate.fullName,
      candidateEmail: candidate.email,
      wixJobRecordId: job.wixRecordId,
      jobId: job.jobId,
      jobTitleSnapshot: job.jobTitle,
      companyNameSnapshot: job.companyName,
      collegeId: candidate.collegeId,
      resumeId: candidate.resumeId,
      resumeName: candidate.resumeName!,
      applicationStatus: ApplicationStatus.submitted,
      submissionSource: submissionSource,
      submittedAt: now,
      updatedAt: now,
    );
    _applications.insert(0, app);

    final stuIdx = _students.indexWhere((s) => s.candidateId == candidate.id);
    if (stuIdx != -1) {
      final s = _students[stuIdx];
      _students[stuIdx] = s.copyWith(applicationsCount: s.applicationsCount + 1);
    }

    _notifications.insert(
      0,
      NotificationItem(
        id: 'notif_${DateTime.now().microsecondsSinceEpoch}',
        recipientUserId: candidate.id,
        type: 'APPLICATION_SUBMITTED',
        title: 'Application Submitted',
        message:
            'Your application for ${job.jobTitle} (${job.jobId}) at ${job.companyName} was received.',
        relatedRoute: 'applications',
        read: false,
        createdAt: now,
      ),
    );

    await _appendSyncLog(
      collection: 'Applications',
      recordId: app.applicationId,
      operation: 'UPSERT',
      detail: 'Simulated Teable backup archived application ${app.applicationId}.',
    );
    await _persist();
    return app;
  }

  Future<ApplicationRecord> updateApplicationStatus(
    String applicationId,
    ApplicationStatus status,
  ) async {
    _assertDemoMode();
    await ensureInitialized();
    final idx =
        _applications.indexWhere((a) => a.applicationId == applicationId);
    if (idx == -1) {
      throw AppSessionException('Application not found.', code: 'NOT_FOUND');
    }
    final now = DateTime.now().toIso8601String();
    final updated = _applications[idx].copyWith(
      applicationStatus: status,
      updatedAt: now,
    );
    _applications[idx] = updated;

    final stuIdx =
        _students.indexWhere((s) => s.candidateId == updated.candidateId);
    if (stuIdx != -1) {
      final stu = _students[stuIdx];
      if (status == ApplicationStatus.selected) {
        _students[stuIdx] = stu.copyWith(
          placementStatus: 'Placed',
          placedCompany: updated.companyNameSnapshot,
        );
      } else if (status == ApplicationStatus.shortlisted ||
          status == ApplicationStatus.interviewScheduled) {
        if (stu.placementStatus != 'Placed') {
          _students[stuIdx] = stu.copyWith(placementStatus: 'Shortlisted');
        }
      }
    }

    _notifications.insert(
      0,
      NotificationItem(
        id: 'notif_${DateTime.now().microsecondsSinceEpoch}',
        recipientUserId: updated.candidateId,
        type: 'STATUS_UPDATE',
        title: 'Status Updated: ${status.label}',
        message:
            'Your application for ${updated.jobTitleSnapshot} (${updated.jobId}) is now "${status.label}".',
        relatedRoute: 'applications',
        read: false,
        createdAt: now,
      ),
    );

    await _appendSyncLog(
      collection: 'Applications',
      recordId: updated.applicationId,
      operation: 'UPSERT',
      detail:
          'Simulated Teable backup synced status "${status.label}" for ${updated.candidateName}.',
    );
    await _persist();
    return updated;
  }

  Future<CollegeOrgRecord> updateCollegeVerification(
    String collegeId,
    String verificationStatus,
  ) async {
    _assertDemoMode();
    await ensureInitialized();
    final idx = _colleges.indexWhere((c) => c.collegeId == collegeId);
    if (idx == -1) {
      throw AppSessionException('Institution not found.', code: 'NOT_FOUND');
    }
    final updated =
        _colleges[idx].copyWith(verificationStatus: verificationStatus);
    _colleges[idx] = updated;

    for (var i = 0; i < _accounts.length; i++) {
      final acct = _accounts[i];
      if (acct.user.collegeId == collegeId &&
          acct.user.role == UserRole.college) {
        final normalizedStatus = verificationStatus.trim().toLowerCase() == 'verified' ||
                verificationStatus.trim().toLowerCase() == 'approved'
            ? 'approved'
            : (verificationStatus.trim().toLowerCase() == 'rejected'
                ? 'rejected'
                : 'pending');
        _accounts[i] = DemoAccountCredential(
          user: acct.user.copyWith(
            collegeVerified: normalizedStatus == 'approved',
            collegeApprovalStatus: normalizedStatus,
          ),
          password: acct.password,
          subtitle: acct.subtitle,
        );
      }
    }

    await _appendSyncLog(
      collection: 'Colleges',
      recordId: collegeId,
      operation: 'UPSERT',
      detail:
          'Updated ${updated.institutionName} verification to "$verificationStatus".',
    );
    await _persist();
    return updated;
  }

  Future<StudentRecord> addOrUpdateStudent(StudentRecord student) async {
    _assertDemoMode();
    await ensureInitialized();
    final idx = _students.indexWhere((s) => s.studentId == student.studentId);
    if (idx != -1) {
      _students[idx] = student;
    } else {
      _students.insert(0, student);
    }
    await _appendSyncLog(
      collection: 'Students',
      recordId: student.studentId,
      operation: 'UPSERT',
      detail: 'Updated placement roster entry for ${student.fullName}.',
    );
    await _persist();
    return student;
  }

  Future<CampusDrive> createDrive(CampusDrive drive) async {
    _assertDemoMode();
    await ensureInitialized();
    _drives.insert(0, drive);
    await _appendSyncLog(
      collection: 'CampusDrives',
      recordId: drive.driveId,
      operation: 'UPSERT',
      detail: 'Scheduled campus drive "${drive.driveTitle}".',
    );
    await _persist();
    return drive;
  }

  Future<void> markNotificationRead(String notificationId) async {
    _assertDemoMode();
    final idx = _notifications.indexWhere((n) => n.id == notificationId);
    if (idx != -1) {
      _notifications[idx] = _notifications[idx].copyWith(read: true);
      await _persist();
    }
  }

  Future<void> markAllNotificationsRead(String userId) async {
    _assertDemoMode();
    for (var i = 0; i < _notifications.length; i++) {
      if (_notifications[i].recipientUserId == userId) {
        _notifications[i] = _notifications[i].copyWith(read: true);
      }
    }
    await _persist();
  }

  Future<List<SyncLogEvent>> triggerReconciliation() async {
    _assertDemoMode();
    await ensureInitialized();
    await _appendSyncLog(
      collection: 'AllCollections',
      recordId: 'batch_${DateTime.now().millisecondsSinceEpoch}',
      operation: 'RECONCILE',
      detail:
          'Simulated Teable reconciliation completed (${_jobs.length} jobs, ${_applications.length} applications, ${_colleges.length} colleges).',
    );
    await _persist();
    return syncLogs;
  }

  CollegeDashboardData buildCollegeDashboard(String collegeId) {
    final org = _colleges.firstWhere(
      (c) => c.collegeId == collegeId,
      orElse: () => _colleges.first,
    );
    final roster = _students.where((s) => s.collegeId == org.collegeId).toList();
    final deptNames = roster.map((s) => s.department).toSet().toList()..sort();
    final deptStats = deptNames.map((dept) {
      final ds = roster.where((s) => s.department == dept).toList();
      final selected = ds.where((s) => s.placementStatus == 'Placed').length;
      final shortlisted =
          ds.where((s) => s.placementStatus == 'Shortlisted').length;
      final applicants = ds.where((s) => s.applicationsCount > 0).length;
      return DepartmentStat(
        department: dept,
        registeredStudents: ds.length,
        applicants: applicants,
        shortlistedStudents: shortlisted,
        selectedStudents: selected,
        placementPercentage:
            ds.isEmpty ? 0 : ((selected / ds.length) * 100).round(),
      );
    }).toList();

    final selectedTotal =
        roster.where((s) => s.placementStatus == 'Placed').length;
    final drives = _drives.where((d) => d.collegeId == org.collegeId).toList();

    return CollegeDashboardData(
      college: org,
      registeredStudents: roster.length,
      totalApplications:
          roster.fold<int>(0, (sum, s) => sum + s.applicationsCount),
      selectedStudents: selectedTotal,
      activeDrives: drives.where((d) => d.driveStatus == 'Active').length,
      overallPlacementPercentage:
          roster.isEmpty ? 0 : ((selectedTotal / roster.length) * 100).round(),
      departmentStats: deptStats,
      drives: drives,
    );
  }

  AuthUser _syncCollegeFlag(AuthUser u) {
    if (u.role == UserRole.college && u.collegeId != null) {
      for (final org in _colleges) {
        if (org.collegeId == u.collegeId) {
          final raw = org.verificationStatus.trim().toLowerCase();
          final normalized = (raw == 'verified' || raw == 'approved')
              ? 'approved'
              : (raw == 'rejected' ? 'rejected' : 'pending');
          return u.copyWith(
            collegeVerified: normalized == 'approved',
            collegeApprovalStatus: normalized,
          );
        }
      }
    }
    return u;
  }

  Future<void> _appendSyncLog({
    required String collection,
    required String recordId,
    required String operation,
    required String detail,
  }) async {
    _syncLogs.insert(
      0,
      SyncLogEvent(
        id: 'sync_${DateTime.now().microsecondsSinceEpoch}',
        collectionName: collection,
        sourceRecordId: recordId,
        operation: operation,
        status: 'SIMULATED',
        attemptedAt: DateTime.now().toIso8601String(),
        detail: detail,
      ),
    );
    if (_syncLogs.length > 40) {
      _syncLogs = _syncLogs.sublist(0, 40);
    }
  }

  Future<void> _persist() async {
    final payload = {
      'accounts': _accounts
          .map(
            (a) => {
              'user': a.user.toJson(),
              'password': a.password,
              'subtitle': a.subtitle,
            },
          )
          .toList(),
      'colleges': _colleges.map((c) => c.toJson()).toList(),
      'jobs': _jobs.map((j) => j.toJson()).toList(),
      'applications': _applications.map((a) => a.toJson()).toList(),
      'students': _students.map((s) => s.toJson()).toList(),
      'drives': _drives.map((d) => d.toJson()).toList(),
      'notifications': _notifications.map((n) => n.toJson()).toList(),
      'syncLogs': _syncLogs.map((s) => s.toJson()).toList(),
      'resumes': _resumes.values.map((r) => r.toJson()).toList(),
    };
    await _prefs?.setString(_storageKey, jsonEncode(payload));
  }

  void _hydrateFromMap(Map<String, dynamic> map) {
    _accounts = (map['accounts'] as List<dynamic>? ?? []).map((raw) {
      final m = raw as Map<String, dynamic>;
      return DemoAccountCredential(
        user: AuthUser.fromJson(m['user'] as Map<String, dynamic>),
        password: m['password'] as String? ?? demoPassword,
        subtitle: m['subtitle'] as String? ?? '',
      );
    }).toList();

    _colleges = (map['colleges'] as List<dynamic>? ?? [])
        .map((e) => CollegeOrgRecord.fromJson(e as Map<String, dynamic>))
        .toList();
    _jobs = (map['jobs'] as List<dynamic>? ?? [])
        .map((e) => JobRecord.fromJson(e as Map<String, dynamic>))
        .toList();
    _applications = (map['applications'] as List<dynamic>? ?? [])
        .map((e) => ApplicationRecord.fromJson(e as Map<String, dynamic>))
        .toList();
    _students = (map['students'] as List<dynamic>? ?? [])
        .map((e) => StudentRecord.fromJson(e as Map<String, dynamic>))
        .toList();
    _drives = (map['drives'] as List<dynamic>? ?? [])
        .map((e) => CampusDrive.fromJson(e as Map<String, dynamic>))
        .toList();
    _notifications = (map['notifications'] as List<dynamic>? ?? [])
        .map((e) => NotificationItem.fromJson(e as Map<String, dynamic>))
        .toList();
    _syncLogs = (map['syncLogs'] as List<dynamic>? ?? [])
        .map((e) => SyncLogEvent.fromJson(e as Map<String, dynamic>))
        .toList();
    _resumes = {
      for (final raw in (map['resumes'] as List<dynamic>? ?? []))
        (raw as Map<String, dynamic>)['resumeId'] as String:
            ResumeFileRecord.fromJson(raw),
    };
  }

  void _seedInitialData() {
    _colleges = [
      const CollegeOrgRecord(
        collegeId: 'col_stxaviers',
        institutionName: "St. Xavier's Institute of Technology",
        officialEmail: 'college@voltare.example',
        contactNumber: '+91 44 2817 4400',
        representativeName: 'Dr. Meera Krishnan',
        representativeDesignation: 'Dean — Training & Placement',
        institutionAddress:
            '14 Cathedral Road, Gopalapuram, Chennai, Tamil Nadu 600086',
        verificationStatus: 'verified',
        createdAt: '2026-01-12T09:00:00.000Z',
      ),
      const CollegeOrgRecord(
        collegeId: 'col_deccan',
        institutionName: 'Deccan College of Engineering & Design',
        officialEmail: 'placements@deccaneng.example',
        contactNumber: '+91 40 2341 9920',
        representativeName: 'Prof. Arvind Deshmukh',
        representativeDesignation: 'Placement Officer',
        institutionAddress:
            'Banjara Hills Road No. 12, Hyderabad, Telangana 500034',
        verificationStatus: 'pending',
        createdAt: '2026-12-08T11:30:00.000Z',
      ),
    ];

    _accounts = [
      const DemoAccountCredential(
        user: AuthUser(
          id: 'usr_super_admin',
          email: 'admin@voltare.example',
          phone: '+919800000001',
          role: UserRole.superAdmin,
          fullName: 'Ananya Iyer',
          isDemoAccount: true,
        ),
        password: demoPassword,
        subtitle: 'Ananya Iyer · Full Platform & Sync Control',
      ),
      const DemoAccountCredential(
        user: AuthUser(
          id: 'usr_recruiter',
          email: 'recruiter@voltare.example',
          phone: '+919800000002',
          role: UserRole.recruiter,
          fullName: 'Vikram Menon',
          companyName: 'Aurelia FinTech & Partner Drives',
          isDemoAccount: true,
        ),
        password: demoPassword,
        subtitle: 'Vikram Menon · Jobs & Applicant Pipeline',
      ),
      const DemoAccountCredential(
        user: AuthUser(
          id: 'usr_candidate',
          email: 'candidate@voltare.example',
          phone: '+919840123456',
          role: UserRole.candidate,
          fullName: 'Rahul Kumar',
          collegeId: 'col_stxaviers',
          collegeName: "St. Xavier's Institute of Technology",
          department: 'B.E • Computer Science & Engineering',
          graduationYear: 2026,
          linkedinUrl: 'https://linkedin.com/in/rahul-kumar-voltare',
          resumeId: 'res_rahul_default',
          resumeName: 'Rahul_Kumar_Resume.pdf',
          skills: 'Java, Python, SQL, Payment Systems',
          hasCompletedVci: true,
          isDemoAccount: true,
        ),
        password: demoPassword,
        subtitle: 'Rahul Kumar · B.E CSE 2026 (OTP: 123456)',
      ),
      const DemoAccountCredential(
        user: AuthUser(
          id: 'usr_college',
          email: 'college@voltare.example',
          phone: '+914428174400',
          role: UserRole.college,
          fullName: 'Dr. Meera Krishnan',
          collegeId: 'col_stxaviers',
          collegeName: "St. Xavier's Institute of Technology",
          collegeVerified: true,
          isDemoAccount: true,
        ),
        password: demoPassword,
        subtitle: "Dr. Meera Krishnan · St. Xavier's Institute",
      ),
    ];

    _resumes = {
      'res_rahul_default': ResumeFileRecord(
        resumeId: 'res_rahul_default',
        ownerId: 'usr_candidate',
        fileName: 'Rahul_Sharma_SWE_2026.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 248320,
        uploadedAt: '2026-12-01T10:15:00.000Z',
        contentBase64: base64Encode(
          utf8.encode(
            '%PDF-1.4\n% Voltare Demo Resume — Rahul Sharma (CSE 2026)\n%%EOF',
          ),
        ),
      ),
    };

    _jobs = [
      const JobRecord(
        wixRecordId: 'wix_job_101',
        jobId: 'VOL-2026-101',
        jobTitle: 'Software Development Engineer — Full Stack',
        companyName: 'Aurelia FinTech Systems',
        domain: 'Engineering',
        location: 'Chennai',
        jobType: 'Full-time',
        compensation: '₹10 – ₹14 LPA',
        experience: '0–2 Years (2025/2026 Graduates)',
        summary:
            'Build resilient banking APIs and responsive customer applications powering cross-border treasury settlements.',
        sections: [
          JobDescriptionSection(
            heading: 'Role Overview',
            paragraphs: [
              'As a Full Stack Software Engineer at Aurelia FinTech Systems, you will partner directly with product architects to ship low-latency payment workflows and real-time analytics dashboards.',
            ],
          ),
          JobDescriptionSection(
            heading: 'Key Responsibilities',
            bullets: [
              'Design and maintain TypeScript/Node.js & Dart services with strict input validation.',
              'Build accessible, mobile-first interfaces with predictable state transitions.',
              'Write automated integration tests and participate in peer architecture reviews.',
            ],
          ),
        ],
        applyLink: 'https://forms.fillout.com/t/voltare-sde-101',
        isApplyLinkValid: true,
        isOpen: true,
        closingDate: '2027-01-20',
        postedAt: '2026-12-10T08:00:00.000Z',
        source: 'demo_wix_cms',
      ),
      const JobRecord(
        wixRecordId: 'wix_job_102',
        jobId: 'VOL-2026-102',
        jobTitle: 'Product Design Associate (UI/UX)',
        companyName: 'Kora Mobility Studio',
        domain: 'Design',
        location: 'Bengaluru',
        jobType: 'Full-time',
        compensation: '₹8.5 – ₹11 LPA',
        experience: '0–1 Years',
        summary:
            'Craft intuitive EV fleet telemetry dashboards and driver mobile experiences from research to production handoff.',
        sections: [
          JobDescriptionSection(
            heading: 'What You Will Craft',
            paragraphs: [
              'Own component libraries, usability testing sessions, and high-contrast outdoor-legible mobile interfaces for electric commercial fleets across South India.',
            ],
          ),
        ],
        isOpen: true,
        closingDate: '2027-01-28',
        postedAt: '2026-12-11T09:30:00.000Z',
        source: 'demo_wix_cms',
      ),
      const JobRecord(
        wixRecordId: 'wix_job_103',
        jobId: 'VOL-2026-103',
        jobTitle: 'Data & Decision Analyst',
        companyName: 'Meridian Health Analytics',
        domain: 'Data & Analytics',
        location: 'Hyderabad',
        jobType: 'Full-time',
        compensation: '₹9 – ₹12 LPA',
        experience: 'Freshers & 1 Year',
        summary:
            'Transform clinical operations datasets into executive forecasting models and automated hospital throughput reports.',
        sections: [
          JobDescriptionSection(
            heading: 'Core Impact',
            bullets: [
              'Build clean SQL transformation pipelines and reproducible forecasting notebooks.',
              'Partner with hospital leadership to analyze patient wait-time bottlenecks.',
            ],
          ),
        ],
        applyLink: 'https://forms.fillout.com/t/voltare-data-103',
        isApplyLinkValid: true,
        isOpen: true,
        closingDate: '2027-02-05',
        postedAt: '2026-12-12T07:45:00.000Z',
        source: 'demo_wix_cms',
      ),
      const JobRecord(
        wixRecordId: 'wix_job_104',
        jobId: 'VOL-2026-104',
        jobTitle: 'Cloud Infrastructure & DevOps Intern',
        companyName: 'Stratos Grid Technologies',
        domain: 'Engineering',
        location: 'Remote (India)',
        jobType: 'Internship',
        compensation: '₹35,000 / month + PPO',
        experience: 'Final Year Students',
        summary:
            'Automate containerized deployments, Terraform modules, and zero-downtime release pipelines on Google Cloud.',
        sections: [
          JobDescriptionSection(
            heading: 'Internship Scope',
            bullets: [
              'Maintain Docker build pipelines and Cloud Run deployment templates.',
              'High-performing interns receive pre-placement offers (PPO) within 16 weeks.',
            ],
          ),
        ],
        isOpen: true,
        closingDate: '2027-01-15',
        postedAt: '2026-12-13T10:00:00.000Z',
        source: 'demo_wix_cms',
      ),
      const JobRecord(
        wixRecordId: 'wix_job_105',
        jobId: 'VOL-2026-105',
        jobTitle: 'Embedded Firmware Engineer',
        companyName: 'Vayu Robotics',
        domain: 'Hardware & IoT',
        location: 'Chennai',
        jobType: 'Full-time',
        compensation: '₹9.5 – ₹13 LPA',
        experience: '0–2 Years',
        summary:
            'Develop deterministic C/C++ RTOS firmware for autonomous warehouse inspection drones and sensor fusion nodes.',
        sections: [
          JobDescriptionSection(
            heading: 'Technical Focus',
            bullets: [
              'Write low-level drivers over SPI, I2C, CAN, and UART interfaces on ARM Cortex-M.',
              'Benchmark power budgets and real-time control loops on hardware-in-the-loop rigs.',
            ],
          ),
        ],
        isOpen: true,
        closingDate: '2027-02-10',
        postedAt: '2026-12-13T14:20:00.000Z',
        source: 'demo_wix_cms',
      ),
      const JobRecord(
        wixRecordId: 'wix_job_106',
        jobId: 'VOL-2026-106',
        jobTitle: 'Business Operations & Strategy Analyst',
        companyName: 'Veridian Supply Chain',
        domain: 'Operations',
        location: 'Mumbai',
        jobType: 'Full-time',
        compensation: '₹8 – ₹10.5 LPA',
        experience: '0–1 Years',
        summary:
            'Optimize regional cold-chain dispatch networks and vendor SLA governance across western India hubs.',
        sections: [
          JobDescriptionSection(
            heading: 'What You Will Own',
            bullets: [
              'Analyze daily hub fulfillment variance and publish weekly corrective action plans.',
            ],
          ),
        ],
        isOpen: true,
        closingDate: '2027-01-30',
        postedAt: '2026-12-14T06:00:00.000Z',
        source: 'demo_wix_cms',
      ),
      const JobRecord(
        wixRecordId: 'wix_job_107',
        jobId: 'VOL-2026-107',
        jobTitle: 'Investment & Treasury Associate',
        companyName: 'Sovereign Capital Advisory',
        domain: 'Finance',
        location: 'Mumbai',
        jobType: 'Full-time',
        compensation: '₹11 – ₹15 LPA',
        experience: '0–2 Years',
        summary:
            'Support corporate debt structuring, DCF valuation models, and institutional quarterly portfolio reviews.',
        sections: [
          JobDescriptionSection(
            heading: 'Role Scope',
            bullets: [
              'Construct audited 3-statement financial models and sensitivity tables.',
            ],
          ),
        ],
        isOpen: true,
        closingDate: '2027-02-18',
        postedAt: '2026-12-14T11:15:00.000Z',
        source: 'demo_wix_cms',
      ),
    ];

    _applications = [
      const ApplicationRecord(
        applicationId: 'app_demo_001',
        candidateId: 'usr_candidate',
        candidateName: 'Rahul Sharma',
        candidateEmail: 'candidate@voltare.example',
        wixJobRecordId: 'wix_job_101',
        jobId: 'VOL-2026-101',
        jobTitleSnapshot: 'Software Development Engineer — Full Stack',
        companyNameSnapshot: 'Aurelia FinTech Systems',
        collegeId: 'col_stxaviers',
        resumeId: 'res_rahul_default',
        resumeName: 'Rahul_Sharma_SWE_2026.pdf',
        applicationStatus: ApplicationStatus.shortlisted,
        submissionSource: 'native',
        submittedAt: '2026-12-11T10:20:00.000Z',
        updatedAt: '2026-12-13T15:40:00.000Z',
      ),
      const ApplicationRecord(
        applicationId: 'app_demo_002',
        candidateId: 'usr_candidate',
        candidateName: 'Rahul Sharma',
        candidateEmail: 'candidate@voltare.example',
        wixJobRecordId: 'wix_job_103',
        jobId: 'VOL-2026-103',
        jobTitleSnapshot: 'Data & Decision Analyst',
        companyNameSnapshot: 'Meridian Health Analytics',
        collegeId: 'col_stxaviers',
        resumeId: 'res_rahul_default',
        resumeName: 'Rahul_Sharma_SWE_2026.pdf',
        applicationStatus: ApplicationStatus.underReview,
        submissionSource: 'native',
        submittedAt: '2026-12-13T09:10:00.000Z',
        updatedAt: '2026-12-14T08:05:00.000Z',
      ),
    ];

    _students = [
      const StudentRecord(
        studentId: 'stu_01',
        candidateId: 'usr_candidate',
        collegeId: 'col_stxaviers',
        fullName: 'Rahul Sharma',
        email: 'candidate@voltare.example',
        department: 'CSE',
        graduationYear: 2026,
        cgpa: '8.92',
        placementStatus: 'Shortlisted',
        applicationsCount: 2,
      ),
      const StudentRecord(
        studentId: 'stu_02',
        candidateId: 'cand_priya',
        collegeId: 'col_stxaviers',
        fullName: 'Priya Nair',
        email: 'priya.nair@stxaviers.example',
        department: 'CSE',
        graduationYear: 2026,
        cgpa: '9.34',
        placementStatus: 'Placed',
        applicationsCount: 3,
        placedCompany: 'Aurelia FinTech Systems',
      ),
      const StudentRecord(
        studentId: 'stu_03',
        candidateId: 'cand_karthik',
        collegeId: 'col_stxaviers',
        fullName: 'Karthik Subramanian',
        email: 'karthik.s@stxaviers.example',
        department: 'ECE',
        graduationYear: 2026,
        cgpa: '8.75',
        placementStatus: 'Placed',
        applicationsCount: 2,
        placedCompany: 'Vayu Robotics',
      ),
      const StudentRecord(
        studentId: 'stu_04',
        candidateId: 'cand_divya',
        collegeId: 'col_stxaviers',
        fullName: 'Divya Menon',
        email: 'divya.m@stxaviers.example',
        department: 'IT',
        graduationYear: 2026,
        cgpa: '9.10',
        placementStatus: 'Placed',
        applicationsCount: 4,
        placedCompany: 'Meridian Health Analytics',
      ),
      const StudentRecord(
        studentId: 'stu_05',
        candidateId: 'cand_rohan',
        collegeId: 'col_stxaviers',
        fullName: 'Rohan Kulkarni',
        email: 'rohan.k@stxaviers.example',
        department: 'CSE',
        graduationYear: 2026,
        cgpa: '8.48',
        placementStatus: 'Placed',
        applicationsCount: 3,
        placedCompany: 'Stratos Grid Technologies',
      ),
      const StudentRecord(
        studentId: 'stu_06',
        candidateId: 'cand_sneha',
        collegeId: 'col_stxaviers',
        fullName: 'Sneha Sundaram',
        email: 'sneha.s@stxaviers.example',
        department: 'ECE',
        graduationYear: 2026,
        cgpa: '8.61',
        placementStatus: 'Shortlisted',
        applicationsCount: 2,
      ),
      const StudentRecord(
        studentId: 'stu_07',
        candidateId: 'cand_aditya',
        collegeId: 'col_stxaviers',
        fullName: 'Aditya Venkatesh',
        email: 'aditya.v@stxaviers.example',
        department: 'Mechanical',
        graduationYear: 2026,
        cgpa: '8.20',
        placementStatus: 'Applied',
        applicationsCount: 1,
      ),
      const StudentRecord(
        studentId: 'stu_08',
        candidateId: 'cand_nisha',
        collegeId: 'col_stxaviers',
        fullName: 'Nisha Ramanathan',
        email: 'nisha.r@stxaviers.example',
        department: 'IT',
        graduationYear: 2026,
        cgpa: '8.85',
        placementStatus: 'Shortlisted',
        applicationsCount: 2,
      ),
      const StudentRecord(
        studentId: 'stu_09',
        candidateId: 'cand_vikram',
        collegeId: 'col_stxaviers',
        fullName: 'Vikramjit Das',
        email: 'vikram.d@stxaviers.example',
        department: 'Mechanical',
        graduationYear: 2026,
        cgpa: '8.55',
        placementStatus: 'Placed',
        applicationsCount: 2,
        placedCompany: 'Veridian Supply Chain',
      ),
    ];

    _drives = [
      const CampusDrive(
        driveId: 'drv_2026_01',
        driveTitle: 'Voltare Winter Engineering Drive 2026',
        collegeId: 'col_stxaviers',
        companyPartner: 'Aurelia FinTech & Stratos Grid',
        eligibleDepartments: ['CSE', 'IT', 'ECE'],
        driveDate: '2027-01-12',
        registrationDeadline: '2027-01-05',
        driveStatus: 'Active',
        associatedJobIds: ['VOL-2026-101', 'VOL-2026-104'],
        registeredCount: 84,
        description:
            'On-campus technical assessment and panel interviews for 2026 graduating software and cloud engineering cohorts.',
      ),
      const CampusDrive(
        driveId: 'drv_2026_02',
        driveTitle: 'Robotics & Hardware Core Placement Day',
        collegeId: 'col_stxaviers',
        companyPartner: 'Vayu Robotics',
        eligibleDepartments: ['ECE', 'Mechanical', 'CSE'],
        driveDate: '2027-01-24',
        registrationDeadline: '2027-01-18',
        driveStatus: 'Upcoming',
        associatedJobIds: ['VOL-2026-105'],
        registeredCount: 52,
        description:
            'Core embedded firmware and mechatronics hiring drive featuring practical debugging rounds.',
      ),
      const CampusDrive(
        driveId: 'drv_2026_03',
        driveTitle: 'Analytics & Product Consulting Cohort',
        collegeId: 'col_stxaviers',
        companyPartner: 'Meridian Health & Veridian',
        eligibleDepartments: ['CSE', 'IT', 'Mechanical'],
        driveDate: '2026-11-28',
        registrationDeadline: '2026-11-20',
        driveStatus: 'Completed',
        associatedJobIds: ['VOL-2026-103', 'VOL-2026-106'],
        registeredCount: 68,
        description:
            'Completed fall hiring cycle resulting in 14 final offers across data analytics and business operations.',
      ),
    ];

    _notifications = [
      const NotificationItem(
        id: 'notif_1',
        recipientUserId: 'usr_candidate',
        type: 'STATUS_UPDATE',
        title: 'Shortlisted — Aurelia FinTech Systems',
        message:
            'Your application for Software Development Engineer (VOL-2026-101) has been shortlisted.',
        relatedRoute: 'applications',
        read: false,
        createdAt: '2026-12-13T15:40:00.000Z',
      ),
      const NotificationItem(
        id: 'notif_2',
        recipientUserId: 'usr_candidate',
        type: 'NEW_JOB',
        title: 'New Role in Chennai',
        message: 'Vayu Robotics posted Embedded Firmware Engineer (VOL-2026-105).',
        relatedRoute: 'jobs',
        read: false,
        createdAt: '2026-12-13T14:25:00.000Z',
      ),
      const NotificationItem(
        id: 'notif_3',
        recipientUserId: 'usr_college',
        type: 'CAMPUS_DRIVE',
        title: '84 Students Registered for Winter Drive',
        message:
            'Voltare Winter Engineering Drive 2026 registrations close on Jan 5, 2027.',
        relatedRoute: 'drives',
        read: false,
        createdAt: '2026-12-14T08:30:00.000Z',
      ),
      const NotificationItem(
        id: 'notif_4',
        recipientUserId: 'usr_super_admin',
        type: 'COLLEGE_VERIFICATION',
        title: 'Institution Approval Pending',
        message:
            'Deccan College of Engineering & Design submitted verification credentials.',
        relatedRoute: 'colleges',
        read: false,
        createdAt: '2026-12-08T11:32:00.000Z',
      ),
    ];

    _syncLogs = [
      const SyncLogEvent(
        id: 'sync_001',
        collectionName: 'Applications',
        sourceRecordId: 'app_demo_001',
        operation: 'UPSERT',
        status: 'SIMULATED',
        attemptedAt: '2026-12-13T15:40:05.000Z',
        detail:
            'Simulated Teable backup archived application app_demo_001 locally.',
      ),
      const SyncLogEvent(
        id: 'sync_002',
        collectionName: 'Jobswebsite',
        sourceRecordId: 'wix_job_107',
        operation: 'RECONCILE',
        status: 'SIMULATED',
        attemptedAt: '2026-12-14T11:20:00.000Z',
        detail: 'Simulated Wix CMS catalog loaded 7 active job postings.',
      ),
    ];
  }
}
