import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/config/app_config.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../widgets/voltare_shell_scaffold.dart';
import '../widgets/voltare_ui.dart';
import 'vci_report_view.dart';

class CandidateShell extends ConsumerStatefulWidget {
  const CandidateShell({super.key});

  @override
  ConsumerState<CandidateShell> createState() => _CandidateShellState();
}

class _CandidateShellState extends ConsumerState<CandidateShell> {
  int _tabIndex = 0;
  String _homeSearch = '';
  String _exploreSearch = '';
  String _typeFilter = 'All';
  String _appStatusFilter = 'All';

  Future<void> _openVoltareVitaeSheet(AuthUser user) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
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
            const SizedBox(height: 16),
            Text(
              'Voltare Vitae — Resume Vault',
              style: VoltareTheme.brandSerif(fontSize: 25),
            ),
            const SizedBox(height: 4),
            Text(
              'Attach or update your PDF resume for instant 1-tap applications across campus drives.',
              style: VoltareTheme.bodySans(
                fontSize: 13,
                color: VoltareColors.inkSecondary,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: VoltareColors.fieldFill,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: VoltareColors.border),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.picture_as_pdf_rounded,
                    color: VoltareColors.maroon,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      user.resumeName ?? 'No resume uploaded yet',
                      style: VoltareTheme.bodySans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (user.resumeId != null)
                    IconButton(
                      tooltip: 'Remove Resume',
                      onPressed: () async {
                        await ref.read(authProvider.notifier).deleteResume();
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: VoltareColors.danger,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: () async {
                final picked = await FilePicker.platform.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: const ['pdf', 'doc', 'docx'],
                  withData: true,
                );
                if (picked == null || picked.files.isEmpty) return;
                final f = picked.files.first;
                final bytes = f.bytes;
                if (bytes == null) return;
                final mime = f.extension == 'pdf'
                    ? 'application/pdf'
                    : 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
                await ref.read(authProvider.notifier).uploadResume(
                      fileName: f.name,
                      mimeType: mime,
                      bytes: bytes,
                    );
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Uploaded ${f.name} to Voltare Vitae.')),
                  );
                }
              },
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: Text(
                user.resumeName == null
                    ? 'Upload Resume (PDF / DOCX)'
                    : 'Replace Resume',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openJob(JobRecord job, bool hasVci) async {
    final res = await context.push<String>('/jobs/${job.wixRecordId}');
    if (res == 'go_applications' && mounted) {
      setState(() => _tabIndex = hasVci ? 3 : 2);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final data = ref.watch(voltareDataProvider);
    if (user == null) return const SizedBox.shrink();

    final hasVci = !AppConfig.demoMode || user.hasCompletedVci;
    final openJobs = data.openJobs;
    final myApps =
        data.applications.where((a) => a.candidateId == user.id).toList();

    final navItems = <VoltareNavItem>[
      const VoltareNavItem(
        label: 'Home',
        icon: Icons.home_outlined,
        selectedIcon: Icons.home_rounded,
      ),
      const VoltareNavItem(
        label: 'Jobs',
        icon: Icons.work_outline_rounded,
        selectedIcon: Icons.work_rounded,
      ),
      if (hasVci)
        const VoltareNavItem(
          label: 'VCI',
          icon: Icons.verified_user_outlined,
          selectedIcon: Icons.verified_user_rounded,
        ),
      const VoltareNavItem(
        label: 'Applications',
        icon: Icons.assignment_outlined,
        selectedIcon: Icons.assignment_rounded,
      ),
    ];

    final pageTitles = <String>[
      'VOLTARE',
      'Explore Jobs',
      if (hasVci) 'VCI Report',
      'My Applications',
    ];

    final safeIdx = _tabIndex.clamp(0, navItems.length - 1);

    final pages = <Widget>[
      _buildHomeTab(user, openJobs, hasVci),
      _buildExploreJobsTab(openJobs, hasVci),
      if (hasVci) VciReportView(user: user),
      _buildApplicationsTab(myApps),
    ];

    return VoltareShellScaffold(
      portalTitle: 'Candidate Portal',
      userName: user.fullName,
      userSubtitle: user.collegeName ?? user.email,
      navItems: navItems,
      pageTitles: pageTitles,
      currentIndex: safeIdx,
      onSelectIndex: (idx) => setState(() => _tabIndex = idx),
      onOpenProfile: () async {
        final res = await context.push<String>('/candidate/profile');
        if (res == 'go_applications' && mounted) {
          setState(() => _tabIndex = hasVci ? 3 : 2);
        }
      },
      onNavigateRoute: (route) {
        if (route.contains('applications')) {
          setState(() => _tabIndex = hasVci ? 3 : 2);
        } else if (route.contains('jobs')) {
          setState(() => _tabIndex = 1);
        }
      },
      body: RefreshIndicator(
        onRefresh: () async {
          if (!AppConfig.demoMode) ref.invalidate(liveVciProvider(user.id));
          await ref.read(voltareDataProvider.notifier).refreshAll();
        },
        child: IndexedStack(
          index: safeIdx,
          children: pages,
        ),
      ),
    );
  }

  Widget _buildHomeTab(AuthUser user, List<JobRecord> openJobs, bool hasVci) {
    final firstName = user.fullName.trim().split(' ').first;
    final filtered = openJobs.where((j) {
      if (_homeSearch.trim().isEmpty) return true;
      final q = _homeSearch.trim().toLowerCase();
      return '${j.jobTitle} ${j.companyName} ${j.location}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      children: [
        const DemoModeBanner(compact: true),
        const SizedBox(height: 14),
        Text(
          'Hello, $firstName!',
          style: VoltareTheme.bodySans(
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Explore the latest job opportunities',
          style: VoltareTheme.bodySans(
            fontSize: 13,
            color: VoltareColors.inkSecondary,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          onChanged: (v) => setState(() => _homeSearch = v),
          decoration: const InputDecoration(
            hintText: 'Search jobs...',
            prefixIcon: Icon(Icons.search_rounded, color: VoltareColors.inkMuted),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 16),

        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => _openVoltareVitaeSheet(user),
            child: const Text('Manage saved resume'),
          ),
        ),
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () async {
            final opened = await launchUrl(Uri.parse('https://voltare-resume-builder.vercel.app/'));
            if (!opened && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Could not open the resume builder.')),
              );
            }
          },
          child: Container(
            height: 150,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  VoltareColors.maroonHeroStart,
                  Color(0xFFEAD6DC),
                  VoltareColors.maroonHeroEnd,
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
                        'Draft your last\nresume',
                        style: VoltareTheme.bodySans(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                          height: 1.25,
                          color: const Color(0xFF2B1218),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        user.resumeName != null
                            ? '(Voltare Vitae • Attached)'
                            : '(Voltare Vitae)',
                        style: VoltareTheme.bodySans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: VoltareColors.maroon,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: VoltareColors.maroon,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: VoltareColors.maroon.withValues(alpha: 0.3),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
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
                'Latest Jobs',
                style: VoltareTheme.bodySans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _tabIndex = 1),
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

        if (filtered.isEmpty)
          const EmptyStateCard(
            icon: Icons.search_off_rounded,
            title: 'No matching jobs found',
            subtitle: 'Try another search term or view all roles.',
          )
        else
          ...filtered.take(4).map(
                (job) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _PrototypeJobCard(
                    job: job,
                    onTap: () => _openJob(job, hasVci),
                  ),
                ),
              ),
      ],
    );
  }

  Widget _buildExploreJobsTab(List<JobRecord> openJobs, bool hasVci) {
    final types = <String>{
      'All',
      ...openJobs.map((j) => j.jobType),
    }.toList();

    final filtered = openJobs.where((j) {
      if (_typeFilter != 'All' && j.jobType != _typeFilter) return false;
      if (_exploreSearch.trim().isNotEmpty) {
        final q = _exploreSearch.trim().toLowerCase();
        final hay =
            '${j.jobTitle} ${j.companyName} ${j.location} ${j.domain}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        TextField(
          onChanged: (v) => setState(() => _exploreSearch = v),
          decoration: const InputDecoration(
            hintText: 'Search role, company, or city...',
            prefixIcon: Icon(Icons.search_rounded, color: VoltareColors.inkMuted),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: types
                .map(
                  (t) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(t),
                      selected: _typeFilter == t,
                      onSelected: (_) => setState(() => _typeFilter = t),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          const EmptyStateCard(
            icon: Icons.search_off_rounded,
            title: 'No jobs match this filter',
            subtitle: 'Try selecting All or clearing your search query.',
          )
        else
          ...filtered.map(
            (job) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _PrototypeJobCard(
                job: job,
                showCompensation: true,
                onTap: () => _openJob(job, hasVci),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildApplicationsTab(List<ApplicationRecord> myApps) {
    final filters = [
      'All',
      ...ApplicationStatus.values.map((s) => s.label),
    ];
    final filtered = _appStatusFilter == 'All'
        ? myApps
        : myApps
            .where((a) => a.applicationStatus.label == _appStatusFilter)
            .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: filters
                .map(
                  (f) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(f),
                      selected: _appStatusFilter == f,
                      onSelected: (_) => setState(() => _appStatusFilter = f),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          EmptyStateCard(
            icon: Icons.assignment_outlined,
            title: 'No applications found',
            subtitle:
                'Explore open roles in the Jobs tab to submit your first application.',
            actionLabel: 'Explore Jobs',
            onAction: () => setState(() => _tabIndex = 1),
          )
        else
          ...filtered.map(
            (app) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: VoltareCard(
                onTap: app.wixJobRecordId.isEmpty
                    ? null
                    : () => context.push('/jobs/${app.wixJobRecordId}'),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      app.jobTitleSnapshot,
                      style: VoltareTheme.bodySans(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${app.companyNameSnapshot} • ${app.jobId}',
                      style: VoltareTheme.bodySans(
                        fontSize: 12.5,
                        color: VoltareColors.inkSecondary,
                      ),
                    ),
                    if (app.applicationNumber != null)
                      Text('Application #${app.applicationNumber}'),
                    if (app.stage.isNotEmpty) Text('Stage: ${app.stage}'),
                    if (app.decision.isNotEmpty) Text('Decision: ${app.decision}'),
                    const SizedBox(height: 12),
                    const Divider(),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        StatusReadout(status: app.applicationStatus.label),
                        Text(
                          formatShortDate(app.submittedAt),
                          style: VoltareTheme.bodySans(
                            fontSize: 12,
                            color: VoltareColors.inkMuted,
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
}

class _PrototypeJobCard extends StatelessWidget {
  const _PrototypeJobCard({
    required this.job,
    required this.onTap,
    this.showCompensation = false,
  });

  final JobRecord job;
  final VoidCallback onTap;
  final bool showCompensation;

  @override
  Widget build(BuildContext context) {
    return VoltareCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      job.jobTitle,
                      style: VoltareTheme.bodySans(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [job.companyName, job.location]
                          .where((s) => s.trim().isNotEmpty)
                          .join(' • '),
                      style: VoltareTheme.bodySans(
                        fontSize: 12.5,
                        color: VoltareColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (showCompensation && job.compensation.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    job.compensation,
                    style: VoltareTheme.bodySans(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: VoltareColors.maroon,
                      tabular: true,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 13),
          const Divider(),
          const SizedBox(height: 11),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: VoltareColors.cream,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.work_outline_rounded,
                        size: 14,
                        color: VoltareColors.maroon,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          job.jobType,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VoltareTheme.bodySans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: VoltareColors.inkSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: onTap,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(90, 34),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  textStyle: VoltareTheme.bodySans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('Apply Now'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
