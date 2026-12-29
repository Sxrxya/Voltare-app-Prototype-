import 'dart:convert';

enum UserRole {
  candidate('candidate', 'Candidate'),
  college('college', 'College Admin'),
  recruiter('recruiter', 'Recruiter'),
  superAdmin('super_admin', 'Super Admin');

  const UserRole(this.wireValue, this.displayName);

  final String wireValue;
  final String displayName;

  static UserRole fromWire(String raw) {
    final lower = raw.trim().toLowerCase();
    for (final r in UserRole.values) {
      if (r.wireValue == lower || r.name.toLowerCase() == lower) return r;
    }
    if (lower == 'admin') return UserRole.superAdmin;
    return UserRole.candidate;
  }
}

enum ApplicationStatus {
  submitted('Submitted'),
  underReview('Under Review'),
  shortlisted('Shortlisted'),
  interviewScheduled('Interview Scheduled'),
  selected('Selected'),
  rejected('Rejected');

  const ApplicationStatus(this.label);

  final String label;

  static ApplicationStatus fromLabel(String raw) {
    for (final s in ApplicationStatus.values) {
      if (s.label.toLowerCase() == raw.trim().toLowerCase()) return s;
    }
    return ApplicationStatus.submitted;
  }
}

/// What a candidate has to tell us; their ID is made from it.
class CandidateDetails {
  const CandidateDetails({
    required this.fullName,
    required this.phone,
    required this.collegeName,
    required this.degree,
    required this.department,
    required this.graduationYear,
    required this.registrationNumber,
    this.linkedinUrl = '',
  });

  final String fullName;
  final String phone;
  final String collegeName;
  final String degree;
  final String department;
  final int graduationYear;
  final String registrationNumber;
  final String linkedinUrl;

  Map<String, dynamic> toJson() => {
        'fullName': fullName,
        'phone': phone,
        'collegeName': collegeName,
        'degree': degree,
        'department': department,
        'graduationYear': graduationYear,
        'registrationNumber': registrationNumber,
        'linkedinUrl': linkedinUrl,
      };
}

class AuthUser {
  const AuthUser({
    required this.id,
    required this.email,
    required this.role,
    required this.fullName,
    this.phone = '',
    this.collegeId,
    this.collegeName,
    this.collegeVerified = true,
    this.collegeApprovalStatus,
    this.collegeRejectionReason,
    this.collegeStatusReason,
    this.representativeDesignation,
    this.institutionAddress,
    this.collegeWebsite,
    this.city,
    this.state,
    this.degree,
    this.department,
    this.graduationYear,
    this.linkedinUrl,
    this.profilePicUrl,
    this.resumeId,
    this.resumeName,
    this.companyName,
    this.skills,
    this.hasCompletedVci = true,
    this.detailsRequired = false,
    this.isDemoAccount = false,
    this.adminAccess,
  });

  final String id;
  final String email;
  final UserRole role;
  final String fullName;
  final String phone;
  final String? collegeId;
  final String? collegeName;
  final bool collegeVerified;
  final String? collegeApprovalStatus;
  final String? collegeRejectionReason;

  /// Why the administrator rejected, suspended or returned the registration.
  final String? collegeStatusReason;
  final String? representativeDesignation;
  final String? institutionAddress;
  final String? collegeWebsite;
  final String? city;
  final String? state;
  final String? degree;
  final String? department;
  final int? graduationYear;
  final String? linkedinUrl;
  final String? profilePicUrl;
  final String? resumeId;
  final String? resumeName;
  final String? companyName;
  final String? skills;
  final bool hasCompletedVci;

  /// A candidate account that still lacks what its ID is made of.
  final bool detailsRequired;
  final bool isDemoAccount;

  /// Administrators only: what the server lets them do.
  final AdminAccess? adminAccess;

  String get effectiveCollegeApprovalStatus {
    if (role != UserRole.college) return 'approved';
    final raw = collegeApprovalStatus?.trim().toLowerCase();
    if (raw == 'verified' || raw == 'approved') return 'approved';
    if (const {
      'awaiting_email_verification',
      'pending',
      'needs_info',
      'rejected',
      'suspended',
    }.contains(raw)) {
      return raw!;
    }
    return collegeVerified ? 'approved' : 'pending';
  }

  bool get isCollegeApproved => effectiveCollegeApprovalStatus == 'approved';

  AuthUser copyWith({
    String? fullName,
    String? phone,
    String? collegeId,
    String? collegeName,
    bool? collegeVerified,
    String? collegeApprovalStatus,
    String? degree,
    String? department,
    int? graduationYear,
    String? linkedinUrl,
    String? profilePicUrl,
    String? resumeId,
    String? resumeName,
    bool clearResume = false,
    String? companyName,
    String? skills,
    bool? hasCompletedVci,
    AdminAccess? adminAccess,
  }) {
    return AuthUser(
      id: id,
      email: email,
      role: role,
      fullName: fullName ?? this.fullName,
      phone: phone ?? this.phone,
      collegeId: collegeId ?? this.collegeId,
      collegeName: collegeName ?? this.collegeName,
      collegeVerified: collegeVerified ?? this.collegeVerified,
      collegeApprovalStatus:
          collegeApprovalStatus ?? this.collegeApprovalStatus,
      collegeRejectionReason: collegeRejectionReason,
      collegeStatusReason: collegeStatusReason,
      representativeDesignation: representativeDesignation,
      institutionAddress: institutionAddress,
      collegeWebsite: collegeWebsite,
      city: city,
      state: state,
      degree: degree ?? this.degree,
      department: department ?? this.department,
      graduationYear: graduationYear ?? this.graduationYear,
      linkedinUrl: linkedinUrl ?? this.linkedinUrl,
      profilePicUrl: profilePicUrl ?? this.profilePicUrl,
      resumeId: clearResume ? null : (resumeId ?? this.resumeId),
      resumeName: clearResume ? null : (resumeName ?? this.resumeName),
      companyName: companyName ?? this.companyName,
      skills: skills ?? this.skills,
      hasCompletedVci: hasCompletedVci ?? this.hasCompletedVci,
      detailsRequired: detailsRequired,
      isDemoAccount: isDemoAccount,
      adminAccess: adminAccess ?? this.adminAccess,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'role': role.wireValue,
        'fullName': fullName,
        'phone': phone,
        'collegeId': collegeId,
        'collegeName': collegeName,
        'collegeVerified': collegeVerified,
        'collegeApprovalStatus': collegeApprovalStatus,
        'collegeRejectionReason': collegeRejectionReason,
        'collegeStatusReason': collegeStatusReason,
        'representativeDesignation': representativeDesignation,
        'institutionAddress': institutionAddress,
        'collegeWebsite': collegeWebsite,
        'city': city,
        'state': state,
        'degree': degree,
        'department': department,
        'graduationYear': graduationYear,
        'linkedinUrl': linkedinUrl,
        'profilePicUrl': profilePicUrl,
        'resumeId': resumeId,
        'resumeName': resumeName,
        'companyName': companyName,
        'skills': skills,
        'hasCompletedVci': hasCompletedVci,
        'detailsRequired': detailsRequired,
        'isDemoAccount': isDemoAccount,
        if (adminAccess != null) 'adminAccess': adminAccess!.toJson(),
      };

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      id: json['id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      role: UserRole.fromWire(json['role'] as String? ?? 'candidate'),
      fullName: json['fullName'] as String? ?? 'Voltare User',
      phone: json['phone'] as String? ?? '',
      collegeId: json['collegeId'] as String?,
      collegeName: json['collegeName'] as String?,
      collegeVerified: json['collegeVerified'] as bool? ?? false,
      collegeApprovalStatus: json['collegeApprovalStatus'] as String?,
      collegeRejectionReason: json['collegeRejectionReason'] as String?,
      collegeStatusReason: json['collegeStatusReason'] as String?,
      representativeDesignation: json['representativeDesignation'] as String?,
      institutionAddress: json['institutionAddress'] as String?,
      collegeWebsite: json['collegeWebsite'] as String?,
      city: json['city'] as String?,
      state: json['state'] as String?,
      degree: json['degree'] as String?,
      department: json['department'] as String?,
      graduationYear: (json['graduationYear'] as num?)?.toInt(),
      linkedinUrl: json['linkedinUrl'] as String?,
      profilePicUrl: json['profilePicUrl'] as String?,
      resumeId: json['resumeId'] as String?,
      resumeName: json['resumeName'] as String?,
      companyName: json['companyName'] as String?,
      skills: json['skills'] as String?,
      hasCompletedVci: json['hasCompletedVci'] as bool? ?? true,
      detailsRequired: json['detailsRequired'] == true,
      isDemoAccount: json['isDemoAccount'] as bool? ?? false,
      adminAccess: AdminAccess.fromJson(json['adminAccess']),
    );
  }
}

/// What an administrator may do. The server decides on every request
/// (backend/src/services/adminAccess.js); the app only hides what would fail.
class AdminAccess {
  const AdminAccess({
    required this.level,
    this.primary = false,
    this.modules = const [],
    this.state = 'active',
  });

  static const labels = {
    'super_admin': 'Super Admin',
    'admin': 'Admin',
    'view_only': 'View Only',
  };

  final String level;
  final bool primary;
  final List<String> modules;

  /// `verify_email` and `change_password` come before the portal opens.
  final String state;

  String get label => labels[level] ?? 'Administrator';
  bool get isSuperAdmin => level == 'super_admin';

  bool can(String module, [String action = 'view']) =>
      isSuperAdmin ||
      modules.contains(module) &&
          (action == 'view' || action == 'edit' && level == 'admin');

  static AdminAccess? fromJson(Object? json) => json is! Map
      ? null
      : AdminAccess(
          level: '${json['level']}',
          primary: json['primary'] == true,
          modules: [...(json['modules'] as List? ?? const []).whereType<String>()],
          state: json['state'] as String? ?? 'active',
        );

  Map<String, dynamic> toJson() => {
        'level': level,
        'primary': primary,
        'modules': modules,
        'state': state,
      };

  @override
  bool operator ==(Object other) =>
      other is AdminAccess && '${other.toJson()}' == '${toJson()}';

  @override
  int get hashCode => '${toJson()}'.hashCode;
}

class JobDescriptionSection {
  const JobDescriptionSection({
    required this.heading,
    this.paragraphs = const [],
    this.bullets = const [],
  });

  final String heading;
  final List<String> paragraphs;
  final List<String> bullets;

  Map<String, dynamic> toJson() => {
        'heading': heading,
        'paragraphs': paragraphs,
        'bullets': bullets,
      };

  factory JobDescriptionSection.fromJson(Map<String, dynamic> json) {
    return JobDescriptionSection(
      heading: json['heading'] as String? ?? json['title'] as String? ?? 'Details',
      paragraphs: (json['paragraphs'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      bullets: (json['bullets'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class JobRecord {
  const JobRecord({
    required this.wixRecordId,
    required this.jobId,
    required this.jobTitle,
    required this.companyName,
    required this.domain,
    required this.location,
    required this.jobType,
    this.compensation = '',
    this.experience = '',
    required this.summary,
    this.sections = const [],
    this.applyLink = '',
    this.isApplyLinkValid = false,
    this.canApply = true,
    required this.isOpen,
    required this.closingDate,
    required this.postedAt,
    this.source = 'demo_store',
    this.createdByUserId,
  });

  final String wixRecordId;
  final String jobId;
  final String jobTitle;
  final String companyName;
  final String domain;
  final String location;
  final String jobType;
  final String compensation;
  final String experience;
  final String summary;
  final List<JobDescriptionSection> sections;
  final String applyLink;
  final bool isApplyLinkValid;
  final bool canApply;
  final bool isOpen;
  final String closingDate;
  final String postedAt;
  final String source;
  final String? createdByUserId;

  JobRecord copyWith({
    String? jobTitle,
    String? companyName,
    String? domain,
    String? location,
    String? jobType,
    String? compensation,
    String? experience,
    String? summary,
    List<JobDescriptionSection>? sections,
    String? applyLink,
    bool? isApplyLinkValid,
    bool? isOpen,
    String? closingDate,
    String? source,
  }) {
    return JobRecord(
      wixRecordId: wixRecordId,
      jobId: jobId,
      jobTitle: jobTitle ?? this.jobTitle,
      companyName: companyName ?? this.companyName,
      domain: domain ?? this.domain,
      location: location ?? this.location,
      jobType: jobType ?? this.jobType,
      compensation: compensation ?? this.compensation,
      experience: experience ?? this.experience,
      summary: summary ?? this.summary,
      sections: sections ?? this.sections,
      applyLink: applyLink ?? this.applyLink,
      isApplyLinkValid: isApplyLinkValid ?? this.isApplyLinkValid,
      canApply: canApply,
      isOpen: isOpen ?? this.isOpen,
      closingDate: closingDate ?? this.closingDate,
      postedAt: postedAt,
      source: source ?? this.source,
      createdByUserId: createdByUserId,
    );
  }

  Map<String, dynamic> toJson() => {
        'wixRecordId': wixRecordId,
        'jobId': jobId,
        'jobTitle': jobTitle,
        'companyName': companyName,
        'domain': domain,
        'location': location,
        'jobType': jobType,
        'compensation': compensation,
        'experience': experience,
        'summary': summary,
        'sections': sections.map((s) => s.toJson()).toList(),
        'applyLink': applyLink,
        'isApplyLinkValid': isApplyLinkValid,
        'isOpen': isOpen,
        'closingDate': closingDate,
        'postedAt': postedAt,
        'source': source,
        'createdByUserId': createdByUserId,
      };

  factory JobRecord.fromJson(Map<String, dynamic> json) {
    return JobRecord(
      wixRecordId: json['wixRecordId'] as String? ?? '',
      jobId: json['jobId'] as String? ?? '',
      jobTitle: json['jobTitle'] as String? ?? '',
      companyName: json['companyName'] as String? ?? '',
      domain: json['domain'] as String? ?? 'General',
      location: json['location'] as String? ?? 'India',
      jobType: json['jobType'] as String? ?? 'Full-time',
      compensation: json['compensation'] as String? ?? '',
      experience: json['experience'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      sections: (json['sections'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(JobDescriptionSection.fromJson)
          .toList(),
      applyLink: json['applyLink'] as String? ?? '',
      isApplyLinkValid: json['isApplyLinkValid'] as bool? ?? false,
      canApply: json['canApply'] as bool? ?? true,
      isOpen: json['isOpen'] as bool? ?? true,
      closingDate: json['closingDate'] as String? ?? '2027-02-28',
      postedAt: json['postedAt'] as String? ?? DateTime.now().toIso8601String(),
      source: json['source'] as String? ?? 'demo_store',
      createdByUserId: json['createdByUserId'] as String?,
    );
  }
}

class ApplicationRecord {
  const ApplicationRecord({
    required this.applicationId,
    required this.candidateId,
    required this.candidateName,
    required this.candidateEmail,
    required this.wixJobRecordId,
    required this.jobId,
    required this.jobTitleSnapshot,
    required this.companyNameSnapshot,
    this.collegeId,
    this.resumeId,
    required this.resumeName,
    required this.applicationStatus,
    required this.submissionSource,
    required this.submittedAt,
    required this.updatedAt,
    this.stage = '',
    this.decision = '',
    this.results = const {},
    this.canReapply = false,
    this.applicationNumber,
  });

  final String applicationId;
  final String candidateId;
  final String candidateName;
  final String candidateEmail;
  final String wixJobRecordId;
  final String jobId;
  final String jobTitleSnapshot;
  final String companyNameSnapshot;
  final String? collegeId;
  final String? resumeId;
  final String resumeName;
  final ApplicationStatus applicationStatus;
  final String submissionSource; // 'native' | 'fillout_external'
  final String submittedAt;
  final String updatedAt;
  final String stage;
  final String decision;

  /// Teable's outcome per round: `screening`, `round1` and `round2`.
  final Map<String, String> results;
  final bool canReapply;
  final String? applicationNumber;

  /// Recorded outcomes in round order, ready to show.
  List<String> get resultLines => results.isEmpty
      ? [if (decision.isNotEmpty) 'Decision: $decision']
      : [
          for (final round in const {
            'screening': 'Screening decision',
            'round1': 'Round 1 result',
            'round2': 'Round 2 result',
          }.entries)
            if ((results[round.key] ?? '').isNotEmpty)
              '${round.value}: ${results[round.key]}',
        ];

  ApplicationRecord copyWith({
    ApplicationStatus? applicationStatus,
    String? updatedAt,
  }) {
    return ApplicationRecord(
      applicationId: applicationId,
      candidateId: candidateId,
      candidateName: candidateName,
      candidateEmail: candidateEmail,
      wixJobRecordId: wixJobRecordId,
      jobId: jobId,
      jobTitleSnapshot: jobTitleSnapshot,
      companyNameSnapshot: companyNameSnapshot,
      collegeId: collegeId,
      resumeId: resumeId,
      resumeName: resumeName,
      applicationStatus: applicationStatus ?? this.applicationStatus,
      submissionSource: submissionSource,
      submittedAt: submittedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      stage: stage,
      decision: decision,
      results: results,
      canReapply: canReapply,
      applicationNumber: applicationNumber,
    );
  }

  Map<String, dynamic> toJson() => {
        'applicationId': applicationId,
        'candidateId': candidateId,
        'candidateName': candidateName,
        'candidateEmail': candidateEmail,
        'wixJobRecordId': wixJobRecordId,
        'jobId': jobId,
        'jobTitleSnapshot': jobTitleSnapshot,
        'companyNameSnapshot': companyNameSnapshot,
        'collegeId': collegeId,
        'resumeId': resumeId,
        'resumeName': resumeName,
        'applicationStatus': applicationStatus.label,
        'submissionSource': submissionSource,
        'submittedAt': submittedAt,
        'updatedAt': updatedAt,
        'stage': stage,
        'decision': decision,
        'results': results,
        'canReapply': canReapply,
        'applicationNumber': applicationNumber,
      };

  factory ApplicationRecord.fromJson(Map<String, dynamic> json) {
    return ApplicationRecord(
      applicationId: json['applicationId'] as String? ?? '',
      candidateId: json['candidateId'] as String? ?? '',
      candidateName: json['candidateName'] as String? ?? '',
      candidateEmail: json['candidateEmail'] as String? ?? '',
      wixJobRecordId: json['wixJobRecordId'] as String? ?? '',
      jobId: json['jobId'] as String? ?? '',
      jobTitleSnapshot: json['jobTitleSnapshot'] as String? ?? '',
      companyNameSnapshot: json['companyNameSnapshot'] as String? ?? '',
      collegeId: json['collegeId'] as String?,
      resumeId: json['resumeId'] as String?,
      resumeName: json['resumeName'] as String? ?? 'Resume.pdf',
      applicationStatus:
          ApplicationStatus.fromLabel(json['applicationStatus'] as String? ?? ''),
      submissionSource: json['submissionSource'] as String? ?? 'native',
      submittedAt: json['submittedAt'] as String? ?? '',
      updatedAt: json['updatedAt'] as String? ?? '',
      stage: json['stage'] as String? ?? '',
      decision: json['decision'] as String? ?? '',
      results: {
        for (final entry in (json['results'] as Map? ?? const {}).entries)
          if ('${entry.value ?? ''}'.isNotEmpty) '${entry.key}': '${entry.value}',
      },
      canReapply: json['canReapply'] == true,
      applicationNumber: json['applicationNumber']?.toString(),
    );
  }
}

class StudentRecord {
  const StudentRecord({
    required this.studentId,
    required this.candidateId,
    required this.collegeId,
    required this.fullName,
    required this.email,
    required this.department,
    required this.graduationYear,
    required this.cgpa,
    required this.placementStatus,
    required this.applicationsCount,
    this.placedCompany,
  });

  final String studentId;
  final String candidateId;
  final String collegeId;
  final String fullName;
  final String email;
  final String department;
  final int graduationYear;
  final String cgpa;
  final String placementStatus; // Placed | Shortlisted | Applied | Unplaced
  final int applicationsCount;
  final String? placedCompany;

  StudentRecord copyWith({
    String? placementStatus,
    int? applicationsCount,
    String? placedCompany,
  }) {
    return StudentRecord(
      studentId: studentId,
      candidateId: candidateId,
      collegeId: collegeId,
      fullName: fullName,
      email: email,
      department: department,
      graduationYear: graduationYear,
      cgpa: cgpa,
      placementStatus: placementStatus ?? this.placementStatus,
      applicationsCount: applicationsCount ?? this.applicationsCount,
      placedCompany: placedCompany ?? this.placedCompany,
    );
  }

  Map<String, dynamic> toJson() => {
        'studentId': studentId,
        'candidateId': candidateId,
        'collegeId': collegeId,
        'fullName': fullName,
        'email': email,
        'department': department,
        'graduationYear': graduationYear,
        'cgpa': cgpa,
        'placementStatus': placementStatus,
        'applicationsCount': applicationsCount,
        'placedCompany': placedCompany,
      };

  factory StudentRecord.fromJson(Map<String, dynamic> json) {
    return StudentRecord(
      studentId: json['studentId'] as String? ?? '',
      candidateId: json['candidateId'] as String? ?? '',
      collegeId: json['collegeId'] as String? ?? '',
      fullName: json['fullName'] as String? ?? '',
      email: json['email'] as String? ?? '',
      department: json['department'] as String? ?? 'CSE',
      graduationYear: (json['graduationYear'] as num?)?.toInt() ?? 2026,
      cgpa: json['cgpa'] as String? ?? '8.0',
      placementStatus: json['placementStatus'] as String? ?? 'Applied',
      applicationsCount: (json['applicationsCount'] as num?)?.toInt() ?? 0,
      placedCompany: json['placedCompany'] as String?,
    );
  }
}

class CampusDrive {
  const CampusDrive({
    required this.driveId,
    required this.driveTitle,
    required this.collegeId,
    required this.companyPartner,
    required this.eligibleDepartments,
    required this.driveDate,
    required this.registrationDeadline,
    required this.driveStatus,
    required this.associatedJobIds,
    required this.registeredCount,
    required this.description,
  });

  final String driveId;
  final String driveTitle;
  final String collegeId;
  final String companyPartner;
  final List<String> eligibleDepartments;
  final String driveDate;
  final String registrationDeadline;
  final String driveStatus; // Active | Upcoming | Completed
  final List<String> associatedJobIds;
  final int registeredCount;
  final String description;

  Map<String, dynamic> toJson() => {
        'driveId': driveId,
        'driveTitle': driveTitle,
        'collegeId': collegeId,
        'companyPartner': companyPartner,
        'eligibleDepartments': eligibleDepartments,
        'driveDate': driveDate,
        'registrationDeadline': registrationDeadline,
        'driveStatus': driveStatus,
        'associatedJobIds': associatedJobIds,
        'registeredCount': registeredCount,
        'description': description,
      };

  factory CampusDrive.fromJson(Map<String, dynamic> json) {
    return CampusDrive(
      driveId: json['driveId'] as String? ?? '',
      driveTitle: json['driveTitle'] as String? ?? '',
      collegeId: json['collegeId'] as String? ?? '',
      companyPartner: json['companyPartner'] as String? ?? '',
      eligibleDepartments: (json['eligibleDepartments'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      driveDate: json['driveDate'] as String? ?? '',
      registrationDeadline: json['registrationDeadline'] as String? ?? '',
      driveStatus: json['driveStatus'] as String? ?? 'Active',
      associatedJobIds: (json['associatedJobIds'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      registeredCount: (json['registeredCount'] as num?)?.toInt() ?? 0,
      description: json['description'] as String? ?? '',
    );
  }
}

class CollegeOrgRecord {
  const CollegeOrgRecord({
    required this.collegeId,
    required this.institutionName,
    required this.officialEmail,
    required this.contactNumber,
    required this.representativeName,
    required this.representativeDesignation,
    required this.institutionAddress,
    required this.verificationStatus,
    required this.createdAt,
  });

  final String collegeId;
  final String institutionName;
  final String officialEmail;
  final String contactNumber;
  final String representativeName;
  final String representativeDesignation;
  final String institutionAddress;
  final String verificationStatus; // verified | pending | rejected
  final String createdAt;

  CollegeOrgRecord copyWith({String? verificationStatus}) {
    return CollegeOrgRecord(
      collegeId: collegeId,
      institutionName: institutionName,
      officialEmail: officialEmail,
      contactNumber: contactNumber,
      representativeName: representativeName,
      representativeDesignation: representativeDesignation,
      institutionAddress: institutionAddress,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'collegeId': collegeId,
        'institutionName': institutionName,
        'officialEmail': officialEmail,
        'contactNumber': contactNumber,
        'representativeName': representativeName,
        'representativeDesignation': representativeDesignation,
        'institutionAddress': institutionAddress,
        'verificationStatus': verificationStatus,
        'createdAt': createdAt,
      };

  factory CollegeOrgRecord.fromJson(Map<String, dynamic> json) {
    return CollegeOrgRecord(
      collegeId: json['collegeId'] as String? ?? '',
      institutionName: json['institutionName'] as String? ?? '',
      officialEmail: json['officialEmail'] as String? ?? '',
      contactNumber: json['contactNumber'] as String? ?? '',
      representativeName: json['representativeName'] as String? ?? '',
      representativeDesignation:
          json['representativeDesignation'] as String? ?? '',
      institutionAddress: json['institutionAddress'] as String? ?? '',
      verificationStatus: json['verificationStatus'] as String? ?? 'pending',
      createdAt: json['createdAt'] as String? ?? '',
    );
  }
}

class DepartmentStat {
  const DepartmentStat({
    required this.department,
    required this.registeredStudents,
    required this.applicants,
    required this.shortlistedStudents,
    required this.selectedStudents,
    required this.placementPercentage,
  });

  final String department;
  final int registeredStudents;
  final int applicants;
  final int shortlistedStudents;
  final int selectedStudents;
  final int placementPercentage;
}

class CollegeDashboardData {
  const CollegeDashboardData({
    required this.college,
    required this.registeredStudents,
    required this.totalApplications,
    required this.selectedStudents,
    required this.activeDrives,
    required this.overallPlacementPercentage,
    required this.departmentStats,
    required this.drives,
  });

  final CollegeOrgRecord college;
  final int registeredStudents;
  final int totalApplications;
  final int selectedStudents;
  final int activeDrives;
  final int overallPlacementPercentage;
  final List<DepartmentStat> departmentStats;
  final List<CampusDrive> drives;
}

class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.recipientUserId,
    required this.type,
    required this.title,
    required this.message,
    this.relatedRoute,
    required this.read,
    required this.createdAt,
  });

  final String id;
  final String recipientUserId;
  final String type;
  final String title;
  final String message;
  final String? relatedRoute;
  final bool read;
  final String createdAt;

  NotificationItem copyWith({bool? read}) {
    return NotificationItem(
      id: id,
      recipientUserId: recipientUserId,
      type: type,
      title: title,
      message: message,
      relatedRoute: relatedRoute,
      read: read ?? this.read,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'recipientUserId': recipientUserId,
        'type': type,
        'title': title,
        'message': message,
        'relatedRoute': relatedRoute,
        'read': read,
        'createdAt': createdAt,
      };

  factory NotificationItem.fromJson(Map<String, dynamic> json) {
    return NotificationItem(
      id: json['id'] as String? ?? '',
      recipientUserId: json['recipientUserId'] as String? ?? '',
      type: json['type'] as String? ?? 'GENERAL',
      title: json['title'] as String? ?? '',
      message: json['message'] as String? ?? '',
      relatedRoute: json['relatedRoute'] as String?,
      read: json['read'] as bool? ?? false,
      createdAt: json['createdAt'] as String? ?? '',
    );
  }
}

class SyncLogEvent {
  const SyncLogEvent({
    required this.id,
    required this.collectionName,
    required this.sourceRecordId,
    required this.operation,
    required this.status,
    required this.attemptedAt,
    required this.detail,
  });

  final String id;
  final String collectionName;
  final String sourceRecordId;
  final String operation; // UPSERT | RECONCILE
  final String status; // SUCCESS | QUEUED | FAILED | SIMULATED
  final String attemptedAt;
  final String detail;

  Map<String, dynamic> toJson() => {
        'id': id,
        'collectionName': collectionName,
        'sourceRecordId': sourceRecordId,
        'operation': operation,
        'status': status,
        'attemptedAt': attemptedAt,
        'detail': detail,
      };

  factory SyncLogEvent.fromJson(Map<String, dynamic> json) {
    return SyncLogEvent(
      id: json['id'] as String? ?? '',
      collectionName: json['collectionName'] as String? ?? '',
      sourceRecordId: json['sourceRecordId'] as String? ?? '',
      operation: json['operation'] as String? ?? 'UPSERT',
      status: json['status'] as String? ?? 'SUCCESS',
      attemptedAt: json['attemptedAt'] as String? ?? '',
      detail: json['detail'] as String? ?? '',
    );
  }
}

class ResumeFileRecord {
  const ResumeFileRecord({
    required this.resumeId,
    required this.ownerId,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
    required this.uploadedAt,
    required this.contentBase64,
  });

  final String resumeId;
  final String ownerId;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final String uploadedAt;
  final String contentBase64;

  Map<String, dynamic> toJson() => {
        'resumeId': resumeId,
        'ownerId': ownerId,
        'fileName': fileName,
        'mimeType': mimeType,
        'sizeBytes': sizeBytes,
        'uploadedAt': uploadedAt,
        'contentBase64': contentBase64,
      };

  factory ResumeFileRecord.fromJson(Map<String, dynamic> json) {
    return ResumeFileRecord(
      resumeId: json['resumeId'] as String? ?? '',
      ownerId: json['ownerId'] as String? ?? '',
      fileName: json['fileName'] as String? ?? 'Resume.pdf',
      mimeType: json['mimeType'] as String? ?? 'application/pdf',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      uploadedAt: json['uploadedAt'] as String? ?? '',
      contentBase64: json['contentBase64'] as String? ?? '',
    );
  }
}

class AdapterHealth {
  const AdapterHealth({
    required this.name,
    required this.modeLabel,
    required this.isSimulated,
    required this.isHealthy,
    required this.detail,
  });

  final String name;
  final String modeLabel;
  final bool isSimulated;
  final bool isHealthy;
  final String detail;
}

class AppSessionException implements Exception {
  AppSessionException(this.message, {this.code = 'ERROR'});

  final String message;
  final String code;

  @override
  String toString() => message;
}

class VciDimensionScore {
  const VciDimensionScore({
    required this.name,
    required this.weightPercent,
    required this.score,
    required this.maxScore,
  });

  final String name;
  final int weightPercent;
  final double score;
  final double maxScore;

  double get fraction => (score / maxScore).clamp(0.0, 1.0);
}

class VciCompetencyScore {
  const VciCompetencyScore({
    required this.title,
    required this.score,
    required this.maxScore,
    this.fullWidth = false,
  });

  final String title;
  final double score;
  final double maxScore;
  final bool fullWidth;

  double get fraction => (score / maxScore).clamp(0.0, 1.0);
}

class VciReport {
  const VciReport({
    required this.initials,
    required this.candidateName,
    required this.targetRole,
    required this.college,
    required this.department,
    required this.degree,
    required this.dimensions,
    required this.compositeScore,
    required this.competencies,
    required this.evaluatorName,
    required this.evaluationDate,
    required this.evaluationId,
    required this.remarks,
  });

  final String initials;
  final String candidateName;
  final String targetRole;
  final String college;
  final String department;
  final String degree;
  final List<VciDimensionScore> dimensions;
  final double compositeScore;
  final List<VciCompetencyScore> competencies;
  final String evaluatorName;
  final String evaluationDate;
  final String evaluationId;
  final String remarks;

  factory VciReport.fromTeable(AuthUser user, Map<String, dynamic> fields) {
    double score(String key) => (fields[key] as num?)?.toDouble() ?? 0;
    final name = user.fullName.trim();
    final parts = name.split(RegExp(r'\s+'));
    return VciReport(
      initials: parts.length > 1 ? '${parts.first[0]}${parts.last[0]}'.toUpperCase() : (name.isEmpty ? 'VC' : name[0].toUpperCase()),
      candidateName: name, targetRole: 'VCI Assessment', college: user.collegeName ?? '',
      department: user.department ?? '', degree: '',
      dimensions: [
        VciDimensionScore(name: 'Skills', weightPercent: 20, score: score('Skills'), maxScore: 20),
        VciDimensionScore(name: 'Role Fit', weightPercent: 20, score: score('Role Fit'), maxScore: 20),
        VciDimensionScore(name: 'Academic', weightPercent: 20, score: score('Academic'), maxScore: 20),
        VciDimensionScore(name: 'Projects', weightPercent: 20, score: score('Projects'), maxScore: 20),
        VciDimensionScore(name: 'Experience', weightPercent: 20, score: score('Experience'), maxScore: 20),
      ],
      compositeScore: score('Final Score'),
      competencies: [
        VciCompetencyScore(title: 'Professionalism', score: score('Professionalism'), maxScore: 10),
        VciCompetencyScore(title: 'Communication', score: score('Communication'), maxScore: 10),
        VciCompetencyScore(title: 'Reasoning', score: score('Reasoning'), maxScore: 10),
        VciCompetencyScore(title: 'Aptitude', score: score('Aptitude'), maxScore: 10),
        VciCompetencyScore(title: 'Leadership', score: score('Leadership'), maxScore: 10, fullWidth: true),
      ],
      evaluatorName: '', evaluationDate: '', evaluationId: fields['Unique ID']?.toString() ?? '',
      remarks: fields['Data Warnings']?.toString() ?? fields['Report Status']?.toString() ?? '',
    );
  }

  factory VciReport.forUser(AuthUser user) {
    final parts = user.fullName.trim().split(RegExp(r'\s+'));
    final initials = parts.length >= 2
        ? '${parts.first[0]}${parts.last[0]}'.toUpperCase()
        : (user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : 'VC');

    return VciReport(
      initials: initials,
      candidateName: user.fullName,
      targetRole: 'Junior Payment Infrastructure Developer',
      college: user.collegeName ?? 'Kumaraguru College Of Technology',
      department: user.department ?? 'Computer Science and Engineering',
      degree: 'B.E',
      dimensions: const [
        VciDimensionScore(
          name: 'Skills & Technical Acumen',
          weightPercent: 20,
          score: 17.6,
          maxScore: 20,
        ),
        VciDimensionScore(
          name: 'Role Alignment & Match',
          weightPercent: 20,
          score: 16.0,
          maxScore: 20,
        ),
        VciDimensionScore(
          name: 'Academic Performance',
          weightPercent: 20,
          score: 16.8,
          maxScore: 20,
        ),
        VciDimensionScore(
          name: 'Project Work & Expertise',
          weightPercent: 20,
          score: 14.0,
          maxScore: 20,
        ),
        VciDimensionScore(
          name: 'Internship & Practical Exposure',
          weightPercent: 20,
          score: 9.0,
          maxScore: 20,
        ),
      ],
      compositeScore: 73.3,
      competencies: const [
        VciCompetencyScore(
          title: 'Professionalism & Workplace Readiness',
          score: 9.8,
          maxScore: 10,
        ),
        VciCompetencyScore(
          title: 'Communication',
          score: 9.0,
          maxScore: 10,
        ),
        VciCompetencyScore(
          title: 'Reasoning',
          score: 10.0,
          maxScore: 10,
        ),
        VciCompetencyScore(
          title: 'Aptitude',
          score: 9.0,
          maxScore: 10,
        ),
        VciCompetencyScore(
          title: 'Leadership Skills',
          score: 9.0,
          maxScore: 10,
          fullWidth: true,
        ),
      ],
      evaluatorName: 'Anchit Goyal',
      evaluationDate: '28 October 2026',
      evaluationId: '2130',
      remarks: 'No evaluator remarks have been recorded.',
    );
  }
}

String encodePrettyJson(Object data) => const JsonEncoder.withIndent('  ').convert(data);

/// The optional retention of recruitment records, as the server offers it.
class RetentionOffer {
  const RetentionOffer({
    required this.months,
    required this.preselected,
    required this.policyVersion,
  });

  final int months;
  final bool preselected;
  final String policyVersion;
}

class DeletionOptions {
  const DeletionOptions({required this.enabled, this.retention});

  final bool enabled;

  /// Null when there is nothing to ask.
  final RetentionOffer? retention;

  factory DeletionOptions.fromJson(Map<String, dynamic> json) {
    final offer = json['retention'];
    final months = offer is Map ? offer['months'] : null;
    return DeletionOptions(
      enabled: json['enabled'] == true,
      retention: offer is Map && months is int
          ? RetentionOffer(
              months: months,
              preselected: offer['preselected'] == true,
              policyVersion: '${offer['policyVersion'] ?? ''}',
            )
          : null,
    );
  }
}

class DeletionResult {
  const DeletionResult({this.keptUntil, this.erasurePending = false});

  /// When the consent to keep recruitment records ends.
  final DateTime? keptUntil;
  final bool erasurePending;

  factory DeletionResult.fromJson(Map<String, dynamic> json) => DeletionResult(
        keptUntil: DateTime.tryParse('${json['keptUntil'] ?? ''}'),
        erasurePending: json['erasurePending'] == true,
      );
}
