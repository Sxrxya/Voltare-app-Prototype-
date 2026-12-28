part of 'vci_report_view.dart';

/// Where a candidate stands before a report is released: what is done, what
/// comes next, and what the report will show.
class VciProgressView extends StatelessWidget {
  const VciProgressView(this.data, {super.key, this.action, required this.onRefresh});

  final Map data;

  /// The one thing the candidate can do now, if anything.
  final Widget? action;
  final VoidCallback onRefresh;

  static const _steps = [
    ('Candidate ID', 'Made from your college details'),
    ('Request', 'You ask for your assessment'),
    ('Assessment', 'Our team assesses ten competencies'),
    ('Report', 'Your scores, charts and feedback'),
  ];

  /// The current step, a headline and an explanation.
  (int, String, String) get _now {
    final request = data['requestStatus']?.toString();
    switch (data['status']) {
      case 'verify_email':
        return (0, 'Confirm your email address',
            'Open the link we sent to your inbox. Your candidate ID is created right after that.');
      case 'details_required':
        return (0, 'Add your college details',
            'Your candidate ID is made from them, and your VCI report is filed under that ID.');
      case 'id_review':
        final why = switch (data['reason']) {
          'ID_INCOMPLETE' => 'Your recruitment record is missing a detail that your ID needs.',
          'ID_SHARED' => 'Another record has the same ID, so we are giving you your own.',
          _ => 'Your details need a quick check by our recruitment team.',
        };
        return (0, 'We are checking your candidate ID',
            '$why You can request your assessment as soon as it is confirmed. You can still apply for jobs.');
    }
    if (data['requested'] == true) {
      return switch (request) {
        'Approved' => (2, 'Your request was approved', 'Your assessment is being prepared.'),
        'Scheduled' => (2, 'Your assessment is scheduled', 'Recruitment will contact you with the details.'),
        _ => (1, 'Your request was sent', 'Recruitment will review it. We notify you when something changes.'),
      };
    }
    if (data['status'] == 'unavailable') {
      return (3, 'Your report is being matched',
          'Your assessment is complete, but its report is not linked to your ID yet. Contact recruitment if this stays for more than a day.');
    }
    return request == 'Rejected'
        ? (1, 'Your last request was not approved', 'You can send a new request.')
        : (1, 'Request your VCI assessment',
            'Get an independent score of your workplace and technical skills that recruiters can trust.');
  }

  @override
  Widget build(BuildContext context) {
    final (current, title, message) = _now;
    final id = '${data['candidateId'] ?? ''}';
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [VoltareColors.maroonHighlight, VoltareColors.maroonDeep],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Voltare Competency Index',
                style: VoltareTheme.bodySans(fontSize: 12.5, fontWeight: FontWeight.w600, color: const Color(0xFFF3DCDF)),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: VoltareTheme.brandSerif(fontSize: 25, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: .1),
              ),
              const SizedBox(height: 8),
              Text(message, style: VoltareTheme.bodySans(fontSize: 13.5, height: 1.5, color: Colors.white)),
              if (action != null) ...[
                const SizedBox(height: 18),
                Theme(
                  data: Theme.of(context).copyWith(
                    filledButtonTheme: FilledButtonThemeData(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: VoltareColors.maroon,
                        disabledBackgroundColor: Colors.white70,
                        disabledForegroundColor: VoltareColors.maroon,
                        minimumSize: const Size(0, 46),
                      ),
                    ),
                  ),
                  child: action!,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        _VciCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _VciSectionHeader('YOUR PROGRESS'),
              for (var i = 0; i < _steps.length; i++)
                _VciStep(
                  number: i + 1,
                  title: _steps[i].$1,
                  detail: i == 0 && id.isNotEmpty
                      ? id
                      : i == 1 && data['requested'] == true && data['requestedAt'] != null
                          ? 'Requested ${vciDate('${data['requestedAt']}')}'
                          : _steps[i].$2,
                  done: i < current,
                  current: i == current,
                  last: i == _steps.length - 1,
                ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Refresh status'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _VciCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _VciSectionHeader('WHAT YOUR REPORT SHOWS'),
              for (final (group, items) in [
                ('Behaviour and reasoning', vciBehaviour.values),
                ('Profile and experience', vciProfile.values),
              ]) ...[
                Text(group, style: VoltareTheme.bodySans(fontSize: 13, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Row(children: [
                      const Icon(Icons.check_rounded, size: 16, color: VoltareColors.maroon),
                      const SizedBox(width: 8),
                      Expanded(child: Text(item, style: VoltareTheme.bodySans(fontSize: 13, color: VoltareColors.inkSecondary))),
                    ]),
                  ),
                const SizedBox(height: 10),
              ],
              Text(
                'You also get the evaluator’s remarks, your strengths, what to improve, and a PDF to download.',
                style: VoltareTheme.bodySans(fontSize: 13, height: 1.45, color: VoltareColors.inkSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VciStep extends StatelessWidget {
  const _VciStep({
    required this.number,
    required this.title,
    required this.detail,
    required this.done,
    required this.current,
    required this.last,
  });

  final int number;
  final String title;
  final String detail;
  final bool done;
  final bool current;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final active = done || current;
    return Semantics(
      label: 'Step $number, $title, ${done ? 'done' : current ? 'now' : 'later'}',
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: done ? VoltareColors.success : current ? VoltareColors.maroon : VoltareColors.vciBarTrack,
                ),
                child: done
                    ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
                    : Text(
                        '$number',
                        style: VoltareTheme.bodySans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: current ? Colors.white : VoltareColors.vciMutedText,
                        ),
                      ),
              ),
              if (!last)
                Expanded(
                  child: Container(width: 2, color: done ? VoltareColors.success : VoltareColors.vciBarTrack),
                ),
            ]),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: 4, bottom: last ? 4 : 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: VoltareTheme.bodySans(
                        fontSize: 14,
                        fontWeight: current ? FontWeight.w800 : FontWeight.w600,
                        color: active ? VoltareColors.ink : VoltareColors.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: VoltareTheme.bodySans(fontSize: 12.5, color: VoltareColors.inkSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Checks whether the email was confirmed, and sends the link again if not.
class VciVerifyEmailButton extends ConsumerStatefulWidget {
  const VciVerifyEmailButton({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  ConsumerState<VciVerifyEmailButton> createState() => _VciVerifyEmailButtonState();
}

class _VciVerifyEmailButtonState extends ConsumerState<VciVerifyEmailButton> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        icon: const Icon(Icons.mark_email_read_outlined),
        label: Text(_busy ? 'Checking…' : 'I confirmed it, or send it again'),
        onPressed: _busy
            ? null
            : () async {
                setState(() => _busy = true);
                final message = await ref.read(authProvider.notifier).sendCandidateVerification();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
                setState(() => _busy = false);
                widget.onDone();
              },
      );
}
