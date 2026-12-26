import 'live_college_portal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../widgets/voltare_decor.dart';
import '../widgets/voltare_shell_scaffold.dart';
import '../widgets/voltare_ui.dart';

class CollegeShell extends ConsumerStatefulWidget {
  const CollegeShell({super.key});

  @override
  ConsumerState<CollegeShell> createState() => _CollegeShellState();
}

class _CollegeShellState extends ConsumerState<CollegeShell> {
  int _tabIndex = 0;
  String _studentQuery = '';
  String _deptFilter = 'All';
  final _homeSearchCtrl = TextEditingController();
  bool _checkingApproval = false;

  @override
  void dispose() {
    _homeSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openStudentEditor(
    String collegeId, {
    StudentRecord? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.fullName ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final deptCtrl = TextEditingController(text: existing?.department ?? 'CSE');
    final gradCtrl = TextEditingController(
      text: (existing?.graduationYear ?? 2026).toString(),
    );
    final cgpaCtrl = TextEditingController(text: existing?.cgpa ?? '8.5');
    final companyCtrl =
        TextEditingController(text: existing?.placedCompany ?? '');
    String status = existing?.placementStatus ?? 'Applied';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              24 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: VoltareColors.border,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    existing == null ? 'Add Student Record' : 'Update Student',
                    style: VoltareTheme.brandSerif(fontSize: 24),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Full Name *'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(labelText: 'Email *'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: deptCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Department'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: gradCtrl,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Grad Year'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: cgpaCtrl,
                          decoration: const InputDecoration(labelText: 'CGPA'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: status,
                    isExpanded: true,
                    decoration:
                        const InputDecoration(labelText: 'Placement Status'),
                    items: const [
                      DropdownMenuItem(value: 'Applied', child: Text('Applied')),
                      DropdownMenuItem(
                        value: 'Shortlisted',
                        child: Text('Shortlisted'),
                      ),
                      DropdownMenuItem(value: 'Placed', child: Text('Placed')),
                      DropdownMenuItem(
                        value: 'Unplaced',
                        child: Text('Unplaced'),
                      ),
                    ],
                    onChanged: (v) =>
                        setSheetState(() => status = v ?? status),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: companyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Placed Company (optional)',
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () async {
                      if (nameCtrl.text.trim().isEmpty ||
                          emailCtrl.text.trim().isEmpty) {
                        return;
                      }
                      final id = existing?.studentId ??
                          'stu_${DateTime.now().millisecondsSinceEpoch}';
                      final record = StudentRecord(
                        studentId: id,
                        candidateId: existing?.candidateId ?? 'cand_$id',
                        collegeId: collegeId,
                        fullName: nameCtrl.text.trim(),
                        email: emailCtrl.text.trim(),
                        department: deptCtrl.text.trim().isEmpty
                            ? 'CSE'
                            : deptCtrl.text.trim(),
                        graduationYear:
                            int.tryParse(gradCtrl.text.trim()) ?? 2026,
                        cgpa: cgpaCtrl.text.trim(),
                        placementStatus: status,
                        applicationsCount: existing?.applicationsCount ?? 1,
                        placedCompany: companyCtrl.text.trim().isEmpty
                            ? null
                            : companyCtrl.text.trim(),
                      );
                      await ref
                          .read(voltareDataProvider.notifier)
                          .saveStudent(record);
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                    child: const Text('Save Student'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    nameCtrl.dispose();
    emailCtrl.dispose();
    deptCtrl.dispose();
    gradCtrl.dispose();
    cgpaCtrl.dispose();
    companyCtrl.dispose();
  }

  Future<void> _exportPlacementCsv(
    CollegeDashboardData dash,
    List<StudentRecord> students,
  ) async {
    final buffer = StringBuffer(
      'Student ID,Full Name,Email,Department,Grad Year,CGPA,Status,Placed Company\n',
    );
    for (final s in students) {
      buffer.writeln(
        '${s.studentId},"${s.fullName}",${s.email},${s.department},${s.graduationYear},${s.cgpa},${s.placementStatus},"${s.placedCompany ?? ''}"',
      );
    }
    final csv = buffer.toString();
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Placement Report CSV Copied',
          style: VoltareTheme.brandSerif(fontSize: 22),
        ),
        content: SingleChildScrollView(
          child: Text(
            '${dash.college.institutionName} (${students.length} students) exported and copied to clipboard.\n\n$csv',
            style: VoltareTheme.bodySans(fontSize: 11.5),
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _showCampusDetailsSheet(
    AuthUser user,
    CollegeDashboardData? dash,
  ) async {
    final org = dash?.college;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: VoltareColors.border,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    org?.institutionName ?? user.collegeName ?? 'Partner Campus',
                    style: VoltareTheme.brandSerif(fontSize: 24),
                  ),
                ),
                StatusReadout(
                  status: org?.verificationStatus ?? 'Verified',
                ),
              ],
            ),
            const SizedBox(height: 14),
            _DetailRow(
              'Coordinator',
              org?.representativeName ?? user.fullName,
            ),
            _DetailRow(
              'Designation',
              org?.representativeDesignation ?? 'Training & Placement Officer',
            ),
            _DetailRow('Official Email', org?.officialEmail ?? user.email),
            _DetailRow('Phone', org?.contactNumber ?? user.phone),
            _DetailRow(
              'Campus Location',
              org?.institutionAddress ?? 'Partner Institution',
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final data = ref.watch(voltareDataProvider);
    if (user == null) return const SizedBox.shrink();

    if (!user.isCollegeApproved) {
      return user.isCollegeRejected
          ? _buildRejectedScreen(user)
          : _buildPendingApprovalScreen(user);
    }

    if(!AppConfig.demoMode) return LiveCollegePortal(key:ValueKey(user.id),user:user,jobs:data.jobs);
    final dash = data.collegeDashboard;
    final students = data.students;
    final collegeId = user.collegeId ?? dash?.college.collegeId ?? '';

    return VoltareShellScaffold(
      portalTitle: 'College Placement Portal',
      userName: user.collegeName ?? user.fullName,
      userSubtitle: user.email,
      currentIndex: _tabIndex,
      onSelectIndex: (idx) => setState(() => _tabIndex = idx),
      pageTitles: [
        'VOLTARE',
        'Students (${students.length})',
        'Placement Reports',
        'College Profile',
      ],
      navItems: const [
        VoltareNavItem(
          label: 'Home',
          icon: Icons.home_outlined,
          selectedIcon: Icons.home_rounded,
        ),
        VoltareNavItem(
          label: 'Students',
          icon: Icons.groups_outlined,
          selectedIcon: Icons.groups_rounded,
        ),
        VoltareNavItem(
          label: 'Reports',
          icon: Icons.bar_chart_outlined,
          selectedIcon: Icons.bar_chart_rounded,
        ),
        VoltareNavItem(
          label: 'Profile',
          icon: Icons.person_outline_rounded,
          selectedIcon: Icons.person_rounded,
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () => ref.read(voltareDataProvider.notifier).refreshAll(),
        child: IndexedStack(
          index: _tabIndex,
          children: [
            _buildHomeTab(dash, students),
            _buildStudentsTab(collegeId, students),
            _buildReportsTab(dash, students, data.drives),
            _buildProfileTab(user, dash),
          ],
        ),
      ),
    );
  }

  Future<void> _checkApproval() async {
    final before = ref.read(authProvider).user?.effectiveCollegeApprovalStatus;
    setState(() => _checkingApproval = true);
    String? message;
    try {
      await ref.read(authProvider.notifier).refreshUserSession();
      final now = ref.read(authProvider).user?.effectiveCollegeApprovalStatus;
      if (now == before) {
        message = now == 'rejected'
            ? 'The decision has not changed.'
            : 'Your registration is still being reviewed.';
      }
    } catch (_) {
      message = 'Could not check the status. Please try again.';
    }
    if (!mounted) return;
    setState(() => _checkingApproval = false);
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _resubmit(AuthUser user) async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) => _ResubmitDialog(user: user),
    );
    if (sent == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sent for review again.')),
      );
    }
  }

  Widget _buildPendingApprovalScreen(AuthUser user) {
    return Scaffold(
      body: VoltareAuthDecor(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: [
                    SizedBox(
                      height: 24,
                      child: _checkingApproval
                          ? const Align(
                              alignment: Alignment.topCenter,
                              child: LinearProgressIndicator(),
                            )
                          : null,
                    ),
                    Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF881F33), VoltareColors.maroon],
                        ),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: VoltareColors.maroon.withValues(alpha: 0.28),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.verified_user_outlined,
                        size: 36,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Review pending',
                      textAlign: TextAlign.center,
                      style: VoltareTheme.bodySans(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Your registration has been sent to the Voltare administrator. College access opens as soon as it is approved.',
                      textAlign: TextAlign.center,
                      style: VoltareTheme.bodySans(
                        fontSize: 13,
                        height: 1.5,
                        color: VoltareColors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    VoltareCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          const _PendingMetaRow(
                            label: 'Status',
                            trailing: StatusReadout(
                              status: 'Pending Authority Approval',
                            ),
                          ),
                          _PendingMetaRow(
                            label: 'Institution',
                            value: user.collegeName ?? 'Partner Institution',
                          ),
                          _PendingMetaRow(
                            label: 'Coordinator',
                            value: user.fullName,
                          ),
                          const _PendingMetaRow(
                            label: 'Est. Review Time',
                            value: '24 – 48 Hours',
                            showDivider: false,
                          ),
                          const SizedBox(height: 10),
                          const Divider(),
                          const SizedBox(height: 12),
                          const _VerificationStep(
                            badge: '✓',
                            label: '1. Request Received',
                            state: _StepState.done,
                          ),
                          const SizedBox(height: 10),
                          const _VerificationStep(
                            badge: '2',
                            label:
                                '2. Voltare Authority Verification (In Progress)',
                            state: _StepState.active,
                          ),
                          const SizedBox(height: 10),
                          const _VerificationStep(
                            badge: '3',
                            label: '3. College Login Credentials Activated',
                            state: _StepState.upcoming,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: _checkingApproval ? null : _checkApproval,
                      child: const Text('Check Verification Status'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: () => ref.read(authProvider.notifier).signOut(),
                      child: const Text('Back to Login'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRejectedScreen(AuthUser user) {
    return Scaffold(
      body: VoltareAuthDecor(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: [
                    Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(
                        color: VoltareColors.dangerBg,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: VoltareColors.danger.withValues(alpha: 0.35),
                          width: 2,
                        ),
                      ),
                      child: const Icon(
                        Icons.block_rounded,
                        size: 36,
                        color: VoltareColors.danger,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'College Registration Rejected',
                      textAlign: TextAlign.center,
                      style: VoltareTheme.bodySans(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Your institutional registration was rejected by the Voltare administrator. College dashboard access remains blocked until an administrator approves your account.',
                      textAlign: TextAlign.center,
                      style: VoltareTheme.bodySans(
                        fontSize: 13,
                        height: 1.5,
                        color: VoltareColors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    VoltareCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          const _PendingMetaRow(
                            label: 'Status',
                            trailing: StatusReadout(status: 'Rejected'),
                          ),
                          _PendingMetaRow(
                            label: 'Institution',
                            value: user.collegeName ?? 'Partner Institution',
                          ),
                          _PendingMetaRow(
                            label: 'Official Email',
                            value: user.email,
                          ),
                          _PendingMetaRow(
                            label: 'Reason',
                            value: user.collegeRejectionReason?.trim().isNotEmpty == true
                                ? user.collegeRejectionReason!.trim()
                                : 'Not given. Please contact the administrator.',
                          ),
                          const _PendingMetaRow(
                            label: 'Next Step',
                            value: 'Correct your details and send them for review again',
                            showDivider: false,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: () => _resubmit(user),
                      child: const Text('Edit Details & Resubmit'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Please contact your Voltare administrator with your official college email to request a review.',
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                      child: const Text('Contact Administrator'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: _checkingApproval ? null : _checkApproval,
                      child: const Text('Refresh Approval Status'),
                    ),
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: () => ref.read(authProvider.notifier).signOut(),
                      child: const Text('Back to Login'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHomeTab(
    CollegeDashboardData? dash,
    List<StudentRecord> students,
  ) {
    final totalApps = dash?.totalApplications ?? students.length;
    final selected = dash?.selectedStudents ??
        students.where((s) => s.placementStatus == 'Placed').length;
    final ongoing = dash?.activeDrives ?? 1;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      children: [
        if (AppConfig.demoMode) ...[
          const DemoModeBanner(compact: true),
          const SizedBox(height: 14),
        ],
        Text(
          'Welcome, College!',
          style: VoltareTheme.bodySans(
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Manage your campus recruitment',
          style: VoltareTheme.bodySans(
            fontSize: 13,
            color: VoltareColors.inkSecondary,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _homeSearchCtrl,
          onSubmitted: (v) {
            setState(() {
              _studentQuery = v;
              _tabIndex = 1;
            });
          },
          decoration: const InputDecoration(
            hintText: 'Search students or jobs...',
            prefixIcon: Icon(Icons.search_rounded, color: VoltareColors.inkMuted),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 16),

        // Campus Drive 2026 Hero Banner
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() => _tabIndex = 2),
          child: Container(
            height: 126,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFF5E6E1),
                  Color(0xFFECDAD4),
                  Color(0xFFE3C9C2),
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: VoltareColors.maroon.withValues(alpha: 0.1),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Campus Drive\n2026',
                        style: VoltareTheme.bodySans(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                          height: 1.25,
                          color: const Color(0xFF2B1218),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            'View Details',
                            style: VoltareTheme.bodySans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: VoltareColors.maroon,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 19,
                            height: 19,
                            decoration: const BoxDecoration(
                              color: VoltareColors.maroon,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.arrow_forward_rounded,
                              color: Colors.white,
                              size: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.account_balance_rounded,
                  size: 62,
                  color: Color(0x3D6E353A),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        Row(
          children: [
            Expanded(
              child: Text(
                'Your Statistics',
                style: VoltareTheme.bodySans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _tabIndex = 2),
              child: Text(
                'View All →',
                style: VoltareTheme.bodySans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: VoltareColors.maroon,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // 3-Column Statistics Card
        VoltareCard(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: _CollegeStatCol(
                  icon: Icons.groups_outlined,
                  value: '$totalApps',
                  label: 'Applications',
                  onTap: () => setState(() => _tabIndex = 1),
                ),
              ),
              Container(width: 1, height: 54, color: const Color(0xFFF1E9E6)),
              Expanded(
                child: _CollegeStatCol(
                  icon: Icons.how_to_reg_outlined,
                  value: '$selected',
                  label: 'Selected',
                  onTap: () => setState(() => _tabIndex = 1),
                ),
              ),
              Container(width: 1, height: 54, color: const Color(0xFFF1E9E6)),
              Expanded(
                child: _CollegeStatCol(
                  icon: Icons.event_available_outlined,
                  value: '$ongoing',
                  label: 'Ongoing',
                  onTap: () => setState(() => _tabIndex = 2),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        Text(
          'Quick Actions',
          style: VoltareTheme.bodySans(
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),

        _QuickActionCard(
          icon: Icons.bar_chart_rounded,
          label: 'View Reports',
          onTap: () => setState(() => _tabIndex = 2),
        ),
        const SizedBox(height: 10),
        _QuickActionCard(
          icon: Icons.groups_rounded,
          label: 'Manage Student Roster',
          onTap: () => setState(() => _tabIndex = 1),
        ),
      ],
    );
  }

  Widget _buildStudentsTab(String collegeId, List<StudentRecord> students) {
    final depts = <String>{'All', ...students.map((s) => s.department)}.toList();
    final filtered = students.where((s) {
      if (_deptFilter != 'All' && s.department != _deptFilter) return false;
      if (_studentQuery.trim().isNotEmpty) {
        final q = _studentQuery.trim().toLowerCase();
        if (!s.fullName.toLowerCase().contains(q) &&
            !s.email.toLowerCase().contains(q) &&
            !s.department.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: (v) => setState(() => _studentQuery = v),
                decoration: const InputDecoration(
                  hintText: 'Filter by student or branch...',
                  prefixIcon: Icon(Icons.search_rounded),
                  fillColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton.icon(
              onPressed: () => _openStudentEditor(collegeId),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(86, 48),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
              label: const Text('Add'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: depts
                .map(
                  (d) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(d),
                      selected: _deptFilter == d,
                      onSelected: (_) => setState(() => _deptFilter = d),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          const EmptyStateCard(
            icon: Icons.groups_outlined,
            title: 'No matching students',
            subtitle: 'Add a student or clear department filters.',
          )
        else
          ...filtered.map(
            (s) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: VoltareCard(
                onTap: () => _openStudentEditor(collegeId, existing: s),
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: VoltareColors.maroonSoft,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        _initialsFor(s.fullName),
                        style: VoltareTheme.bodySans(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: VoltareColors.maroon,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.fullName,
                            style: VoltareTheme.bodySans(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${s.department} (${s.graduationYear}) • CGPA ${s.cgpa}',
                            style: VoltareTheme.bodySans(
                              fontSize: 12,
                              color: VoltareColors.inkSecondary,
                            ),
                          ),
                          if (s.placedCompany != null)
                            Text(
                              'Offer: ${s.placedCompany}',
                              style: VoltareTheme.bodySans(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: VoltareColors.success,
                              ),
                            ),
                        ],
                      ),
                    ),
                    StatusReadout(status: s.placementStatus),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildReportsTab(
    CollegeDashboardData? dash,
    List<StudentRecord> students,
    List<CampusDrive> drives,
  ) {
    if (dash == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        VoltareCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Campus Drive 2026 — By Department',
                          style: VoltareTheme.bodySans(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Placement conversion rate across active branches',
                          style: VoltareTheme.bodySans(
                            fontSize: 12,
                            color: VoltareColors.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Export CSV',
                    onPressed: () => _exportPlacementCsv(dash, students),
                    icon: const Icon(
                      Icons.download_rounded,
                      color: VoltareColors.maroon,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              for (final stat in dash.departmentStats) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              stat.department,
                              style: VoltareTheme.bodySans(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            '${stat.placementPercentage}%',
                            style: VoltareTheme.bodySans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: VoltareColors.maroon,
                              tabular: true,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: (stat.placementPercentage / 100.0).clamp(0, 1),
                          minHeight: 9,
                          backgroundColor: VoltareColors.maroonSoft,
                          color: VoltareColors.maroon,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'Ongoing Drives',
          style: VoltareTheme.bodySans(
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        if (drives.isEmpty)
          const EmptyStateCard(
            icon: Icons.event_busy_outlined,
            title: 'No drives scheduled',
            subtitle: 'Upcoming partner campus drives will appear here.',
          )
        else
          ...drives.map(
            (d) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: VoltareCard(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.driveTitle,
                      style: VoltareTheme.bodySans(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${d.companyPartner} • ${d.registeredCount} Applicants • ${d.eligibleDepartments.join(', ')}',
                      style: VoltareTheme.bodySans(
                        fontSize: 12.5,
                        color: VoltareColors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Divider(),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        StatusReadout(status: d.driveStatus),
                        Text(
                          formatShortDate(d.driveDate),
                          style: VoltareTheme.bodySans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: VoltareColors.maroon,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildProfileTab(AuthUser user, CollegeDashboardData? dash) {
    final org = dash?.college;
    final instName =
        org?.institutionName ?? user.collegeName ?? 'Partner Institution';
    final address = org?.institutionAddress ?? user.email;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 28),
      children: [
        Column(
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: VoltareColors.maroonSoft,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: [
                  BoxShadow(
                    color: VoltareColors.maroon.withValues(alpha: 0.12),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Icon(
                Icons.account_balance_rounded,
                size: 38,
                color: VoltareColors.maroon,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              instName,
              textAlign: TextAlign.center,
              style: VoltareTheme.bodySans(
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              address,
              textAlign: TextAlign.center,
              style: VoltareTheme.bodySans(
                fontSize: 13,
                color: VoltareColors.inkSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: VoltareColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _CollegeMenuRow(
                icon: Icons.account_balance_rounded,
                label: 'Campus Details',
                onTap: () => _showCampusDetailsSheet(user, dash),
              ),
              const Divider(),
              _CollegeMenuRow(
                icon: Icons.assignment_turned_in_rounded,
                label: 'Recruitment Activity',
                onTap: () => setState(() => _tabIndex = 2),
              ),
              const Divider(),
              _CollegeMenuRow(
                icon: Icons.groups_rounded,
                label: 'Student Applications',
                onTap: () => setState(() => _tabIndex = 1),
              ),
              const Divider(),
              _CollegeMenuRow(
                icon: Icons.bar_chart_rounded,
                label: 'Reports',
                onTap: () => setState(() => _tabIndex = 2),
              ),
              const Divider(),
              _CollegeMenuRow(
                icon: Icons.logout_rounded,
                label: 'Logout',
                isDanger: true,
                onTap: () => ref.read(authProvider.notifier).signOut(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _initialsFor(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return 'ST';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}

class _CollegeStatCol extends StatelessWidget {
  const _CollegeStatCol({
    required this.icon,
    required this.value,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String value;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Column(
          children: [
            Icon(icon, size: 20, color: VoltareColors.maroon),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: VoltareTheme.bodySans(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  tabular: true,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: VoltareTheme.bodySans(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: VoltareColors.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return VoltareCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: VoltareColors.maroonSoft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: VoltareColors.maroon),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: VoltareTheme.bodySans(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: VoltareColors.inkMuted,
          ),
        ],
      ),
    );
  }
}

class _CollegeMenuRow extends StatelessWidget {
  const _CollegeMenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isDanger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: VoltareColors.maroonSoft,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, size: 16, color: VoltareColors.maroon),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Text(
                label,
                style: VoltareTheme.bodySans(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: isDanger ? VoltareColors.danger : VoltareColors.ink,
                ),
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 19,
              color: VoltareColors.inkMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _ResubmitDialog extends ConsumerStatefulWidget {
  const _ResubmitDialog({required this.user});

  final AuthUser user;

  @override
  ConsumerState<_ResubmitDialog> createState() => _ResubmitDialogState();
}

class _ResubmitDialogState extends ConsumerState<_ResubmitDialog> {
  late final _institution =
      TextEditingController(text: widget.user.collegeName ?? '');
  late final _name = TextEditingController(text: widget.user.fullName);
  late final _phone = TextEditingController(text: widget.user.phone);
  final _designation = TextEditingController();
  final _address = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    for (final field in [_institution, _name, _phone, _designation, _address]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    if (_institution.text.trim().isEmpty || _name.text.trim().isEmpty) {
      setState(() => _error = 'Enter the institution and coordinator names.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).resubmitCollege(
            institutionName: _institution.text,
            representativeName: _name.text,
            phone: _phone.text,
            designation: _designation.text,
            address: _address.text,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = 'Could not send your details. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Correct your details'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, field, limit) in [
              ('Institution name', _institution, 180),
              ('Placement coordinator', _name, 120),
              ('Phone', _phone, 32),
              ('Designation (blank keeps the last one)', _designation, 120),
              ('Address (blank keeps the last one)', _address, 500),
            ])
              TextField(
                controller: field,
                enabled: !_sending,
                maxLength: limit,
                decoration:
                    InputDecoration(labelText: label, counterText: ''),
              ),
            if (_error != null) Text(_error!),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _sending ? null : () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _sending ? null : _send,
            child: const Text('Send for review'),
          ),
        ],
      );
}

class _PendingMetaRow extends StatelessWidget {
  const _PendingMetaRow({
    required this.label,
    this.value,
    this.trailing,
    this.showDivider = true,
  });

  final String label;
  final String? value;
  final Widget? trailing;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(bottom: BorderSide(color: Color(0xFFF3ECE9)))
            : null,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: VoltareTheme.bodySans(
              fontSize: 12.5,
              color: VoltareColors.inkSecondary,
            ),
          ),
          const SizedBox(width: 10),
          if (trailing != null)
            Flexible(
              child: Align(
                alignment: Alignment.centerRight,
                child: trailing!,
              ),
            )
          else
            Flexible(
              child: Text(
                value ?? '',
                textAlign: TextAlign.right,
                style: VoltareTheme.bodySans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

enum _StepState { done, active, upcoming }

class _VerificationStep extends StatelessWidget {
  const _VerificationStep({
    required this.badge,
    required this.label,
    required this.state,
  });

  final String badge;
  final String label;
  final _StepState state;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    final Color textCol;
    switch (state) {
      case _StepState.done:
        bg = VoltareColors.success;
        fg = Colors.white;
        textCol = VoltareColors.ink;
      case _StepState.active:
        bg = VoltareColors.warningBg;
        fg = VoltareColors.warning;
        textCol = VoltareColors.warning;
      case _StepState.upcoming:
        bg = const Color(0xFFEFE9E7);
        fg = VoltareColors.inkMuted;
        textCol = VoltareColors.inkSecondary;
    }

    return Row(
      children: [
        Container(
          width: 21,
          height: 21,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: state == _StepState.active
                ? Border.all(color: VoltareColors.warning, width: 1.4)
                : null,
          ),
          child: Text(
            badge,
            style: VoltareTheme.bodySans(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: fg,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: VoltareTheme.bodySans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: textCol,
            ),
          ),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: VoltareTheme.bodySans(
                fontSize: 12.5,
                color: VoltareColors.inkSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: VoltareTheme.bodySans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
