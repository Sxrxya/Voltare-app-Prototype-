import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/recruiter_applications.dart';

import 'support/fake_api.dart';

void main() {
  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);

  Future<FakeApi> open(WidgetTester tester, FakeReply Function(dynamic request) reply) async {
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeApi(reply);
    await tester.pumpWidget(ProviderScope(
      overrides: [dioClientProvider.overrideWithValue(api.client())],
      child: const MaterialApp(home: Scaffold(body: RecruiterApplications())),
    ));
    await tester.pumpAndSettle();
    return api;
  }

  Map<String, Object?> page(String stage) => {
        'items': [{'applicationId': 'recAPP1', 'candidateName': 'A Person', 'jobTitleSnapshot': 'Data Analyst', 'companyNameSnapshot': 'Acme',
          'stage': stage, 'applicationStatus': stage == 'Round 1' ? 'Shortlisted' : 'Submitted', 'submittedAt': '2026-12-25T06:00:00.000Z'}],
        'stages': ['Screening', 'Round 1', 'Round 2'], 'nextOffset': null,
      };

  Future<void> choose(WidgetTester tester, String stage) async {
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Interview Scheduled'), findsNothing, reason: 'only stages that exist in Teable');
    await tester.tap(find.text(stage).last);
    await tester.pumpAndSettle();
  }

  testWidgets('recruiter moves an assigned application and sees the saved stage', (tester) async {
    var stage = '';
    final api = await open(tester, (r) {
      if (r.method == 'PATCH') {
        stage = (r.data as Map)['stage'] as String;
        return (200, {'stage': stage, 'changed': true});
      }
      return (200, page(stage));
    });
    expect(find.text('Not set'), findsOneWidget);
    await choose(tester, 'Round 1');
    expect(api.sent('PATCH', '/api/recruiter/applications/recAPP1/stage').single.data, {'stage': 'Round 1', 'previous': ''});
    expect(find.text('Stage saved: Round 1'), findsOneWidget);
    expect(find.text('Shortlisted'), findsOneWidget);
    expect(find.text('Round 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refused change explains why and shows the real stage again', (tester) async {
    await open(tester, (r) => r.method == 'PATCH'
        ? (409, {'message': 'The stage was changed by someone else. Refresh and try again.'})
        : (200, page('Screening')));
    await choose(tester, 'Round 2');
    expect(find.textContaining('changed by someone else'), findsOneWidget);
    expect(find.text('Screening'), findsOneWidget);
    expect(find.text('Round 2'), findsNothing);
  });

  testWidgets('a refused list shows the reason instead of looking empty', (tester) async {
    await open(tester, (_) => (403, {'message': 'Multi-factor authentication is required for this account.'}));
    expect(find.textContaining('Multi-factor authentication'), findsOneWidget);
    expect(find.text('No applications assigned to you'), findsNothing);
  });
}
