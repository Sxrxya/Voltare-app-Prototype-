import 'voltare_models.dart';

class AdminOverview {
  const AdminOverview({
    this.activeJobs,
    required this.candidates,
    required this.recruiters,
    required this.colleges,
    required this.pendingColleges,
    required this.approvedColleges,
    this.awaitingColleges = 0,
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
  final int awaitingColleges;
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
      awaitingColleges: (counts['awaitingColleges'] as num?)?.toInt() ?? 0,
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
    this.emailVerified = false,
    this.emailType = '',
    this.statusReason = '',
    this.website = '',
    this.city = '',
    this.state = '',
    this.universityAffiliation = '',
    this.submittedAt = '',
    this.reviewedAt = '',
    this.additionalOfficer = false,
    this.previousRole = '',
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
  final bool emailVerified;

  /// `personal`, `academic` or `other`: a hint for the review, never a decision.
  final String emailType;
  final String statusReason;
  final String website;
  final String city;
  final String state;
  final String universityAffiliation;
  final String submittedAt;
  final String reviewedAt;
  final bool additionalOfficer;
  final String previousRole;

  String get displayName => fullName.isEmpty ? email : fullName;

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
      emailVerified: json['emailVerified'] as bool? ?? false,
      emailType: json['emailType'] as String? ?? '',
      statusReason: json['statusReason'] as String? ?? '',
      website: json['website'] as String? ?? '',
      city: json['city'] as String? ?? '',
      state: json['state'] as String? ?? '',
      universityAffiliation: json['universityAffiliation'] as String? ?? '',
      submittedAt: json['submittedAt'] as String? ??
          json['createdAt'] as String? ??
          '',
      reviewedAt: json['reviewedAt'] as String? ?? '',
      additionalOfficer: json['additionalOfficer'] as bool? ?? false,
      previousRole: json['previousRole'] as String? ?? '',
    );
  }
}

class AdminActivityChange {
  const AdminActivityChange(this.label, this.from, this.to);

  final String label;
  final String from;
  final String to;

  String get summary => from.isEmpty ? to : to.isEmpty ? '$from removed' : '$from → $to';
}

class AdminActivity {
  const AdminActivity({
    required this.id,
    required this.action,
    required this.actorName,
    required this.targetName,
    required this.previousStatus,
    required this.newStatus,
    required this.reason,
    required this.result,
    required this.createdAt,
    this.actorEmail = '',
    this.actorRole = '',
    this.facts = const [],
    this.changes = const [],
  });

  final String id;
  final String actorEmail;
  final String actorRole;

  /// What the entry is about, such as the job ID.
  final List<({String label, String value})> facts;
  final List<AdminActivityChange> changes;
  final String action;
  final String actorName;
  final String targetName;
  final String previousStatus;
  final String newStatus;
  final String reason;
  final String result;
  final String createdAt;

  static const _labels = {
    'administrator_created': 'Administrator added',
    'administrator_access_changed': 'Administrator access changed',
    'administrator_updated': 'Administrator details changed',
    'administrator_password_reset': 'Administrator password reset',
    'administrator_password_chosen': 'Administrator chose a new password',
    'administrator_activated': 'Administrator activated',
    'administrator_deactivated': 'Administrator deactivated',
    'administrator_signed_in': 'Administrator signed in',
    'primary_super_admin_set': 'Primary Super Admin set',
    'role_closed': 'Job closed',
    'role_reopened': 'Job reopened',
    'job_updated': 'Job edited',
    'roster_approved': 'Student added to college',
    'roster_invited': 'Student invited to college',
    'roster_rejected': 'Student request rejected',
    'candidate_announcement': 'Message sent to candidate',
    'reapplication_allowed': 'New application allowed',
  };

  /// "College approved", from `college_approved`.
  String get actionLabel => _labels[action] ?? readableStatus(action);

  factory AdminActivity.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key] as String? ?? '';
    return AdminActivity(
      id: text('id'),
      action: text('action'),
      actorName: text('actorName'),
      targetName: text('targetName'),
      previousStatus: text('previousStatus'),
      newStatus: text('newStatus'),
      reason: text('reason'),
      result: text('result'),
      createdAt: text('createdAt'),
      actorEmail: text('actorEmail'),
      actorRole: text('actorRole'),
      facts: [
        for (final item in (json['facts'] as List? ?? const []).whereType<Map>())
          (label: '${item['label'] ?? ''}', value: '${item['value'] ?? ''}'),
      ],
      changes: [
        for (final item in (json['changes'] as List? ?? const []).whereType<Map>())
          AdminActivityChange('${item['label'] ?? ''}', '${item['from'] ?? ''}', '${item['to'] ?? ''}'),
      ],
    );
  }
}

String readableStatus(String value) {
  final text = value.replaceAll('_', ' ').trim().replaceAllMapped(
        RegExp(r'\bvci\b', caseSensitive: false),
        (_) => 'VCI',
      );
  return text.isEmpty ? '' : '${text[0].toUpperCase()}${text.substring(1)}';
}

/// One thing waiting for the administrator.
class AdminQueueItem {
  const AdminQueueItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.at,
  });

  final String id;
  final String title;
  final String subtitle;
  final String at;
}

/// Everything waiting for the administrator, by kind.
class AdminQueue {
  const AdminQueue(this._groups, {this.access});

  /// The administrator's access at the time of this check.
  final AdminAccess? access;

  final Map<String, (int, List<AdminQueueItem>)> _groups;

  int count(String group) => _groups[group]?.$1 ?? 0;
  List<AdminQueueItem> items(String group) => _groups[group]?.$2 ?? const [];

  factory AdminQueue.fromJson(Map<String, dynamic> json) => AdminQueue({
        for (final MapEntry(:key, :value)
            in (json['groups'] as Map<String, dynamic>? ?? const {}).entries)
          if (value is Map<String, dynamic>)
            key: (
              (value['count'] as num?)?.toInt() ?? 0,
              [
                for (final item in (value['items'] as List? ?? const [])
                    .whereType<Map<String, dynamic>>())
                  AdminQueueItem(
                    id: '${item['id'] ?? ''}',
                    title: '${item['title'] ?? ''}',
                    subtitle: '${item['subtitle'] ?? ''}',
                    at: '${item['at'] ?? ''}',
                  ),
              ],
            ),
      }, access: AdminAccess.fromJson(json['access']));
}

/// A deleted account and the recruitment records it left behind.
class AdminDeletion {
  AdminDeletion.fromJson(this._json);

  final Map<String, dynamic> _json;

  String _text(String key) => '${_json[key] ?? ''}';
  List<String> _rows(String key) => [
        for (final row in _json[key] as List? ?? const [])
          row is Map ? '${row['table']} ${row['id']}' : '$row',
      ];

  String get id => _text('id');
  String get title => _text('title');
  String get role => readableStatus(_text('role'));
  String get status => _text('status');
  String get requestedAt => _text('requestedAt');
  String get completedAt => _text('completedAt');
  String get dueAt => _text('dueAt');
  bool get eraseDue => _json['eraseDue'] == true;
  String get decision => _text('decision');
  String get decidedAt => _text('decidedAt');
  String get expiresAt => _text('expiresAt');
  String get withdrawnAt => _text('withdrawnAt');
  bool get preselected => _json['preselected'] == true;
  String get policyVersion => _text('policyVersion');
  String get holdReason => _text('holdReason');
  List<String> get appAccountRows => _rows('appAccountRows');
  List<String> get trash => _rows('trash');
  List<String> get manual => _rows('manual');
  List<String> get denied => _rows('denied');

  /// Only in the details of one deletion.
  bool get returned => _json['returned'] == true;
  List<String> get review => _rows('review');
  Map<String, dynamic> get records =>
      _json['records'] as Map<String, dynamic>? ?? const {};
  String get personName => '${(_json['person'] as Map?)?['name'] ?? ''}';
  String get personEmail => '${(_json['person'] as Map?)?['email'] ?? ''}';

  bool get canWithdraw =>
      decision == 'granted' &&
      withdrawnAt.isEmpty &&
      !eraseDue &&
      const {'retained', 'follow_up'}.contains(status);
}

class AdminDeletions {
  AdminDeletions.fromJson(Map<String, dynamic> json)
      : items = [
          for (final item in json['items'] as List? ?? const [])
            AdminDeletion.fromJson(item as Map<String, dynamic>),
        ],
        _settings = json['settings'] as Map<String, dynamic>? ?? const {};

  final List<AdminDeletion> items;
  final Map<String, dynamic> _settings;

  bool get deletionEnabled => _settings['deletionEnabled'] == true;
  bool get retentionApproved => _settings['retentionApproved'] == true;
  int get months => (_settings['months'] as num?)?.toInt() ?? 12;
  String get policyVersion => '${_settings['policyVersion'] ?? ''}';
}
