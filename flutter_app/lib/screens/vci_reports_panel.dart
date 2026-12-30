import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import '../services/vci_pdf.dart' show vciBehaviour, vciNumber, vciProfile;
import '../widgets/admin_dialogs.dart';
import '../widgets/admin_search_field.dart';
import '../widgets/voltare_ui.dart' show formatShortDate;

const _statuses = {'pending': 'Pending Release', 'released': 'Released', 'identity': 'Identity Conflict', 'incomplete': 'Incomplete Report', 'withdrawn': 'Withdrawn'};
const _reasons = {
  'NO_CANDIDATE': 'No matching candidate', 'NO_EMAIL': 'Candidate has no email', 'EMAIL_INVALID': 'Candidate email not valid', 'EMAIL_CONFLICT': 'Different email on the report',
  'ID_SHARED': 'Unique ID used twice', 'ID_INCOMPLETE': 'Unique ID incomplete', 'NO_ID': 'No Unique ID',
};

/// Every VCI report in Teable and why its candidate does or does not see it.
/// Scores and releases are changed in Teable, so there is nothing to type here.
class VciReportsPanel extends ConsumerStatefulWidget {
  const VciReportsPanel({super.key});

  @override
  ConsumerState<VciReportsPanel> createState() => _VciReportsPanelState();
}

class _VciReportsPanelState extends ConsumerState<VciReportsPanel> {
  final _search = TextEditingController();
  String _status = 'pending';
  String _reason = '';
  bool _suggested = false;
  int _offset = 0;
  bool _checking = false;
  late Future<Map<String, dynamic>> _page = _load();

  AdminService get _service => ref.read(adminServiceProvider);
  Future<Map<String, dynamic>> _load({bool refresh = false}) => _service.loadVciReports(
      status: _status, reason: _reason, suggested: _suggested, query: _search.text.trim(), offset: _offset, refresh: refresh);
  void _change(VoidCallback change, {bool keepPage = false}) => setState(() {
        change();
        if (!keepPage) _offset = 0;
        _page = _load();
      });

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _say(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _check() async {
    setState(() => _checking = true);
    try {
      final done = await _service.checkVciReports();
      if (!mounted) return;
      _say('Teable checked: ${done['released']} released, ${done['withdrawn']} withdrawn, ${done['waiting']} waiting for the candidate to sign up, ${done['emails']} emails filled.');
      setState(() { _page = _load(refresh: true); });
    } catch (error) {
      if (mounted) _say(adminApiError(error));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
        future: _page,
        builder: (context, snapshot) {
          final waiting = snapshot.connectionState != ConnectionState.done;
          final data = snapshot.data;
          final counts = data?['counts'] as Map? ?? const {};
          final reasons = data?['reasons'] as Map? ?? const {};
          final items = (data?['items'] as List? ?? const []).cast<Map<String, dynamic>>();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('VCI reports in Teable', style: Theme.of(context).textTheme.titleLarge),
              if (adminCan(ref, 'vci', 'edit'))
                TextButton.icon(onPressed: _checking ? null : _check, icon: _checking
                    ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync_rounded), label: const Text('Check Teable now')),
              IconButton(tooltip: 'Refresh list', icon: const Icon(Icons.refresh_rounded), onPressed: () => setState(() { _page = _load(refresh: true); })),
            ]),
            const AdminNote('To release a report, tick "VCI Release to Production" in Teable. The candidate sees it within about five minutes, or as soon as they open the VCI tab. Clear the box to withdraw it. Scores are never typed here.'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final MapEntry(:key, :value) in _statuses.entries)
                ChoiceChip(label: Text(counts[key] == null ? value : '$value (${counts[key]})'), selected: _status == key,
                    onSelected: (_) => _change(() { _status = key; _reason = ''; _suggested = false; })),
            ]),
            if (_status == 'identity' && reasons.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final MapEntry(:key, :value) in _reasons.entries)
                  if (reasons[key] != null || _reason == key)
                    FilterChip(label: Text('$value (${reasons[key] ?? 0})'), selected: _reason == key, onSelected: (on) => _change(() => _reason = on ? key : '')),
                FilterChip(label: Text('Has a suggested match (${data?['suggested'] ?? 0})'), selected: _suggested, onSelected: (on) => _change(() => _suggested = on)),
              ]),
            ],
            const SizedBox(height: 12),
            AdminSearchField(controller: _search, hint: 'Search candidate, Unique ID or email', onSearch: () => _change(() {})),
            const SizedBox(height: 12),
            if (snapshot.hasError && !waiting)
              Row(children: [Expanded(child: Text(adminApiError(snapshot.error!))), OutlinedButton(onPressed: () => _change(() {}, keepPage: true), child: const Text('Try again'))])
            else if (data == null) const LinearProgressIndicator()
            else ...[
              if (waiting) const LinearProgressIndicator(),
              if (items.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No reports here.')),
              for (final item in items) _card(item),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Flexible(child: Text(items.isEmpty ? '' : '${_offset + 1}–${_offset + items.length} of ${data['total']}')),
                IconButton(tooltip: 'Previous page', icon: const Icon(Icons.chevron_left_rounded), onPressed: _offset == 0 || waiting ? null : () => _change(() => _offset -= 25, keepPage: true)),
                IconButton(tooltip: 'Next page', icon: const Icon(Icons.chevron_right_rounded), onPressed: data['nextOffset'] == null || waiting ? null : () => _change(() => _offset = data['nextOffset'] as int, keepPage: true)),
              ]),
            ],
          ]);
        },
      );

  String _or(Object? value, String other) => '${value ?? ''}'.trim().isEmpty ? other : '$value';
  String _date(Object? value) => value == null ? 'Not recorded' : formatShortDate('$value');
  String _state(Map<String, dynamic> r) => switch (r['status']) {
        'released' => 'Released ${_date(r['releasedAt'])}',
        'withdrawn' => 'Withdrawn ${_date(r['withdrawnAt'])}',
        'pending' when r['ticked'] == true => 'Ticked. Waiting for the candidate to sign up and verify this email',
        'pending' => 'Ready. Not ticked in Teable',
        _ when r['ticked'] == true => 'Ticked, but kept back until this is corrected',
        _ => 'Kept back until this is corrected in Teable',
      };

  Widget _facts(Map<String, dynamic> r) => Wrap(spacing: 18, runSpacing: 6, children: [
        for (final (label, value) in [
          ('Unique ID', _or(r['uniqueId'], 'None')), ('Mail ID', _or(r['email'], 'Empty')), ('Report created', _date(r['createdAt'])),
          ('Overall score', '${vciNumber(r['overall'])} / 100'), ('Final score', '${vciNumber(r['final'])} / 100'), ('Report status', _or(r['reportStatus'], 'Not recorded')),
        ])
          Text.rich(TextSpan(children: [
            TextSpan(text: '$label: ', style: const TextStyle(color: VoltareColors.inkSecondary)),
            TextSpan(text: value, style: const TextStyle(fontWeight: FontWeight.w600)),
          ]), style: const TextStyle(fontSize: 13)),
      ]);

  Widget _card(Map<String, dynamic> r) {
    final problems = (r['problems'] as List? ?? const []).cast<String>();
    final suggestions = (r['suggestions'] as List? ?? const []).cast<Map<String, dynamic>>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(_or(r['name'], 'No matching candidate'), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700))),
            TextButton(onPressed: () => _preview(r['id'] as String), child: const Text('Preview Report')),
          ]),
          _facts(r),
          const SizedBox(height: 8),
          Text(_state(r), style: const TextStyle(fontWeight: FontWeight.w600, color: VoltareColors.maroon)),
          for (final problem in problems)
            Padding(padding: const EdgeInsets.only(top: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.warning_amber_rounded, size: 18, color: VoltareColors.warning),
              const SizedBox(width: 6),
              Expanded(child: Text(problem)),
            ])),
          if (r['reason'] == 'EMAIL_CONFLICT') Padding(padding: const EdgeInsets.only(top: 6), child: Text('Master Candidate email: ${r['candidateEmail']}')),
          if (suggestions.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              title: Text('Suggested matches (${r['suggestionCount']})', style: const TextStyle(fontSize: 14)),
              subtitle: const Text('Check by hand. Nothing is linked. If one is right, correct the Unique ID in Teable.', style: TextStyle(fontSize: 12.5)),
              children: [
                for (final s in suggestions)
                  ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(_or(s['name'], 'No name')),
                      subtitle: SelectableText('${s['uniqueId']}\n${_or(s['email'], 'No email')}${_or(s['college'], '').isEmpty ? '' : ' · ${s['college']}'}'), trailing: Text('Different ${s['differs']}')),
              ],
            ),
        ]),
      ),
    );
  }

  Future<void> _preview(String id) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('VCI report'),
          content: SizedBox(width: 480, child: FutureBuilder<Map<String, dynamic>>(
            future: _service.loadVciReport(id),
            builder: (context, snapshot) {
              if (snapshot.hasError) return Text(adminApiError(snapshot.error!));
              final r = snapshot.data;
              if (r == null) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
              final report = r['report'] as Map, scores = report['scores'] as Map;
              Widget line(String label, String value, {bool strong = false}) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
                    Expanded(child: Text(label, style: TextStyle(fontWeight: strong ? FontWeight.w700 : null))),
                    Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]));
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_or(r['name'], 'No matching candidate'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                _facts(r),
                const Divider(height: 24),
                for (final MapEntry(:key, :value) in {...vciBehaviour, ...vciProfile}.entries) line(value, '${vciNumber(scores[key])} / 10'),
                line('Assessment test', '${vciNumber(report['assessment'])} / 40'),
                const Divider(height: 24),
                line('Aggregate Score', '${vciNumber(report['aggregate'])} / 100', strong: true),
                line('Weighted Composite Score', '${vciNumber(report['composite'])} / 100', strong: true),
                line('Final Score', '${vciNumber(report['final'])} / 100', strong: true),
                if (_or(r['warnings'], '').isNotEmpty) AdminNote('Data warning in Teable: ${r['warnings']}', warning: true),
              ]);
            },
          )),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
        ),
      );
}
