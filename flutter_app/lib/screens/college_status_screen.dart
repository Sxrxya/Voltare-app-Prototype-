import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../widgets/account_actions.dart';
import '../widgets/voltare_decor.dart';
import '../widgets/voltare_ui.dart';

/// How one registration status is explained to the college.
class _StatusCopy {
  const _StatusCopy({
    required this.icon,
    required this.color,
    required this.title,
    required this.label,
    required this.message,
    required this.unchanged,
    required this.nextStep,
    this.showReason = false,
    this.canResubmit = false,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String label;
  final String message;
  final String unchanged;
  final String nextStep;
  final bool showReason;
  final bool canResubmit;

  static _StatusCopy of(String status) => switch (status) {
        'awaiting_email_verification' => const _StatusCopy(
            icon: Icons.mark_email_unread_outlined,
            color: VoltareColors.maroon,
            title: 'Verify your email',
            label: 'Awaiting email verification',
            message:
                'Your registration is saved. Open the link we emailed you and it goes to the Voltare administrator for review.',
            unchanged:
                'The email has not been verified yet. Open the link, then check again.',
            nextStep: 'Open the verification link',
          ),
        'needs_info' => const _StatusCopy(
            icon: Icons.assignment_late_outlined,
            color: VoltareColors.warning,
            title: 'More information needed',
            label: 'Waiting for your reply',
            message:
                'The Voltare administrator needs something more before deciding on your registration.',
            unchanged: 'The administrator is still waiting for your details.',
            nextStep: 'Update your details and send them back',
            showReason: true,
            canResubmit: true,
          ),
        'rejected' => const _StatusCopy(
            icon: Icons.block_rounded,
            color: VoltareColors.danger,
            title: 'College Registration Rejected',
            label: 'Rejected',
            message:
                'The Voltare administrator did not approve this registration.',
            unchanged: 'The decision has not changed.',
            nextStep: 'Correct your details and send them for review again',
            showReason: true,
            canResubmit: true,
          ),
        'suspended' => const _StatusCopy(
            icon: Icons.pause_circle_outline_rounded,
            color: VoltareColors.danger,
            title: 'College access suspended',
            label: 'Suspended',
            message:
                'The Voltare administrator has paused access for this college. Your details and student records are kept.',
            unchanged: 'Access is still suspended.',
            nextStep: 'Contact the administrator',
            showReason: true,
          ),
        _ => const _StatusCopy(
            icon: Icons.verified_user_outlined,
            color: VoltareColors.maroon,
            title: 'Review pending',
            label: 'With the administrator',
            message:
                'Your email is verified and your registration is with the Voltare administrator. College access opens as soon as it is approved.',
            unchanged: 'Your registration is still being reviewed.',
            nextStep: 'Nothing to do. We will notify you',
          ),
      };
}

/// What a college sees until it is approved, and if approval is withdrawn.
class CollegeStatusScreen extends ConsumerStatefulWidget {
  const CollegeStatusScreen({required this.user, super.key});

  final AuthUser user;

  @override
  ConsumerState<CollegeStatusScreen> createState() =>
      _CollegeStatusScreenState();
}

class _CollegeStatusScreenState extends ConsumerState<CollegeStatusScreen> {
  bool _busy = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // People leave to open the email link or a notification, and come back.
    _lifecycle = AppLifecycleListener(onResume: () => _check(quiet: true));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _check({bool quiet = false}) async {
    if (_busy) return;
    final before = widget.user.effectiveCollegeApprovalStatus;
    setState(() => _busy = true);
    String? message;
    try {
      await ref.read(authProvider.notifier).refreshUserSession();
      final now = ref.read(authProvider).user?.effectiveCollegeApprovalStatus;
      if (now == before) message = _StatusCopy.of(before).unchanged;
    } catch (_) {
      message = 'Could not check the status. Please try again.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (message != null && !quiet) _say(message);
  }

  Future<void> _resend() async {
    setState(() => _busy = true);
    final sent =
        await ref.read(authProvider.notifier).resendCollegeVerificationEmail();
    if (!mounted) return;
    setState(() => _busy = false);
    _say(sent
        ? 'Verification email sent to ${widget.user.email}. Check spam too.'
        : ref.read(authProvider).error ?? 'Could not send the email.');
  }

  Future<void> _resubmit() async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) => _ResubmitDialog(user: widget.user),
    );
    if (sent == true) _say('Sent for review again.');
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final status = user.effectiveCollegeApprovalStatus;
    final copy = _StatusCopy.of(status);
    final reason = [user.collegeStatusReason, user.collegeRejectionReason]
        .map((text) => text?.trim() ?? '')
        .firstWhere((text) => text.isNotEmpty, orElse: () => '');
    final college = user.collegeName ?? 'our institution';

    return Scaffold(
      body: VoltareAuthDecor(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 24,
                      child: _busy
                          ? const Align(
                              alignment: Alignment.topCenter,
                              child: LinearProgressIndicator(),
                            )
                          : null,
                    ),
                    Center(
                      child: Container(
                        width: 78,
                        height: 78,
                        decoration: BoxDecoration(
                          color: copy.color.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: copy.color.withValues(alpha: 0.35),
                            width: 2,
                          ),
                        ),
                        child: Icon(copy.icon, size: 36, color: copy.color),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      copy.title,
                      textAlign: TextAlign.center,
                      style: VoltareTheme.bodySans(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      copy.message,
                      textAlign: TextAlign.center,
                      style: VoltareTheme.bodySans(
                        fontSize: 13,
                        height: 1.5,
                        color: VoltareColors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    VoltareCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          for (final (label, value) in [
                            ('Status', copy.label),
                            if (copy.showReason)
                              (
                                'From the administrator',
                                reason.isEmpty
                                    ? 'No reason was given. Please contact the administrator.'
                                    : reason,
                              ),
                            ('Institution', user.collegeName ?? 'Not given'),
                            ('Coordinator', user.fullName),
                            ('Email', user.email),
                            ('Next step', copy.nextStep),
                          ])
                            _MetaRow(label: label, value: value),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (copy.canResubmit) ...[
                      ElevatedButton(
                        onPressed: _busy ? null : _resubmit,
                        child: const Text('Edit Details & Resubmit'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: _busy ? null : _check,
                        child: const Text('Check Status'),
                      ),
                    ] else
                      ElevatedButton(
                        onPressed: _busy ? null : _check,
                        child: Text(
                          status == 'awaiting_email_verification'
                              ? "I've Verified My Email"
                              : 'Check Status',
                        ),
                      ),
                    const SizedBox(height: 10),
                    if (status == 'awaiting_email_verification') ...[
                      OutlinedButton(
                        onPressed: _busy ? null : _resend,
                        child: const Text('Send the Email Again'),
                      ),
                      const SizedBox(height: 10),
                    ],
                    OutlinedButton(
                      onPressed: () => contactAdministrator(
                        context,
                        subject: 'College registration: $college',
                        body: 'Institution: $college\n'
                            'Registered email: ${user.email}\n'
                            'Status shown: ${copy.label}\n\n',
                      ),
                      child: const Text('Contact Administrator'),
                    ),
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: () =>
                          ref.read(authProvider.notifier).signOut(),
                      child: const Text('Sign out'),
                    ),
                    TextButton(
                      onPressed: () => showDeleteAccountDialog(context),
                      style: TextButton.styleFrom(
                        foregroundColor: VoltareColors.inkSecondary,
                      ),
                      child: const Text('Delete account'),
                    ),
                    const PolicyLinks(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: Text(
                label,
                style: VoltareTheme.bodySans(
                  fontSize: 12.5,
                  color: VoltareColors.inkSecondary,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: VoltareTheme.bodySans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
}

class _ResubmitDialog extends ConsumerStatefulWidget {
  const _ResubmitDialog({required this.user});

  final AuthUser user;

  @override
  ConsumerState<_ResubmitDialog> createState() => _ResubmitDialogState();
}

class _ResubmitDialogState extends ConsumerState<_ResubmitDialog> {
  late final _institution =
      TextEditingController(text: widget.user.collegeName ?? '');
  late final _name = TextEditingController(text: widget.user.fullName);
  late final _phone = TextEditingController(text: widget.user.phone);
  late final _designation =
      TextEditingController(text: widget.user.representativeDesignation ?? '');
  late final _address =
      TextEditingController(text: widget.user.institutionAddress ?? '');
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    for (final field in [_institution, _name, _phone, _designation, _address]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    if (_institution.text.trim().isEmpty || _name.text.trim().isEmpty) {
      setState(() => _error = 'Enter the institution and coordinator names.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).resubmitCollege(
            institutionName: _institution.text,
            representativeName: _name.text,
            phone: _phone.text,
            designation: _designation.text,
            address: _address.text,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = 'Could not send your details. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Correct your details'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, field, limit) in [
              ('Institution name', _institution, 180),
              ('Placement coordinator', _name, 120),
              ('Phone', _phone, 32),
              ('Designation', _designation, 120),
              ('Address, AICTE code or other proof', _address, 500),
            ])
              TextField(
                controller: field,
                enabled: !_sending,
                maxLength: limit,
                maxLines: null,
                decoration:
                    InputDecoration(labelText: label, counterText: ''),
              ),
            if (_error != null) Text(_error!),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _sending ? null : () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _sending ? null : _send,
            child: const Text('Send for review'),
          ),
        ],
      );
}
