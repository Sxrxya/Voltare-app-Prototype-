import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../models/admin_models.dart';
import '../providers/voltare_providers.dart';
import '../services/admin_service.dart';
import '../widgets/admin_dialogs.dart';
import '../widgets/admin_search_field.dart';
import '../widgets/voltare_ui.dart';
import 'portal_panels.dart';
import 'user_export.dart';

/// The registration statuses in the order an administrator works through them.
const collegeStatusTabs = {
  'pending': 'To review',
  'awaiting_email_verification': 'Awaiting email',
  'needs_info': 'Info requested',
  'approved': 'Approved',
  'rejected': 'Rejected',
  'suspended': 'Suspended',
};

Color _statusColor(String status) => switch (status) {
      'approved' => VoltareColors.success,
      'rejected' || 'suspended' => VoltareColors.danger,
      _ => VoltareColors.warning,
    };

const _emailHints = {
  'personal': 'Personal email',
  'academic': 'Academic email domain',
  'other': 'Organisation email domain',
};

class AdminCollegesPanel extends ConsumerStatefulWidget {
  const AdminCollegesPanel({
    required this.colleges,
    required this.search,
    required this.onChanged,
    this.initialStatus = 'pending',
    super.key,
  });

  final Future<List<AdminManagedUser>> colleges;
  final TextEditingController search;

  /// Called after a decision, so that counts and lists are read again.
  final VoidCallback onChanged;
  final String initialStatus;

  @override
  ConsumerState<AdminCollegesPanel> createState() => _AdminCollegesPanelState();
}

class _AdminCollegesPanelState extends ConsumerState<AdminCollegesPanel> {
  late String _status = widget.initialStatus;
  bool _busy = false;

  AdminService get _service => ref.read(adminServiceProvider);

  void _say(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      _say(done);
      widget.onChanged();
    } catch (error) {
      _say(adminApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide(AdminManagedUser college, String status) async {
    final name = college.collegeName.isEmpty ? college.email : college.collegeName;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _DecisionDialog(
        name: name,
        status: status,
        restoring: college.collegeApprovalStatus == 'suspended',
        personalEmail: college.emailType == 'personal',
      ),
    );
    if (reason == null) return;
    await _run(
      () => _service.setCollegeApproval(
        college.id,
        status,
        reason: reason.isEmpty ? null : reason,
      ),
      switch (status) {
        'approved' => '$name approved.',
        'rejected' => '$name rejected.',
        'suspended' => '$name suspended.',
        _ => 'Request sent to $name.',
      },
    );
  }

  Future<void> _approveOfficer(
    AdminManagedUser officer,
    List<AdminManagedUser> all,
  ) async {
    final approved = all.where((u) =>
        u.collegeApprovalStatus == 'approved' &&
        u.id != officer.id &&
        !u.additionalOfficer);
    final primary = await showDialog<AdminManagedUser>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('${officer.displayName} is an officer at'),
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'They get access to this college\'s students and rosters. Confirm with the college first.',
            ),
          ),
          for (final college in approved)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, college),
              child: Text('${college.collegeName} · ${college.email}'),
            ),
          if (approved.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: Text('No college has been approved yet.'),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (primary == null) return;
    await _run(
      () => _service.approveOfficer(primary.id, officer.id),
      '${officer.displayName} added to ${primary.collegeName}.',
    );
  }

  void _showStudents(AdminManagedUser college) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(college.collegeName),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: PortalPanel(
                'admin/colleges/${college.id}/students',
                college: college.id,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );

  /// Every action that fits this registration's status.
  List<(String, VoidCallback, bool)> _actions(
    AdminManagedUser college,
    List<AdminManagedUser> all,
  ) {
    final status = college.collegeApprovalStatus;
    final mayEdit = adminCan(ref, 'colleges', 'edit');
    if (!mayEdit) {
      return [
        if (status == 'approved')
          ('View students', () => _showStudents(college), false),
      ];
    }
    (String, VoidCallback, bool) decide(String label, String to,
            {bool danger = false}) =>
        (label, () => _decide(college, to), danger);
    return [
      if (status == 'pending' || status == 'needs_info' || status == 'rejected')
        decide('Approve', 'approved'),
      if (status == 'suspended') decide('Restore access', 'approved'),
      if (status == 'approved')
        ('View students', () => _showStudents(college), false),
      if (status == 'pending') decide('Ask for information', 'needs_info'),
      if (status == 'pending')
        (
          'Approve as additional placement officer',
          () => _approveOfficer(college, all),
          false,
        ),
      if (status == 'approved') decide('Suspend', 'suspended', danger: true),
      if (status != 'approved' && status != 'rejected')
        decide('Reject', 'rejected', danger: true),
    ];
  }

  Future<void> _open(
    AdminManagedUser college,
    List<AdminManagedUser> all,
  ) async {
    String same(String value) =>
        value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final twins = college.collegeApprovalStatus == 'approved'
        ? const <AdminManagedUser>[]
        : all
            .where((other) =>
                other.id != college.id &&
                other.collegeApprovalStatus == 'approved' &&
                same(college.collegeName).isNotEmpty &&
                same(other.collegeName) == same(college.collegeName))
            .toList();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(college.collegeName.isEmpty
            ? 'College name missing'
            : college.collegeName),
        scrollable: true,
        content: SizedBox(
          width: 540,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _StatusLabel(college.collegeApprovalStatus),
              const SizedBox(height: 8),
              if (!college.emailVerified)
                const AdminNote(
                  'The email address has not been verified, so this college cannot be approved yet. It moves to “To review” by itself.',
                  warning: true,
                ),
              if (college.emailType == 'personal')
                const AdminNote(
                  'Registered with a personal email. Confirm the institution another way, for example by calling the number on its official website.',
                  warning: true,
                ),
              for (final twin in twins)
                AdminNote(
                  'A college with this name is already approved (${twin.email}). This may be a second placement officer.',
                  warning: true,
                ),
              if (college.statusReason.isNotEmpty)
                AdminDetail('Last message', college.statusReason),
              for (final (label, value) in [
                ('Contact', college.fullName),
                ('Designation', college.designation),
                ('Email', college.email),
                (
                  'Email check',
                  [
                    college.emailVerified ? 'Verified' : 'Not verified',
                    _emailHints[college.emailType] ?? '',
                  ].where((part) => part.isNotEmpty).join(' · '),
                ),
                ('Phone', college.phone),
                ('Address', college.address),
                ('City', college.city),
                ('State', college.state),
                ('Website', college.website),
                ('University', college.universityAffiliation),
                ('Submitted', formatShortDate(college.submittedAt)),
                if (college.reviewedAt.isNotEmpty)
                  ('Last decision', formatShortDate(college.reviewedAt)),
                if (college.previousRole.isNotEmpty)
                  ('Was registered as', college.previousRole),
              ])
                AdminDetail(label, value),
              if (college.collegeApprovalStatus == 'approved')
                _Officers(_service.loadOfficers(college.id)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                if (college.collegeApprovalStatus != 'approved' &&
                    (ref.read(authProvider).user?.adminAccess?.isSuperAdmin ?? true))
                  TextButton(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      if (await showAccountTypeDialog(context,
                          uid: college.id, to: 'candidate')) {
                        _say('Changed to a candidate account.');
                        widget.onChanged();
                      }
                    },
                    child: const Text('This is a candidate'),
                  ),
                for (final (label, action, danger) in _actions(college, all))
                  OutlinedButton(
                    style: danger
                        ? OutlinedButton.styleFrom(
                            foregroundColor: VoltareColors.danger,
                          )
                        : null,
                    onPressed: () {
                      Navigator.pop(ctx);
                      action();
                    },
                    child: Text(label),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<AdminManagedUser>>(
        future: widget.colleges,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(adminApiError(snapshot.error!)),
                  TextButton(
                    onPressed: widget.onChanged,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final all = snapshot.requireData;
          final searching = widget.search.text.trim().isNotEmpty;
          // A search looks through every status; the tabs narrow the rest.
          final shown = all
              .where((college) => searching
                  ? matchesSearch(widget.search, [
                      college.collegeName,
                      college.email,
                      college.fullName,
                      college.phone,
                      college.city,
                      collegeStatusTabs[college.collegeApprovalStatus],
                    ])
                  : college.collegeApprovalStatus == _status)
              .toList()
            ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
          int count(String status) =>
              all.where((c) => c.collegeApprovalStatus == status).length;
          return ListView(
            padding: const EdgeInsets.all(22),
            children: [
              AdminSearchField(
                controller: widget.search,
                hint: 'Search college, contact, email, phone or status',
                onSearch: () => setState(() {}),
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final MapEntry(key: status, value: label)
                      in collegeStatusTabs.entries)
                    ChoiceChip(
                      label: Text('$label (${count(status)})'),
                      selected: !searching && _status == status,
                      onSelected: (_) {
                        widget.search.clear();
                        setState(() => _status = status);
                      },
                    ),
                  const UserExport(role: 'college'),
                ],
              ),
              const SizedBox(height: 14),
              if (_busy) const LinearProgressIndicator(),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    searching
                        ? 'No matching registrations.'
                        : 'No colleges under “${collegeStatusTabs[_status]}”.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final college in shown)
                _CollegeCard(
                  college: college,
                  onOpen: () => _open(college, all),
                  actions: _busy ? const [] : _actions(college, all),
                ),
            ],
          );
        },
      );
}

class _StatusLabel extends StatelessWidget {
  const _StatusLabel(this.status);

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        collegeStatusTabs[status] ?? status,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _CollegeCard extends StatelessWidget {
  const _CollegeCard({
    required this.college,
    required this.onOpen,
    required this.actions,
  });

  final AdminManagedUser college;
  final VoidCallback onOpen;
  final List<(String, VoidCallback, bool)> actions;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        college.collegeName.isEmpty
                            ? 'College name missing'
                            : college.collegeName,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _StatusLabel(college.collegeApprovalStatus),
                  ],
                ),
                const SizedBox(height: 5),
                Text([
                  college.fullName,
                  college.designation,
                  if (college.additionalOfficer) 'Additional officer',
                ].where((part) => part.isNotEmpty).join(' · ')),
                Text([college.email, college.phone]
                    .where((part) => part.isNotEmpty)
                    .join(' · ')),
                const SizedBox(height: 4),
                Text(
                  [
                    'Submitted ${formatShortDate(college.submittedAt)}',
                    if (_emailHints[college.emailType] case final hint?) hint,
                  ].join(' · '),
                  style: const TextStyle(color: VoltareColors.inkSecondary),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilledButton.tonal(
                      onPressed: onOpen,
                      child: const Text('View details'),
                    ),
                    for (final (label, action, danger) in actions)
                      TextButton(
                        onPressed: action,
                        style: danger
                            ? TextButton.styleFrom(
                                foregroundColor: VoltareColors.danger,
                              )
                            : null,
                        child: Text(label),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}

class _Officers extends StatelessWidget {
  const _Officers(this.officers);

  final Future<List<Map<String, dynamic>>> officers;

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<Map<String, dynamic>>>(
        future: officers,
        builder: (context, snapshot) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 12, bottom: 4),
              child: Text(
                'Placement officers',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (snapshot.hasError)
              const Text('Could not load the officers.')
            else if (!snapshot.hasData)
              const LinearProgressIndicator(),
            for (final officer in snapshot.data ?? const [])
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.badge_outlined),
                title: Text('${officer['fullName'] ?? ''}'),
                subtitle: Text([
                  '${officer['email'] ?? ''}',
                  officer['primary'] == true ? 'Registered the college' : 'Added later',
                ].join(' · ')),
              ),
          ],
        ),
      );
}

/// Confirms a decision. Returns the message for the college, empty for none.
class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog({
    required this.name,
    required this.status,
    required this.restoring,
    required this.personalEmail,
  });

  final String name;
  final String status;
  final bool restoring;
  final bool personalEmail;

  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  final _reason = TextEditingController();
  bool _verified = false;

  bool get _approving => widget.status == 'approved';

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (title, message, action) = switch (widget.status) {
      'approved' when widget.restoring => (
          'Restore ${widget.name}?',
          'The college gets its access back.',
          'Restore access',
        ),
      'approved' => (
          'Approve ${widget.name}?',
          'The college can then submit rosters and see the progress of its own students.',
          'Approve college',
        ),
      'rejected' => (
          'Reject ${widget.name}?',
          'The college sees your reason and can correct its details and apply again.',
          'Reject college',
        ),
      'suspended' => (
          'Suspend ${widget.name}?',
          'Access stops at once and nothing is deleted. The college sees your reason.',
          'Suspend college',
        ),
      _ => (
          'Ask ${widget.name} for information',
          'The college sees your question and can reply by updating its details.',
          'Send request',
        ),
    };
    return AlertDialog(
      title: Text(title),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message),
            const SizedBox(height: 10),
            if (_approving)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _verified,
                onChanged: (value) =>
                    setState(() => _verified = value ?? false),
                title: Text(widget.personalEmail
                    ? 'I have confirmed this institution and this person without relying on the personal email address'
                    : 'I have confirmed that this institution and this person are genuine'),
              )
            else
              TextField(
                controller: _reason,
                autofocus: true,
                maxLength: 500,
                maxLines: null,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: widget.status == 'needs_info'
                      ? 'What do you need?'
                      : 'Reason',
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
        FilledButton(
          onPressed: (_approving ? _verified : _reason.text.trim().isNotEmpty)
              ? () => Navigator.of(context).pop(_reason.text.trim())
              : null,
          child: Text(action),
        ),
      ],
    );
  }
}
