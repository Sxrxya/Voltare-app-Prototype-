import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/recruitment_admin_panel.dart';

import 'support/fake_api.dart';

Map<String, Object?> _row(int number, {String decision = ''}) => {
      'applicationId': 'recAPP$number', 'applicationNumber': number, 'linked': true,
      'jobTitleSnapshot': 'Data Analyst', 'candidateName': 'Person $number', 'candidateEmail': 'p$number@example.com',
      'stage': 'Screening', 'decision': decision, 'results': {'screening': decision}, 'applicationStatus': decision == 'Selected' ? 'Shortlisted' : 'Under Review', 'submittedAt': '2026-12-25T06:00:00.000Z',
    };

void main() {
  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);

  testWidgets('admin sees submitted applications in server order and can page to older ones', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeApi((r) => (200, r.queryParameters['offset'] == 0
        ? {'items': [_row(31), _row(30, decision: 'Selected')], 'nextOffset': 25, 'stages': ['Screening']}
        : {'items': [_row(5)], 'nextOffset': null, 'stages': ['Screening']}));
    await tester.pumpWidget(ProviderScope(
      overrides: [dioClientProvider.overrideWithValue(api.client())],
      child: const MaterialApp(home: Scaffold(body: RecruitmentAdminPanel())),
    ));
    await tester.pumpAndSettle();

    expect(find.text('p31@example.com\n#31 · Submitted 25 Dec 2026 · Screening\nCandidate sees: Under Review'), findsOneWidget);
    expect(find.text('p30@example.com\n#30 · Submitted 25 Dec 2026 · Screening · Selected\nCandidate sees: Shortlisted'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Data Analyst · Person 31')).dy,
        lessThan(tester.getTopLeft(find.text('Data Analyst · Person 30')).dy));

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(api.calls.last.queryParameters['offset'], 25);
    expect(find.text('Data Analyst · Person 5'), findsOneWidget);
    expect(find.text('Data Analyst · Person 31'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin saves a selection decision and sees the status the candidate will see', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var saved = '';
    final api = FakeApi((r) {
      if (r.method == 'PATCH') {
        saved = (r.data as Map)['result'] as String;
        return (200, {'changed': true});
      }
      return (200, {'items': [_row(31, decision: saved)], 'nextOffset': null, 'stages': ['Screening'],
        'decisions': {'screening': ['Selected', 'BackUp', 'Rejected'], 'round1': ['Selected', 'Rejected'], 'round2': ['Selected', 'Rejected']}});
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [dioClientProvider.overrideWithValue(api.client())],
      child: const MaterialApp(home: Scaffold(body: RecruitmentAdminPanel())),
    ));
    await tester.pumpAndSettle();
    Future<void> openDialog() async {
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set selection decision'));
      // The list behind shows an endless progress bar while the dialog is open.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await openDialog();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save decision')).onPressed, isNull,
        reason: 'nothing has changed yet');
    await tester.tap(find.text('Round 1 Result'));
    await tester.pump();
    expect(find.text('BackUp'), findsNothing, reason: 'Teable has no BackUp option for rounds');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.method == 'PATCH'), isEmpty);

    await openDialog();
    await tester.tap(find.text('Selected'));
    await tester.pump();
    await tester.tap(find.text('Save decision'));
    await tester.pumpAndSettle();
    final sent = api.sent('PATCH', '/api/admin/applications/recAPP31/decision').single;
    expect(sent.data, {'round': 'screening', 'result': 'Selected', 'previous': ''});
    expect(find.textContaining('Candidate sees: Shortlisted'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
