import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/screens/vci_report_view.dart';
import 'package:voltare_app/services/vci_guide.dart';
import 'package:voltare_app/services/vci_pdf.dart';

const _user = AuthUser(id: 'c', email: 'c@example.com', role: UserRole.candidate, fullName: 'Candidate');
const _data = {'candidateId': '2026-SIST-B2-BTK-IT-4444', 'reportId': 'rec1', 'requested': false, 'releasedAt': '2026-12-01T00:00:00.000Z', 'report': {
  'scores': {'Professionalism': 7.95, 'Communication': 8, 'Reasoning': 5.99, 'Aptitude': 3.9, 'Leadership': 4, 'Skills': 8.8, 'Academic': 6.9, 'Projects': 5.5, 'Experience': 9, 'Role Fit': 2.99},
  'core': 29.84, 'test': 40, 'aggregate': 69.84, 'composite': 66.38, 'final': 71, 'assessment': 32, 'weightedMatrix': 39}};

void main() {
  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);

  test('decimal scores fall in one band, by its lower limit', () {
    for (final (key, score, band) in [
      ('Communication', 10, 'Excellent'), ('Communication', 8, 'Excellent'), ('Communication', 7.99, 'Proficient'), ('Communication', 6, 'Proficient'), ('Communication', 5.95, 'Developing'),
      ('Communication', 3.99, 'Weak'), ('Communication', 0, 'Weak'), ('Skills', 9, 'Exceptional'), ('Skills', 8.99, 'Proficient'), ('Skills', 5.5, 'Developing'), ('Skills', 2.5, 'Insufficient'),
      ('Academic', 8.5, 'Good'), ('Academic', 7, 'Good'), ('Academic', 6.9, 'Average'), ('Academic', 4.9, 'Below Par'), ('Role Fit', 6, 'Strong'), ('Experience', 9.2, 'Extensive'), ('Projects', 3, 'Basic'),
    ]) {
      expect(vciGuides[key]!.bandFor(score)!.name, band, reason: '$key $score');
    }
    expect(vciGuides['Skills']!.bandFor(null), isNull);
    expect(vciGuides['Skills']!.bandFor(11), isNull);
    expect(vciGuides.keys.toSet(), {...vciBehaviour.keys, ...vciProfile.keys});
    expect(vciGuides['Academic']!.bands.map((b) => b.range), ['9–10', '7–8.9', '5–6.9', '0–4.9']);
    expect(vciGuides['Skills']!.bands.map((b) => b.range), ['9–10', '6–8.9', '3–5.9', '0–2.9']);
  });

  test('nothing internal is shown to candidates', () {
    final all = [for (final (a, b) in vciMethodology) '$a $b', for (final g in vciGuides.values) ...[g.definition, ...g.assessed, for (final b in g.bands) b.note ?? '']].join(' ').toLowerCase();
    for (final word in ['fast-track', 'reject', 'capable', 'internal', 'panel', 'recruiter', 'evaluator']) {
      expect(all, isNot(contains(word)), reason: word);
    }
  });

  for (final size in const [Size(360, 740), Size(1200, 900)]) {
    testWidgets('each competency explains itself at $size', (tester) async {
      tester.view..physicalSize = size..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: VoltareTheme.buildTheme(), home: const Scaffold(body: LiveVciReport(data: _data, user: _user, requestButton: SizedBox()))));
      await tester.pumpAndSettle();
      for (final MapEntry(:key, value: label) in {...vciBehaviour, ...vciProfile}.entries) {
        final button = find.byTooltip('About $label');
        await tester.scrollUntilVisible(button, 200, scrollable: find.byType(Scrollable).first);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(40));
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.byType(size.width < 700 ? BottomSheet : Dialog), findsOneWidget);
        final score = (_data['report'] as Map)['scores'][key] as num;
        expect(find.text('${vciNumber(score)} / 10'), findsWidgets, reason: label);
        if (vciProfile.containsKey(key)) expect(find.text('${vciNumber(score * 2)} / 20'), findsWidgets, reason: label);
        expect(find.text('You'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
      }
      final more = find.text('Understanding Your VCI Report');
      await tester.scrollUntilVisible(more, 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('No guarantee of employment'), findsNothing);
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('No guarantee of employment', skipOffstage: false), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
