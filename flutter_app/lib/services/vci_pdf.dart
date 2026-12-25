import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Shown instead of a recruiter's name on anything a candidate can open.
const vciEvaluator = 'Voltare Assessment Team';

const vciBehaviour = {
  'Professionalism': 'Professionalism & Workplace Readiness',
  'Communication': 'Communication',
  'Reasoning': 'Reasoning',
  'Aptitude': 'Aptitude',
  'Leadership': 'Leadership Skills',
};
const vciProfile = {
  'Skills': 'Skills & Technical Acumen',
  'Role Fit': 'Role Alignment & Match',
  'Academic': 'Academic Performance',
  'Projects': 'Project Work & Expertise',
  'Experience': 'Internship & Practical Exposure',
};
const vciProfileAxes = ['Skills', 'Academic', 'Projects', 'Experience', 'Role Fit'];

/// Up to two decimals without padding: 17, 17.6, 76.02. Missing stays missing.
String vciNumber(Object? value) => value is num
    ? value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')
    : '—';

String vciDate(String? iso) {
  final date = DateTime.tryParse(iso ?? '')?.toLocal();
  if (date == null) return '—';
  const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December'];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

String vciInitials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return 'V';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

List<String> vciLines(Object? text) => (text ?? '')
    .toString()
    .split('\n')
    .map((line) => line.replaceFirst(RegExp(r'^\s*[-•*]\s*'), '').trim())
    .where((line) => line.isNotEmpty)
    .toList();

String vciOutcome(Map? rounds) => switch (rounds?['round2']) {
      'Selected' => 'Selected after the final interview round.',
      'Rejected' => 'Not selected after the final interview round.',
      _ => 'Evaluation is pending a final review from the hiring panel.',
    };

/// One released assessment. [report] is the scorecard computed by the backend;
/// this file only lays it out and never derives or substitutes a score.
class VciDocument {
  const VciDocument({
    required this.candidateId,
    required this.report,
    this.details = const {},
    this.feedback,
    this.releasedAt,
    this.reportId = '',
    this.evaluations = 1,
  });

  final String candidateId;
  final Map report;
  final Map details;
  final Map? feedback;
  final String? releasedAt;
  final String reportId;
  final int evaluations;

  Map get scores => report['scores'] as Map? ?? const {};
  Map? get rounds => details['rounds'] as Map?;
  String detail(String key) {
    final value = (details[key] ?? '').toString().trim();
    return value.isEmpty ? '—' : value;
  }
}

const _maroon = PdfColor.fromInt(0xff7d1128);
const _dark = PdfColor.fromInt(0xff4a0e1d);
const _ink = PdfColor.fromInt(0xff1c1c1e);
const _grey = PdfColor.fromInt(0xff6b6878);
const _muted = PdfColor.fromInt(0xff9c8f87);
const _line = PdfColor.fromInt(0xffe9e4e0);
const _paper = PdfColor.fromInt(0xfff5f1ee);

/// Pages 1 and 2 of the Voltare candidate evaluation report.
Future<Uint8List> buildVciPdf(VciDocument doc, {DateTime? generatedAt}) async {
  // Not Future.wait: cached assets are SynchronousFutures, which it mishandles.
  final assets = <ByteData>[];
  for (final path in const [
    'assets/fonts/CormorantGaramond-Medium.ttf',
    'assets/fonts/CormorantGaramond-Bold.ttf',
    'assets/images/voltare_brand_logo.png',
    'assets/images/voltare_symbol.png',
  ]) {
    assets.add(await rootBundle.load(path));
  }
  final sheet = _Sheet(
    doc,
    pw.Font.ttf(assets[0]),
    pw.Font.ttf(assets[1]),
    pw.MemoryImage(assets[2].buffer.asUint8List()),
    pw.MemoryImage(assets[3].buffer.asUint8List()),
    (generatedAt ?? DateTime.now()).toIso8601String().split('T').first,
  );
  final pdf = pw.Document(title: 'Voltare VCI Report', author: 'Voltare');
  for (final page in [sheet.overall(), sheet.role()]) {
    pdf.addPage(pw.Page(
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(24, 20, 24, 20),
        buildBackground: (_) =>
            pw.FullPage(ignoreMargins: true, child: pw.Container(color: _paper)),
      ),
      build: (_) => page,
    ));
  }
  return pdf.save();
}

class _Sheet {
  _Sheet(this.doc, this.medium, this.bold, this.logo, this.symbol, this.today);
  final VciDocument doc;
  final pw.Font medium, bold;
  final pw.ImageProvider logo, symbol;
  final String today;

  /// The embedded faces cover Latin text; anything else would abort the export.
  static String _safe(String text) => String.fromCharCodes(text.runes.map((c) =>
      c == 0x20 || (c > 0x20 && c < 0x7f) || (c >= 0xa0 && c <= 0x17f) ||
              const [0x2013, 0x2014, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022].contains(c)
          ? c
          : c == 0x0a || c == 0x0d || c == 0x09 ? 0x20 : 0x3f));

  pw.Widget text(String value, double size,
          {PdfColor color = _ink, bool strong = false, pw.TextAlign? align, double spacing = 0, int? lines}) =>
      pw.Text(_safe(value),
          textAlign: align,
          maxLines: lines,
          style: pw.TextStyle(font: strong ? bold : medium, fontSize: size, color: color, letterSpacing: spacing));

  pw.Widget card(String title, pw.Widget child, {double? height}) => pw.Container(
        height: height,
        width: double.infinity,
        padding: const pw.EdgeInsets.fromLTRB(10.5, 11, 10.5, 10),
        decoration: pw.BoxDecoration(color: PdfColors.white, border: pw.Border.all(color: _line, width: .75)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(title, style: pw.TextStyle(font: pw.Font.timesBold(), fontSize: 8.2, color: _maroon, letterSpacing: .75)),
          pw.SizedBox(height: 6),
          pw.Container(height: .75, color: _line),
          pw.SizedBox(height: 6),
          height == null ? child : pw.Expanded(child: child),
        ]),
      );

  pw.Widget header(pw.Widget image, String title, String subtitle, Map<String, String> meta) =>
      pw.Column(children: [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(width: 165, child: pw.Align(alignment: pw.Alignment.topLeft, child: image)),
          pw.Expanded(child: pw.Column(children: [
            pw.SizedBox(height: 3),
            text(title, 11.8, color: _maroon, strong: true, align: pw.TextAlign.center),
            pw.SizedBox(height: 4),
            text(subtitle, 7.5, color: _muted, align: pw.TextAlign.center),
          ])),
          pw.SizedBox(width: 165, child: pw.Column(children: [
            for (final item in meta.entries)
              pw.Padding(padding: const pw.EdgeInsets.only(bottom: 2.4), child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Expanded(child: text(item.key, 6.8, color: _muted, align: pw.TextAlign.right)),
                pw.SizedBox(width: 10),
                pw.SizedBox(width: 104, child: text(item.value, 7.3, strong: true, align: pw.TextAlign.right, lines: 3)),
              ])),
          ])),
        ]),
        pw.SizedBox(height: 6),
        pw.Container(height: 1.5, color: _maroon),
        pw.SizedBox(height: 11),
      ]);

  pw.Widget badge(double size) => pw.Container(
        width: size, height: size, alignment: pw.Alignment.center,
        decoration: pw.BoxDecoration(color: _maroon, borderRadius: pw.BorderRadius.circular(8)),
        child: text(vciInitials(doc.detail('name')), 10.5, color: PdfColors.white),
      );

  pw.Widget pair(String label, String value, double labelWidth, {double size = 6.8, double gap = 5}) => pw.Padding(
        padding: pw.EdgeInsets.only(bottom: gap),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(width: labelWidth, child: text(label, size - .6, color: _muted)),
          pw.Expanded(child: text(value, size + .2, strong: true, lines: 2)),
        ]),
      );

  pw.Widget bar(num? value, num max, {double height = 4.5}) => pw.LayoutBuilder(builder: (_, box) {
        final width = box!.maxWidth, part = value == null ? 0.0 : (value / max).clamp(0, 1).toDouble();
        return pw.Stack(children: [
          pw.Container(width: width, height: height, decoration: pw.BoxDecoration(color: _line, borderRadius: pw.BorderRadius.circular(3))),
          if (part > 0)
            pw.Container(width: width * part, height: height, decoration: pw.BoxDecoration(
                color: part >= .8 ? _dark : _maroon, borderRadius: pw.BorderRadius.circular(3))),
        ]);
      });

  pw.Widget ring(num? value, double size, double stroke, double font) => pw.SizedBox(
        width: size, height: size,
        child: pw.Stack(alignment: pw.Alignment.center, children: [
          pw.SizedBox(width: size, height: size, child: pw.CircularProgressIndicator(
              value: value == null ? 0 : (value / 100).clamp(0, 1).toDouble(),
              strokeWidth: stroke, color: _maroon, backgroundColor: _line)),
          pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
            text(vciNumber(value), font, color: _maroon, strong: true),
            text('/100', font * .35 + 1, color: _muted),
          ]),
        ]),
      );

  pw.Widget radar(List<String> axes) {
    const width = 262.0, height = 172.0, radius = 66.0;
    const center = PdfPoint(width / 2 - 8, height / 2 - 6);
    PdfPoint at(int i, double r) {
      final angle = math.pi / 2 - i * 2 * math.pi / 5;
      return PdfPoint(center.x + math.cos(angle) * r, center.y + math.sin(angle) * r);
    }
    void trace(PdfGraphics g, double Function(int) r) {
      for (var i = 0; i < 5; i++) {
        final p = at(i, r(i));
        i == 0 ? g.moveTo(p.x, p.y) : g.lineTo(p.x, p.y);
      }
      g.closePath();
    }
    final marks = [for (final axis in axes) doc.scores[axis] as num?];
    if (marks.contains(null)) return pw.Center(child: text('Not all five scores were recorded.', 8.2, color: _muted));
    return pw.Center(child: pw.SizedBox(width: width, height: height, child: pw.Stack(children: [
      pw.CustomPaint(size: const PdfPoint(width, height), painter: (g, _) {
        g..setStrokeColor(_line)..setLineWidth(.75);
        for (var n = 1; n <= 4; n++) {
          trace(g, (_) => radius * n / 4);
          g.strokePath();
        }
        for (var i = 0; i < 5; i++) {
          final p = at(i, radius);
          g..drawLine(center.x, center.y, p.x, p.y)..strokePath();
        }
        double score(int i) => radius * (marks[i]! / 10).clamp(0, 1);
        g..saveContext()..setGraphicState(const PdfGraphicState(opacity: .15))..setFillColor(_maroon);
        trace(g, score);
        g..fillPath()..restoreContext()..setStrokeColor(_maroon)..setLineWidth(1.5);
        trace(g, score);
        g.strokePath();
      }),
      for (var i = 0; i < 5; i++)
        pw.Positioned(
          left: at(i, radius).x + const [-45.0, 5.0, 3.0, -81.0, -83.0][i],
          top: height - at(i, radius).y + const [-16.0, -10.0, 0.0, 0.0, -10.0][i],
          child: pw.SizedBox(width: i == 0 ? 90 : 78, child: text(axes[i], 10, color: _grey,
              align: i == 0 ? pw.TextAlign.center : i < 3 ? pw.TextAlign.left : pw.TextAlign.right)),
        ),
    ])));
  }

  pw.Widget footer(String left, int page) => pw.Column(children: [
        pw.Container(height: .75, color: _line),
        pw.SizedBox(height: 7),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          text(left, 6.8, color: _grey),
          text('Voltare ATS · $today · Page $page of 2', 6.8, color: _muted),
        ]),
      ]);

  pw.Widget overall() {
    final r = doc.report;
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      header(pw.Image(logo, width: 62), 'Overall Candidate Performance Report', 'Consolidated Candidate Assessment', {
        'Candidate': doc.detail('name'), 'Candidate ID': doc.candidateId,
        'Evaluations': '${doc.evaluations}', 'Latest Evaluation': vciDate(doc.releasedAt),
      }),
      card('CANDIDATE PROFILE SUMMARY', height: 95, pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        badge(39),
        pw.SizedBox(width: 13),
        pw.Expanded(flex: 19, child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          text(doc.detail('name'), 10.5, strong: true, lines: 2),
          pw.SizedBox(height: 4),
          text('Candidate ID · ${doc.candidateId}', 6.8, color: _muted, lines: 2),
        ])),
        pw.SizedBox(width: 10),
        pw.Expanded(flex: 14, child: pw.Column(children: [
          for (final item in const {'COLLEGE': 'college', 'DEPARTMENT': 'department', 'DEGREE': 'degree'}.entries)
            pair(item.key, doc.detail(item.value), 54),
        ])),
        pw.SizedBox(width: 8),
        pw.SizedBox(width: 118, child: pw.Column(children: [
          pair('CORE SCORE', '${vciNumber(r['core'])}/50', 62, gap: 3.5),
          pair('ASSESSMENT TEST', '${vciNumber(r['test'])}/50', 62, gap: 3.5),
          pair('OVERALL SCORE', '${vciNumber(r['aggregate'])}/100', 62, gap: 3.5),
          pair('FINAL SCORE', '${vciNumber(r['final'])}/100', 62, gap: 3.5),
        ])),
      ])),
      pw.SizedBox(height: 7),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.SizedBox(width: 121, child: card('AGGREGATE SCORE', height: 229, pw.Column(children: [
          pw.SizedBox(height: 14),
          ring(r['aggregate'] as num?, 85, 7, 19.7),
          pw.SizedBox(height: 13),
          text('Based on ${doc.evaluations} candidate evaluation${doc.evaluations == 1 ? '' : 's'}', 8.2, color: _grey, align: pw.TextAlign.center),
        ]))),
        pw.SizedBox(width: 7),
        pw.Expanded(child: card('SKILL & BEHAVIOURAL COMPETENCY CHART', height: 229, radar(vciBehaviour.keys.toList()))),
      ]),
      pw.SizedBox(height: 7),
      card('COMPETENCY BREAKDOWN', height: 132, pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        for (final item in vciBehaviour.entries) ...[
          if (item.key != 'Professionalism') pw.SizedBox(width: 8),
          pw.Expanded(child: pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            decoration: pw.BoxDecoration(color: _paper, border: pw.Border.all(color: _line, width: .75)),
            child: pw.Column(children: [
              text(item.value, 9, color: _grey, align: pw.TextAlign.center),
              pw.Spacer(),
              text((doc.scores[item.key] as num?)?.toStringAsFixed(1) ?? '—', 13.1, color: _maroon, strong: true),
              text('/10', 6, color: _muted),
              pw.SizedBox(height: 6),
              bar(doc.scores[item.key] as num?, 10),
            ]),
          )),
        ],
      ])),
      pw.SizedBox(height: 7),
      card('LATEST INTERVIEW EVALUATION', pw.Column(children: [
        pair('Evaluator', vciEvaluator, 83, size: 7.4, gap: 7),
        pair('Evaluation Date', vciDate(doc.releasedAt), 83, size: 7.4, gap: 7),
        pair('Evaluation ID', doc.reportId.isEmpty ? '—' : doc.reportId, 83, size: 7.4, gap: 3),
      ])),
      pw.SizedBox(height: 7),
      card('EVALUATOR REMARKS', text(
          vciLines(doc.feedback?['remarks']).isEmpty ? 'No evaluator remarks have been recorded.' : vciLines(doc.feedback?['remarks']).join(' '),
          7.5, color: _grey, lines: 14)),
      pw.Spacer(),
      footer('Voltare Candidate Evaluation Framework · Confidential', 1),
    ]);
  }

  pw.Widget bullets(Object? value, PdfColor color, String none) {
    final all = vciLines(value);
    final lines = all.length > 8 ? [...all.take(7), all.skip(7).join(' · ')] : all;
    if (lines.isEmpty) return text(none, 7.5, color: _muted);
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      for (final line in lines)
        pw.Padding(padding: const pw.EdgeInsets.only(bottom: 7), child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Container(width: 3.6, height: 3.6, margin: const pw.EdgeInsets.only(top: 3, right: 5.5),
              decoration: pw.BoxDecoration(color: color, shape: pw.BoxShape.circle)),
          pw.Expanded(child: text(line, 7.5, color: _grey)),
        ])),
    ]);
  }

  pw.Widget role() {
    final composite = doc.report['composite'] as num?, rounds = doc.rounds;
    final position = doc.detail('position');
    pw.Widget columns(pw.Widget left, pw.Widget right) => pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [pw.Expanded(child: left), pw.SizedBox(width: 7), pw.Expanded(child: right)]);
    pw.Widget round(String label, Object? value) => pw.Padding(padding: const pw.EdgeInsets.only(bottom: 4), child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          text(label, 6.8, strong: true),
          pw.Container(padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: pw.BoxDecoration(color: const PdfColor.fromInt(0xfff3f4f6), borderRadius: pw.BorderRadius.circular(2)),
              child: text((value ?? '—').toString(), 6, color: _grey)),
        ]));
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      header(pw.Container(
          // The emblem artwork is white, so it needs the brand colour behind it.
          width: 34, height: 34, padding: const pw.EdgeInsets.all(5),
          decoration: pw.BoxDecoration(color: _maroon, borderRadius: pw.BorderRadius.circular(7)),
          child: pw.Image(symbol)), 'Role / Application Performance Report', 'Confidential — Candidate Copy', {
        'Report ID': doc.candidateId, 'Recruiter': vciEvaluator, 'Evaluation Date': vciDate(doc.releasedAt),
        'Position': position, 'Final Score': '${vciNumber(doc.report['final'])}/100',
      }),
      columns(
        card('CANDIDATE INFORMATION', height: 115, pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          badge(36),
          pw.SizedBox(width: 8),
          pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            text(doc.detail('name'), 9.2, strong: true, lines: 1),
            pw.SizedBox(height: 3),
            text(position, 8.2, color: _muted, lines: 1),
            pw.SizedBox(height: 6),
            for (final item in const {'COLLEGE': 'college', 'DEPARTMENT': 'department', 'DEGREE': 'degree'}.entries)
              pair(item.key, doc.detail(item.value), 54, size: 7.3, gap: 3),
          ])),
        ])),
        card('OVERALL ASSESSMENT', height: 115, pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
          ring(composite, 52, 4.5, 13.1),
          pw.SizedBox(width: 13),
          pw.Expanded(child: text(vciOutcome(rounds), 7.5, color: _grey)),
        ])),
      ),
      pw.SizedBox(height: 7),
      columns(
        card('PERFORMANCE SUMMARY', height: 229, pw.Column(children: [
          pw.Row(children: [
            pw.Expanded(child: text('DIMENSION', 6.8, color: _muted, spacing: .5)),
            pw.SizedBox(width: 25, child: text('WT.', 6.8, color: _muted, spacing: .5)),
            pw.SizedBox(width: 109, child: text('SCORE', 6.8, color: _muted, spacing: .5)),
          ]),
          pw.SizedBox(height: 5),
          for (final item in vciProfile.entries) ...[
            pw.Container(height: .75, color: _line),
            pw.SizedBox(height: 23, child: pw.Row(children: [
              pw.Expanded(child: text(item.value, 7.5, strong: true)),
              pw.SizedBox(width: 25, child: text('20%', 6.8, color: _muted)),
              pw.SizedBox(width: 73, child: bar(doc.scores[item.key] as num?, 10, height: 4)),
              pw.SizedBox(width: 36, child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
                text(vciNumber(doc.scores[item.key] is num ? (doc.scores[item.key] as num) * 2 : null), 8.2, color: _maroon, strong: true),
                text(' /20', 6.8, color: _muted),
              ])),
            ])),
          ],
          pw.SizedBox(height: 5),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            decoration: pw.BoxDecoration(color: _paper, border: pw.Border.all(color: _line, width: .75), borderRadius: pw.BorderRadius.circular(8)),
            child: pw.Row(children: [
              pw.Expanded(child: text('Weighted Composite Score', 7.5, strong: true)),
              text(vciNumber(composite), 10.5, color: _maroon, strong: true),
              text(' /100', 6.8, color: _muted),
            ]),
          ),
        ])),
        card('PROFILE BASED COMPETENCY CHART', height: 229, radar(vciProfileAxes)),
      ),
      pw.SizedBox(height: 7),
      // Long feedback shrinks to fit: it must never fall off the page.
      pw.Expanded(child: pw.FittedBox(fit: pw.BoxFit.scaleDown, alignment: pw.Alignment.topCenter,
          child: pw.SizedBox(width: PdfPageFormat.a4.width - 48, child: columns(
        card('STRENGTHS', bullets(doc.feedback?['strengths'], _maroon, 'No strengths have been recorded.')),
        card('AREAS FOR IMPROVEMENT', pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          bullets(doc.feedback?['improvements'], const PdfColor.fromInt(0xffb87333), 'No recommendations have been recorded.'),
          pw.SizedBox(height: 6),
          pw.Container(height: .75, color: _line),
          pw.SizedBox(height: 6),
          text('INTERVIEW ROUNDS', 6.8, color: _muted, spacing: .3),
          pw.SizedBox(height: 5),
          round('Screening Decision', rounds?['screening']),
          round('Interview Attendance', rounds?['attended'] == true ? 'Recorded' : null),
          round('Round 1', rounds?['round1']),
          round('Round 2', rounds?['round2']),
        ])),
      )))),
      pw.SizedBox(height: 6),
      footer('Generated by Voltare ATS · ${doc.candidateId}', 2),
    ]);
  }
}
