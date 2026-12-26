import 'dart:typed_data';
import '../core/config/app_config.dart';
import '../data/demo_database.dart';
import '../models/voltare_models.dart';
import 'adapters/service_interfaces.dart';
import 'dio_client.dart';

class VoltareRepository {
  VoltareRepository({
    required this.demoDb,
    required this.dioClient,
    required this.authAdapter,
    required this.jobsAdapter,
    required this.resumeAdapter,
    required this.backupAdapter,
    required this.filloutAdapter,
    required this.pushAdapter,
  });

  final DemoDatabase demoDb;
  final VoltareDioClient dioClient;
  final AuthServiceAdapter authAdapter;
  final JobsCmsAdapter jobsAdapter;
  final ResumeStorageAdapter resumeAdapter;
  final BackupSyncAdapter backupAdapter;
  final FilloutFormAdapter filloutAdapter;
  final PushNotificationAdapter pushAdapter;

  List<AdapterHealth> getAllAdapterHealth() => [
        authAdapter.healthCheck(),
        jobsAdapter.healthCheck(),
        resumeAdapter.healthCheck(),
        backupAdapter.healthCheck(),
        filloutAdapter.healthCheck(),
        pushAdapter.healthCheck(),
      ];

  Future<List<JobRecord>> loadJobs({
    bool includeClosed = false,
    bool inlineErrors = false,
  }) async {
    return jobsAdapter.fetchJobs(
      includeClosed: includeClosed,
      inlineErrors: inlineErrors,
    );
  }

  Future<JobRecord> createJob(JobRecord draft) async {
    final created = await jobsAdapter.createJob(draft);
    await backupAdapter.mirrorRecord(
      collectionName: AppConfig.wixJobsCollection,
      sourceRecordId: created.wixRecordId,
      fields: {'job_id': created.jobId, 'job_title': created.jobTitle},
    );
    return created;
  }

  Future<JobRecord> updateJob(JobRecord updated) async {
    final saved = await jobsAdapter.updateJob(updated);
    await backupAdapter.mirrorRecord(
      collectionName: AppConfig.wixJobsCollection,
      sourceRecordId: saved.wixRecordId,
      fields: {'job_id': saved.jobId, 'is_open': saved.isOpen},
    );
    return saved;
  }

  Future<JobRecord> toggleJobOpen(String wixRecordId, bool isOpen) {
    return jobsAdapter.toggleJobStatus(wixRecordId, isOpen);
  }

  Future<List<ApplicationRecord>> loadApplications({
    AuthUser? forUser,
    bool inlineErrors = false,
  }) async {
    if (AppConfig.demoMode) {
      await demoDb.ensureInitialized();
      if (forUser != null && forUser.role == UserRole.candidate) {
        return demoDb.applications
            .where((a) => a.candidateId == forUser.id)
            .toList();
      }
      return demoDb.applications;
    }

    if (!AppConfig.hasBackendUrl) return [];
    final endpoint = (forUser?.role == UserRole.candidate)
        ? '/api/applications'
        : '/api/admin/overview';
    final res = await dioClient.raw.get<Map<String, dynamic>>(
      endpoint,
      options: inlineErrors ? VoltareDioClient.inlineErrors() : null,
    );
    final raw =
        (res.data?['items'] ?? res.data?['applications']) as List<dynamic>? ??
            [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(ApplicationRecord.fromJson)
        .toList();
  }

  Future<ApplicationRecord> submitApplication({
    required AuthUser candidate,
    required JobRecord job,
    String submissionSource = 'native',
    Map<String, dynamic>? form,
  }) async {
    if (AppConfig.demoMode) {
      return demoDb.submitApplication(
        candidate: candidate,
        job: job,
        submissionSource: submissionSource,
      );
    }

    final res = await dioClient.raw.post<Map<String, dynamic>>(
      '/api/applications',
      data: form,
    );
    final rows = res.data?['applications'] as List<dynamic>? ?? [];
    if (rows.isEmpty) throw StateError('Application was not created.');
    final row = rows.first as Map<String, dynamic>;
    final now = DateTime.now().toIso8601String();
    return ApplicationRecord(
        applicationId: row['id'] as String? ?? '',
        candidateId: candidate.id,
        candidateName: candidate.fullName,
        candidateEmail: candidate.email,
        wixJobRecordId: job.wixRecordId,
        jobId: job.jobId,
        jobTitleSnapshot: job.jobTitle,
        companyNameSnapshot: job.companyName,
        resumeName: candidate.resumeName ?? '',
        applicationStatus: ApplicationStatus.submitted,
        submissionSource: submissionSource,
        submittedAt: now,
        updatedAt: now);
  }

  Future<ApplicationRecord> updateApplicationStatus(
    String applicationId,
    ApplicationStatus status,
  ) async {
    if (AppConfig.demoMode) {
      return demoDb.updateApplicationStatus(applicationId, status);
    }
    // Teable has no single status column; live recruiters use [updateAssignedStage].
    throw StateError('Application status is derived from the Teable stage.');
  }

  /// One page of the applications Teable assigns to the signed-in recruiter.
  Future<({List<ApplicationRecord> items, List<String> stages, int? nextOffset})>
      loadAssignedApplications({int offset = 0}) async {
    final res = await dioClient.raw.get<Map<String, dynamic>>(
      '/api/recruiter/applications',
      queryParameters: {'offset': offset},
      options: VoltareDioClient.inlineErrors(),
    );
    final data = res.data ?? const {};
    return (
      items: (data['items'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(ApplicationRecord.fromJson)
          .toList(),
      stages: (data['stages'] as List? ?? []).whereType<String>().toList(),
      nextOffset: data['nextOffset'] as int?,
    );
  }

  Future<void> updateAssignedStage(ApplicationRecord app, String stage) =>
      dioClient.raw.patch<Map<String, dynamic>>(
        '/api/recruiter/applications/${Uri.encodeComponent(app.applicationId)}/stage',
        data: {'stage': stage, 'previous': app.stage},
        options: VoltareDioClient.inlineErrors(),
      );

  /// Result of the last master-record sync: synced, review, pending or skipped.
  String? lastMasterSync;

  Future<AuthUser> updateProfile(AuthUser updatedUser) async {
    if (AppConfig.demoMode) {
      return demoDb.updateUserProfile(updatedUser);
    }
    final res = await dioClient.raw.patch<Map<String, dynamic>>(
      '/api/profile',
      data: {
        'fullName': updatedUser.fullName,
        'phone': updatedUser.phone,
        'collegeName': updatedUser.collegeName,
        'department': updatedUser.department,
        'graduationYear': updatedUser.graduationYear,
        'linkedinUrl': updatedUser.linkedinUrl,
        'skills': updatedUser.skills,
      },
    );
    lastMasterSync = res.data?['masterSync'] as String?;
    return AuthUser.fromJson(res.data?['user'] as Map<String, dynamic>);
  }

  Future<ResumeFileRecord> uploadResume({
    required AuthUser user,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) {
    return resumeAdapter.uploadResume(
      ownerId: user.id,
      fileName: fileName,
      mimeType: mimeType,
      bytes: bytes,
    );
  }

  Future<void> deleteResume(String resumeId, String ownerId) async {
    if (AppConfig.demoMode) {
      await demoDb.deleteResume(resumeId, ownerId);
    } else {
      await resumeAdapter.deleteResume(resumeId);
    }
  }

  Future<ResumeFileRecord?> fetchResume(String resumeId) {
    return resumeAdapter.fetchResume(resumeId);
  }

  Future<CollegeDashboardData?> loadCollegeDashboard(String collegeId) async {
    if (AppConfig.demoMode) {
      await demoDb.ensureInitialized();
      return demoDb.buildCollegeDashboard(collegeId);
    }
    if (!AppConfig.hasBackendUrl) return null;
    final res =
        await dioClient.raw.get<Map<String, dynamic>>('/api/college/dashboard');
    final data = res.data ?? {};
    final college = CollegeOrgRecord.fromJson(
      data['college'] as Map<String, dynamic>,
    );
    final summary = data['summary'] as Map<String, dynamic>? ?? {};
    final deptStats = (data['departmentStats'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(
          (d) => DepartmentStat(
            department: d['department'] as String? ?? '',
            registeredStudents: (d['registeredStudents'] as num?)?.toInt() ?? 0,
            applicants: (d['applicants'] as num?)?.toInt() ?? 0,
            shortlistedStudents:
                (d['shortlistedStudents'] as num?)?.toInt() ?? 0,
            selectedStudents: (d['selectedStudents'] as num?)?.toInt() ?? 0,
            placementPercentage:
                (d['placementPercentage'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
    final drives = (data['drives'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(CampusDrive.fromJson)
        .toList();
    return CollegeDashboardData(
      college: college,
      registeredStudents: (summary['registeredStudents'] as num?)?.toInt() ?? 0,
      totalApplications: (summary['totalApplications'] as num?)?.toInt() ?? 0,
      selectedStudents: (summary['selectedStudents'] as num?)?.toInt() ?? 0,
      activeDrives: (summary['activeDrives'] as num?)?.toInt() ?? 0,
      overallPlacementPercentage:
          (summary['overallPlacementPercentage'] as num?)?.toInt() ?? 0,
      departmentStats: deptStats,
      drives: drives,
    );
  }

  Future<List<StudentRecord>> loadStudents({String? collegeId}) async {
    if (AppConfig.demoMode) {
      await demoDb.ensureInitialized();
      if (collegeId == null || collegeId.isEmpty) return demoDb.students;
      return demoDb.students.where((s) => s.collegeId == collegeId).toList();
    }
    if (!AppConfig.hasBackendUrl) return [];
    final res =
        await dioClient.raw.get<Map<String, dynamic>>('/api/college/students');
    return (res.data?['items'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(StudentRecord.fromJson)
        .toList();
  }

  Future<StudentRecord> saveStudent(StudentRecord student) async {
    if (AppConfig.demoMode) {
      return demoDb.addOrUpdateStudent(student);
    }
    return student;
  }

  Future<List<CampusDrive>> loadDrives({String? collegeId}) async {
    if (AppConfig.demoMode) {
      await demoDb.ensureInitialized();
      if (collegeId == null || collegeId.isEmpty) return demoDb.drives;
      return demoDb.drives.where((d) => d.collegeId == collegeId).toList();
    }
    return [];
  }

  Future<CampusDrive> createDrive(CampusDrive drive) async {
    if (AppConfig.demoMode) {
      return demoDb.createDrive(drive);
    }
    return drive;
  }

  Future<List<CollegeOrgRecord>> loadColleges() async {
    if (AppConfig.demoMode) {
      await demoDb.ensureInitialized();
      return demoDb.colleges;
    }
    if (!AppConfig.hasBackendUrl) return [];
    final res =
        await dioClient.raw.get<Map<String, dynamic>>('/api/admin/overview');
    return (res.data?['colleges'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(CollegeOrgRecord.fromJson)
        .toList();
  }

  Future<CollegeOrgRecord> updateCollegeVerification(
    String collegeId,
    String verificationStatus,
  ) async {
    if (AppConfig.demoMode) {
      return demoDb.updateCollegeVerification(collegeId, verificationStatus);
    }
    final res = await dioClient.raw.patch<Map<String, dynamic>>(
      '/api/admin/colleges/${Uri.encodeComponent(collegeId)}/verification',
      data: {'verificationStatus': verificationStatus},
    );
    return CollegeOrgRecord.fromJson(
      res.data?['college'] as Map<String, dynamic>,
    );
  }

  Future<List<NotificationItem>> loadNotifications(String userId) async {
    if (AppConfig.demoMode) {
      await demoDb.ensureInitialized();
      return demoDb.notifications
          .where((n) => n.recipientUserId == userId)
          .toList();
    }
    if (!AppConfig.hasBackendUrl) return [];
    final res =
        await dioClient.raw.get<Map<String, dynamic>>('/api/notifications');
    return (res.data?['items'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(NotificationItem.fromJson)
        .toList();
  }

  Future<void> markNotificationRead(String id) async {
    if (AppConfig.demoMode) {
      await demoDb.markNotificationRead(id);
    } else if (AppConfig.hasBackendUrl) {
      await dioClient.raw
          .patch('/api/notifications/${Uri.encodeComponent(id)}/read');
    }
  }

  Future<void> markAllNotificationsRead(String userId) async {
    if (AppConfig.demoMode) {
      await demoDb.markAllNotificationsRead(userId);
    } else if (AppConfig.hasBackendUrl) {
      await dioClient.raw.post('/api/notifications/read-all');
    }
  }

  Future<List<SyncLogEvent>> loadSyncLogs() async {
    if (AppConfig.demoMode) {
      await demoDb.ensureInitialized();
      return demoDb.syncLogs;
    }
    if (!AppConfig.hasBackendUrl) return [];
    final res =
        await dioClient.raw.get<Map<String, dynamic>>('/api/admin/overview');
    final raw = (res.data?['sync'] as Map<String, dynamic>?)?['logs']
            as List<dynamic>? ??
        [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(SyncLogEvent.fromJson)
        .toList();
  }

  Future<List<SyncLogEvent>> triggerReconciliation({
    required int jobsCount,
    required int applicationsCount,
    required int collegesCount,
  }) {
    return backupAdapter.triggerReconciliation(
      jobsCount: jobsCount,
      applicationsCount: applicationsCount,
      collegesCount: collegesCount,
    );
  }
}
