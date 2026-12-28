import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../models/admin_models.dart';
import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import '../widgets/admin_dialogs.dart';
import '../widgets/admin_search_field.dart';
import '../widgets/voltare_ui.dart' show formatShortDate;

String _decisionText(AdminDeletion row) {
  if (row.withdrawnAt.isNotEmpty) {
    return 'Agreed, then withdrawn on ${formatShortDate(row.withdrawnAt)}';
  }
  return switch (row.decision) {
    'granted' => 'Agreed, until ${formatShortDate(row.expiresAt)}',
    'declined' => 'Did not agree',
    _ => 'Was not asked',
  };
}

String _statusText(AdminDeletion row) => switch (row.status) {
      'processing' => 'Interrupted',
      'on_hold' => 'Postponed until ${formatShortDate(row.dueAt)}',
      'retained' => 'Kept until ${formatShortDate(row.dueAt)}',
      'done' => 'Finished',
      _ => row.eraseDue || row.appAccountRows.isNotEmpty
          ? 'Erase now'
          : 'Confirm the last steps',
    };

/// What deleted accounts left behind: who agreed to what, until when, and what
/// still has to be erased.
class AdminRetentionPanel extends ConsumerStatefulWidget {
  const AdminRetentionPanel({required this.onChanged, super.key});

  final VoidCallback onChanged;

  @override
  ConsumerState<AdminRetentionPanel> createState() =>
      _AdminRetentionPanelState();
}

class _AdminRetentionPanelState extends ConsumerState<AdminRetentionPanel> {
  final _email = TextEditingController();
  late Future<AdminDeletions> _register;

  AdminService get _service => ref.read(adminServiceProvider);

  @override
  void initState() {
    super.initState();
    _register = _service.loadDeletions();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _load() => setState(() {
        _register = _service.loadDeletions(email: _email.text);
      });

  Future<void> _open(AdminDeletion row) async {
    if (await showDeletionDialog(context, _service, row.id) && mounted) {
      _load();
      widget.onChanged();
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(22),
        children: [
          AdminSearchField(
            controller: _email,
            hint: "Former user's email address",
            onSearch: _load,
          ),
          const SizedBox(height: 12),
          FutureBuilder<AdminDeletions>(
            future: _register,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return AdminNote(adminApiError(snapshot.error!), warning: true);
              }
              final data = snapshot.requireData;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!data.deletionEnabled)
                    const AdminNote(
                      'Account deletion is switched off on the server.',
                      warning: true,
                    ),
                  AdminNote(
                    data.retentionApproved
                        ? 'People can agree to keep their recruitment records for ${data.months} months. Policy version: ${data.policyVersion}.'
                        : 'Retention is not approved, so nobody is asked to agree to it. The proposed period is ${data.months} months.',
                    warning: !data.retentionApproved,
                  ),
                  const SizedBox(height: 8),
                  if (data.items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _email.text.trim().isEmpty
                            ? 'No deleted account has records left.'
                            : 'No open records for this email address.',
                      ),
                    ),
                  for (final row in data.items)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Text(row.title),
                        subtitle: Text(
                          'Retention: ${_decisionText(row)}\n'
                          'Account deleted ${formatShortDate(row.completedAt.isEmpty ? row.requestedAt : row.completedAt)}',
                        ),
                        trailing: Text(
                          _statusText(row),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: row.status == 'follow_up'
                                ? VoltareColors.danger
                                : VoltareColors.inkSecondary,
                          ),
                        ),
                        onTap: () => _open(row),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      );
}

/// Everything about one deleted account. Returns true when something changed.
Future<bool> showDeletionDialog(
  BuildContext context,
  AdminService service,
  String id,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _DeletionDialog(service, id),
    ) ??
    false;

class _DeletionDialog extends StatefulWidget {
  const _DeletionDialog(this.service, this.id);

  final AdminService service;
  final String id;

  @override
  State<_DeletionDialog> createState() => _DeletionDialogState();
}

class _DeletionDialogState extends State<_DeletionDialog> {
  final _reason = TextEditingController();
  late Future<AdminDeletion> _row = widget.service.loadDeletion(widget.id);
  bool _confirmed = false;
  bool _trash = false;
  bool _other = false;
  bool _busy = false;
  bool _changed = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _run(String step, [Map<String, Object?> data = const {}]) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? failure;
    try {
      await widget.service.deletionStep(widget.id, step, data);
    } catch (error) {
      failure = adminApiError(error);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _changed = true;
      _error = failure;
      _confirmed = _trash = _other = false;
      _reason.clear();
      _row = widget.service.loadDeletion(widget.id);
    });
  }

  Widget _tick(String text, bool value, ValueChanged<bool> onChanged) =>
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: value,
        onChanged:
            _busy ? null : (next) => setState(() => onChanged(next ?? false)),
        title: Text(text),
      );

  List<Widget> _details(AdminDeletion row) {
    final erase = row.eraseDue || row.appAccountRows.isNotEmpty;
    final confirm = !erase && (row.trash.isNotEmpty || row.manual.isNotEmpty);
    final rows = [
      for (final MapEntry(:key, :value) in row.records.entries) '$key: $value',
    ];
    return [
      if (row.personName.isNotEmpty || row.personEmail.isNotEmpty)
        AdminDetail('Person', '${row.personName}\n${row.personEmail}'),
      AdminDetail('Account type', row.role),
      AdminDetail('Status', _statusText(row)),
      AdminDetail('Retention', _decisionText(row)),
      if (row.decidedAt.isNotEmpty && row.decision != 'not_offered')
        AdminDetail(
          'Asked',
          '${formatShortDate(row.decidedAt)}, policy ${row.policyVersion}, box ${row.preselected ? 'ticked' : 'empty'} in advance',
        ),
      if (row.holdReason.isNotEmpty) AdminDetail('Postponed', row.holdReason),
      if (rows.isNotEmpty) AdminDetail('Records', rows.join('\n')),
      if (row.review.isNotEmpty)
        AdminNote(
          'Not erased by the app, because a person has to decide: ${row.review.join(', ')}.',
          warning: true,
        ),
      if (row.status == 'processing')
        const AdminNote(
          'The deletion was interrupted. The person can sign in and finish it. If they cannot, ask your developer.',
          warning: true,
        )
      else if (erase) ...[
        if (row.returned)
          const AdminNote(
            'This person has an account again and uses these records. Nothing will be erased from recruitment.',
          )
        else if (row.eraseDue)
          const AdminNote(
            'Erasing removes these rows, with their attachments, from Teable for everyone. It cannot be undone from here.',
            warning: true,
          ),
        if (row.denied.isNotEmpty)
          AdminNote(
            'Teable refused to delete: ${row.denied.join(', ')}. Give the token permission to delete records, or remove these rows by hand and try again.',
            warning: true,
          ),
        _tick(
          row.returned
              ? 'Close this request'
              : 'I have checked the person and the records, and authorize the erasure',
          _confirmed,
          (value) => _confirmed = value,
        ),
        FilledButton(
          style: row.returned
              ? null
              : FilledButton.styleFrom(backgroundColor: VoltareColors.danger),
          onPressed: _busy || !_confirmed
              ? null
              : () => _run('erase', {'confirm': 'ERASE'}),
          child: Text(row.returned ? 'Close request' : 'Erase records'),
        ),
        if (row.eraseDue && !row.returned) ...[
          const SizedBox(height: 14),
          TextField(
            controller: _reason,
            enabled: !_busy,
            maxLength: 500,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Legal reason to postpone',
              counterText: '',
            ),
          ),
          TextButton(
            onPressed: _busy || _reason.text.trim().length < 5
                ? null
                : () => _run('hold', {'reason': _reason.text.trim()}),
            child: const Text('Postpone for 30 days'),
          ),
        ],
      ] else if (confirm) ...[
        if (row.trash.isNotEmpty)
          AdminDetail('In Teable trash', row.trash.join('\n')),
        if (row.manual.isNotEmpty)
          AdminDetail('Decide by hand', row.manual.join('\n')),
        _tick(
          'I removed these rows from the Teable trash for good',
          _trash,
          (value) => _trash = value,
        ),
        _tick(
          'I dealt with the rows to decide by hand, and looked for this person in the AI Audit Log',
          _other,
          (value) => _other = value,
        ),
        FilledButton(
          onPressed: _busy || !_trash || !_other
              ? null
              : () => _run(
                    'complete',
                    {'trashCleared': true, 'otherRecordsChecked': true},
                  ),
          child: const Text('Confirm'),
        ),
      ],
      if (row.canWithdraw) ...[
        const SizedBox(height: 14),
        const Text(
          'If this person asks you to stop keeping their records, record it here. They are then due for erasure at once.',
        ),
        TextButton(
          onPressed: _busy ? null : () => _run('withdraw'),
          child: const Text('Record withdrawal of consent'),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_busy) Navigator.of(context).pop(_changed);
        },
        child: FutureBuilder<AdminDeletion>(
          future: _row,
          builder: (context, snapshot) {
            final loading = snapshot.connectionState != ConnectionState.done;
            return AlertDialog(
              title: Text(snapshot.data?.title ?? 'Deleted account'),
              scrollable: true,
              content: SizedBox(
                width: 520,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (loading || _busy) const LinearProgressIndicator(),
                    if (_error != null) AdminNote(_error!, warning: true),
                    if (!loading && snapshot.hasError)
                      Text(adminApiError(snapshot.error!)),
                    if (!loading && snapshot.hasData)
                      ..._details(snapshot.requireData),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed:
                      _busy ? null : () => Navigator.of(context).pop(_changed),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        ),
      );
}
