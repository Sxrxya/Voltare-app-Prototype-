import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import 'admin_dashboard_screen.dart';
import '../widgets/job_editor_sheet.dart';
import '../widgets/voltare_shell_scaffold.dart';
import '../widgets/voltare_ui.dart';

class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({super.key});

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> {
  int _tabIndex = 0;
  String _jobQuery = '';
  bool _reconciling = false;

  Future<void> _openCreateDriveModal(List<CollegeOrgRecord> colleges) async {
    final titleCtrl = TextEditingController();
    final partnerCtrl = TextEditingController();
    final dateCtrl = TextEditingController(text: '2026-11-22');
    final descCtrl = TextEditingController();
    String selectedCollegeId =
        colleges.isNotEmpty ? colleges.first.collegeId : 'col_stxaviers';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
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
              Text(
                'New Campus Drive',
                style: VoltareTheme.brandSerif(fontSize: 24),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Drive Title *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: partnerCtrl,
                decoration:
                    const InputDecoration(labelText: 'Company Partner *'),
              ),
              const SizedBox(height: 10),
              if (colleges.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: selectedCollegeId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Institution'),
                  items: colleges
                      .map(
                        (c) => DropdownMenuItem(
                          value: c.collegeId,
                          child: Text(
                            c.institutionName,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => selectedCollegeId = v ?? selectedCollegeId,
                ),
              const SizedBox(height: 10),
              TextField(
                controller: dateCtrl,
                decoration: const InputDecoration(
                  labelText: 'Drive Date (YYYY-MM-DD)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              const SizedBox(height: 14),
              ElevatedButton(
                onPressed: () async {
                  if (titleCtrl.text.trim().isEmpty ||
                      partnerCtrl.text.trim().isEmpty) {
                    return;
                  }
                  final now = DateTime.now();
                  await ref.read(voltareDataProvider.notifier).createDrive(
                        CampusDrive(
                          driveId: 'drv_${now.millisecondsSinceEpoch}',
                          driveTitle: titleCtrl.text.trim(),
                          collegeId: selectedCollegeId,
                          companyPartner: partnerCtrl.text.trim(),
                          eligibleDepartments: const [
                            'CSE',
                            'ECE',
                            'IT',
                            'MBA'
                          ],
                          driveDate: dateCtrl.text.trim(),
                          registrationDeadline: dateCtrl.text.trim(),
                          driveStatus: 'Active',
                          associatedJobIds: const [],
                          registeredCount: 0,
                          description: descCtrl.text.trim().isEmpty
                              ? 'Admin-scheduled recruitment drive.'
                              : descCtrl.text.trim(),
                        ),
                      );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Create Drive'),
              ),
            ],
          ),
        ),
      ),
    );
    titleCtrl.dispose();
    partnerCtrl.dispose();
    dateCtrl.dispose();
    descCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.demoMode) {
      return const AdminDashboardScreen();
    }

    final user = ref.watch(authProvider).user;
    final data = ref.watch(voltareDataProvider);
    final adapters = ref.read(voltareRepositoryProvider).getAllAdapterHealth();
    if (user == null) return const SizedBox.shrink();

    return VoltareShellScaffold(
      portalTitle: 'Super Admin Command Center',
      userName: user.fullName,
      userSubtitle: user.email,
      currentIndex: _tabIndex,
      onSelectIndex: (idx) => setState(() => _tabIndex = idx),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              backgroundColor: VoltareColors.maroon,
              foregroundColor: Colors.white,
              onPressed: () => showJobEditorSheet(context, ref),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Create Job'),
            )
          : null,
      navItems: const [
        VoltareNavItem(
          label: 'Jobs',
          icon: Icons.work_outline_rounded,
          selectedIcon: Icons.work_rounded,
        ),
        VoltareNavItem(
          label: 'Applications',
          icon: Icons.assignment_outlined,
          selectedIcon: Icons.assignment_rounded,
        ),
        VoltareNavItem(
          label: 'Colleges',
          icon: Icons.account_balance_outlined,
          selectedIcon: Icons.account_balance_rounded,
        ),
        VoltareNavItem(
          label: 'Sync & Backup',
          icon: Icons.sync_outlined,
          selectedIcon: Icons.sync_rounded,
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () => ref.read(voltareDataProvider.notifier).refreshAll(),
        child: IndexedStack(
          index: _tabIndex,
          children: [
            _buildJobsTab(data),
            _buildApplicationsTab(data.applications),
            _buildCollegesTab(data.colleges, data.students, data.drives),
            _buildSyncTab(adapters, data.syncLogs),
          ],
        ),
      ),
    );
  }

  Widget _buildJobsTab(VoltareDataState data) {
    final jobs = data.jobs.where((j) {
      if (_jobQuery.trim().isEmpty) return true;
      final q = _jobQuery.trim().toLowerCase();
      return j.jobTitle.toLowerCase().contains(q) ||
          j.companyName.toLowerCase().contains(q);
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 84),
      children: [
        const DemoModeBanner(compact: true),
        const SizedBox(height: 12),
        GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            mainAxisExtent: 104,
          ),
          children: [
            MetricTile(label: 'Open Roles', value: '${data.openJobs.length}'),
            MetricTile(
              label: 'Applications',
              value: '${data.applications.length}',
              valueColor: VoltareColors.maroon,
            ),
            MetricTile(
              label: 'Partner Colleges',
              value: '${data.colleges.length}',
            ),
            MetricTile(
              label: 'Students Rostered',
              value: '${data.students.length}',
              valueColor: VoltareColors.success,
            ),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          onChanged: (v) => setState(() => _jobQuery = v),
          decoration: const InputDecoration(
            hintText: 'Filter jobs by title or company...',
            prefixIcon: Icon(Icons.search_rounded),
          ),
        ),
        const SizedBox(height: 12),
        ...jobs.map(
          (job) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: VoltareCard(
              onTap: () => context.push('/jobs/${job.wixRecordId}'),
              padding: const EdgeInsets.all(15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          job.jobTitle,
                          style: VoltareTheme.bodySans(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      StatusReadout(status: job.isOpen ? 'Open' : 'Closed'),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${job.companyName} · ${job.domain} · ${job.jobId}',
                    style: VoltareTheme.bodySans(
                      fontSize: 12,
                      color: VoltareColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () =>
                            showJobEditorSheet(context, ref, existing: job),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit'),
                      ),
                      TextButton(
                        onPressed: () => ref
                            .read(voltareDataProvider.notifier)
                            .toggleJobStatus(job.wixRecordId, !job.isOpen),
                        child: Text(job.isOpen ? 'Close Role' : 'Publish'),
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

  Widget _buildApplicationsTab(List<ApplicationRecord> apps) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        if (apps.isEmpty)
          const EmptyStateCard(
            icon: Icons.assignment_outlined,
            title: 'No applications recorded yet',
            subtitle: 'Candidate submissions will appear here.',
          )
        else
          ...apps.map(
            (app) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: VoltareCard(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            app.candidateName,
                            style: VoltareTheme.bodySans(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        StatusReadout(status: app.applicationStatus.label),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${app.jobTitleSnapshot} · ${app.companyNameSnapshot} · ${app.resumeName}',
                      style: VoltareTheme.bodySans(
                        fontSize: 12,
                        color: VoltareColors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<ApplicationStatus>(
                      initialValue: app.applicationStatus,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Application Stage',
                      ),
                      items: ApplicationStatus.values
                          .map(
                            (st) => DropdownMenuItem(
                              value: st,
                              child: Text(
                                st.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (next) {
                        if (next != null) {
                          ref
                              .read(voltareDataProvider.notifier)
                              .updateApplicationStatus(app.applicationId, next);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCollegesTab(
    List<CollegeOrgRecord> colleges,
    List<StudentRecord> students,
    List<CampusDrive> drives,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        Text(
          'College Verification Queue',
          style: VoltareTheme.brandSerif(fontSize: 22),
        ),
        const SizedBox(height: 10),
        ...colleges.map(
          (col) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: VoltareCard(
              padding: const EdgeInsets.all(15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          col.institutionName,
                          style: VoltareTheme.bodySans(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      StatusReadout(status: col.verificationStatus),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${col.representativeName} (${col.representativeDesignation}) · ${col.officialEmail}',
                    style: VoltareTheme.bodySans(
                      fontSize: 12,
                      color: VoltareColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (col.verificationStatus != 'verified')
                        ElevatedButton(
                          onPressed: () => ref
                              .read(voltareDataProvider.notifier)
                              .updateCollegeVerification(
                                col.collegeId,
                                'verified',
                              ),
                          child: const Text('Approve'),
                        ),
                      if (col.verificationStatus != 'rejected')
                        OutlinedButton(
                          onPressed: () => ref
                              .read(voltareDataProvider.notifier)
                              .updateCollegeVerification(
                                col.collegeId,
                                'rejected',
                              ),
                          child: const Text('Reject'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                'Campus Drives (${drives.length})',
                style: VoltareTheme.brandSerif(fontSize: 22),
              ),
            ),
            ElevatedButton.icon(
              onPressed: () => _openCreateDriveModal(colleges),
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('New Drive'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...drives.map(
          (d) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: VoltareCard(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.driveTitle,
                          style: VoltareTheme.bodySans(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${d.companyPartner} · ${formatShortDate(d.driveDate)}',
                          style: VoltareTheme.bodySans(
                            fontSize: 12,
                            color: VoltareColors.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  StatusReadout(status: d.driveStatus),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Student Roster Summary (${students.length})',
          style: VoltareTheme.brandSerif(fontSize: 22),
        ),
        const SizedBox(height: 8),
        ...students.take(5).map(
              (s) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: VoltareCard(
                  padding: const EdgeInsets.all(13),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${s.fullName} · ${s.department} (${s.graduationYear})',
                          style: VoltareTheme.bodySans(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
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

  Widget _buildSyncTab(
    List<AdapterHealth> adapters,
    List<SyncLogEvent> syncLogs,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        const DemoModeBanner(),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _reconciling
                    ? null
                    : () async {
                        setState(() => _reconciling = true);
                        await ref
                            .read(voltareDataProvider.notifier)
                            .triggerReconciliation();
                        if (mounted) {
                          setState(() => _reconciling = false);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Reconciliation completed and logged.',
                              ),
                            ),
                          );
                        }
                      },
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: Text(
                  _reconciling ? 'Syncing...' : 'Trigger Backup Reconciliation',
                ),
              ),
            ),
          ],
        ),
        if (AppConfig.demoMode) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              await ref.read(voltareDataProvider.notifier).resetDemoData();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Demo database reset to initial seed state.'),
                  ),
                );
              }
            },
            icon: const Icon(Icons.restart_alt_rounded, size: 18),
            label: const Text('Reset Demo Database'),
          ),
        ],
        const SizedBox(height: 18),
        Text(
          'Service Adapters',
          style: VoltareTheme.brandSerif(fontSize: 22),
        ),
        const SizedBox(height: 8),
        ...adapters.map(
          (a) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: VoltareCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          a.name,
                          style: VoltareTheme.bodySans(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      StatusReadout(status: a.modeLabel),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    a.detail,
                    style: VoltareTheme.bodySans(
                      fontSize: 12,
                      color: VoltareColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Teable Backup Sync Ledger',
          style: VoltareTheme.brandSerif(fontSize: 22),
        ),
        const SizedBox(height: 8),
        ...syncLogs.take(12).map(
              (log) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: VoltareCard(
                  padding: const EdgeInsets.all(13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${log.collectionName} · ${log.operation}',
                              style: VoltareTheme.bodySans(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          StatusReadout(status: log.status),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        log.detail,
                        style: VoltareTheme.bodySans(
                          fontSize: 12,
                          color: VoltareColors.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
