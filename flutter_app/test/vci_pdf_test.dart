import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voltare_app/services/vci_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  VciDocument sample({Map? feedback, String name = 'Sample Candidate'}) => VciDocument(
        candidateId: '2026-TEST-B1-B.Tech-NA-0001',
        report: const {
          'scores': {'Professionalism': 5.5, 'Communication': 6.5, 'Reasoning': 6.67, 'Aptitude': 6.5, 'Leadership': 5,
            'Skills': 8.8, 'Role Fit': 6.2, 'Academic': 8.5, 'Projects': 5.5, 'Experience': 6},
          'core': 30.17, 'test': 45.85, 'aggregate': 76.02, 'composite': 70, 'final': 75.78,
        },
        details: {'name': name, 'college': 'Example College Of Technology', 'department': 'Information Technology',
          'degree': 'B.Tech', 'position': 'Junior Payment Infrastructure Developer',
          'rounds': const {'screening': 'Selected', 'round1': null, 'round2': null, 'attended': true}},
        feedback: feedback, releasedAt: '2026-11-06T06:00:00.000Z', reportId: 'recTESTreport0001',
      );

  test('formats scores and dates without inventing values', () {
    expect(vciNumber(17), '17');
    expect(vciNumber(17.60), '17.6');
    expect(vciNumber(76.02), '76.02');
    expect(vciNumber(100), '100');
    expect(vciNumber(null), '—');
    expect(vciDate(null), '—');
    expect(vciLines('- One\n\n• Two'), ['One', 'Two']);
    expect(vciInitials('Shruti P'), 'SP');
  });

  test('builds exactly two pages for full, empty and awkward content', () async {
    final full = await buildVciPdf(sample(feedback: const {'remarks': 'Clear communicator.',
      'strengths': 'Solid academic foundation\nStrong technical skills', 'improvements': 'Limited project depth — broaden it'}),
      generatedAt: DateTime(2026, 11, 13));
    final long = List.filled(107, 'thirteen chars').join(' ');
    final outputs = [full, await buildVciPdf(sample(name: 'தமிழ் Name')),
      await buildVciPdf(sample(feedback: {'remarks': long, 'strengths': long, 'improvements': List.filled(400, 'a').join('\n')})),
      await buildVciPdf(const VciDocument(candidateId: 'x', report: {'scores': {'Skills': 8}}))];
    for (final bytes in outputs) {
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(RegExp(r'/Type\s*/Page\b(?!s)').allMatches(String.fromCharCodes(bytes)).length, 2);
    }
    final out = Platform.environment['VCI_PDF_OUT'];
    if (out != null) {
      File('$out/new.pdf').writeAsBytesSync(full);
      File('$out/long.pdf').writeAsBytesSync(outputs[2]);
    }
  });
}
