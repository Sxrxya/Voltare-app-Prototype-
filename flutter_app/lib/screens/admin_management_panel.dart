import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../models/administrator.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import '../services/auth_errors.dart';
import '../widgets/admin_dialogs.dart';
import '../widgets/admin_search_field.dart';
import '../widgets/voltare_ui.dart' show formatShortDate;

const _meaning = {
  'super_admin': 'Everything, including deleting, activity logs and managing administrators.',
  'admin': 'Views, adds, edits and approves in the chosen modules. Cannot delete or manage access.',
  'view_only': 'Only reads the chosen modules. Changes nothing.',
};

/// The server enforces the same rule.
String? weakPassword(String value) => value.length >= 12 &&
        value.contains(RegExp('[a-z]')) &&
        value.contains(RegExp('[A-Z]')) &&
        value.contains(RegExp(r'\d')) &&
        value.contains(RegExp('[^A-Za-z0-9]'))
    ? null
    : 'Use at least 12 characters with an upper-case letter, a lower-case letter, a number and a symbol.';

String _generatePassword() {
  final random = Random.secure();
  String pick(String from, int count) =>
      List.generate(count, (_) => from[random.nextInt(from.length)]).join();
  final letters = [
    ...(pick('ABCDEFGHJKLMNPQRSTUVWXYZ', 4) +
            pick('abcdefghijkmnopqrstuvwxyz', 6) +
            pick('23456789', 4) +
            pick('!@#%*?', 2))
        .split(''),
  ]..shuffle(random);
  return letters.join();
}

/// Who can use the admin portal, and what they can do there.
class AdminManagementPanel extends ConsumerStatefulWidget {
  const AdminManagementPanel({required this.search, super.key});

  final TextEditingController search;

  @override
  ConsumerState<AdminManagementPanel> createState() => _AdminManagementPanelState();
}

class _AdminManagementPanelState extends ConsumerState<AdminManagementPanel> {
  late Future<AdministratorList> _list = _service.loadAdministrators();
  String _level = 'all';
  String _status = 'all';

  AdminService get _service => ref.read(adminServiceProvider);
  void _reload() => setState(() { _list = _service.loadAdministrators(); });

  void _say(String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _edit(Map<String, String> modules, [Administrator? admin]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AdministratorDialog(modules: modules, admin: admin),
    );
    if (saved != true || !mounted) return;
    _reload();
    _say(admin == null
        ? 'Administrator created. Give them the temporary password yourself; it is not emailed.'
        : 'Access saved. It applies at once.');
  }

  Future<void> _resetPassword(Administrator admin) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PasswordDialog(admin),
    );
    if (saved != true || !mounted) return;
    _reload();
    _say('Password reset. Give ${admin.displayName} the temporary password yourself.');
  }

  Future<void> _setStatus(Administrator admin) async {
    final activate = !admin.active;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDialog(
        title: activate ? 'Activate ${admin.displayName}?' : 'Deactivate ${admin.displayName}?',
        message: activate
            ? 'They can sign in again with the same access as before.'
            : 'They are signed out everywhere at once and cannot sign in. Nothing is deleted, and you can activate them again.',
        action: activate ? 'Activate' : 'Deactivate',
        danger: !activate,
        run: () => _service.setAdministratorStatus(admin.id, active: activate),
      ),
    );
    if (saved != true || !mounted) return;
    _reload();
    _say(activate ? 'Administrator activated.' : 'Administrator deactivated.');
  }

  Widget _filter(String label, String value, Map<String, String> options, ValueChanged<String> onChanged) =>
      SizedBox(
        width: 160,
        child: DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: value,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final MapEntry(:key, :value) in {'all': 'All', ...options}.entries)
              DropdownMenuItem(value: key, child: Text(value)),
          ],
          onChanged: (next) => setState(() { onChanged(next ?? 'all'); }),
        ),
      );

  @override
  Widget build(BuildContext context) => FutureBuilder<AdministratorList>(
        future: _list,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(adminApiError(snapshot.error!), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: _reload, child: const Text('Try again')),
              ]),
            );
          }
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final (:items, :modules) = snapshot.requireData;
          final shown = items
              .where((a) =>
                  (_level == 'all' || a.access.level == _level) &&
                  (_status == 'all' || a.active == (_status == 'active')) &&
                  matchesSearch(widget.search, [a.fullName, a.email, a.employeeId]))
              .toList();
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: () => _edit(modules),
                    icon: const Icon(Icons.person_add_alt_1_outlined),
                    label: const Text('Add Admin'),
                  ),
                  _filter('Access type', _level, AdminAccess.labels, (v) => _level = v),
                  _filter('Status', _status, const {'active': 'Active', 'inactive': 'Inactive'}, (v) => _status = v),
                ],
              ),
              const SizedBox(height: 16),
              AdminSearchField(
                controller: widget.search,
                hint: 'Search name, email or employee ID',
                onSearch: () => setState(() {}),
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 16),
              Text('${shown.length} of ${items.length} administrators',
                  style: const TextStyle(color: VoltareColors.inkSecondary)),
              const SizedBox(height: 8),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No matching administrators.', textAlign: TextAlign.center),
                ),
              for (final admin in shown)
                _AdministratorCard(
                  admin: admin,
                  modules: modules,
                  isSelf: ref.watch(authProvider).user?.id == admin.id,
                  onEdit: () => _edit(modules, admin),
                  onReset: () => _resetPassword(admin),
                  onStatus: () => _setStatus(admin),
                ),
            ],
          );
        },
      );
}

class _AdministratorCard extends StatelessWidget {
  const _AdministratorCard({
    required this.admin,
    required this.modules,
    required this.isSelf,
    required this.onEdit,
    required this.onReset,
    required this.onStatus,
  });

  final Administrator admin;
  final Map<String, String> modules;
  final bool isSelf;
  final VoidCallback onEdit;
  final VoidCallback onReset;
  final VoidCallback onStatus;

  @override
  Widget build(BuildContext context) {
    final a = admin;
    final waiting = switch (a.access.state) {
      'verify_email' => 'Waiting for them to confirm the email address',
      'change_password' => 'Waiting for them to choose their own password',
      _ => '',
    };
    final mayManage = !a.access.primary && !isSelf;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(a.displayName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                _Badge(a.access.primary ? 'Primary Super Admin' : a.access.label, VoltareColors.maroon),
                _Badge(a.active ? 'Active' : 'Inactive', a.active ? VoltareColors.success : VoltareColors.danger),
                if (isSelf) const _Badge('You', VoltareColors.inkSecondary),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (a.designation.isNotEmpty) a.designation,
                a.employeeId.isEmpty ? 'No employee ID' : 'Employee ID ${a.employeeId}',
              ].join(' · '),
            ),
            SelectableText(a.email),
            const SizedBox(height: 6),
            Text(
              'Permissions: ${a.access.isSuperAdmin ? 'Everything' : a.access.modules.isEmpty ? 'No modules' : a.access.modules.map((key) => modules[key] ?? key).join(', ')}',
              style: const TextStyle(color: VoltareColors.inkSecondary),
            ),
            Text(
              'Created ${a.createdAt.isEmpty ? 'date unknown' : formatShortDate(a.createdAt)} · '
              'Last login ${a.lastLoginAt.isEmpty ? 'never' : formatShortDate(a.lastLoginAt)}',
              style: const TextStyle(color: VoltareColors.inkSecondary),
            ),
            if (waiting.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(waiting, style: const TextStyle(color: VoltareColors.warning, fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 10),
            if (a.access.primary && !isSelf)
              const Text(
                'Protected. Nobody can deactivate, demote or change this account.',
                style: TextStyle(color: VoltareColors.inkSecondary),
              )
            else
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton(onPressed: onEdit, child: const Text('Edit Access')),
                if (mayManage) ...[
                  OutlinedButton(onPressed: onReset, child: const Text('Reset Password')),
                  OutlinedButton(
                    onPressed: onStatus,
                    style: a.active ? OutlinedButton.styleFrom(foregroundColor: VoltareColors.danger) : null,
                    child: Text(a.active ? 'Deactivate' : 'Activate'),
                  ),
                ],
              ]),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(text, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700)),
      );
}

/// Runs a sensitive change. The server wants a recent sign-in for it, so when
/// the last one is too long ago the password is asked for and it runs again.
mixin _SensitiveChange<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool busy = false;
  String error = '';

  Future<void> save(Future<void> Function() change) async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      try {
        await change();
      } catch (failure) {
        if (adminApiCode(failure) != 'REAUTH_REQUIRED') rethrow;
        if (!mounted || !await _confirmIdentity()) {
          if (mounted) setState(() => busy = false);
          return;
        }
        await change();
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (failure) {
      if (mounted) {
        setState(() {
          busy = false;
          error = adminApiError(failure);
        });
      }
    }
  }

  Future<bool> _confirmIdentity() async =>
      await showDialog<bool>(context: context, builder: (_) => const _IdentityDialog()) == true;

  Widget get problem => error.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(error, style: const TextStyle(color: VoltareColors.danger, fontWeight: FontWeight.w600)),
        );

  List<Widget> buttons(String action, VoidCallback? onSave, {bool danger = false}) => [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy ? null : onSave,
          style: danger ? FilledButton.styleFrom(backgroundColor: VoltareColors.danger) : null,
          child: busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(action),
        ),
      ];
}

class _IdentityDialog extends ConsumerStatefulWidget {
  const _IdentityDialog();

  @override
  ConsumerState<_IdentityDialog> createState() => _IdentityDialogState();
}

class _IdentityDialogState extends ConsumerState<_IdentityDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await ref.read(authProvider.notifier).confirmAdminIdentity(password: _password.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (failure) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = authErrorMessage(failure);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final withPassword = ref.read(authProvider.notifier).signsInWithPassword;
    return AlertDialog(
      title: const Text('Confirm it is you'),
      scrollable: true,
      content: SizedBox(
        width: 380,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(withPassword
              ? 'You signed in some time ago. Enter your own password to save this change.'
              : 'You signed in some time ago. Sign in with Google again to save this change.'),
          if (withPassword) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _password,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Your password'),
              onSubmitted: (_) => _confirm(),
            ),
          ],
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_error, style: const TextStyle(color: VoltareColors.danger)),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _confirm, child: const Text('Confirm')),
      ],
    );
  }
}

class _ConfirmDialog extends ConsumerStatefulWidget {
  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.action,
    required this.danger,
    required this.run,
  });

  final String title;
  final String message;
  final String action;
  final bool danger;
  final Future<void> Function() run;

  @override
  ConsumerState<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends ConsumerState<_ConfirmDialog> with _SensitiveChange {
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        scrollable: true,
        content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(widget.message), problem]),
        actions: buttons(widget.action, () => save(widget.run), danger: widget.danger),
      );
}

/// A temporary password: shown while typing on request, copied, or made up.
class _TemporaryPassword extends StatefulWidget {
  const _TemporaryPassword(this.controller);

  final TextEditingController controller;

  @override
  State<_TemporaryPassword> createState() => _TemporaryPasswordState();
}

class _TemporaryPasswordState extends State<_TemporaryPassword> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextFormField(
          controller: widget.controller,
          obscureText: _hidden,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: 'Temporary Password',
            errorMaxLines: 3,
            suffixIcon: IconButton(
              tooltip: _hidden ? 'Show password' : 'Hide password',
              icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _hidden = !_hidden),
            ),
          ),
          validator: (value) => weakPassword(value ?? ''),
        ),
        Wrap(spacing: 4, children: [
          TextButton(
            onPressed: () => setState(() {
              widget.controller.text = _generatePassword();
              _hidden = false;
            }),
            child: const Text('Create a strong one'),
          ),
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: widget.controller.text)),
            child: const Text('Copy'),
          ),
        ]),
        const Text(
          'It is not saved or shown again. They must confirm their email address and choose their own password before anything opens.',
          style: TextStyle(fontSize: 12.5, color: VoltareColors.inkSecondary),
        ),
      ]);
}

class _PasswordDialog extends ConsumerStatefulWidget {
  const _PasswordDialog(this.admin);

  final Administrator admin;

  @override
  ConsumerState<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<_PasswordDialog> with _SensitiveChange {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Reset the password of ${widget.admin.displayName}?'),
        scrollable: true,
        content: SizedBox(
          width: 460,
          child: Form(
            key: _form,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('They are signed out everywhere, and the old password stops working.'),
              const SizedBox(height: 16),
              _TemporaryPassword(_password),
              problem,
            ]),
          ),
        ),
        actions: buttons('Reset Password', () {
          if (_form.currentState!.validate()) {
            save(() => ref.read(adminServiceProvider).resetAdministratorPassword(widget.admin.id, _password.text));
          }
        }),
      );
}

/// Adds an administrator, or changes one when [admin] is given.
class _AdministratorDialog extends ConsumerStatefulWidget {
  const _AdministratorDialog({required this.modules, this.admin});

  final Map<String, String> modules;
  final Administrator? admin;

  @override
  ConsumerState<_AdministratorDialog> createState() => _AdministratorDialogState();
}

class _AdministratorDialogState extends ConsumerState<_AdministratorDialog> with _SensitiveChange {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.admin?.fullName);
  late final _designation = TextEditingController(text: widget.admin?.designation);
  late final _employeeId = TextEditingController(text: widget.admin?.employeeId);
  final _email = TextEditingController();
  final _password = TextEditingController();
  late String _level = widget.admin?.access.level ?? 'admin';
  late final Set<String> _modules = {
    ...(widget.admin == null || widget.admin!.access.isSuperAdmin ? widget.modules.keys : widget.admin!.access.modules),
  };

  bool get _adding => widget.admin == null;

  /// Nobody changes their own level, so no one can lock themselves out.
  bool get _levelLocked =>
      !_adding && (widget.admin!.access.primary || ref.read(authProvider).user?.id == widget.admin!.id);

  @override
  void dispose() {
    for (final field in [_name, _designation, _employeeId, _email, _password]) {
      field.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    if (_level != 'super_admin' && _modules.isEmpty) {
      setState(() => error = 'Choose at least one module.');
      return;
    }
    final details = {
      'accessType': _level,
      'fullName': _name.text.trim(),
      'designation': _designation.text.trim(),
      'employeeId': _employeeId.text.trim(),
      if (_level != 'super_admin') 'modules': _modules.toList(),
    };
    final service = ref.read(adminServiceProvider);
    save(() => _adding
        ? service.createAdministrator({...details, 'email': _email.text.trim(), 'temporaryPassword': _password.text})
        : service.updateAdministrator(widget.admin!.id, details));
  }

  Widget _field(String label, TextEditingController controller, {String? Function(String)? check, TextInputType? keyboard}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          controller: controller,
          keyboardType: keyboard,
          decoration: InputDecoration(labelText: label),
          validator: (value) {
            final text = (value ?? '').trim();
            return check != null ? check(text) : text.length < 2 ? 'Enter the ${label.toLowerCase()}.' : null;
          },
        ),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(_adding ? 'Add Admin' : 'Edit Access'),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Form(
            key: _form,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Access Type', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final MapEntry(:key, :value) in AdminAccess.labels.entries)
                  ChoiceChip(
                    label: Text(value),
                    selected: _level == key,
                    onSelected: busy || _levelLocked ? null : (_) => setState(() => _level = key),
                  ),
              ]),
              AdminNote(_levelLocked
                  ? widget.admin!.access.primary
                      ? 'The primary Super Admin always keeps full access.'
                      : 'Another Super Admin has to change your own access type.'
                  : _meaning[_level]!),
              const SizedBox(height: 10),
              _field('Full Name', _name),
              _field('Designation', _designation),
              if (_adding)
                _field('Email ID', _email,
                    keyboard: TextInputType.emailAddress,
                    check: (text) =>
                        RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text) ? null : 'Enter a valid email address.')
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: AdminDetail('Email ID', widget.admin!.email),
                ),
              if (_adding) ...[_TemporaryPassword(_password), const SizedBox(height: 14)],
              _field('Employee ID', _employeeId,
                  check: (text) => text.isEmpty && (_adding || widget.admin!.employeeId.isNotEmpty)
                      ? 'Enter the employee ID.'
                      : null),
              if (_level != 'super_admin') ...[
                const Text('Modules they can open', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final MapEntry(:key, :value) in widget.modules.entries)
                    FilterChip(
                      label: Text(value),
                      selected: _modules.contains(key),
                      onSelected: busy
                          ? null
                          : (on) => setState(() => on ? _modules.add(key) : _modules.remove(key)),
                    ),
                ]),
              ],
              problem,
            ]),
          ),
        ),
        actions: buttons(_adding ? 'Create Admin' : 'Save access', _save),
      );
}
