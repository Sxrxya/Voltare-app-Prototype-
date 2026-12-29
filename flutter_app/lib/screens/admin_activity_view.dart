import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../models/admin_models.dart';

/// What part of VOLTARE an entry is about, for its icon and the filter.
enum AdminActivityKind {
  jobs('Jobs', Icons.work_outline_rounded),
  applications('Applications', Icons.assignment_outlined),
  vci('VCI', Icons.verified_user_outlined),
  colleges('Colleges', Icons.account_balance_outlined),
  accounts('People', Icons.person_outline_rounded),
  administrators('Administrators', Icons.admin_panel_settings_outlined),
  other('Other', Icons.history_rounded);

  const AdminActivityKind(this.label, this.icon);

  final String label;
  final IconData icon;

  static AdminActivityKind of(String action) {
    bool has(List<String> words) => words.any(action.contains);
    if (has(['administrator', 'super_admin'])) return administrators;
    if (has(['vci'])) return vci;
    if (has(['application', 'placement'])) return applications;
    if (has(['role_', 'job_'])) return jobs;
    if (has(['college', 'roster'])) return colleges;
    if (has(['account', 'candidate', 'user', 'retention', 'erasure', 'records'])) return accounts;
    return other;
  }
}

String activityWhen(String iso, {bool full = false}) {
  final date = DateTime.tryParse(iso)?.toLocal();
  if (date == null) return '';
  return DateFormat(full ? "EEEE, d MMMM yyyy 'at' h:mm a" : 'd MMM yyyy\nh:mm a').format(date);
}

String _who(AdminActivity a) => a.actorName.isEmpty ? 'an account that no longer exists' : a.actorName;

/// One entry in words: who did what to whom. Opens everything that is known.
class AdminActivityTile extends StatelessWidget {
  const AdminActivityTile(this.activity, {super.key});

  final AdminActivity activity;

  @override
  Widget build(BuildContext context) {
    final a = activity;
    final failed = a.result.isNotEmpty && a.result != 'success';
    final status = [a.previousStatus, a.newStatus].where((s) => s.isNotEmpty).map(readableStatus).join(' → ');
    final changed = a.changes.length == 1
        ? '${a.changes.single.label}: ${a.changes.single.summary}'
        : a.changes.isEmpty
            ? ''
            : 'Changed: ${a.changes.map((c) => c.label).join(', ')}';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: () => showAdminActivity(context, a),
        leading: CircleAvatar(
          backgroundColor: failed ? VoltareColors.dangerBg : VoltareColors.maroonSoft,
          foregroundColor: failed ? VoltareColors.danger : VoltareColors.maroon,
          child: Icon(failed ? Icons.error_outline_rounded : AdminActivityKind.of(a.action).icon, size: 20),
        ),
        title: Text(
          a.targetName.isEmpty ? a.actionLabel : '${a.actionLabel}: ${a.targetName}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            'By ${_who(a)}',
            if (status.isNotEmpty) status,
            if (changed.isNotEmpty) changed,
            if (a.reason.isNotEmpty) a.reason,
            if (failed) readableStatus(a.result),
          ].join('\n'),
          maxLines: 5,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(activityWhen(a.createdAt), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12)),
          const Icon(Icons.chevron_right_rounded, color: VoltareColors.inkMuted),
        ]),
      ),
    );
  }
}

Future<void> showAdminActivity(BuildContext context, AdminActivity a) => showDialog<void>(
      context: context,
      builder: (context) {
        final failed = a.result.isNotEmpty && a.result != 'success';
        final changes = [
          if (a.previousStatus.isNotEmpty || a.newStatus.isNotEmpty)
            AdminActivityChange('Status', readableStatus(a.previousStatus), readableStatus(a.newStatus)),
          ...a.changes,
        ];
        return AlertDialog(
          icon: Icon(AdminActivityKind.of(a.action).icon, color: VoltareColors.maroon),
          title: Text(a.targetName.isEmpty ? a.actionLabel : '${a.actionLabel}: ${a.targetName}', textAlign: TextAlign.center),
          scrollable: true,
          content: SizedBox(
            width: 520,
            child: SelectionArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (changes.isNotEmpty) ...[
                    const _Heading('What changed'),
                    for (final change in changes) _ChangeRow(change),
                  ],
                  if (a.facts.isNotEmpty) ...[
                    const _Heading('Details'),
                    for (final fact in a.facts) _Line(fact.label, fact.value),
                  ],
                  if (a.reason.isNotEmpty) ...[
                    const _Heading('Reason'),
                    Text(a.reason),
                  ],
                  const _Heading('Who and when'),
                  _Line('Done by', _who(a)),
                  if (a.actorEmail.isNotEmpty && a.actorEmail != a.actorName) _Line('Email', a.actorEmail),
                  if (a.actorRole.isNotEmpty) _Line('Role', readableStatus(a.actorRole)),
                  _Line('Time', activityWhen(a.createdAt, full: true)),
                  _Line('Result', failed ? readableStatus(a.result) : 'Saved'),
                  if (changes.isEmpty && a.facts.isEmpty && a.reason.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 14),
                      child: Text(
                        'This entry was saved before the log kept more details.',
                        style: TextStyle(color: VoltareColors.inkSecondary),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
        );
      },
    );

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, color: VoltareColors.maroon)),
      );
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 130, child: Text(label, style: const TextStyle(color: VoltareColors.inkSecondary))),
          Expanded(child: Text(value)),
        ]),
      );
}

class _ChangeRow extends StatelessWidget {
  const _ChangeRow(this.change);

  final AdminActivityChange change;

  @override
  Widget build(BuildContext context) {
    Widget side(String label, String value, Color color, Color background) => Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          color: background,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 58, child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color))),
            Expanded(child: Text(value.isEmpty ? 'Empty' : value)),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(change.label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Column(children: [
            side('Before', change.from, VoltareColors.danger, VoltareColors.dangerBg),
            side('After', change.to, VoltareColors.success, VoltareColors.successBg),
          ]),
        ),
      ]),
    );
  }
}
