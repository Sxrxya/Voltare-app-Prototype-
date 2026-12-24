class AdminOverview {
  const AdminOverview({
    this.activeJobs,
    required this.candidates,
    required this.recruiters,
    required this.colleges,
    required this.pendingColleges,
    required this.approvedColleges,
    required this.recentRegistrations,
    required this.recentActivity,
    required this.availability,
  });

  final int? activeJobs;
  final int candidates;
  final int recruiters;
  final int colleges;
  final int pendingColleges;
  final int approvedColleges;
  final List<AdminManagedUser> recentRegistrations;
  final List<AdminActivity> recentActivity;
  final String availability;

  factory AdminOverview.fromJson(Map<String, dynamic> json) {
    final counts = json['counts'] as Map<String, dynamic>? ?? {};
    final availability = json['availability'] as Map<String, dynamic>? ?? {};
    return AdminOverview(
      activeJobs: (counts["activeJobs"] as num?)?.toInt(),
      candidates: (counts['candidates'] as num?)?.toInt() ?? 0,
      recruiters: (counts['recruiters'] as num?)?.toInt() ?? 0,
      colleges: (counts['colleges'] as num?)?.toInt() ?? 0,
      pendingColleges: (counts['pendingColleges'] as num?)?.toInt() ?? 0,
      approvedColleges: (counts['approvedColleges'] as num?)?.toInt() ?? 0,
      recentRegistrations: (json['recentRegistrations'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(AdminManagedUser.fromJson)
          .toList(),
      recentActivity: (json['recentActivity'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(AdminActivity.fromJson)
          .toList(),
      availability: availability['activeJobs'] as String? ?? '',
    );
  }
}

class AdminManagedUser {
  const AdminManagedUser({
    required this.id,
    required this.email,
    required this.fullName,
    required this.role,
    required this.status,
    required this.providers,
    required this.createdAt,
    required this.phone,
    required this.collegeId,
    this.candidateUniqueId='',
    required this.collegeName,
    required this.department,
    required this.graduationYear,
    required this.linkedinUrl,
    required this.companyName,
    required this.designation,
    required this.address,
    required this.collegeApprovalStatus,
  });

  final String id;
  final String email;
  final String fullName;
  final String role;
  final String status;
  final List<String> providers;
  final String createdAt;
  final String phone;
  final String collegeId;
  final String candidateUniqueId;
  final String collegeName;
  final String department;
  final int? graduationYear;
  final String linkedinUrl;
  final String companyName;
  final String designation;
  final String address;
  final String collegeApprovalStatus;

  bool get isActive => status == 'active';

  factory AdminManagedUser.fromJson(Map<String, dynamic> json) {
    return AdminManagedUser(
      candidateUniqueId:json['candidateUniqueId'] as String? ?? '',
      id: json['id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      fullName: json['fullName'] as String? ?? '',
      role: json['role'] as String? ?? 'candidate',
      status: json['status'] as String? ?? 'active',
      providers: (json['providers'] as List<dynamic>? ?? [])
          .map((provider) => provider.toString())
          .toList(),
      createdAt: json['createdAt'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      collegeId: json['collegeId'] as String? ?? '',
      collegeName: json['collegeName'] as String? ?? '',
      department: json['department'] as String? ?? '',
      graduationYear: (json['graduationYear'] as num?)?.toInt(),
      linkedinUrl: json['linkedinUrl'] as String? ?? '',
      companyName: json['companyName'] as String? ?? '',
      designation: json['designation'] as String? ?? '',
      address: json['address'] as String? ?? '',
      collegeApprovalStatus:
          json['collegeApprovalStatus'] as String? ?? 'pending',
    );
  }
}

class AdminActivity {
  const AdminActivity({
    required this.id,
    required this.adminUserId,
    required this.action,
    required this.targetRecordId,
    required this.result,
    required this.createdAt,
  });

  final String id;
  final String adminUserId;
  final String action;
  final String targetRecordId;
  final String result;
  final String createdAt;

  factory AdminActivity.fromJson(Map<String, dynamic> json) {
    return AdminActivity(
      id: json['id'] as String? ?? '',
      adminUserId: json['adminUserId'] as String? ?? '',
      action: json['action'] as String? ?? '',
      targetRecordId: json['targetRecordId'] as String? ?? '',
      result: json['result'] as String? ?? '',
      createdAt: json['createdAt'] as String? ?? '',
    );
  }
}
