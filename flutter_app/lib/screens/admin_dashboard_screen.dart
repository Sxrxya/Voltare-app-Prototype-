import 'portal_panels.dart';
import 'user_export.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/voltare_theme.dart';
import '../models/admin_models.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import '../widgets/voltare_logo.dart';
import '../widgets/job_editor_sheet.dart';
import 'recruitment_admin_panel.dart';

enum _AdminSection {
  dashboard('Dashboard', Icons.dashboard_outlined),
  candidates('Candidates', Icons.person_search_outlined),
  recruiters('Recruiters', Icons.business_center_outlined),
  colleges('College Approvals', Icons.account_balance_outlined),
  jobs('Manage Jobs', Icons.work_outline_rounded),
  blogs('Blogs', Icons.article_outlined),
  reviews('VCI reviews', Icons.rate_review_outlined),
  recruitment('Recruitment', Icons.assignment_outlined),
  settings('Admin Settings', Icons.settings_outlined);

  const _AdminSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen> {
  _AdminSection _section = _AdminSection.dashboard;
  final _searchController = TextEditingController();
  String _statusFilter = 'all';
  late Future<AdminOverview> _overviewFuture;
  late Future<List<AdminManagedUser>> _candidatesFuture;
  late Future<List<AdminManagedUser>> _recruitersFuture;
  late Future<List<AdminManagedUser>> _collegesFuture;
  late Future<List<AdminActivity>> _activityFuture;
  late Future<List<JobRecord>> _jobsFuture;

  AdminService get _service => ref.read(adminServiceProvider);

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _reload() {
    final service = _service;
    _overviewFuture = service.loadOverview();
    _candidatesFuture = service.loadUsers(
      role: 'candidate',
      status: _statusFilter == 'all' ? null : _statusFilter,
    );
    _recruitersFuture = service.loadUsers(
      role: 'recruiter',
      status: _statusFilter == 'all' ? null : _statusFilter,
    );
    _collegesFuture = service.loadColleges();
    _activityFuture = service.loadActivity();
    _jobsFuture = service.loadJobs();
  }

  void _reloadUsers() {
    final query = _searchController.text.trim();
    final status = _statusFilter == 'all' ? null : _statusFilter;
    setState(() {
      _candidatesFuture =
          _service.loadUsers(role: 'candidate', query: query, status: status);
      _recruitersFuture =
          _service.loadUsers(role: 'recruiter', query: query, status: status);
      _collegesFuture = _service.loadColleges();
    });
  }

  void _refreshAll() {
    setState(_reload);
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    String confirmLabel = 'Continue',
    bool destructive = false,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: destructive
                ? TextButton.styleFrom(
                    foregroundColor: const Color(0xFFB3261E),
                  )
                : null,
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _changeAccountStatus(
    AdminManagedUser user,
    String status,
  ) async {
    final active = status == 'active';
    final confirmed = await _confirm(
      title: active ? 'Reactivate account?' : 'Deactivate account?',
      message: active
          ? 'Allow ${user.email} to sign in again?'
          : 'Disable sign-in for ${user.email}? This can be reversed later.',
      confirmLabel: active ? 'Reactivate' : 'Deactivate',
      destructive: !active,
    );
    if (!confirmed) return;

    try {
      await _service.setAccountStatus(user.id, status);
      if (mounted) {
        _showMessage(active ? 'Account reactivated.' : 'Account deactivated.');
        _refreshAfterMutation();
      }
    } catch (error) {
      if (mounted) _showMessage(adminApiError(error), isError: true);
    }
  }

  Future<void> _showUserDetails(AdminManagedUser user) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(user.fullName.isEmpty ? user.email : user.fullName),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if(user.role=='candidate') _DetailLine(label: 'Candidate / VCI ID', value: user.candidateUniqueId.isEmpty?'Awaiting verification':user.candidateUniqueId),
                _DetailLine(label: 'Firebase user ID', value: user.id),
                _DetailLine(label: 'Email', value: user.email),
                _DetailLine(label: 'Role', value: user.role),
                _DetailLine(label: 'Account status', value: user.status),
                _DetailLine(
                  label: 'Authentication provider',
                  value: _providerLabel(user.providers),
                ),
                _DetailLine(
                  label: 'Registration date',
                  value: _dateLabel(user.createdAt),
                ),
                _DetailLine(label: 'Phone', value: user.phone),
                _DetailLine(label: 'College ID', value: user.collegeId),
                _DetailLine(label: 'College', value: user.collegeName),
                _DetailLine(label: 'Department', value: user.department),
                _DetailLine(
                  label: 'Graduation year',
                  value: user.graduationYear?.toString() ?? '',
                ),
                _DetailLine(label: 'LinkedIn', value: user.linkedinUrl),
                _DetailLine(label: 'Company', value: user.companyName),
                _DetailLine(label: 'Designation', value: user.designation),
                _DetailLine(label: 'Address', value: user.address),
                _DetailLine(
                  label: 'College approval',
                  value: user.collegeApprovalStatus,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _setCollegeApproval(
    AdminManagedUser college,
    String status,
  ) async {
    final approved = status == 'approved';
    final confirmed = await _confirm(
      title: approved ? 'Approve college?' : 'Reject college?',
      message: approved
          ? 'Approve ${college.collegeName} for college portal access?'
          : 'Reject ${college.collegeName}? Its protected college features will remain unavailable.',
      confirmLabel: approved ? 'Approve' : 'Reject',
      destructive: !approved,
    );
    if (!confirmed) return;

    try {
      String? reason;
      if(!approved){
        if(!mounted)return;
        String input='';
        reason=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Reason for rejection'),content:TextField(maxLength:500,onChanged:(v)=>input=v.trim()),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,input),child:const Text('Submit reason'))]));
        if(reason==null||reason.isEmpty)return;
      }
      await _service.setCollegeApproval(college.id, status,reason:reason);
      if (mounted) {
        _showMessage(approved ? 'College approved.' : 'College rejected.');
        _refreshAfterMutation();
      }
    } catch (error) {
      if (mounted) _showMessage(adminApiError(error), isError: true);
    }
  }

  void _refreshAfterMutation() {
    setState(_reload);
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? const Color(0xFFB3261E) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    if (user == null || user.role != UserRole.superAdmin) {
      return const Scaffold(
        body: Center(child: Text('Administrator authorization is required.')),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1000) {
          return _buildDesktop(user);
        }
        return _buildCompact(user);
      },
    );
  }

  Widget _buildDesktop(AuthUser user) {
    return Scaffold(
      body: Row(
        children: [
          SizedBox(
            width: 248,
            child: _AdminSidebar(
              selected: _section,
              onSelect: (section) => setState(() => _section = section),
            ),
          ),
          Expanded(
            child: Column(
              children: [
                _AdminHeader(
                  section: _section,
                  user: user,
                  onRefresh: _refreshAll,
                  onSignOut: _signOut,
                ),
                Expanded(child: _sectionBody(user)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompact(AuthUser user) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_section.label),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refreshAll,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: _signOut,
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: _AdminSection.values.map((section) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(section.label),
                    selected: _section == section,
                    onSelected: (_) => setState(() => _section = section),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(child: _sectionBody(user)),
        ],
      ),
    );
  }

  Widget _sectionBody(AuthUser user) {
    switch (_section) {
      case _AdminSection.dashboard:
        return _dashboardContent();
      case _AdminSection.candidates:
        return _userContent(_candidatesFuture, roleLabel: 'candidate');
      case _AdminSection.recruiters:
        return _userContent(_recruitersFuture, roleLabel: 'recruiter');
      case _AdminSection.colleges:
        return _collegeContent();
      case _AdminSection.jobs:
        return _jobsContent();
      case _AdminSection.blogs:
        return ListView(padding:const EdgeInsets.all(20),children:const [PortalPanel('blogs',manage:true)]);
      case _AdminSection.reviews:
        return ListView(padding:const EdgeInsets.all(20),children:const [PortalPanel('admin/reviews')]);
      case _AdminSection.recruitment:
        return const RecruitmentAdminPanel();
      case _AdminSection.settings:
        return _settingsContent(user);
    }
  }

  Widget _dashboardContent() {
    return _page(
      FutureBuilder<AdminOverview>(
        future: _overviewFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _ErrorPanel(
              message: adminApiError(snapshot.error!),
              onRetry: _refreshAll,
            );
          }
          if (!snapshot.hasData) return const _LoadingPanel();
          final overview = snapshot.requireData;
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              _MetricGrid(
                children: [
                  _MetricCard(label: 'Candidates', value: overview.candidates),
                  _MetricCard(label: 'Recruiters', value: overview.recruiters),
                  _MetricCard(label: 'Colleges', value: overview.colleges),
                  _MetricCard(
                    label: 'Pending approvals',
                    value: overview.pendingColleges,
                  ),
                  _MetricCard(
                    label: 'Approved colleges',
                    value: overview.approvedColleges,
                  ),
                  _MetricCard(
                    label: 'Active jobs',
                    valueLabel: overview.activeJobs?.toString() ?? '—',
                  ),
                ],
              ),
              if (overview.availability.isNotEmpty) ...[
                const SizedBox(height: 16),
                _InfoBanner(message: overview.availability),
              ],
              const SizedBox(height: 24),
              const _SectionHeading(title: 'Recent registrations'),
              const SizedBox(height: 8),
              if (overview.recentRegistrations.isEmpty)
                const _EmptyPanel(message: 'No registrations are available.')
              else
                ...overview.recentRegistrations.map(
                  (entry) => _RegistrationTile(user: entry),
                ),
              const SizedBox(height: 24),
              const _SectionHeading(title: 'Recent administrator activity'),
              const SizedBox(height: 8),
              if (overview.recentActivity.isEmpty)
                const _EmptyPanel(message: 'No admin activity has been logged.')
              else
                ...overview.recentActivity.map(_ActivityTile.new),
            ],
          );
        },
      ),
    );
  }

  Widget _userContent(
    Future<List<AdminManagedUser>> future, {
    required String roleLabel,
  }) {
    return _page(
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _reloadUsers(),
                    decoration: InputDecoration(
                      hintText: 'Search name or email',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: IconButton(
                        tooltip: 'Search',
                        onPressed: _reloadUsers,
                        icon: const Icon(Icons.arrow_forward_rounded),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 150,
                  child: DropdownButtonFormField<String>(
                    initialValue: _statusFilter,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All')),
                      DropdownMenuItem(value: 'active', child: Text('Active')),
                      DropdownMenuItem(
                        value: 'inactive',
                        child: Text('Inactive'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() => _statusFilter = value);
                      _reloadUsers();
                    },
                  ),
                ),
              ],
            ),
          ),
          Align(alignment: Alignment.centerRight, child: UserExport(future)),
          Expanded(
            child: FutureBuilder<List<AdminManagedUser>>(
              future: future,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return _ErrorPanel(
                    message: adminApiError(snapshot.error!),
                    onRetry: _reloadUsers,
                  );
                }
                if (!snapshot.hasData) return const _LoadingPanel();
                final users = snapshot.requireData;
                if (users.isEmpty) {
                  return _EmptyPanel(message: 'No $roleLabel accounts found.');
                }
                return LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth < 760) {
                      return ListView(
                        padding: const EdgeInsets.all(16),
                        children: users
                            .map((user) => _UserCard(
                                  user: user,
                                  onView: _showUserDetails,
                                  onStatusChange: _changeAccountStatus,
                                ))
                            .toList(),
                      );
                    }
                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('Name')),
                          DataColumn(label: Text('Email')),
                          DataColumn(label: Text('Provider')),
                          DataColumn(label: Text('Registered')),
                          DataColumn(label: Text('Status')),
                          DataColumn(label: Text('Actions')),
                        ],
                        rows: users.map((user) {
                          return DataRow(
                            cells: [
                              DataCell(Text(user.fullName)),
                              DataCell(Text(user.email)),
                              DataCell(Text(_providerLabel(user.providers))),
                              DataCell(Text(_dateLabel(user.createdAt))),
                              DataCell(_StatusBadge(status: user.status)),
                              DataCell(
                                _AccountActions(
                                  user: user,
                                  onView: _showUserDetails,
                                  onStatusChange: _changeAccountStatus,
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // Adds a pending college account as another officer of an approved college.
  Future<void> _approveOfficer(AdminManagedUser officer, List<AdminManagedUser> all) async {
    final primary = await showDialog<AdminManagedUser>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Approve ${officer.email} as an officer at'),
        children: [
          for (final p in all.where((u) => u.collegeApprovalStatus == 'approved' && u.id != officer.id))
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, p), child: Text('${p.collegeName} · ${p.email}')),
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ],
      ),
    );
    if (primary == null || !mounted) return;
    try {
      await ref.read(dioClientProvider).raw.put(
          '/api/admin/colleges/${Uri.encodeComponent(primary.id)}/officers',
          data: {'officer': officer.id});
      if (mounted) {
        _showMessage('Officer approved for ${primary.collegeName}.');
        _refreshAll();
      }
    } catch (error) {
      if (mounted) _showMessage(adminApiError(error), isError: true);
    }
  }

  Widget _collegeContent() {
    return _page(
      FutureBuilder<List<AdminManagedUser>>(
        future: _collegesFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _ErrorPanel(
              message: adminApiError(snapshot.error!),
              onRetry: _refreshAll,
            );
          }
          if (!snapshot.hasData) return const _LoadingPanel();
          final query = _searchController.text.trim().toLowerCase();
          final colleges = snapshot.requireData.where((college) {
            if (query.isEmpty) return true;
            return '${college.collegeName} ${college.email} ${college.fullName}'
                .toLowerCase()
                .contains(query);
          }).toList();

          return ListView(
            padding: const EdgeInsets.all(22),
            children: [
              TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Filter by college, contact person, or email',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
              const SizedBox(height: 14),
              if(colleges.isEmpty)const Text('No matching registrations.'),
              ...colleges.map(
                (college) => Column(children:[
                  _CollegeCard(college:college,onSetApproval:_setCollegeApproval),
                  if(college.collegeApprovalStatus=='pending')TextButton(
                    onPressed:()=>_approveOfficer(college,snapshot.requireData),
                    child:const Text('Approve as additional placement officer')),
                  if(college.collegeApprovalStatus=='approved')TextButton(onPressed:()=>showDialog(context:context,builder:(ctx)=>AlertDialog(actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text("Close"))],title:Text(college.collegeName),content:SizedBox(width:520,child:SingleChildScrollView(child:PortalPanel('admin/colleges/${college.id}/students',college:college.id))))),child:const Text('View students')),
                ]),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _jobsContent() {
    return _page(
      FutureBuilder<List<JobRecord>>(
        future: _jobsFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _ErrorPanel(
              message: adminApiError(snapshot.error!),
              onRetry: _refreshAll,
            );
          }
          if (!snapshot.hasData) return const _LoadingPanel();
          final jobs = snapshot.requireData;
          if (jobs.isEmpty) {
            return const _EmptyPanel(
              message: 'The Wix candidate feed returned no jobs.',
            );
          }
          return ListView(
            padding: const EdgeInsets.all(22),
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  onPressed: () async {
                    await showJobEditorSheet(context, ref);
                    if (mounted) _refreshAll();
                  },
                  child: const Text('Create Wix job'),
                ),
              ),
              const SizedBox(height: 16),
              ...jobs.map(
                (job) => Card(
                  child: ListTile(
                    leading: IconButton(tooltip:'Delete from Wix',icon:const Icon(Icons.delete_outline),onPressed:()async{
                      final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text('Delete ${job.jobTitle} from Wix CMS?'),content:Text(job.companyName),actions:[
                        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
                        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Delete from Wix'))]));
                      if(yes!=true||!mounted)return;
                      try{await ref.read(dioClientProvider).raw.delete('/api/admin/jobs/${Uri.encodeComponent(job.wixRecordId)}');
                      if(mounted)_refreshAll();}catch(_){if(mounted)_showMessage('Could not confirm deletion. Refresh jobs.');}
                    }),
                    title: Text(job.jobTitle),
                    subtitle: Text(
                      [
                        job.companyName,
                        job.location,
                        job.jobType,
                      ].where((part) => part.isNotEmpty).join(' · '),
                    ),
                    trailing: IconButton(
                      tooltip: 'Edit Wix job',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () async {
                        await showJobEditorSheet(context, ref, existing: job);
                        if (mounted) _refreshAll();
                      },
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _settingsContent(AuthUser user) {
    return _page(
      ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const _SectionHeading(title: 'Signed-in administrator'),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.admin_panel_settings_outlined),
              ),
              title: Text(user.fullName),
              subtitle: Text(user.email),
              trailing: const _StatusBadge(status: 'server verified'),
            ),
          ),
          const SizedBox(height: 24),
          const _SectionHeading(title: 'Access and data'),
          const SizedBox(height: 10),
          const _InfoBanner(
            message:
                'Admin APIs verify Firebase ID tokens, revoked sessions, the server-managed admin role, and the allowed web origin on each request. Admin access is provisioned outside the app; there is no admin self-registration.',
          ),
          const SizedBox(height: 12),
          const _InfoBanner(
            message:
                'Candidate and college profiles are stored in Firestore by the backend. Direct client reads and writes are denied by Firestore rules.',
          ),
          const SizedBox(height: 12),
          const _InfoBanner(
            message:
                'Wix listing visibility is managed in Wix. Recruitment availability is managed under Role mappings.',
          ),
          const SizedBox(height: 24),
          const _SectionHeading(title: 'Administrator activity log'),
          const SizedBox(height: 8),
          FutureBuilder<List<AdminActivity>>(
            future: _activityFuture,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return _ErrorPanel(
                  message: adminApiError(snapshot.error!),
                  onRetry: _refreshAll,
                );
              }
              if (!snapshot.hasData) return const _LoadingPanel();
              if (snapshot.requireData.isEmpty) {
                return const _EmptyPanel(
                  message: 'No administrator actions have been recorded.',
                );
              }
              return Column(
                children: snapshot.requireData.map(_ActivityTile.new).toList(),
              );
            },
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: _signOut,
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign out'),
          ),
        ],
      ),
    );
  }

  Widget _page(Widget child) {
    return Container(
      color: const Color(0xFFF7F5F2),
      child: child,
    );
  }

  Future<void> _signOut() async {
    await ref.read(authProvider.notifier).signOut();
    if (mounted) context.go('/auth');
  }
}

class _AdminSidebar extends StatelessWidget {
  const _AdminSidebar({required this.selected, required this.onSelect});

  final _AdminSection selected;
  final ValueChanged<_AdminSection> onSelect;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: VoltareColors.border)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 16, 22),
              child: Row(
                children: [
                  const VoltareWingedLogo(width: 34, height: 30),
                  const SizedBox(width: 10),
                  Text(
                    'VOLTARE',
                    style: VoltareTheme.brandSerif(
                      fontSize: 20,
                      color: VoltareColors.maroon,
                      letterSpacing: 1.8,
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 12, 12),
              child: Text(
                'ADMINISTRATION',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w800,
                  color: VoltareColors.inkMuted,
                ),
              ),
            ),
            ..._AdminSection.values.map((section) {
              final isSelected = selected == section;
              return Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                child: ListTile(
                  selected: isSelected,
                  selectedTileColor: VoltareColors.maroonSoft,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  leading: Icon(section.icon),
                  title: Text(section.label),
                  onTap: () => onSelect(section),
                ),
              );
            }),
            const Spacer(),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Secure admin portal',
                style: TextStyle(
                  fontSize: 11,
                  color: VoltareColors.inkMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminHeader extends StatelessWidget {
  const _AdminHeader({
    required this.section,
    required this.user,
    required this.onRefresh,
    required this.onSignOut,
  });

  final _AdminSection section;
  final AuthUser user;
  final VoidCallback onRefresh;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 26),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: VoltareColors.border)),
      ),
      child: Row(
        children: [
          Text(section.label, style: VoltareTheme.brandSerif(fontSize: 23)),
          const Spacer(),
          Text(
            user.email,
            style: VoltareTheme.bodySans(
              fontSize: 12,
              color: VoltareColors.inkSecondary,
            ),
          ),
          IconButton(
            tooltip: 'Refresh data',
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: onSignOut,
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
    );
  }
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 680
            ? 2
            : constraints.maxWidth < 1020
                ? 3
                : 4;
        return GridView.count(
          crossAxisCount: columns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.8,
          children: children,
        );
      },
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, this.value, this.valueLabel});

  final String label;
  final int? value;
  final String? valueLabel;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              valueLabel ?? '${value ?? 0}',
              style: VoltareTheme.brandSerif(
                fontSize: 25,
                color: VoltareColors.maroon,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: VoltareTheme.bodySans(
                fontSize: 12,
                color: VoltareColors.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UserCard extends StatelessWidget {
  const _UserCard({
    required this.user,
    required this.onView,
    required this.onStatusChange,
  });

  final AdminManagedUser user;
  final Future<void> Function(AdminManagedUser) onView;
  final Future<void> Function(AdminManagedUser, String) onStatusChange;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    user.fullName.isEmpty ? 'No name provided' : user.fullName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                _StatusBadge(status: user.status),
              ],
            ),
            const SizedBox(height: 4),
            Text(user.email),
            const SizedBox(height: 4),
            Text(
              '${_providerLabel(user.providers)} · ${_dateLabel(user.createdAt)}',
              style: const TextStyle(color: VoltareColors.inkSecondary),
            ),
            const SizedBox(height: 8),
            _AccountActions(
              user: user,
              onView: onView,
              onStatusChange: onStatusChange,
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountActions extends StatelessWidget {
  const _AccountActions({
    required this.user,
    required this.onView,
    required this.onStatusChange,
  });

  final AdminManagedUser user;
  final Future<void> Function(AdminManagedUser) onView;
  final Future<void> Function(AdminManagedUser, String) onStatusChange;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      children: [
        TextButton(
          onPressed: () => onView(user),
          child: const Text('Details'),
        ),
        TextButton(
          onPressed: () =>
              onStatusChange(user, user.isActive ? 'inactive' : 'active'),
          child: Text(user.isActive ? 'Suspend' : 'Reactivate'),
        ),

      ],
    );
  }
}

class _CollegeCard extends StatelessWidget {
  const _CollegeCard({required this.college, required this.onSetApproval});

  final AdminManagedUser college;
  final Future<void> Function(AdminManagedUser, String) onSetApproval;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    college.collegeName.isEmpty
                        ? 'College name unavailable'
                        : college.collegeName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                _StatusBadge(status: college.collegeApprovalStatus),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              [
                college.fullName,
                college.designation,
              ].where((part) => part.isNotEmpty).join(' · '),
            ),
            Text(college.email),
            if (college.phone.isNotEmpty) Text(college.phone),
            if (college.address.isNotEmpty) Text(college.address),
            const SizedBox(height: 4),
            Text(
              'Registered ${_dateLabel(college.createdAt)}',
              style: const TextStyle(color: VoltareColors.inkSecondary),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: college.collegeApprovalStatus == 'approved'
                      ? null
                      : () => onSetApproval(college, 'approved'),
                  child: const Text('Approve'),
                ),
                TextButton(
                  onPressed: college.collegeApprovalStatus == 'rejected'
                      ? null
                      : () => onSetApproval(college, 'rejected'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFB3261E),
                  ),
                  child: const Text('Reject'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RegistrationTile extends StatelessWidget {
  const _RegistrationTile({required this.user});

  final AdminManagedUser user;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.person_outline_rounded),
        title: Text(user.fullName.isEmpty ? user.email : user.fullName),
        subtitle: Text('${user.role} · ${user.email}'),
        trailing: Text(_dateLabel(user.createdAt)),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile(this.activity);

  final AdminActivity activity;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.history_rounded),
        title: Text(_actionLabel(activity.action)),
        subtitle: Text(
          '${activity.targetRecordId} · ${activity.result} · by ${activity.adminUserId}',
        ),
        trailing: Text(_dateLabel(activity.createdAt)),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final normalized = status.toLowerCase();
    final color = normalized == 'active' ||
            normalized == 'approved' ||
            normalized == 'success' ||
            normalized == 'server verified'
        ? VoltareColors.success
        : normalized == 'rejected' || normalized == 'inactive'
            ? const Color(0xFFB3261E)
            : VoltareColors.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: VoltareColors.maroonSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, color: VoltareColors.maroon),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Color(0xFFB3261E),
            ),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadingPanel extends StatelessWidget {
  const _LoadingPanel();

  @override
  Widget build(BuildContext context) {
    return const Center(child: CircularProgressIndicator());
  }
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(message, textAlign: TextAlign.center),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: VoltareTheme.brandSerif(fontSize: 21),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(child: Text(value.isEmpty ? 'Not provided' : value)),
        ],
      ),
    );
  }
}

String _providerLabel(List<String> providers) {
  if (providers.isEmpty) return 'Unknown provider';
  return providers
      .map((provider) {
        if (provider == 'google.com') return 'Google';
        if (provider == 'password') return 'Email/password';
        return provider;
      })
      .toSet()
      .join(', ');
}

String _dateLabel(String value) {
  if (value.isEmpty) return 'Date unavailable';
  final date = DateTime.tryParse(value);
  if (date == null) return 'Date unavailable';
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

String _actionLabel(String action) {
  return action
      .split('_')
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}
