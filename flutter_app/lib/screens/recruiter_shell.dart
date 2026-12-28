import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../widgets/job_editor_sheet.dart';
import '../widgets/voltare_shell_scaffold.dart';
import '../widgets/account_actions.dart';
import '../widgets/voltare_ui.dart';
import 'recruiter_applications.dart';

class RecruiterShell extends ConsumerStatefulWidget {
  const RecruiterShell({super.key});

  @override
  ConsumerState<RecruiterShell> createState() => _RecruiterShellState();
}

class _RecruiterShellState extends ConsumerState<RecruiterShell> {
  int _tabIndex = 0;
  String _appStageFilter = 'All';
  final _assigned = GlobalKey<RecruiterApplicationsState>();

  Future<void> _openCreateDriveModal(List<CollegeOrgRecord> colleges) async {
    final titleCtrl = TextEditingController();
    final partnerCtrl = TextEditingController();
    final dateCtrl = TextEditingController(text: '2026-11-18');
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
                'Schedule Campus Drive',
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
                decoration: const InputDecoration(labelText: 'Hiring Partner *'),
              ),
              const SizedBox(height: 10),
              if (colleges.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: selectedCollegeId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Partner College'),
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
                  onChanged: (v) =>
                      selectedCollegeId = v ?? selectedCollegeId,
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
                decoration: const InputDecoration(labelText: 'Description'),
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
                          eligibleDepartments: const ['CSE', 'ECE', 'IT'],
                          driveDate: dateCtrl.text.trim(),
                          registrationDeadline: dateCtrl.text.trim(),
                          driveStatus: 'Upcoming',
                          associatedJobIds: const [],
                          registeredCount: 0,
                          description: descCtrl.text.trim().isEmpty
                              ? 'Campus recruitment drive.'
                              : descCtrl.text.trim(),
                        ),
                      );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Publish Drive'),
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
    final user = ref.watch(authProvider).user;
    final data = ref.watch(voltareDataProvider);
    if (user == null) return const SizedBox.shrink();

    return VoltareShellScaffold(
      portalTitle: 'Recruiter Studio',
      userName: user.fullName,
      userSubtitle: user.companyName ?? user.email,
      currentIndex: _tabIndex,
      onSelectIndex: (idx) => setState(() => _tabIndex = idx),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              backgroundColor: VoltareColors.maroon,
              foregroundColor: Colors.white,
              onPressed: () => showJobEditorSheet(context, ref),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New Role'),
            )
          : null,
      navItems: const [
        VoltareNavItem(
          label: 'Jobs',
          icon: Icons.work_outline_rounded,
          selectedIcon: Icons.work_rounded,
        ),
        VoltareNavItem(
          label: 'Candidates',
          icon: Icons.people_outline_rounded,
          selectedIcon: Icons.people_rounded,
        ),
        VoltareNavItem(
          label: 'Drives',
          icon: Icons.event_note_outlined,
          selectedIcon: Icons.event_note_rounded,
        ),
        VoltareNavItem(
          label: 'Profile',
          icon: Icons.person_outline_rounded,
          selectedIcon: Icons.person_rounded,
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () => Future.wait([
          ref.read(voltareDataProvider.notifier).refreshAll(),
          if (_assigned.currentState case final assigned?) assigned.reload(),
        ]),
        child: IndexedStack(
          index: _tabIndex,
          children: [
            _buildJobsTab(data.jobs),
            if (AppConfig.demoMode)
              _buildCandidatesTab(data.applications)
            else
              RecruiterApplications(key: _assigned),
            _buildDrivesTab(data.drives, data.colleges),
            _buildProfileTab(user),
          ],
        ),
      ),
    );
  }

  Widget _buildJobsTab(List<JobRecord> jobs) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 84),
      children: [
        const DemoModeBanner(compact: true),
        const SizedBox(height: 12),
        if (jobs.isEmpty)
          EmptyStateCard(
            icon: Icons.work_outline_rounded,
            title: 'No roles posted yet',
            subtitle: 'Tap New Role to publish a requisition.',
            actionLabel: 'Post New Role',
            onAction: () => showJobEditorSheet(context, ref),
          )
        else
          ...jobs.map(
            (job) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: VoltareCard(
                onTap: () => context.push('/jobs/${job.wixRecordId}'),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            job.jobTitle,
                            style: VoltareTheme.bodySans(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        StatusReadout(status: job.isOpen ? 'Open' : 'Closed'),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${job.companyName} · ${job.location} · ${job.jobId}',
                      style: VoltareTheme.bodySans(
                        fontSize: 12.5,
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

  Widget _buildCandidatesTab(List<ApplicationRecord> applications) {
    final stages = [
      'All',
      ...ApplicationStatus.values.map((e) => e.label),
    ];
    final filtered = _appStageFilter == 'All'
        ? applications
        : applications
            .where((a) => a.applicationStatus.label == _appStageFilter)
            .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: stages
                .map(
                  (s) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(s),
                      selected: _appStageFilter == s,
                      onSelected: (_) => setState(() => _appStageFilter = s),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          const EmptyStateCard(
            icon: Icons.people_outline_rounded,
            title: 'No candidate applications in this stage',
            subtitle: 'New submissions appear automatically.',
          )
        else
          ...filtered.map(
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
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        StatusReadout(status: app.applicationStatus.label),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${app.jobTitleSnapshot} · ${app.companyNameSnapshot}',
                      style: VoltareTheme.bodySans(
                        fontSize: 12.5,
                        color: VoltareColors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<ApplicationStatus>(
                      initialValue: app.applicationStatus,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Update Hiring Stage',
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

  Widget _buildDrivesTab(
    List<CampusDrive> drives,
    List<CollegeOrgRecord> colleges,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Partner Campus Drives',
                style: VoltareTheme.brandSerif(fontSize: 22),
              ),
            ),
            ElevatedButton.icon(
              onPressed: () => _openCreateDriveModal(colleges),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Schedule'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ...drives.map(
          (d) => Padding(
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
                          d.driveTitle,
                          style: VoltareTheme.bodySans(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      StatusReadout(status: d.driveStatus),
                    ],
                  ),
                  const SizedBox(height: 4),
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
          ),
        ),
      ],
    );
  }

  Widget _buildProfileTab(AuthUser user) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        VoltareCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user.fullName,
                style: VoltareTheme.brandSerif(fontSize: 24),
              ),
              const SizedBox(height: 4),
              Text(
                '${user.role.displayName} · ${user.companyName ?? 'VOLTARE Talent Partners'}',
                style: VoltareTheme.bodySans(
                  fontSize: 13,
                  color: VoltareColors.inkSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                user.email,
                style: VoltareTheme.bodySans(fontSize: 13),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => ref.read(authProvider.notifier).signOut(),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Sign Out'),
              ),
              TextButton(
                onPressed: () => showDeleteAccountDialog(context),
                child: const Text('Delete account'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
