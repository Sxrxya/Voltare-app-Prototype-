import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/competency_chart.dart';
import 'package:voltare_app/screens/portal_panels.dart';
import 'package:voltare_app/screens/vci_report_view.dart';

import 'support/fake_api.dart';

const names = ['Professionalism', 'Communication', 'Reasoning', 'Aptitude', 'Leadership', 'Skills', 'Academic', 'Projects', 'Experience', 'Role Fit'];
const scores = {'Professionalism': 5.5, 'Communication': 6.5, 'Reasoning': 6.67, 'Aptitude': 6.5, 'Leadership': 5,
  'Skills': 8.8, 'Academic': 8.5, 'Projects': 5.5, 'Experience': 6, 'Role Fit': 6.2};
const report = {'scores': scores, 'core': 30.17, 'test': 45.85, 'aggregate': 76.02, 'composite': 70, 'final': 75.78,
  'assessment': 36.68, 'weightedMatrix': 39.1, 'matrix': 65.17};
const candidate = AuthUser(id: 'u1', email: 'a@example.com', role: UserRole.candidate, fullName: 'App Name', phone: '');

void main() {
  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);

  Future<void> size(WidgetTester tester, Size value) async {
    tester.view
      ..physicalSize = value
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('released report shows real scores for both pages on a narrow phone', (tester) async {
    await size(tester, const Size(360, 6000));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LiveVciReport(
      user: candidate, requestButton: Text('REQUEST'),
      data: {'candidateId': '2026-SIST-B2-B.Tech-NA-4444', 'report': report, 'releasedAt': '2026-11-06T06:00:00.000Z',
        'reportId': 'recREPORT', 'reviewAfter': '2099-01-01T00:00:00.000Z', 'requested': false, 'requestStatus': 'Completed',
        'details': {'name': 'Record Name', 'college': 'Record College', 'position': 'Data Analyst',
          'rounds': {'screening': 'Selected', 'attended': true}},
        'feedback': {'remarks': 'Clear', 'strengths': 'SQL\nPython', 'improvements': ''},
        'history': [{'reportId': 'recOLD', 'vciReleasedAt': '2026-06-01T00:00:00.000Z', 'report': report, 'feedback': null}]},
    ))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final text in ['Record Name', 'Record College', '2026-SIST-B2-B.Tech-NA-4444', '30.17', '45.85', '76.02', '75.78',
      'recREPORT', 'Voltare Assessment Team', 'Data Analyst', '17.6 / 20', '•  SQL', 'Recorded', 'Based on 2 candidate evaluations',
      'No recommendations have been recorded.', 'Previous report · 1 June 2026']) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(find.byType(CompetencyChart), findsNWidgets(2));
    expect(find.text('REQUEST'), findsNothing);
    expect(find.textContaining('Reassessment available from'), findsOneWidget);
  });

  testWidgets('request status explains each state', (tester) async {
    for (final (status, requested, expected) in [('Pending', true, 'waiting for recruitment'), ('Approved', true, 'was approved'),
      ('Scheduled', true, 'is scheduled'), ('Rejected', false, 'can send a new request')]) {
      await tester.pumpWidget(MaterialApp(home: VciRequestStatus({'requestStatus': status, 'requested': requested})));
      expect(find.textContaining(expected), findsOneWidget, reason: status);
    }
    await tester.pumpWidget(const MaterialApp(home: VciRequestStatus({'requestStatus': 'Completed', 'requested': false})));
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('admin queue opens the assessment form, saves a draft, calculates and releases', (tester) async {
    await size(tester, const Size(1200, 1600));
    var items = <Map<String, Object?>>[{'uid': 'u1', 'name': 'Record Name', 'email': 'a@example.com', 'candidateId': 'ID-1', 'type': 'Initial',
      'status': 'Pending', 'requestedAt': '2026-12-20T06:00:00.000Z', 'draft': {'scores': {'Skills': 8.8}, 'assessment': null, 'warnings': '',
        'feedback': {'remarks': 'From draft', 'strengths': '', 'improvements': ''}}}];
    final api = FakeApi((r) => r.method == 'GET' ? (200, {'items': items, 'scoreFields': names,
      'closed': [{'uid': 'u2', 'name': 'Old Person', 'email': 'b@example.com', 'candidateId': 'ID-2', 'status': 'Rejected', 'requestedAt': '2026-11-01T06:00:00.000Z'}]}) : (200, {'saved': true}));
    await tester.pumpWidget(ProviderScope(overrides: [dioClientProvider.overrideWithValue(api.client())],
        child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: PortalPanel('admin/reviews'))))));
    await tester.pumpAndSettle();
    expect(find.text('Record Name'), findsOneWidget);
    expect(find.textContaining('a@example.com\nID-1\nRequested 20 December 2026 · Pending · Draft saved'), findsOneWidget);
    await tester.tap(find.text('Completed and rejected'));
    await tester.pumpAndSettle();
    expect(find.text('Old Person'), findsOneWidget);

    // A request made while the page is open appears without a refresh.
    items = [...items, {'uid': 'u3', 'name': 'New Arrival', 'email': 'c@example.com', 'candidateId': 'ID-3', 'type': 'Initial', 'status': 'Pending', 'requestedAt': '2026-12-25T06:00:00.000Z'}];
    await tester.pump(const Duration(seconds: 31));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('New Arrival'), findsOneWidget);

    Future<void> open() async {
      await tester.tap(find.text('Record Name'));
      await tester.pumpAndSettle();
    }
    Finder field(String label) => find.widgetWithText(TextField, label);
    FilledButton release() => tester.widget(find.widgetWithText(FilledButton, 'Save and release'));
    await open();
    expect(find.text('From draft'), findsOneWidget);
    expect(find.text('8.8'), findsOneWidget);
    expect(release().onPressed, isNull);
    await tester.enterText(field('Aptitude / 10'), '11');
    await tester.pump();
    expect(find.text('Enter 0 to 10'), findsOneWidget);
    await tester.enterText(field('Aptitude / 10'), '6.5');
    await tester.pump();
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    final draft = api.sent('PUT', '/api/admin/reviews/u1/draft').single.data as Map;
    expect((draft['scores'] as Map)['Aptitude'], 6.5);
    expect((draft['scores'] as Map)['Leadership'], isNull);

    await open();
    for (final entry in scores.entries) {
      await tester.enterText(field('${entry.key} / 10'), '${entry.value}');
    }
    await tester.enterText(field('Assessment Score (Max 40)'), '36.68');
    await tester.enterText(field('Strengths (one per line)'), 'SQL');
    await tester.pump();
    expect(find.textContaining('Overall Score  65.17 / 100   ·   Final Score  75.78 / 100'), findsOneWidget);
    await tester.tap(find.text('Save and release'));
    await tester.pumpAndSettle();
    final sent = api.sent('POST', '/api/admin/reviews/u1/complete').single.data as Map;
    expect(sent['scores'], scores);
    expect(sent['assessment'], 36.68);
    expect(sent['requestedAt'], '2026-12-20T06:00:00.000Z');
    expect((sent['feedback'] as Map)['strengths'], 'SQL');
    expect(find.text('Save and release'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
