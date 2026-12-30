import 'dart:async';
import 'dart:math' as math;

import 'admin_activity_view.dart';
import 'admin_colleges_panel.dart';
import 'admin_management_panel.dart';
import 'admin_retention_panel.dart';
import 'human_resources_panel.dart';
import 'portal_panels.dart';
import 'user_export.dart';
import 'vci_reports_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/voltare_theme.dart';
import '../models/admin_models.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import '../widgets/admin_dialogs.dart';
import '../widgets/admin_search_field.dart';
import '../widgets/voltare_logo.dart';
import '../widgets/voltare_ui.dart' show formatShortDate;
import '../widgets/job_editor_sheet.dart';
import 'recruitment_admin_panel.dart';

enum _AdminSection {
  dashboard('Dashboard', Icons.dashboard_outlined),
  candidates('Candidates', Icons.person_search_outlined),
  recruiters('Human Resources', Icons.groups_2_outlined),
  colleges('College Approvals', Icons.account_balance_outlined),
  jobs('Manage Jobs', Icons.work_outline_rounded),
  blogs('Career Reads', Icons.article_outlined),
  reviews('VCI reviews', Icons.rate_review_outlined),
  recruitment('Recruitment', Icons.assignment_outlined),
  administrators('Admin Management', Icons.manage_accounts_outlined),
  retention('Data Retention', Icons.auto_delete_outlined),
  activity('Activity Log', Icons.history_rounded),
  settings('Admin Settings', Icons.settings_outlined);

  const _AdminSection(this.label, this.icon);

  final String label;
  final IconData icon;

  /// Whether this page has anything for them. The server decides the same way.
  bool isOpenTo(AdminAccess? access) =>
      access == null ||
      access.isSuperAdmin ||
      switch (this) {
        dashboard || settings => true,
        candidates => access.can('candidates'),
        recruiters => access.can('recruiters'),
        colleges => access.can('colleges'),
        jobs => access.can('jobs'),
        blogs => access.can('career_reads'),
        reviews => access.can('vci'),
        recruitment => recruitmentSections.values.any(access.can),
        administrators || retention || activity => false,
      };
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
  AdminActivityKind? _activityKind;
  late Future<List<JobRecord>> _jobsFuture;

  /// Null until the first answer; kept when a later check fails.
  AdminQueue? _queue;
  String? _queueError;
  DateTime? _queueCheckedAt;
  Timer? _queueTimer;
  bool _queueBusy = false;
  String _collegeStatus = 'pending';

  /// Raised by a shortcut, so the page opens on what it points to.
  int _shortcut = 0;
  String _recruitmentSection = 'Applications';
  bool _vciRequests = false;

  AdminService get _service => ref.read(adminServiceProvider);

  @override
  void initState() {
    super.initState();
    _reload();
    unawaited(_checkQueue());
    // New requests show up while the page is open, without a manual reload.
    _queueTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_checkQueue(announce: true)),
    );
  }

  @override
  void dispose() {
    _queueTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _reload() {
    final service = _service;
    _overviewFuture = service.loadOverview();
    _candidatesFuture = _users('candidate');
    _recruitersFuture = _users('recruiter');
    _collegesFuture = _colleges();
    _activityFuture = _sees(_AdminSection.activity)
        ? service.loadActivity()
        : Future.value(const []);
    _jobsFuture = _sees(_AdminSection.jobs)
        ? service.loadJobs()
        : Future.value(const []);
  }

  bool _sees(_AdminSection section) =>
      section.isOpenTo(ref.read(authProvider).user?.adminAccess);

  Future<List<AdminManagedUser>> _users(String role) => adminCan(ref, '${role}s')
      ? _service.loadUsers(
          role: role,
          query: _searchController.text.trim(),
          status: _statusFilter == 'all' ? null : _statusFilter,
        )
      : Future.value(const []);

  Future<List<AdminManagedUser>> _colleges() => adminCan(ref, 'colleges')
      ? _service.loadColleges()
      : Future.value(const []);

  Future<void> _checkQueue({bool announce = false}) async {
    if (_queueBusy) return;
    _queueBusy = true;
    try {
      final next = await _service.loadQueue();
      if (!mounted) return;
      final before = _queue;
      final access = next.access;
      if (access != null && access != ref.read(authProvider).user?.adminAccess) {
        // A Super Admin changed it while this page was open.
        ref.read(authProvider.notifier).updateAdminAccess(access);
        if (!_sees(_section)) _section = _AdminSection.dashboard;
        setState(_reload);
      }
      setState(() {
        _queue = next;
        _queueError = null;
        _queueCheckedAt = DateTime.now();
      });
      if (!announce || before == null) return;
      const colleges = ['colleges', 'awaitingEmail'];
      Set<String> ids(AdminQueue queue, String group) =>
          queue.items(group).map((item) => item.id).toSet();
      if (colleges.any((group) =>
          before.count(group) != next.count(group) ||
          ids(before, group).difference(ids(next, group)).isNotEmpty ||
          ids(next, group).difference(ids(before, group)).isNotEmpty)) {
        setState(() {
          _collegesFuture = _colleges();
          _overviewFuture = _service.loadOverview();
        });
      }
      final known = ids(before, 'colleges');
      final arrived =
          next.items('colleges').where((item) => !known.contains(item.id));
      if (arrived.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 8),
            content: Text(arrived.length == 1
                ? 'New college request: ${arrived.first.title}'
                : '${arrived.length} new college requests'),
            action: SnackBarAction(
              label: 'Review',
              onPressed: () => _openColleges('pending'),
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _queueError = adminApiError(error));
    } finally {
      _queueBusy = false;
    }
  }

  void _openColleges(String status) {
    setState(() {
      _collegeStatus = status;
      _shortcut++;
    });
    _open(_AdminSection.colleges);
  }

  void _openRecruitment(String section) {
    setState(() {
      _recruitmentSection = section;
      _shortcut++;
    });
    _open(_AdminSection.recruitment);
  }

  /// How many open items each page is responsible for.
  int _badge(_AdminSection section) {
    final queue = _queue;
    if (queue == null) return 0;
    return switch (section) {
      _AdminSection.dashboard =>
        queue.count('accountTypes'),
      _AdminSection.colleges => queue.count('colleges'),
      _AdminSection.reviews => queue.count('vci'),
      _AdminSection.retention => queue.count('deletions'),
      _AdminSection.recruitment =>
        queue.count('roster') + queue.count('identity'),
      _ => 0,
    };
  }

  void _reloadUsers() {
    setState(() {
      _candidatesFuture = _users('candidate');
      _recruitersFuture = _users('recruiter');
      _collegesFuture = _colleges();
    });
  }

  /// Each page starts with an empty search box.
  void _open(_AdminSection section) {
    if (section == _section) return;
    final searched = _searchController.text.isNotEmpty;
    _searchController.clear();
    setState(() => _section = section);
    if (searched) _reloadUsers();
  }

  Widget _localSearch(String hint) => AdminSearchField(
        controller: _searchController,
        hint: hint,
        onSearch: () => setState(() {}),
        onChanged: () => setState(() {}),
      );

  void _refreshAll() {
    setState(_reload);
    unawaited(_checkQueue());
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
                // Only needed when asking a developer about this account.
                _DetailLine(label: 'Support reference', value: user.id),
              ],
            ),
          ),
        ),
        actions: [
          if (user.role == 'candidate' && _isSuperAdmin)
            TextButton(
              onPressed: () async {
                Navigator.of(context).pop();
                if (await showAccountTypeDialog(this.context,
                        uid: user.id, to: 'college') &&
                    mounted) {
                  _showMessage('Changed to a college account. It is waiting for review.');
                  _refreshAfterMutation();
                }
              },
              child: const Text('This is a college'),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  bool get _isSuperAdmin =>
      ref.read(authProvider).user?.adminAccess?.isSuperAdmin ?? true;

  void _refreshAfterMutation() => _refreshAll();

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
              sections: _AdminSection.values.where(_sees).toList(),
              badge: _badge,
              onSelect: _open,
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
              children: _AdminSection.values.where(_sees).map((section) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(_badge(section) == 0
                        ? section.label
                        : '${section.label} (${_badge(section)})'),
                    selected: _section == section,
                    onSelected: (_) => _open(section),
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
        return _page(HumanResourcesPanel(accounts: _userContent(_recruitersFuture, roleLabel: 'recruiter')));
      case _AdminSection.colleges:
        return _page(AdminCollegesPanel(
          key: ValueKey(_shortcut),
          colleges: _collegesFuture,
          search: _searchController,
          initialStatus: _collegeStatus,
          onChanged: _refreshAll,
        ));
      case _AdminSection.jobs:
        return _jobsContent();
      case _AdminSection.blogs:
        return ListView(padding:const EdgeInsets.all(20),children:const [PortalPanel('blogs',manage:true)]);
      case _AdminSection.reviews:
        return ListView(padding: const EdgeInsets.all(20), children: [
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              const ButtonSegment(value: false, label: Text('Teable reports')),
              ButtonSegment(value: true, label: Text(_badge(_AdminSection.reviews) == 0 ? 'Requests' : 'Requests (${_badge(_AdminSection.reviews)})')),
            ],
            selected: {_vciRequests},
            onSelectionChanged: (value) => setState(() => _vciRequests = value.first),
          ),
          const SizedBox(height: 16),
          if (_vciRequests) const PortalPanel('admin/reviews') else const VciReportsPanel(),
        ]);
      case _AdminSection.recruitment:
        return RecruitmentAdminPanel(
          key: ValueKey(_shortcut),
          initialSection: _recruitmentSection,
        );
      case _AdminSection.administrators:
        return _page(AdminManagementPanel(search: _searchController));
      case _AdminSection.retention:
        return _page(AdminRetentionPanel(onChanged: _refreshAll));
      case _AdminSection.activity:
        return _activityContent();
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
          final registrations = overview.recentRegistrations
              .where((user) => matchesSearch(_searchController,
                  [user.fullName, user.email, user.role, user.collegeName]))
              .toList();
          final activity = overview.recentActivity.where(_activityMatches);
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              _needsAction(),
              const SizedBox(height: 24),
              _MetricGrid(
                children: [
                  if (_sees(_AdminSection.candidates))
                    _MetricCard(
                    label: 'Candidates',
                    value: overview.candidates,
                    onTap: () => _open(_AdminSection.candidates),
                  ),
                  if (_sees(_AdminSection.recruiters))
                    _MetricCard(
                    label: 'Recruiters',
                    value: overview.recruiters,
                    onTap: () => _open(_AdminSection.recruiters),
                  ),
                  if (_sees(_AdminSection.colleges)) ...[
                  _MetricCard(
                    label: 'Approved colleges',
                    value: overview.approvedColleges,
                    onTap: () => _openColleges('approved'),
                  ),
                  _MetricCard(
                    label: 'Colleges to review',
                    value: overview.pendingColleges,
                    onTap: () => _openColleges('pending'),
                  ),
                  _MetricCard(
                    label: 'Awaiting email verification',
                    value: overview.awaitingColleges,
                    onTap: () => _openColleges('awaiting_email_verification'),
                  ),
                  ],
                  if (_sees(_AdminSection.jobs))
                    _MetricCard(
                    label: 'Active jobs',
                    valueLabel: overview.activeJobs?.toString() ?? '—',
                    onTap: () => _open(_AdminSection.jobs),
                  ),
                ],
              ),
              if (overview.availability.isNotEmpty) ...[
                const SizedBox(height: 16),
                _InfoBanner(message: overview.availability),
              ],
              const SizedBox(height: 24),
              _localSearch('Search recent registrations and activity'),
              const SizedBox(height: 16),
              const _SectionHeading(title: 'Recent registrations'),
              const SizedBox(height: 8),
              if (registrations.isEmpty)
                const _EmptyPanel(message: 'No registrations are available.')
              else
                ...registrations.map(
                  (entry) => _RegistrationTile(user: entry),
                ),
              if (_sees(_AdminSection.activity)) ...[
                const SizedBox(height: 24),
                const _SectionHeading(title: 'Recent administrator activity'),
                const SizedBox(height: 8),
                if (activity.isEmpty)
                  const _EmptyPanel(message: 'No admin activity has been logged.')
                else
                  ...activity.map(AdminActivityTile.new),
              ],
            ],
          );
        },
      ),
    );
  }

  bool _activityMatches(AdminActivity item) => matchesSearch(_searchController, [
        item.actionLabel,
        item.actorName,
        item.targetName,
        item.reason,
        for (final fact in item.facts) fact.value,
        for (final change in item.changes) ...[change.label, change.from, change.to],
        readableStatus(item.newStatus),
        _dateLabel(item.createdAt),
      ]);

  /// What is waiting for a decision, with a direct way to each item.
  Widget _needsAction() {
    final queue = _queue;
    final checked = _queueCheckedAt;
    final service = _service;
    Future<void> follow(Future<bool> Function() open) async {
      try {
        if (await open() && mounted) _refreshAll();
      } catch (error) {
        if (mounted) _showMessage(adminApiError(error), isError: true);
      }
    }

    final groups = [
      (
        'colleges',
        'College requests to review',
        Icons.account_balance_outlined,
        (AdminQueueItem _) => _openColleges('pending'),
      ),
      (
        'accountTypes',
        'Accounts registered under the wrong type',
        Icons.swap_horiz_rounded,
        (AdminQueueItem item) => follow(() => showAccountTypeDialog(
              context,
              uid: item.id,
              to: 'college',
              institutionName: item.title.contains('@') ? '' : item.title,
              requested: true,
            )),
      ),
      (
        'roster',
        'Student rosters to approve',
        Icons.groups_outlined,
        (AdminQueueItem _) => _openRecruitment('Roster approvals'),
      ),
      (
        'vci',
        'VCI requests',
        Icons.rate_review_outlined,
        (AdminQueueItem _) {
          _vciRequests = true;
          _open(_AdminSection.reviews);
        },
      ),
      (
        'identity',
        'Candidate IDs to check',
        Icons.badge_outlined,
        (AdminQueueItem _) => _openRecruitment('Identity reviews'),
      ),
      (
        'deletions',
        'Deleted accounts to finish',
        Icons.person_off_outlined,
        (AdminQueueItem item) =>
            follow(() => showDeletionDialog(context, service, item.id)),
      ),
      (
        'awaitingEmail',
        'Colleges that have not verified their email',
        Icons.mark_email_unread_outlined,
        (AdminQueueItem _) => _openColleges('awaiting_email_verification'),
      ),
    ].where((group) => (queue?.count(group.$1) ?? 0) > 0).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: _SectionHeading(title: 'Needs Your Action')),
            if (checked != null)
              Text(
                'Checked ${TimeOfDay.fromDateTime(checked).format(context)}',
                style: VoltareTheme.bodySans(
                  fontSize: 12,
                  color: VoltareColors.inkSecondary,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_queueError != null)
          AdminNote('Could not check for new requests. $_queueError',
              warning: true),
        if (queue == null && _queueError == null)
          const LinearProgressIndicator()
        else if (queue != null && groups.isEmpty)
          const AdminNote('Nothing is waiting for you.'),
        for (final (key, title, icon, open) in groups)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Column(
              children: [
                ListTile(
                  leading: Icon(icon, color: VoltareColors.maroon),
                  title: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  trailing: _CountBadge(queue!.count(key)),
                ),
                for (final item in queue.items(key).take(3))
                  ListTile(
                    dense: true,
                    title: Text(item.title),
                    subtitle: Text([
                      item.subtitle,
                      if (item.at.isNotEmpty) formatShortDate(item.at),
                    ].where((part) => part.isNotEmpty).join(' · ')),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => open(item),
                  ),
                if (queue.count(key) > 3)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text('and ${queue.count(key) - 3} more'),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _userContent(
    Future<List<AdminManagedUser>> future, {
    required String roleLabel,
  }) {
    final change = adminCan(ref, '${roleLabel}s', 'edit') ? _changeAccountStatus : null;
    return _page(
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
            child: Row(
              children: [
                Expanded(
                  child: AdminSearchField(
                    controller: _searchController,
                    hint: 'Search name, email, college, phone or ID',
                    onSearch: _reloadUsers,
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 130,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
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
          if (adminCan(ref, '${roleLabel}s', 'edit')) Align(alignment: Alignment.centerRight, child: UserExport(
            role: roleLabel,
            query: _searchController.text,
            status: _statusFilter == 'all' ? null : _statusFilter,
          )),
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
                    // Narrower than the table's columns: use cards, so no
                    // column or action is cut off.
                    if (constraints.maxWidth < 1060) {
                      return ListView(
                        padding: const EdgeInsets.all(16),
                        children: users
                            .map((user) => _UserCard(
                                  user: user,
                                  onView: _showUserDetails,
                                  onStatusChange: change,
                                ))
                            .toList(),
                      );
                    }
                    Widget cell(String text, double width) => ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: width),
                          child: Tooltip(
                            message: text,
                            child: Text(text,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        );
                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columnSpacing: 18,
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
                                DataCell(cell(user.fullName, 170)),
                                DataCell(cell(user.email, 235)),
                                DataCell(cell(_providerLabel(user.providers), 130)),
                                DataCell(Text(_dateLabel(user.createdAt))),
                                DataCell(_StatusBadge(status: user.status)),
                                DataCell(
                                  _AccountActions(
                                    user: user,
                                    onView: _showUserDetails,
                                    onStatusChange: change,
                                  ),
                                ),
                              ],
                            );
                          }).toList(),
                        ),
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
          final shown = jobs
              .where((job) => matchesSearch(_searchController, [
                    job.jobTitle,
                    job.companyName,
                    job.location,
                    job.jobType,
                    job.jobId,
                  ]))
              .toList();
          if (jobs.isEmpty) {
            return const _EmptyPanel(
              message: 'The Wix candidate feed returned no jobs.',
            );
          }
          return ListView(
            padding: const EdgeInsets.all(22),
            children: [
              if (adminCan(ref, 'jobs', 'edit')) Align(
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
              _localSearch('Search job title, company, location or job ID'),
              const SizedBox(height: 16),
              if (shown.isEmpty) const Text('No matching jobs.'),
              ...shown.map(
                (job) => Card(
                  child: ListTile(
                    leading: !_isSuperAdmin ? null : IconButton(tooltip:'Delete from Wix',icon:const Icon(Icons.delete_outline),onPressed:()async{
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
                    trailing: !adminCan(ref, 'jobs', 'edit') ? null : IconButton(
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
              trailing: _StatusBadge(
                status: user.adminAccess?.label ?? 'server verified',
              ),
            ),
          ),
          const SizedBox(height: 24),
          const _SectionHeading(title: 'Access and data'),
          const SizedBox(height: 10),
          const _InfoBanner(
            message:
                'Admin APIs verify Firebase ID tokens, revoked sessions, the access level and modules, and the allowed web origin on each request. Super Admins add and change administrators under Admin Management; there is no admin self-registration.',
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
          OutlinedButton.icon(
            onPressed: _signOut,
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign out'),
          ),
        ],
      ),
    );
  }

  Widget _activityContent() => _page(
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
            final shown = snapshot.requireData
                .where(_activityMatches)
                .where((item) => _activityKind == null || AdminActivityKind.of(item.action) == _activityKind)
                .toList();
            return ListView(
              padding: const EdgeInsets.all(22),
              children: [
                _localSearch('Search person, job, college, action or date'),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final kind in [null, ...AdminActivityKind.values])
                    ChoiceChip(
                      label: Text(kind?.label ?? 'All'),
                      selected: _activityKind == kind,
                      onSelected: (_) => setState(() => _activityKind = kind),
                    ),
                ]),
                const SizedBox(height: 12),
                if (shown.isEmpty)
                  _EmptyPanel(
                    message: snapshot.requireData.isEmpty
                        ? 'Nothing has been recorded yet.'
                        : 'No matching activity.',
                  ),
                ...shown.map(AdminActivityTile.new),
              ],
            );
          },
        ),
      );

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
  const _AdminSidebar({
    required this.selected,
    required this.sections,
    required this.badge,
    required this.onSelect,
  });

  final _AdminSection selected;
  final List<_AdminSection> sections;
  final int Function(_AdminSection) badge;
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
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: SingleChildScrollView(
                  child: Column(
                    children: sections.map((section) {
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
                          trailing: badge(section) == 0
                              ? null
                              : _CountBadge(badge(section)),
                          onTap: () => onSelect(section),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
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
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              user.email,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: VoltareTheme.bodySans(
                fontSize: 12,
                color: VoltareColors.inkSecondary,
            ),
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
          // Two label lines must fit on phone-width windows.
          childAspectRatio: math.min(
            1.8,
            (constraints.maxWidth - 12 * (columns - 1)) / columns / 120,
          ),
          children: children,
        );
      },
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge(this.count);

  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$count waiting',
        excludeSemantics: true,
        child: Container(
          constraints: const BoxConstraints(minWidth: 24),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: VoltareColors.maroon,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            count > 99 ? '99+' : '$count',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    this.value,
    this.valueLabel,
    this.onTap,
  });

  final VoidCallback? onTap;

  final String label;
  final int? value;
  final String? valueLabel;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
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
      )),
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
  final Future<void> Function(AdminManagedUser, String)? onStatusChange;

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
  final Future<void> Function(AdminManagedUser, String)? onStatusChange;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          onPressed: () => onView(user),
          child: const Text('Details'),
        ),
        if (onStatusChange case final change?) TextButton(
          onPressed: () =>
              change(user, user.isActive ? 'inactive' : 'active'),
          child: Text(user.isActive ? 'Suspend' : 'Reactivate'),
        ),

      ],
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

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final normalized = status.toLowerCase();
    final color = normalized == 'active' ||
            normalized == 'approved' ||
            normalized == 'success' ||
            normalized == 'server verified' ||
            AdminAccess.labels.containsValue(status)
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
