import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import '../services/voltare_repository.dart';
import '../widgets/voltare_ui.dart';

/// Applications assigned to the signed-in recruiter in Teable, newest first.
class RecruiterApplications extends ConsumerStatefulWidget {
  const RecruiterApplications({super.key});

  @override
  ConsumerState<RecruiterApplications> createState() => RecruiterApplicationsState();
}

class RecruiterApplicationsState extends ConsumerState<RecruiterApplications> {
  VoltareRepository get _repo => ref.read(voltareRepositoryProvider);
  List<ApplicationRecord> _items = [];
  List<String> _stages = [];
  int _offset = 0;
  int? _next;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _fetch(0);
  }

  Future<void> reload() => _fetch(_offset);

  Future<void> _fetch(int offset) async {
    if (mounted) setState(() => _busy = true);
    try {
      final page = await _repo.loadAssignedApplications(offset: offset);
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _stages = page.stages;
        _next = page.nextOffset;
        _offset = offset;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = adminApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _move(ApplicationRecord app, String stage) async {
    setState(() => _busy = true);
    String message;
    try {
      await _repo.updateAssignedStage(app, stage);
      message = 'Stage saved: $stage';
    } catch (error) {
      message = adminApiError(error);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    // Reloading also puts the dropdown back when the change was refused.
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        Row(children: [
          Expanded(child: Text('Assigned to you', style: VoltareTheme.brandSerif(fontSize: 22))),
          IconButton(tooltip: 'Refresh', onPressed: _busy ? null : reload, icon: const Icon(Icons.refresh)),
        ]),
        SizedBox(height: 4, child: _busy ? const LinearProgressIndicator() : null),
        const SizedBox(height: 8),
        if (_error != null)
          Text(_error!, style: const TextStyle(color: VoltareColors.danger))
        else if (_items.isEmpty && !_busy)
          const EmptyStateCard(
            icon: Icons.people_outline_rounded,
            title: 'No applications assigned to you',
            subtitle: 'Applications appear here once Teable assigns them to your sign-in email.',
          ),
        for (final app in _items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: VoltareCard(
              padding: const EdgeInsets.all(15),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(app.candidateName, style: VoltareTheme.bodySans(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  [
                    [app.jobTitleSnapshot, app.companyNameSnapshot].where((text) => text.isNotEmpty).join(' · '),
                    'Submitted ${formatShortDate(app.submittedAt)}',
                    ...app.resultLines,
                  ].join('\n'),
                  style: VoltareTheme.bodySans(fontSize: 12.5, color: VoltareColors.inkSecondary),
                ),
                const SizedBox(height: 8),
                StatusReadout(status: app.applicationStatus.label),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  // A new key after each load, so the field shows what Teable holds.
                  key: ObjectKey(app),
                  initialValue: _stages.contains(app.stage) ? app.stage : null,
                  isExpanded: true,
                  hint: const Text('Not set'),
                  decoration: const InputDecoration(labelText: 'Update Hiring Stage'),
                  items: [for (final stage in _stages) DropdownMenuItem(value: stage, child: Text(stage))],
                  onChanged: _busy
                      ? null
                      : (stage) {
                          if (stage != null && stage != app.stage) _move(app, stage);
                        },
                ),
              ]),
            ),
          ),
        if (_offset > 0 || _next != null)
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            TextButton(
              onPressed: _busy || _offset == 0 ? null : () => _fetch(_offset < 25 ? 0 : _offset - 25),
              child: const Text('Previous'),
            ),
            TextButton(onPressed: _busy || _next == null ? null : () => _fetch(_next!), child: const Text('Next')),
          ]),
      ],
    );
  }
}
