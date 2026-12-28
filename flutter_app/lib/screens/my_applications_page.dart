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

  /// The first check is still running.
  bool _checking = true;
  bool _failed = false;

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
    unawaited(_load(force: force));
  }

  Future<bool> _load({bool force = true}) async {
    final refreshed = await ref
        .read(voltareDataProvider.notifier)
        .refreshApplications(force: force);
    if (mounted) {
      setState(() {
        _checking = false;
        _failed = !refreshed;
      });
    }
    return refreshed;
  }

  Future<void> _pull() async {
    final refreshed = await _load();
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
    int count(ApplicationStatus status) =>
        myApps.where((a) => a.applicationStatus == status).length;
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
            children: [
              _chip('All', myApps.length),
              for (final status in ApplicationStatus.values)
                if (status != ApplicationStatus.interviewScheduled || count(status) > 0)
                  _chip(status.label, count(status)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (myApps.isEmpty && _checking)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 80),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (myApps.isEmpty && _failed)
          EmptyStateCard(
            icon: Icons.cloud_off_rounded,
            title: 'Your applications could not be loaded',
            subtitle: 'Check your connection. The server can take a few seconds to wake up.',
            actionLabel: 'Try again',
            onAction: () {
              setState(() => _checking = true);
              _load();
            },
          )
        else if (filtered.isEmpty)
          EmptyStateCard(
            icon: Icons.assignment_outlined,
            title: 'No applications found',
            subtitle: myApps.isEmpty
                ? 'Explore open roles in the Jobs tab to submit your first application.'
                : 'None of your applications are "$_filter" right now.',
            actionLabel: myApps.isEmpty ? 'Explore Jobs' : 'Show all',
            onAction: () {
              if (myApps.isNotEmpty) {
                setState(() => _filter = 'All');
                return;
              }
              // Opened from a link or notification there may be nothing below.
              final navigator = Navigator.of(context);
              navigator.canPop() ? navigator.pop(true) : context.go('/candidate');
            },
          )
        else
          for (final app in filtered)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _ApplicationCard(app),
            ),
      ],
    );
  }

  Widget _chip(String label, int count) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label),
            if (count > 0) ...[
              const SizedBox(width: 6),
              Text('$count', style: const TextStyle(fontWeight: FontWeight.w800)),
            ],
          ]),
          selected: _filter == label,
          onSelected: (_) => setState(() => _filter = label),
        ),
      );
}

class _ApplicationCard extends StatelessWidget {
  const _ApplicationCard(this.app);

  final ApplicationRecord app;

  /// What the status means for the candidate.
  String get _meaning => switch (app.applicationStatus) {
        ApplicationStatus.submitted => 'We received your application. Recruitment has not reviewed it yet.',
        ApplicationStatus.underReview => 'Recruitment is reviewing your application.',
        ApplicationStatus.shortlisted => 'You moved forward. Recruitment will contact you about the next round.',
        ApplicationStatus.interviewScheduled => 'Your interview is scheduled. Recruitment will contact you with the details.',
        ApplicationStatus.selected => 'Congratulations, you were selected. Recruitment will contact you.',
        ApplicationStatus.rejected => app.canReapply
            ? 'This application was not selected. You can apply for this role again.'
            : 'This application was not selected. You can still apply for other roles.',
      };

  @override
  Widget build(BuildContext context) {
    final muted = VoltareTheme.bodySans(fontSize: 12.5, color: VoltareColors.inkSecondary);
    return VoltareCard(
      onTap: app.wixJobRecordId.isEmpty ? null : () => context.push('/jobs/${app.wixJobRecordId}'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                app.jobTitleSnapshot,
                style: VoltareTheme.bodySans(fontSize: 15.5, fontWeight: FontWeight.w800),
              ),
            ),
            if (app.wixJobRecordId.isNotEmpty)
              const Icon(Icons.chevron_right_rounded, color: VoltareColors.inkMuted),
          ]),
          const SizedBox(height: 3),
          Text(
            [
              app.jobId,
              if (app.applicationNumber != null) 'Application #${app.applicationNumber}',
            ].where((s) => s.isNotEmpty).join('  •  '),
            style: muted,
          ),
          const SizedBox(height: 2),
          Text('Applied ${formatShortDate(app.submittedAt)}', style: muted),
          const SizedBox(height: 14),
          _Rounds(app),
          const SizedBox(height: 14),
          StatusReadout(status: app.applicationStatus.label),
          const SizedBox(height: 4),
          Text(_meaning, style: VoltareTheme.bodySans(fontSize: 13, height: 1.4)),
          if (app.resultLines.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final line in app.resultLines) Text(line, style: muted),
          ],
        ],
      ),
    );
  }
}

/// Applied, Screening, Round 1, Round 2: how far this application has come.
class _Rounds extends StatelessWidget {
  const _Rounds(this.app);

  final ApplicationRecord app;

  static const _names = ['Applied', 'Screening', 'Round 1', 'Round 2'];

  @override
  Widget build(BuildContext context) {
    final results = [for (final key in ['screening', 'round1', 'round2']) app.results[key] ?? ''];
    final rejectedAt = results.indexWhere((r) => r == 'Rejected') + 1;
    final passed = results.lastIndexWhere((r) => r == 'Selected') + 1;
    final reached = [passed, _names.indexOf(app.stage), rejectedAt].reduce((a, b) => a > b ? a : b);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < _names.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Builder(builder: (context) {
              final rejected = i > 0 && i == rejectedAt;
              final done = !rejected && (i <= passed || i < reached);
              final current = !rejected && !done && i == reached;
              final color = rejected
                  ? VoltareColors.danger
                  : done
                      ? VoltareColors.success
                      : current
                          ? VoltareColors.warning
                          : VoltareColors.vciBarTrack;
              return Semantics(
                label: '${_names[i]}, ${rejected ? 'not selected' : done ? 'done' : current ? 'now' : 'later'}',
                excludeSemantics: true,
                child: Column(children: [
                  Container(
                    height: 5,
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    _names[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VoltareTheme.bodySans(
                      fontSize: 11.5,
                      fontWeight: current || rejected ? FontWeight.w800 : FontWeight.w500,
                      color: rejected || current || done ? color : VoltareColors.inkMuted,
                    ),
                  ),
                ]),
              );
            }),
          ),
        ],
      ],
    );
  }
}
