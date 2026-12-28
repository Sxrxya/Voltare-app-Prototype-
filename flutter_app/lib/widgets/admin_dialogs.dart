import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../models/admin_models.dart';
import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import 'admin_search_field.dart';

/// A label and its value in an admin details view.
class AdminDetail extends StatelessWidget {
  const AdminDetail(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 120,
              child: Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SelectableText(value.isEmpty ? 'Not provided' : value),
            ),
          ],
        ),
      );
}

class AdminNote extends StatelessWidget {
  const AdminNote(this.message, {super.key, this.warning = false});

  final String message;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final color = warning ? VoltareColors.warning : VoltareColors.maroon;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            warning ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
            size: 20,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}

/// Finds a person by name, email, college or candidate ID, so nobody has to
/// know or paste an account ID.
Future<AdminManagedUser?> pickPerson(
  BuildContext context,
  AdminService service, {
  required String title,
  required String role,
  bool Function(AdminManagedUser)? allow,
}) =>
    showDialog<AdminManagedUser>(
      context: context,
      builder: (_) => _PersonPicker(
        service: service,
        title: title,
        role: role,
        allow: allow,
      ),
    );

class _PersonPicker extends StatefulWidget {
  const _PersonPicker({
    required this.service,
    required this.title,
    required this.role,
    this.allow,
  });

  final AdminService service;
  final String title;
  final String role;
  final bool Function(AdminManagedUser)? allow;

  @override
  State<_PersonPicker> createState() => _PersonPickerState();
}

class _PersonPickerState extends State<_PersonPicker> {
  final _search = TextEditingController();
  Future<List<AdminManagedUser>>? _found;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _find() {
    final query = _search.text.trim();
    setState(() {
      _found = query.isEmpty
          ? null
          : widget.service.loadUsers(role: widget.role, query: query);
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 460,
          height: 380,
          child: Column(
            children: [
              AdminSearchField(
                controller: _search,
                hint: 'Name, email or candidate ID',
                onSearch: _find,
              ),
              const SizedBox(height: 8),
              Expanded(
                child: FutureBuilder<List<AdminManagedUser>>(
                  future: _found,
                  builder: (context, snapshot) {
                    if (_found == null) {
                      return const Center(child: Text('Search to find someone.'));
                    }
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Center(child: Text(adminApiError(snapshot.error!)));
                    }
                    final people = snapshot.requireData
                        .where(widget.allow ?? (_) => true)
                        .toList();
                    if (people.isEmpty) {
                      return const Center(child: Text('Nobody matches.'));
                    }
                    return ListView(
                      children: [
                        for (final person in people)
                          ListTile(
                            leading: const Icon(Icons.person_outline_rounded),
                            title: Text(person.displayName),
                            subtitle: Text([
                              person.email,
                              person.candidateUniqueId,
                              person.collegeName,
                            ].where((part) => part.isNotEmpty).join(' · ')),
                            onTap: () => Navigator.of(context).pop(person),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      );
}

/// Corrects an account registered under the wrong type. Returns true when
/// something changed.
Future<bool> showAccountTypeDialog(
  BuildContext context, {
  required String uid,
  required String to,
  String institutionName = '',
  bool requested = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _AccountTypeDialog(
        uid: uid,
        to: to,
        institutionName: institutionName,
        requested: requested,
      ),
    ) ??
    false;

class _AccountTypeDialog extends ConsumerStatefulWidget {
  const _AccountTypeDialog({
    required this.uid,
    required this.to,
    required this.institutionName,
    required this.requested,
  });

  final String uid;
  final String to;
  final String institutionName;
  final bool requested;

  @override
  ConsumerState<_AccountTypeDialog> createState() => _AccountTypeDialogState();
}

class _AccountTypeDialogState extends ConsumerState<_AccountTypeDialog> {
  late final AdminService _service = ref.read(adminServiceProvider);
  late final Future<Map<String, dynamic>> _preview =
      _service.previewAccountType(widget.uid, widget.to);
  late final _institution = TextEditingController(text: widget.institutionName);
  final _reason = TextEditingController();
  bool _keep = false;
  bool _busy = false;
  String? _error;

  bool get _toCollege => widget.to == 'college';

  @override
  void dispose() {
    _institution.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = adminApiError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
        future: _preview,
        builder: (context, snapshot) {
          final data = snapshot.data;
          final hasApplications = data != null && data['applications'] != 0;
          final ready = data != null &&
              !_busy &&
              _reason.text.trim().length >= 3 &&
              (!_toCollege || _institution.text.trim().length >= 2) &&
              (!hasApplications || _keep);
          return AlertDialog(
            title: Text(_toCollege
                ? 'Change to a college account'
                : 'Change to a candidate account'),
            scrollable: true,
            content: SizedBox(
              width: 480,
              child: snapshot.hasError
                  ? Text(adminApiError(snapshot.error!))
                  : data == null
                      ? const LinearProgressIndicator()
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AdminDetail('Name', '${data['fullName'] ?? ''}'),
                            AdminDetail('Email', '${data['email'] ?? ''}'),
                            AdminDetail(
                              'Candidate ID',
                              '${data['candidateId'] ?? ''}',
                            ),
                            AdminDetail(
                              'Applications',
                              data['applications'] == null
                                  ? 'Could not be checked'
                                  : '${data['applications']}',
                            ),
                            AdminNote(_toCollege
                                ? 'The candidate profile, Teable record and applications are kept. The college still has to be reviewed before it gets access.'
                                : 'The college details are kept and the earlier candidate profile is used again.'),
                            if (data['needsPassword'] == true)
                              const AdminNote(
                                'This person signs in with Google, and colleges need a password. Ask them to use “Forgot Password?” once before signing in from the College tab.',
                                warning: true,
                              ),
                            if (_toCollege)
                              TextField(
                                controller: _institution,
                                enabled: !_busy,
                                maxLength: 180,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Institution name',
                                  counterText: '',
                                ),
                              ),
                            TextField(
                              controller: _reason,
                              enabled: !_busy,
                              maxLength: 500,
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                labelText: 'Reason (kept in the activity log)',
                                counterText: '',
                              ),
                            ),
                            if (hasApplications)
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                value: _keep,
                                onChanged: _busy
                                    ? null
                                    : (v) => setState(() => _keep = v ?? false),
                                title: const Text(
                                  'I know this account may have job applications. Keep them linked to it.',
                                ),
                              ),
                            if (_error != null)
                              Text(
                                _error!,
                                style: const TextStyle(
                                  color: VoltareColors.danger,
                                ),
                              ),
                          ],
                        ),
            ),
            actionsOverflowButtonSpacing: 8,
            actions: [
              TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              if (widget.requested)
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          () => _service.dismissAccountTypeRequest(widget.uid)),
                  child: const Text('Dismiss request'),
                ),
              FilledButton(
                onPressed: ready
                    ? () => _run(() => _service.changeAccountType(
                          widget.uid,
                          to: widget.to,
                          reason: _reason.text.trim(),
                          institutionName:
                              _toCollege ? _institution.text.trim() : null,
                          confirmApplications: _keep,
                        ))
                    : null,
                child: const Text('Change account'),
              ),
            ],
          );
        },
      );
}

/// Asks what was decided about the records a deleted account left behind.
Future<bool> showDeletionFollowUp(
  BuildContext context,
  AdminService service,
  AdminQueueItem item,
) async {
  final waiting = item.candidateRecord.isNotEmpty || item.appAccountRows.isNotEmpty;
  final outcome = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Deleted account'),
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.subtitle),
            const SizedBox(height: 8),
            AdminDetail('Candidate ID', item.title),
            if (item.candidateRecord.isNotEmpty)
              AdminDetail('Candidate row', item.candidateRecord),
            for (final row in item.appAccountRows)
              AdminDetail('App Accounts row', row),
            const AdminNote(
              'The app never deletes recruitment records. Follow the company’s retention decision: remove rows in Teable first if they have to go, then record here what was done.',
            ),
          ],
        ),
      ),
      actionsOverflowButtonSpacing: 8,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
        if (waiting) ...[
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop('records_removed'),
            child: const Text('Rows were removed'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('records_kept'),
            child: const Text('Keep the records'),
          ),
        ],
      ],
    ),
  );
  if (outcome == null) return false;
  await service.closeDeletion(item.id, outcome);
  return true;
}
