part of 'vci_report_view.dart';

/// The candidate's released assessment, in the order of pages 1 and 2 of the
/// Voltare report. Every figure comes from GET /api/vci; nothing is simulated.
class LiveVciReport extends StatelessWidget {
  const LiveVciReport({super.key, required this.data, required this.user, required this.requestButton});

  final Map data;
  final AuthUser user;
  final Widget requestButton;

  Map get _details {
    final details = data['details'] as Map? ?? const {};
    String pick(String key, String? fallback) {
      final value = (details[key] ?? '').toString().trim();
      return value.isEmpty ? (fallback ?? '') : value;
    }
    return {...details, 'name': pick('name', user.fullName), 'college': pick('college', user.collegeName),
      'department': pick('department', user.department), 'degree': pick('degree', user.degree)};
  }

  VciDocument _document(Map source, int evaluations) => VciDocument(
        candidateId: (data['candidateId'] ?? '').toString(),
        report: source['report'] as Map,
        details: _details,
        feedback: source['feedback'] as Map?,
        releasedAt: (source['releasedAt'] ?? source['vciReleasedAt'])?.toString(),
        reportId: (source['reportId'] ?? '').toString(),
        evaluations: evaluations,
      );

  @override
  Widget build(BuildContext context) {
    final history = (data['history'] as List? ?? const []).whereType<Map>().toList();
    final doc = _document(data, history.length + 1);
    final report = doc.report, scores = doc.scores;
    final reviewAfter = DateTime.tryParse(data['reviewAfter']?.toString() ?? '');
    const gap = SizedBox(height: 14);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        _heading('Overall Candidate Performance Report'),
        _section('CANDIDATE PROFILE SUMMARY', [
          Text(doc.detail('name'), style: VoltareTheme.brandSerif(fontSize: 21, color: VoltareColors.ink, letterSpacing: .2)),
          SelectableText(doc.candidateId),
          const SizedBox(height: 12),
          _VciMetaRow('COLLEGE', doc.detail('college')),
          _VciMetaRow('DEPARTMENT', doc.detail('department')),
          _VciMetaRow('DEGREE', doc.detail('degree')),
          const Divider(color: Color(0xFFEAE1DC), height: 24),
          for (final item in const {'core': 'Core / 50', 'test': 'Test / 50', 'aggregate': 'Overall / 100', 'final': 'Final / 100'}.entries)
            _VciEvalRow(item.value, vciNumber(report[item.key])),
          _VciEvalRow('Calculation', '${vciNumber(report['assessment'])} / 40 + ${vciNumber(report['weightedMatrix'])} / 60'),
        ]),
        gap,
        _section('AGGREGATE SCORE', [
          Center(child: VciScoreRing(report['aggregate'] as num?, size: 132)),
          const SizedBox(height: 10),
          Center(child: Text('Based on ${doc.evaluations} candidate evaluation${doc.evaluations == 1 ? '' : 's'}')),
        ]),
        gap,
        CompetencyChart('Behavioural competencies', vciBehaviour.keys.toList(), scores),
        gap,
        _section('COMPETENCY BREAKDOWN', [
          for (final item in vciBehaviour.entries) _bar(item.key, item.value, scores[item.key] as num?, 10),
        ]),
        gap,
        _section('LATEST INTERVIEW EVALUATION', [
          const _VciEvalRow('Evaluator', vciEvaluator),
          _VciEvalRow('Evaluation Date', vciDate(doc.releasedAt)),
          _VciEvalRow('Evaluation ID', doc.reportId.isEmpty ? '—' : doc.reportId),
        ]),
        gap,
        _section('EVALUATOR REMARKS', _lines(doc.feedback?['remarks'], 'No evaluator remarks have been recorded.')),
        const SizedBox(height: 26),
        _heading('Role / Application Performance Report'),
        _section('OVERALL ASSESSMENT', [
          if (doc.detail('position') != '—') _VciMetaRow('POSITION', doc.detail('position')),
          const SizedBox(height: 10),
          Row(children: [
            VciScoreRing(report['composite'] as num?, size: 92),
            const SizedBox(width: 16),
            Expanded(child: Text(vciOutcome(doc.rounds))),
          ]),
        ]),
        gap,
        _section('PERFORMANCE SUMMARY', [
          for (final item in vciProfile.entries)
            _bar(item.key, item.value, scores[item.key] is num ? (scores[item.key] as num) * 2 : null, 20, weight: '20%'),
          const Divider(color: Color(0xFFF3ECE8)),
          _VciEvalRow('Composite', '${vciNumber(report['composite'])} / 100'),
        ]),
        gap,
        CompetencyChart('Profile competencies', vciProfileAxes, scores, scale: 2),
        gap,
        _section('STRENGTHS', _lines(doc.feedback?['strengths'], 'No strengths have been recorded.')),
        gap,
        _section('AREAS FOR IMPROVEMENT', _lines(doc.feedback?['improvements'], 'No recommendations have been recorded.')),
        if (doc.rounds != null) ...[
          gap,
          _section('INTERVIEW ROUNDS', [
            _VciEvalRow('Screening', (doc.rounds!['screening'] ?? '—').toString()),
            _VciEvalRow('Attendance', doc.rounds!['attended'] == true ? 'Recorded' : '—'),
            _VciEvalRow('Round 1', (doc.rounds!['round1'] ?? '—').toString()),
            _VciEvalRow('Round 2', (doc.rounds!['round2'] ?? '—').toString()),
          ]),
        ],
        const SizedBox(height: 18),
        OutlinedButton.icon(icon: const Icon(Icons.download), label: const Text('Download VCI PDF'),
            onPressed: () => downloadVci(context, doc)),
        for (var i = 0; i < history.length; i++)
          ExpansionTile(
            title: Text('Previous report · ${vciDate(history[i]['vciReleasedAt']?.toString())}'),
            children: [
              for (final entry in ((history[i]['report'] as Map)['scores'] as Map).entries)
                _VciMetaRow(entry.key.toString(), '${vciNumber(entry.value)} → ${vciNumber(scores[entry.key])}'),
              TextButton(onPressed: () => downloadVci(context, _document(history[i], history.length - i)),
                  child: const Text('Download previous PDF')),
            ],
          ),
        const SizedBox(height: 10),
        if (data['requested'] == true)
          VciRequestStatus(data)
        else if (reviewAfter != null && !reviewAfter.isAfter(DateTime.now())) ...[
          VciRequestStatus(data),
          requestButton,
        ] else
          Text(reviewAfter == null ? 'Reassessment date awaiting confirmation' : 'Reassessment available from ${vciDate(data['reviewAfter'].toString())}'),
        const SizedBox(height: 18),
        const VciMethodology(),
      ],
    );
  }

  Widget _heading(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(title, textAlign: TextAlign.center, style: VoltareTheme.brandSerif(fontSize: 19, letterSpacing: .2)),
      );

  Widget _section(String title, List<Widget> children) => _VciCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_VciSectionHeader(title), ...children]),
      );

  List<Widget> _lines(Object? text, String none) {
    final lines = vciLines(text);
    return [
      if (lines.isEmpty) Text(none, style: const TextStyle(color: VoltareColors.vciMutedText)),
      for (final line in lines) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(lines.length == 1 ? line : '•  $line')),
    ];
  }

  Widget _bar(String competency, String label, num? value, num max, {String? weight}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(children: [
          Row(children: [
            Expanded(child: Row(children: [
              Flexible(child: Text(label, style: VoltareTheme.brandSerif(fontSize: 14.5, color: VoltareColors.ink, letterSpacing: .1))),
              VciInfoButton(competency, label, value == null ? null : value * 10 / max),
            ])),
            if (weight != null) Text('$weight   ', style: const TextStyle(fontSize: 12, color: VoltareColors.vciMutedText)),
            Text('${vciNumber(value)} / $max', style: VoltareTheme.brandSerif(fontSize: 15, letterSpacing: .1)),
          ]),
          const SizedBox(height: 1),
          _VciGradientBar(fraction: value == null ? 0 : (value / max).clamp(0, 1).toDouble()),
        ]),
      );
}

/// Request progress in words a candidate can act on.
class VciRequestStatus extends StatelessWidget {
  const VciRequestStatus(this.data, {super.key});
  final Map data;

  @override
  Widget build(BuildContext context) {
    final status = data['requestStatus']?.toString();
    final requested = data['requested'] == true;
    final message = switch (status) {
      'Rejected' => 'Your last request was not approved. You can send a new request.',
      'Approved' when requested => 'Your request was approved. Your assessment is being prepared.',
      'Scheduled' when requested => 'Your assessment is scheduled. Recruitment will contact you with the details.',
      _ when requested => 'Your request is waiting for recruitment to review it.',
      _ => null,
    };
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Assessment request · ${status ?? 'Pending'}', style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(message),
        if (requested && data['requestedAt'] != null) Text('Requested ${vciDate(data['requestedAt'].toString())}'),
      ]),
    );
  }
}

class VciScoreRing extends StatelessWidget {
  const VciScoreRing(this.value, {super.key, required this.size});
  final num? value;
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 900),
        curve: Curves.easeOutCubic,
        tween: Tween(begin: 0, end: value == null ? 0 : (value! / 100).clamp(0, 1).toDouble()),
        builder: (_, progress, child) => SizedBox.square(
          dimension: size,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox.square(dimension: size - 10, child: CircularProgressIndicator(
                value: progress, strokeWidth: size / 13, strokeCap: StrokeCap.round,
                color: VoltareColors.maroon, backgroundColor: VoltareColors.vciBarTrack)),
            child!,
          ]),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(vciNumber(value), style: VoltareTheme.brandSerif(fontSize: size / 5, letterSpacing: 0)),
          const Text('/100', style: TextStyle(fontSize: 11, color: VoltareColors.vciMutedText)),
        ]),
      );
}
