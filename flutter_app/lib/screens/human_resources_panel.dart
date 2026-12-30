import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../models/hr_analytics.dart';
import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import '../widgets/admin_dialogs.dart';
import '../widgets/admin_search_field.dart';
import '../widgets/hr_charts.dart';
import '../widgets/voltare_loading.dart';
import '../widgets/voltare_ui.dart' show formatShortDate;

/// Screening work in numbers, read from Teable. Nothing here changes a record;
/// [accounts] is the list of recruiter accounts, which stays as it was.
class HumanResourcesPanel extends ConsumerStatefulWidget {
  const HumanResourcesPanel({super.key, required this.accounts});
  final Widget accounts;

  @override
  ConsumerState<HumanResourcesPanel> createState() => _HumanResourcesPanelState();
}

class _HumanResourcesPanelState extends ConsumerState<HumanResourcesPanel> {
  bool _accounts = false;
  HrScreener? _open;
  HrFilter _filter = const HrFilter();

  @override
  Widget build(BuildContext context) {
    final open = _open;
    if (open != null) {
      return _ScreenerPage(open, filter: _filter, onBack: () => setState(() => _open = null));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [ButtonSegment(value: false, label: Text('Screening overview')), ButtonSegment(value: true, label: Text('Recruiter accounts'))],
          selected: {_accounts},
          onSelectionChanged: (value) => setState(() => _accounts = value.first),
        ),
      ),
      Expanded(child: _accounts
          ? widget.accounts
          : _Overview(filter: _filter, onFilter: (value) => setState(() => _filter = value), onOpen: (value) => setState(() => _open = value))),
    ]);
  }
}

class _Overview extends ConsumerStatefulWidget {
  const _Overview({required this.filter, required this.onFilter, required this.onOpen});
  final HrFilter filter;
  final ValueChanged<HrFilter> onFilter;
  final ValueChanged<HrScreener> onOpen;

  @override
  ConsumerState<_Overview> createState() => _OverviewState();
}

class _OverviewState extends ConsumerState<_Overview> {
  final _search = TextEditingController();
  late Future<HrOverview> _data = _load();
  bool _outcomes = false;

  Future<HrOverview> _load({bool refresh = false}) => ref.read(adminServiceProvider).loadHrOverview(widget.filter, refresh: refresh);

  @override
  void didUpdateWidget(_Overview old) {
    super.didUpdateWidget(old);
    if (old.filter != widget.filter) _data = _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<HrOverview>(
        future: _data,
        builder: (context, snapshot) {
          final waiting = snapshot.connectionState != ConnectionState.done;
          if (snapshot.hasError && !waiting) return _Failed(snapshot.error!, () => setState(() { _data = _load(); }));
          final data = snapshot.data;
          if (data == null) return const _Skeleton();
          final t = data.totals;
          final shown = data.screeners.where((s) => matchesSearch(_search, [s.name, s.email])).toList();
          return ListView(padding: const EdgeInsets.all(20), children: [
            _Heading('Screening overview', data.checkedAt, busy: waiting, onRefresh: () => setState(() { _data = _load(refresh: true); })),
            _Filters(widget.filter, data.options, widget.onFilter),
            const SizedBox(height: 16),
            _Cards([
              ('Screeners', '${t.screeners}', null),
              ('Assigned candidates', '${data.assigned.candidates}', 'Each person counted once'),
              ('Assigned applications', '${data.assigned.applications}', 'One person can apply for several roles'),
              ('Completed screenings', '${t.completed}', 'Has a screening decision'),
              ('Pending screenings', '${t.pending}', null),
              ('Screening selected', '${t.selected}', 'Not a final hiring decision'),
              ('Screening rejected', '${t.rejected}', null),
              ('Backup applications', '${t.backup}', null),
              ('Completion rate', t.rate, '${t.completed} of ${t.applications}'),
              ('Unassigned applications', '${data.unassigned.applications}', '${data.unassigned.pending} still pending'),
            ]),
            const SizedBox(height: 16),
            if (t.applications == 0)
              const HrCard(title: 'Nothing to show', child: Text('No applications match these filters.'))
            else ...[
              LayoutBuilder(builder: (context, box) {
                final cards = [
                  HrCard(title: 'Screening outcomes', note: 'All ${t.applications} applications by screening decision', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    HrBar({'selected': t.selected, 'rejected': t.rejected, 'backup': t.backup, 'pending': t.pending}, height: 24),
                    const SizedBox(height: 14),
                    HrLegend({'selected': t.selected, 'rejected': t.rejected, 'backup': t.backup, 'pending': t.pending}),
                  ])),
                  HrCard(title: 'Completed and pending', note: 'Assigned and unassigned together', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    HrBar({'completed': t.completed, 'pending': t.pending}, height: 24),
                    const SizedBox(height: 14),
                    HrLegend({'completed': t.completed, 'pending': t.pending}),
                  ])),
                ];
                return box.maxWidth < 860
                    ? Column(children: [cards[0], const SizedBox(height: 16), cards[1]])
                    : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: cards[0]), const SizedBox(width: 16), Expanded(child: cards[1])]);
              }),
              const SizedBox(height: 16),
              HrCard(
                title: 'Workload by screener',
                note: 'Applications assigned to each person. Tap a name for the details.',
                action: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: const [ButtonSegment(value: false, label: Text('Completed')), ButtonSegment(value: true, label: Text('Outcomes'))],
                  selected: {_outcomes},
                  onSelectionChanged: (value) => setState(() => _outcomes = value.first),
                ),
                child: _workload(data),
              ),
              const SizedBox(height: 16),
              HrCard(
                title: 'Screening activity by day',
                note: 'Teable has a date for ${data.withDate} of ${data.decisions} decisions. The others are not in this chart.',
                child: data.activity.isEmpty ? const Text('No screening dates are recorded for these filters.') : HrActivityChart(data.activity),
              ),
            ],
            const SizedBox(height: 24),
            const Text('Screeners', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            AdminSearchField(controller: _search, hint: 'Search screener name or email', onSearch: () => setState(() {}), onChanged: () => setState(() {})),
            const SizedBox(height: 12),
            if (shown.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No matching screeners.')),
            LayoutBuilder(builder: (context, box) {
              final columns = box.maxWidth < 620 ? 1 : box.maxWidth < 1000 ? 2 : 3;
              return Wrap(spacing: 12, runSpacing: 12, children: [
                for (final screener in [...shown, if (_search.text.trim().isEmpty && data.unassigned.applications > 0) HrScreener.unassigned(data.unassigned)])
                  SizedBox(width: (box.maxWidth - 12 * (columns - 1)) / columns, child: _ScreenerCard(screener, () => widget.onOpen(screener))),
              ]);
            }),
            const SizedBox(height: 12),
            AdminNote('Teable recorded who made the decision for ${data.withScreener} of ${data.decisions} decisions. "Screened by them" counts only those, so it can be lower than the real number.'),
          ]);
        },
      );

  Widget _workload(HrOverview data) {
    final people = data.screeners.where((s) => s.totals.applications > 0).toList();
    if (people.isEmpty) return const Text('No assigned applications match these filters.');
    final most = people.map((s) => s.totals.applications).reduce((a, b) => a > b ? a : b);
    // Two people can have one name; the email then tells them apart.
    bool shared(HrScreener person) => people.any((s) => s.id != person.id && s.name == person.name);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final person in people)
        LayoutBuilder(builder: (context, box) {
          final t = person.totals;
          final parts = _outcomes
              ? {'selected': t.selected, 'rejected': t.rejected, 'backup': t.backup, 'pending': t.pending}
              : {'completed': t.completed, 'pending': t.pending};
          return Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
            SizedBox(width: box.maxWidth < 520 ? 104 : 190, child: InkWell(
              onTap: () => widget.onOpen(person),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(person.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: VoltareColors.maroon, fontWeight: FontWeight.w600)),
                if (shared(person)) Text(person.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: VoltareColors.inkSecondary)),
              ])),
            )),
            const SizedBox(width: 10),
            Expanded(child: HrBar(parts, fraction: t.applications / most)),
            SizedBox(width: 48, child: Text('${t.applications}', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]));
        }),
      const SizedBox(height: 12),
      HrLegend(_outcomes ? const {'selected': null, 'rejected': null, 'backup': null, 'pending': null} : const {'completed': null, 'pending': null}),
    ]);
  }
}

class _ScreenerCard extends StatelessWidget {
  const _ScreenerCard(this.screener, this.onOpen);
  final HrScreener screener;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = screener.totals;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(screener.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700))),
              Text(t.rate, style: VoltareTheme.brandSerif(fontSize: 18, letterSpacing: .1)),
              const Icon(Icons.chevron_right_rounded, color: VoltareColors.inkSecondary),
            ]),
            if (screener.email.isNotEmpty) Text(screener.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: VoltareColors.inkSecondary)),
            const SizedBox(height: 10),
            HrBar({'completed': t.completed, 'pending': t.pending}, height: 8),
            const SizedBox(height: 12),
            Wrap(spacing: 16, runSpacing: 8, children: [
              for (final (label, value) in [
                ('Candidates', t.candidates), ('Applications', t.applications), ('Completed', t.completed), ('Pending', t.pending), ('Selected', t.selected),
                ('Rejected', t.rejected), ('Backup', t.backup), if (screener.id != 'unassigned') ('Screened by them', screener.screenedByThem),
              ])
                Text.rich(TextSpan(children: [
                  TextSpan(text: '$value ', style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: label, style: const TextStyle(color: VoltareColors.inkSecondary)),
                ]), style: const TextStyle(fontSize: 13)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// One person's applications.
class _ScreenerPage extends ConsumerStatefulWidget {
  const _ScreenerPage(this.screener, {required this.filter, required this.onBack});
  final HrScreener screener;
  final HrFilter filter;
  final VoidCallback onBack;

  @override
  ConsumerState<_ScreenerPage> createState() => _ScreenerPageState();
}

class _ScreenerPageState extends ConsumerState<_ScreenerPage> {
  static const _columns = {
    'candidate': 'Candidate', 'uniqueId': 'Candidate ID', 'number': 'Application', 'role': 'Job role', 'college': 'College',
    'applied': 'Applied', 'screened': 'Screened', 'decision': 'Decision', 'stage': 'Stage',
  };
  final _search = TextEditingController();
  final _across = ScrollController();
  late HrFilter _filter = widget.filter;
  bool _screened = false;
  String _sort = 'number';
  bool _ascending = false;
  int _offset = 0;
  late Future<HrApplicationPage> _page = _load();

  Future<HrApplicationPage> _load({bool refresh = false}) => ref.read(adminServiceProvider).loadHrApplications(widget.screener.id, _filter,
      screened: _screened, query: _search.text.trim(), sort: _sort, ascending: _ascending, offset: _offset, refresh: refresh);

  void _change(VoidCallback change, {bool keepPage = false}) => setState(() {
        change();
        if (!keepPage) _offset = 0;
        _page = _load();
      });

  @override
  void dispose() {
    _search.dispose();
    _across.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<HrApplicationPage>(
        future: _page,
        builder: (context, snapshot) {
          final waiting = snapshot.connectionState != ConnectionState.done;
          final page = snapshot.data;
          final failed = snapshot.hasError && !waiting;
          final t = page?.totals;
          return ListView(padding: const EdgeInsets.all(20), children: [
            Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: widget.onBack, icon: const Icon(Icons.arrow_back_rounded), label: const Text('Human Resources'))),
            _Heading(widget.screener.name, page?.checkedAt ?? '', subtitle: widget.screener.email, busy: waiting && page != null, onRefresh: () => setState(() { _page = _load(refresh: true); })),
            if (widget.screener.id != 'unassigned')
              Padding(padding: const EdgeInsets.only(bottom: 12), child: Align(alignment: Alignment.centerLeft, child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [ButtonSegment(value: false, label: Text('Assigned to them')), ButtonSegment(value: true, label: Text('Screened by them'))],
                selected: {_screened},
                onSelectionChanged: (value) => _change(() => _screened = value.first),
              ))),
            if (_screened) const AdminNote('Only decisions where Teable recorded this person. Recording began in December 2026.'),
            _Filters(_filter, page?.options ?? (colleges: const [], roles: const []), (value) => _change(() => _filter = value), decisions: true),
            const SizedBox(height: 12),
            AdminSearchField(controller: _search, hint: 'Search candidate, ID, role or college', onSearch: () => _change(() {})),
            const SizedBox(height: 16),
            if (failed) _Failed(snapshot.error!, () => _change(() {}, keepPage: true))
            else if (page == null) const _Skeleton(embedded: true)
            else ...[
              _Cards([
                ('Candidates', '${t!.candidates}', null), ('Applications', '${t.applications}', null), ('Completed', '${t.completed}', t.rate), ('Pending', '${t.pending}', null),
                ('Selected', '${t.selected}', 'In screening'), ('Rejected', '${t.rejected}', 'In screening'), ('Backup', '${t.backup}', null),
              ]),
              const SizedBox(height: 16),
              if (page.items.isEmpty) const HrCard(title: 'No applications', child: Text('Nothing matches these filters.'))
              else LayoutBuilder(builder: (context, box) => box.maxWidth < 1000 ? _cards(page) : _table(page)),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Flexible(child: Text(page.total == 0 ? '' : '${_offset + 1}–${_offset + page.items.length} of ${page.total}')),
                IconButton(tooltip: 'Previous page', icon: const Icon(Icons.chevron_left_rounded), onPressed: _offset == 0 || waiting ? null : () => _change(() => _offset -= 25, keepPage: true)),
                IconButton(tooltip: 'Next page', icon: const Icon(Icons.chevron_right_rounded), onPressed: page.nextOffset == null || waiting ? null : () => _change(() => _offset = page.nextOffset!, keepPage: true)),
              ]),
            ],
          ]);
        },
      );

  String _date(String value) => value == HrApplication.missing ? value : formatShortDate(value);

  Widget _table(HrApplicationPage page) {
    final keys = _columns.keys.toList();
    Widget cell(String text, double width) => ConstrainedBox(constraints: BoxConstraints(maxWidth: width), child: Tooltip(message: text, child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)));
    return Card(
      margin: EdgeInsets.zero,
      child: Scrollbar(
        controller: _across,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _across,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 12),
          child: DataTable(
            showCheckboxColumn: false,
            columnSpacing: 20,
            sortColumnIndex: keys.indexOf(_sort),
            sortAscending: _ascending,
            columns: [
              for (final key in keys) DataColumn(label: Text(_columns[key]!), onSort: (_, up) => _change(() { _sort = key; _ascending = up; })),
              for (final name in const ['Assigned to', 'Screened by', 'Round 1', 'Round 2', 'Remark']) DataColumn(label: Text(name)),
            ],
            rows: [
              for (final a in page.items)
                DataRow(onSelectChanged: (_) => _show(a), cells: [
                  DataCell(cell(a.field('candidate'), 170)), DataCell(cell(a.field('uniqueId'), 190)), DataCell(Text(a.field('number'))),
                  DataCell(cell(a.field('role'), 180)), DataCell(cell(a.field('college'), 170)), DataCell(Text(_date(a.field('applied')))),
                  DataCell(Text(_date(a.field('screened')))), DataCell(HrDecision(a.decision)), DataCell(Text(a.field('stage'))),
                  DataCell(cell(a.assigned, 140)), DataCell(cell(a.screener, 140)), DataCell(Text(a.field('round1'))), DataCell(Text(a.field('round2'))),
                  DataCell(cell(a.field('applicationRemark'), 200)),
                ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cards(HrApplicationPage page) => Column(children: [
        Row(children: [
          Expanded(child: _Pick('Sort by', _sort, _columns, (value) => _change(() => _sort = value))),
          IconButton(tooltip: _ascending ? 'Ascending' : 'Descending', icon: Icon(_ascending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded), onPressed: () => _change(() => _ascending = !_ascending)),
        ]),
        const SizedBox(height: 8),
        for (final a in page.items)
          Card(child: ListTile(
            onTap: () => _show(a),
            isThreeLine: true,
            title: Text(a.field('candidate')),
            subtitle: Text('${a.field('role')} · ${a.field('college')}\n${a.field('uniqueId')}\nApplied ${_date(a.field('applied'))}'),
            trailing: HrDecision(a.decision),
          )),
      ]);

  Future<void> _show(HrApplication a) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(a.field('candidate')),
          content: SizedBox(width: 480, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (label, value) in [
              ('Candidate ID', a.field('uniqueId')), ('Application', a.field('number')), ('Job role', a.field('role')), ('College', a.field('college')),
              ('Applied', _date(a.field('applied'))), ('Assigned to', a.assigned), ('Assigned on', HrApplication.missing), ('Screened by', a.screener),
              ('Screened on', _date(a.field('screened'))), ('Screening decision', hrLabels[a.decision] ?? a.decision), ('Reason', HrApplication.missing),
              if (a.decision == 'backup') ('Backup role', a.field('backupRole')), ('Human override', a.field('override')), ('Remark on application', a.field('applicationRemark')),
              ('Remark on candidate', a.field('remarks')), ('Current stage', a.field('stage')), ('Round 1 result', a.field('round1')), ('Round 2 result', a.field('round2')),
            ])
              Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 130, child: Text(label, style: const TextStyle(color: VoltareColors.inkSecondary))),
                Expanded(child: SelectableText(value)),
              ])),
            const Text('Teable has no column for the reason or the date of assignment. Remarks are shown as they were written.', style: TextStyle(fontSize: 12.5, color: VoltareColors.inkSecondary)),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
        ),
      );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.checkedAt, {this.subtitle = '', required this.busy, required this.onRefresh});
  final String title, checkedAt, subtitle;
  final bool busy;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final at = DateTime.tryParse(checkedAt)?.toLocal();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
          if (subtitle.isNotEmpty) Text(subtitle, style: const TextStyle(color: VoltareColors.inkSecondary)),
          if (at != null) Text('From Teable at ${TimeOfDay.fromDateTime(at).format(context)}', style: const TextStyle(fontSize: 12.5, color: VoltareColors.inkSecondary)),
        ])),
        if (busy) const Padding(padding: EdgeInsets.all(12), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)))
        else IconButton(tooltip: 'Read Teable again', icon: const Icon(Icons.refresh_rounded), onPressed: onRefresh),
      ]),
    );
  }
}

class _Cards extends StatelessWidget {
  const _Cards(this.items);
  final List<(String, String, String?)> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final columns = box.maxWidth < 560 ? 2 : box.maxWidth < 900 ? 3 : 5;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final (label, value, note) in items)
            Container(
              width: (box.maxWidth - 12 * (columns - 1)) / columns,
              constraints: const BoxConstraints(minHeight: 112),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: VoltareColors.border)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(value, style: VoltareTheme.brandSerif(fontSize: 25, letterSpacing: .2)),
                const SizedBox(height: 4),
                Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                if (note != null) Text(note, style: const TextStyle(fontSize: 11.5, color: VoltareColors.inkSecondary)),
              ]),
            ),
        ]);
      });
}

class _Pick extends StatelessWidget {
  const _Pick(this.label, this.value, this.options, this.onChanged);
  final String label, value;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        key: ValueKey('$label$value${options.length}'),
        isExpanded: true,
        initialValue: options.containsKey(value) ? value : null,
        decoration: InputDecoration(labelText: label),
        items: [for (final MapEntry(:key, :value) in options.entries) DropdownMenuItem(value: key, child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis))],
        onChanged: (next) { if (next != null && next != value) onChanged(next); },
      );
}

class _Filters extends StatelessWidget {
  const _Filters(this.filter, this.options, this.onChanged, {this.decisions = false});
  final HrFilter filter;
  final HrOptions options;
  final ValueChanged<HrFilter> onChanged;
  final bool decisions;

  @override
  Widget build(BuildContext context) {
    Map<String, String> list(List<String> values, String chosen) => {'': 'All', for (final v in values) v: v, if (chosen.isNotEmpty) chosen: chosen};
    Widget pick(String label, String value, Map<String, String> from, ValueChanged<String> set) => SizedBox(width: 176, child: _Pick(label, value, from, set));
    final dated = filter.from.isNotEmpty;
    return Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
      OutlinedButton.icon(
        icon: const Icon(Icons.date_range_outlined, size: 18),
        label: Text(dated ? '${formatShortDate(filter.from)} – ${formatShortDate(filter.to)}' : 'Any date'),
        onPressed: () async {
          final now = DateTime.now();
          final range = await showDateRangePicker(context: context, firstDate: DateTime(2024), lastDate: now,
              initialDateRange: dated ? DateTimeRange(start: DateTime.parse(filter.from), end: DateTime.parse(filter.to)) : null);
          String day(DateTime d) => d.toIso8601String().substring(0, 10);
          if (range != null) onChanged(filter.copyWith(from: day(range.start), to: day(range.end)));
        },
      ),
      if (dated) pick('Date of', filter.dateBy, const {'applied': 'Application', 'screened': 'Screening'}, (v) => onChanged(filter.copyWith(dateBy: v))),
      pick('College', filter.college, list(options.colleges, filter.college), (v) => onChanged(filter.copyWith(college: v))),
      pick('Job role', filter.role, list(options.roles, filter.role), (v) => onChanged(filter.copyWith(role: v))),
      if (decisions) ...[
        pick('Decision', filter.decision, const {'': 'All', 'selected': 'Selected', 'rejected': 'Rejected', 'backup': 'Backup', 'pending': 'Pending'}, (v) => onChanged(filter.copyWith(decision: v))),
        pick('Screening', filter.state, const {'': 'All', 'completed': 'Completed', 'pending': 'Pending'}, (v) => onChanged(filter.copyWith(state: v))),
      ],
      if (!filter.isEmpty) TextButton(onPressed: () => onChanged(const HrFilter()), child: const Text('Clear filters')),
    ]);
  }
}

class _Failed extends StatelessWidget {
  const _Failed(this.error, this.onRetry);
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(adminApiError(error), textAlign: TextAlign.center),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
      ])));
}

class _Skeleton extends StatelessWidget {
  const _Skeleton({this.embedded = false});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final body = VoltareShimmer(
      semanticLabel: 'Reading screening data from Teable',
      child: LayoutBuilder(builder: (context, box) {
        final columns = box.maxWidth < 560 ? 2 : box.maxWidth < 900 ? 3 : 5;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 12, runSpacing: 12, children: [for (var i = 0; i < 10; i++) SkeletonBox(width: (box.maxWidth - 12 * (columns - 1)) / columns, height: 112, radius: 14)]),
          const SizedBox(height: 16),
          const SkeletonBox(width: double.infinity, height: 180, radius: 14),
        ]);
      }),
    );
    return embedded ? body : ListView(padding: const EdgeInsets.all(20), children: [body]);
  }
}
