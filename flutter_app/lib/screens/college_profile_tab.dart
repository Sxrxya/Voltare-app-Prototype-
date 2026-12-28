import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../services/auth_errors.dart';
import '../widgets/account_actions.dart';

/// The approved college's own details. What was verified (name, email) is
/// changed by the administrator; contact details can be edited here.
class CollegeProfileTab extends ConsumerWidget {
  const CollegeProfileTab({required this.user, super.key});

  final AuthUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String shown(String? value) =>
        value?.trim().isNotEmpty == true ? value!.trim() : 'Not added yet';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.verified_outlined),
                title: Text(user.collegeName ?? 'College'),
                subtitle: const Text('Approved college'),
              ),
              for (final (label, value) in [
                ('Placement officer', user.fullName),
                ('Designation', shown(user.representativeDesignation)),
                ('Email', user.email),
                ('Phone', shown(user.phone)),
                ('Address', shown(user.institutionAddress)),
                ('City', shown(user.city)),
                ('State', shown(user.state)),
                ('Website', shown(user.collegeWebsite)),
              ])
                ListTile(
                  dense: true,
                  title: Text(label),
                  subtitle: SelectableText(value),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: FilledButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _EditDetailsDialog(user: user),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit details'),
                ),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Text(
            'The institution name and sign-in email were verified at approval. '
            'Ask the administrator to change them or to add another placement officer.',
          ),
        ),
        OutlinedButton(
          onPressed: () => contactAdministrator(
            context,
            subject: 'College account: ${user.collegeName ?? user.fullName}',
            body: 'College: ${user.collegeName ?? ''}\nEmail: ${user.email}\n\n',
          ),
          child: const Text('Contact Administrator'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => ref.read(authProvider.notifier).signOut(),
          child: const Text('Sign out'),
        ),
        TextButton(
          onPressed: () => showDeleteAccountDialog(context),
          child: const Text('Delete account'),
        ),
        const PolicyLinks(),
      ],
    );
  }
}

class _EditDetailsDialog extends ConsumerStatefulWidget {
  const _EditDetailsDialog({required this.user});

  final AuthUser user;

  @override
  ConsumerState<_EditDetailsDialog> createState() => _EditDetailsDialogState();
}

class _EditDetailsDialogState extends ConsumerState<_EditDetailsDialog> {
  late final Map<String, (String, int, TextEditingController)> _fields = {
    for (final (key, label, limit, value) in [
      ('fullName', 'Placement officer name', 120, widget.user.fullName),
      (
        'representativeDesignation',
        'Designation',
        120,
        widget.user.representativeDesignation,
      ),
      ('phone', 'Phone', 32, widget.user.phone),
      ('institutionAddress', 'Address', 500, widget.user.institutionAddress),
      ('city', 'City', 80, widget.user.city),
      ('state', 'State', 80, widget.user.state),
      ('collegeWebsite', 'Website', 200, widget.user.collegeWebsite),
    ])
      key: (label, limit, TextEditingController(text: value ?? '')),
  };
  late final _before = {
    for (final entry in _fields.entries) entry.key: entry.value.$3.text,
  };
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _before; // remember the saved values before anything is typed
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.$3.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_fields['fullName']!.$3.text.trim().isEmpty) {
      setState(() => _error = 'Enter the placement officer name.');
      return;
    }
    final changes = {
      for (final MapEntry(:key, :value) in _fields.entries)
        if (value.$3.text.trim() != _before[key]) key: value.$3.text.trim(),
    };
    if (changes.isEmpty) return Navigator.of(context).pop();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).updateCollegeDetails(changes);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = authErrorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Edit details'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, limit, field) in _fields.values)
              TextField(
                controller: field,
                enabled: !_saving,
                maxLength: limit,
                decoration:
                    InputDecoration(labelText: label, counterText: ''),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error!),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Save'),
          ),
        ],
      );
}
