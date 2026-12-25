import 'package:url_launcher/url_launcher.dart';
import '../core/config/app_config.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../widgets/career_reads.dart';
import '../widgets/voltare_loading.dart';
import '../widgets/voltare_shell_scaffold.dart';
import '../widgets/voltare_ui.dart';
import 'vci_report_view.dart';

class CandidateShell extends ConsumerStatefulWidget {
  const CandidateShell({super.key});

  @override
  ConsumerState<CandidateShell> createState() => _CandidateShellState();
}

class _CandidateShellState extends ConsumerState<CandidateShell> {
  static const Color _burgundy = Color(0xFF7D1128);
  static const Color _ivory = Color(0xFFF7F3EF);

  int _tabIndex = 0;
  String _exploreSearch = '';
  String _typeFilter = 'All';
  String _appStatusFilter = 'All';

  Future<void> _openResumeBuilder() async {
    final opened = await launchUrl(
      Uri.parse('https://vitae.voltare.in'),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the resume builder.')),
      );
    }
  }

  Future<void> _openJob(JobRecord job) async {
    final res = await context.push<String>('/jobs/${job.wixRecordId}');
    if (res == 'go_applications' && mounted) {
      await _openApplications();
    }
  }

  Future<void> _openApplications() async {
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: _ivory,
          appBar: AppBar(
            backgroundColor: _burgundy,
            foregroundColor: _ivory,
            title: const Text('My Applications'),
          ),
          // Watched here so an application submitted moments ago appears.
          body: Consumer(
            builder: (_, ref, __) {
              final userId = ref.watch(authProvider).user?.id;
              final applications = ref.watch(voltareDataProvider).applications;
              return _buildApplicationsTab(
                applications.where((a) => a.candidateId == userId).toList(),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final data = ref.watch(voltareDataProvider);
    if (user == null) return const SizedBox.shrink();

    final openJobs = data.openJobs;
    final myApps =
        data.applications.where((a) => a.candidateId == user.id).toList();

    const navItems = <VoltareNavItem>[
      VoltareNavItem(
        label: 'Home',
        icon: Icons.home_outlined,
        selectedIcon: Icons.home_rounded,
      ),
      VoltareNavItem(
        label: 'Jobs',
        icon: Icons.work_outline_rounded,
        selectedIcon: Icons.work_rounded,
      ),
      VoltareNavItem(
        label: 'VCI',
        icon: Icons.verified_user_outlined,
        selectedIcon: Icons.verified_user_rounded,
      ),
    ];

    const pageTitles = <String>[
      'VOLTARE',
      'Explore Jobs',
      'VCI Report',
    ];

    final safeIdx = _tabIndex.clamp(0, navItems.length - 1);

    final pages = <Widget>[
      _buildHomeTab(openJobs, myApps, jobsFailed: data.jobsFailed),
      // Keeps the loading shimmer idle while another tab is showing.
      TickerMode(
        enabled: safeIdx == 1,
        child: _buildExploreJobsTab(
          openJobs,
          isLoading: data.isLoadingJobs,
          failed: data.jobsFailed,
        ),
      ),
      VciReportView(user: user),
    ];

    return VoltareShellScaffold(
      portalTitle: 'Candidate Portal',
      userName: user.fullName,
      userSubtitle: user.collegeName ?? user.email,
      navItems: navItems,
      pageTitles: pageTitles,
      currentIndex: safeIdx,
      onSelectIndex: (idx) => setState(() => _tabIndex = idx),
      useLuxuryCandidateChrome: true,
      onOpenProfile: () async {
        final res = await context.push<String>('/candidate/profile');
        if (res == 'go_applications' && mounted) {
          await _openApplications();
        } else if (res == 'go_vci' && mounted) {
          setState(() => _tabIndex = 2);
        }
      },
      onNavigateRoute: (route) {
        if (route.contains('applications')) {
          _openApplications();
        } else if (route.contains('jobs')) {
          setState(() => _tabIndex = 1);
        }
      },
      body: RefreshIndicator(
        onRefresh: () async {
          if (!AppConfig.demoMode) {
            ref.invalidate(liveVciProvider(user.id));
            ref.invalidate(careerReadsProvider);
          }
          await ref.read(voltareDataProvider.notifier).refreshAll();
          if (!context.mounted) return;
          final latest = ref.read(voltareDataProvider);
          // With nothing cached, the Jobs page shows its own error instead.
          if (latest.jobsFailed && latest.openJobs.isNotEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not refresh jobs. Please try again.'),
              ),
            );
          }
        },
        child: IndexedStack(
          index: safeIdx,
          children: pages,
        ),
      ),
    );
  }

  Widget _buildHomeTab(
    List<JobRecord> openJobs,
    List<ApplicationRecord> myApps, {
    required bool jobsFailed,
  }) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // 1. Hero Card
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: _burgundy.withValues(alpha: 0.08),
            ),
            boxShadow: [
              BoxShadow(
                color: _burgundy.withValues(alpha: 0.06),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 170,
                child: CustomPaint(
                  painter: _ArchitecturalTowerPainter(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 130, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'YOUR NEXT',
                      style: VoltareTheme.bodySans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _burgundy.withValues(alpha: 0.78),
                      ).copyWith(letterSpacing: 2.0),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Opportunity\nAwaits',
                      style: VoltareTheme.brandSerif(
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        color: _burgundy,
                        letterSpacing: 0.2,
                      ).copyWith(height: 1.05),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Explore jobs. Build your career.',
                      style: VoltareTheme.bodySans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: _burgundy.withValues(alpha: 0.74),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2. Statistics Cards (New Jobs & Applications)
        Row(
          children: [
            Expanded(
              child: _LuxuryStatCard(
                icon: Icons.work_outline_rounded,
                count: '${openJobs.length}',
                label: 'New Jobs',
                solidBadge: false,
                onTap: () => setState(() => _tabIndex = 1),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _LuxuryStatCard(
                icon: Icons.check_rounded,
                count: '${myApps.length}',
                label: 'Applications',
                solidBadge: true,
                onTap: () => _openApplications(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 3. Official Resume Builder Banner
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: _openResumeBuilder,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  _burgundy,
                  _burgundy.withValues(alpha: 0.90),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: _burgundy.withValues(alpha: 0.22),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: _ivory.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.description_outlined,
                    size: 24,
                    color: _ivory,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Create Your Professional Resume',
                        style: VoltareTheme.brandSerif(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w600,
                          color: _ivory,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Build, customize and download your resume.',
                        style: VoltareTheme.bodySans(
                          fontSize: 11.5,
                          color: _ivory.withValues(alpha: 0.86),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: _ivory,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Open Vitae',
                        style: VoltareTheme.bodySans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _burgundy,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: _burgundy,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        // 4. Latest Jobs Section
        Row(
          children: [
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: _burgundy,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Latest Jobs',
                style: VoltareTheme.bodySans(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: _burgundy.withValues(alpha: 0.92),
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
                  color: _burgundy,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        if (openJobs.isEmpty && jobsFailed)
          const JobsLoadErrorCard()
        else if (openJobs.isEmpty)
          const EmptyStateCard(
            icon: Icons.work_outline_rounded,
            title: 'No open jobs right now',
            subtitle: 'Check back soon or tap View All to refresh.',
          )
        else
          ...openJobs.take(4).map(
                (job) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _LuxuryJobCard(
                    job: job,
                    onTap: () => _openJob(job),
                  ),
                ),
              ),
        if (!AppConfig.demoMode) ...[
          const SizedBox(height: 8),
          const CareerReadsPreview(),
        ],
      ],
    );
  }

  Widget _buildExploreJobsTab(
    List<JobRecord> openJobs, {
    required bool isLoading,
    required bool failed,
  }) {
    final types = <String>{
      'All',
      'Full-time',
      'Internship',
      'Remote',
      ...openJobs.map((j) => j.jobType).where((t) => t.trim().isNotEmpty),
    }.toList();

    final filtered = openJobs.where((j) {
      if (_typeFilter != 'All' && j.jobType != _typeFilter) return false;
      if (_exploreSearch.trim().isNotEmpty) {
        final q = _exploreSearch.trim().toLowerCase();
        final hay = '${j.jobTitle} ${j.companyName} ${j.location} ${j.domain}'
            .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _burgundy.withValues(alpha: 0.12)),
            boxShadow: [
              BoxShadow(
                color: _burgundy.withValues(alpha: 0.05),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: TextField(
            onChanged: (v) => setState(() => _exploreSearch = v),
            style: VoltareTheme.bodySans(
              fontSize: 13.5,
              color: _burgundy.withValues(alpha: 0.92),
            ),
            decoration: InputDecoration(
              hintText: 'Search role, company, or city...',
              hintStyle: VoltareTheme.bodySans(
                fontSize: 13.5,
                color: _burgundy.withValues(alpha: 0.48),
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                color: _burgundy.withValues(alpha: 0.72),
                size: 20,
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 14,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: types.map((t) {
              final selected = _typeFilter == t;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => setState(() => _typeFilter = t),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: selected
                          ? _burgundy
                          : Colors.white.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: selected
                            ? _burgundy
                            : _burgundy.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (selected) ...[
                          const Icon(
                            Icons.check_rounded,
                            size: 15,
                            color: _ivory,
                          ),
                          const SizedBox(width: 5),
                        ],
                        Text(
                          t,
                          style: VoltareTheme.bodySans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: selected ? _ivory : _burgundy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 16),
        if (openJobs.isEmpty && isLoading)
          const _JobListSkeleton()
        else if (openJobs.isEmpty && failed)
          const JobsLoadErrorCard()
        else if (filtered.isEmpty)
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
                onTap: () => _openJob(job),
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
                    if (app.decision.isNotEmpty)
                      Text('Decision: ${app.decision}'),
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

  static const Color _burgundy = Color(0xFF7D1128);
  static const Color _ivory = Color(0xFFF7F3EF);

  static final _decoration = BoxDecoration(
    color: Colors.white.withValues(alpha: 0.94),
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: _burgundy.withValues(alpha: 0.09)),
    boxShadow: [
      BoxShadow(
        color: _burgundy.withValues(alpha: 0.05),
        blurRadius: 14,
        offset: const Offset(0, 4),
      ),
    ],
  );

  final JobRecord job;
  final VoidCallback onTap;
  final bool showCompensation;

  @override
  Widget build(BuildContext context) {
    final companyLocation = [job.companyName, job.location]
        .where((s) => s.trim().isNotEmpty)
        .join('  •  ');

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: _decoration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _burgundy.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.work_outline_rounded,
                    size: 21,
                    color: _burgundy,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        job.jobTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: VoltareTheme.bodySans(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: _burgundy.withValues(alpha: 0.94),
                        ),
                      ),
                      if (companyLocation.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          companyLocation,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: VoltareTheme.bodySans(
                            fontSize: 12.5,
                            color: _burgundy.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (showCompensation && job.compensation.trim().isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 110),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8, top: 2),
                      child: Text(
                        job.compensation,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: VoltareTheme.bodySans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _burgundy,
                          tabular: true,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(
              height: 1,
              color: _burgundy.withValues(alpha: 0.08),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _burgundy.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.work_outline_rounded,
                          size: 13.5,
                          color: _burgundy,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            job.jobType,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VoltareTheme.bodySans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: _burgundy,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: job.canApply ? onTap : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _burgundy,
                    foregroundColor: _ivory,
                    elevation: 0,
                    minimumSize: const Size(98, 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                    textStyle: VoltareTheme.bodySans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Text(job.canApply?'Apply Now':'Unavailable'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Placeholders with the dimensions of [_PrototypeJobCard].
class _JobListSkeleton extends StatelessWidget {
  const _JobListSkeleton();

  static const _cards = 5;

  @override
  Widget build(BuildContext context) {
    return VoltareShimmer(
      semanticLabel: 'Loading jobs',
      child: Column(
        children: [
          for (var i = 0; i < _cards; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildCard(),
            ),
        ],
      ),
    );
  }

  Widget _buildCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _PrototypeJobCard._decoration,
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SkeletonBox(width: 44, height: 44, radius: 12),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonText(
                      style: VoltareTheme.bodySans(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                      widthFactor: 0.9,
                    ),
                    const SizedBox(height: 3),
                    SkeletonText(
                      style: VoltareTheme.bodySans(fontSize: 12.5),
                      widthFactor: 0.65,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: SkeletonBox(width: 52, height: 14, radius: 6),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(
            height: 1,
            color: VoltareColors.burgundy.withValues(alpha: 0.08),
          ),
          const SizedBox(height: 12),
          const SizedBox(
            // The Apply Now button with its minimum touch target.
            height: kMinInteractiveDimension,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                SkeletonBox(width: 92, height: 25, radius: 999),
                SkeletonBox(width: 98, height: 36, radius: 999),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LuxuryStatCard extends StatelessWidget {
  const _LuxuryStatCard({
    required this.icon,
    required this.count,
    required this.label,
    required this.solidBadge,
    required this.onTap,
  });

  static const Color _burgundy = Color(0xFF7D1128);
  static const Color _ivory = Color(0xFFF7F3EF);

  final IconData icon;
  final String count;
  final String label;
  final bool solidBadge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _burgundy.withValues(alpha: 0.08)),
          boxShadow: [
            BoxShadow(
              color: _burgundy.withValues(alpha: 0.05),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: _burgundy.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: solidBadge
                  ? Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(
                        color: _burgundy,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 15, color: _ivory),
                    )
                  : Icon(icon, size: 20, color: _burgundy),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    count,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VoltareTheme.bodySans(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: _burgundy,
                      tabular: true,
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VoltareTheme.bodySans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _burgundy.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: _burgundy.withValues(alpha: 0.8),
            ),
          ],
        ),
      ),
    );
  }
}

class _LuxuryJobCard extends StatelessWidget {
  const _LuxuryJobCard({
    required this.job,
    required this.onTap,
  });

  static const Color _burgundy = Color(0xFF7D1128);
  static const Color _ivory = Color(0xFFF7F3EF);

  final JobRecord job;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final companyLocation = [job.companyName, job.location]
        .where((s) => s.trim().isNotEmpty)
        .join('  •  ');

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _burgundy.withValues(alpha: 0.08)),
          boxShadow: [
            BoxShadow(
              color: _burgundy.withValues(alpha: 0.05),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: _burgundy.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(
                Icons.work_outline_rounded,
                size: 23,
                color: _burgundy,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    job.jobTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: VoltareTheme.bodySans(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: _burgundy.withValues(alpha: 0.94),
                    ),
                  ),
                  if (companyLocation.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(
                          Icons.account_balance_outlined,
                          size: 13,
                          color: _burgundy.withValues(alpha: 0.62),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            companyLocation,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VoltareTheme.bodySans(
                              fontSize: 12,
                              color: _burgundy.withValues(alpha: 0.72),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _JobMetaPill(
                        icon: Icons.work_outline_rounded,
                        text: job.jobType,
                      ),
                      if (job.location.trim().isNotEmpty)
                        _JobMetaPill(
                          icon: Icons.location_on_outlined,
                          text: job.location,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                color: _burgundy,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: _ivory,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JobMetaPill extends StatelessWidget {
  const _JobMetaPill({required this.icon, required this.text});

  static const Color _burgundy = Color(0xFF7D1128);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: _burgundy.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: _burgundy),
          const SizedBox(width: 4),
          Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: VoltareTheme.bodySans(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: _burgundy,
            ),
          ),
        ],
      ),
    );
  }
}

class _ArchitecturalTowerPainter extends CustomPainter {
  static const Color _burgundy = Color(0xFF7D1128);

  @override
  void paint(Canvas canvas, Size size) {
    // Soft curved backdrop arc
    final arcPath = Path()
      ..moveTo(size.width * 0.25, size.height)
      ..quadraticBezierTo(
        size.width * 0.22,
        size.height * 0.18,
        size.width,
        0,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      arcPath,
      Paint()..color = _burgundy.withValues(alpha: 0.10),
    );

    // Tall right glass tower
    final tower1 = Path()
      ..moveTo(size.width * 0.56, size.height)
      ..lineTo(size.width * 0.56, size.height * 0.18)
      ..lineTo(size.width * 0.96, 0)
      ..lineTo(size.width * 0.96, size.height)
      ..close();
    canvas.drawPath(
      tower1,
      Paint()..color = _burgundy.withValues(alpha: 0.18),
    );

    // Left glass tower
    final tower2 = Path()
      ..moveTo(size.width * 0.28, size.height)
      ..lineTo(size.width * 0.28, size.height * 0.50)
      ..lineTo(size.width * 0.58, size.height * 0.36)
      ..lineTo(size.width * 0.58, size.height)
      ..close();
    canvas.drawPath(
      tower2,
      Paint()..color = _burgundy.withValues(alpha: 0.14),
    );

    // Architectural window grid lines
    final gridPaint = Paint()
      ..color = _burgundy.withValues(alpha: 0.34)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    for (var i = 0; i <= 4; i++) {
      final t = i / 4.0;
      final x = size.width * (0.56 + 0.40 * t);
      final topY = size.height * (0.18 * (1 - t));
      canvas.drawLine(Offset(x, topY), Offset(x, size.height), gridPaint);
    }
    for (var r = 1; r <= 4; r++) {
      final yLeft = size.height * (0.18 + 0.20 * r);
      final yRight = size.height * (0.20 * r);
      if (yLeft <= size.height) {
        canvas.drawLine(
          Offset(size.width * 0.56, yLeft),
          Offset(size.width * 0.96, yRight),
          gridPaint,
        );
      }
    }

    for (var i = 0; i <= 3; i++) {
      final t = i / 3.0;
      final x = size.width * (0.28 + 0.30 * t);
      final topY = size.height * (0.50 - 0.14 * t);
      canvas.drawLine(Offset(x, topY), Offset(x, size.height), gridPaint);
    }
    for (var r = 1; r <= 3; r++) {
      final yLeft = size.height * (0.50 + 0.16 * r);
      final yRight = size.height * (0.36 + 0.16 * r);
      if (yLeft <= size.height) {
        canvas.drawLine(
          Offset(size.width * 0.28, yLeft),
          Offset(size.width * 0.58, yRight),
          gridPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
