import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../widgets/voltare_ui.dart';

/// The candidate's applications, kept in step with Teable while open.
/// Pops with true when the candidate chooses to explore jobs.
class MyApplicationsPage extends ConsumerStatefulWidget {
  const MyApplicationsPage({super.key});

  @override
  ConsumerState<MyApplicationsPage> createState() => _MyApplicationsPageState();
}

class _MyApplicationsPageState extends ConsumerState<MyApplicationsPage> {
  String _filter = 'All';
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    Future.microtask(_check);
    if (!AppConfig.demoMode) {
      _poll = Timer.periodic(
          const Duration(minutes: 1), (_) => _check(force: true));
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _check({bool force = false}) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!mounted ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return;
    }
    unawaited(
      ref.read(voltareDataProvider.notifier).refreshApplications(force: force),
    );
  }

  Future<void> _pull() async {
    final refreshed = await ref
        .read(voltareDataProvider.notifier)
        .refreshApplications(force: true);
    if (!refreshed && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not refresh applications. Please try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(authProvider).user?.id;
    final applications = ref.watch(voltareDataProvider).applications;
    return Scaffold(
      backgroundColor: const Color(0xFFF7F3EF),
      appBar: AppBar(
        backgroundColor: const Color(0xFF7D1128),
        foregroundColor: const Color(0xFFF7F3EF),
        title: const Text('My Applications'),
      ),
      body: RefreshIndicator(
        onRefresh: _pull,
        child: _list(
          applications.where((a) => a.candidateId == userId).toList(),
        ),
      ),
    );
  }

  Widget _list(List<ApplicationRecord> myApps) {
    final filters = [
      'All',
      ...ApplicationStatus.values.map((s) => s.label),
    ];
    final filtered = _filter == 'All'
        ? myApps
        : myApps.where((a) => a.applicationStatus.label == _filter).toList();

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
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
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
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
            onAction: () {
              // Opened from a link or notification there may be nothing below.
              final navigator = Navigator.of(context);
              navigator.canPop() ? navigator.pop(true) : context.go('/candidate');
            },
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
                    for (final line in app.resultLines) Text(line),
                    const SizedBox(height: 12),
                    const Divider(),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: StatusReadout(
                              status: app.applicationStatus.label),
                        ),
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
