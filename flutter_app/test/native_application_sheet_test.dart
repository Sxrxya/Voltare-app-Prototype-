// The sheet talks to the backend only outside demo mode. Run this file with:
//   flutter test --dart-define=DEMO_MODE=false test/native_application_sheet_test.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/config/app_config.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/native_application_sheet.dart';

import 'support/fake_api.dart';

class _Data extends VoltareDataController {
  _Data(super.ref);
  int refreshes = 0;
  List<String> get applicationIds => [for (final item in state.applications) item.applicationId];
  @override
  Future<void> refreshAll() async => refreshes++;
}

const job = JobRecord(wixRecordId: 'wix1', jobId: 'JOB-1', jobTitle: 'Data Analyst', companyName: 'Acme', location: 'Chennai', domain: 'Data',
    jobType: 'Full-time', summary: '', sections: [], isOpen: true, closingDate: '', postedAt: '');
const roles = [{'id': 'recROLE1', 'title': 'Data Analyst', 'label': 'Data Analyst'}, {'id': 'recROLE2', 'title': 'QA Engineer', 'label': 'QA Engineer (Job ID JOB-2)'},
  {'id': 'recROLE3', 'title': 'BI Analyst'}];
Map<String, Object?> submitted(int rank, String role) => {'roleId': role, 'rank': rank, 'status': 'submitted',
  'application': {'applicationId': 'recAPP$rank', 'jobTitleSnapshot': 'Role $rank', 'applicationStatus': 'Under Review'}};

void main() {
  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);

  Future<(FakeApi, _Data)> open(WidgetTester tester, List<FakeReply> replies) async {
    tester.view
      ..physicalSize = const Size(360, 1800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeApi((r) => r.method == 'POST' ? replies.removeAt(0) : (200, {'roles': roles, 'primary': {'status': 'matched', 'roleId': 'recROLE1'},
      'applicant': {'name': 'Record Name', 'registrationNumber': '21CS1234', 'phone': '9000000001', 'collegeName': 'Record College', 'degree': 'B-TECH',
        'resume': {'id': 'attSITE', 'name': 'site.pdf'}}}));
    await tester.pumpWidget(ProviderScope(
      overrides: [dioClientProvider.overrideWithValue(api.client()), voltareDataProvider.overrideWith(_Data.new)],
      child: const MaterialApp(home: Scaffold(body: NativeApplicationSheet(job: job,
          user: AuthUser(id: 'u1', email: 'a@example.com', role: UserRole.candidate, fullName: 'App Name', phone: '9111111111', degree: 'B.tech')))),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    final scope = ProviderScope.containerOf(tester.element(find.byType(NativeApplicationSheet)));
    return (api, scope.read(voltareDataProvider.notifier) as _Data);
  }

  Future<void> choose(WidgetTester tester, String label, String option) async {
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, {String button = 'Submit Application'}) async {
    await tester.tap(find.text(button));
    await tester.pumpAndSettle();
  }

  testWidgets('website candidate applies to three roles with details and resume on file', (tester) async {
    final (api, data) = await open(tester, [(201, {'results': [submitted(1, 'recROLE1'), submitted(2, 'recROLE2'), submitted(3, 'recROLE3')]})]);
    expect(find.text('21CS1234'), findsOneWidget);
    expect(find.text('9111111111'), findsOneWidget, reason: 'the saved profile phone is kept');
    expect(find.text('Resume: site.pdf'), findsOneWidget);
    await choose(tester, 'Preferred Role 2 (optional)', 'QA Engineer (Job ID JOB-2)');
    expect(find.textContaining('Acme'), findsNothing, reason: 'the client is never named');
    await choose(tester, 'Preferred Role 3 (optional)', 'BI Analyst');
    await submit(tester);
    final body = api.sent('POST', '/api/applications').single.data as Map;
    expect(body['roles'], {'first': 'recROLE1', 'second': 'recROLE2', 'third': 'recROLE3'});
    expect(body['resume'], {'recordResumeId': 'attSITE'});
    expect(body['name'], 'Record Name');
    expect(data.refreshes, 1);
    expect(data.applicationIds, ['recAPP1', 'recAPP2', 'recAPP3']);
  }, skip: AppConfig.demoMode);

  testWidgets('server reasons are shown and a retry keeps the same submission', (tester) async {
    final (api, data) = await open(tester, [
      (409, {'error': 'CANDIDATE_DETAILS_CONFLICT', 'message': 'This registration number does not match.'}),
      (200, {'results': [submitted(1, 'recROLE1'), {'roleId': 'recROLE2', 'rank': 2, 'status': 'already_applied'}]}),
    ]);
    await submit(tester);
    expect(find.text('This registration number does not match.'), findsOneWidget);
    await submit(tester, button: 'Retry');
    expect(find.text('Data Analyst: submitted\nQA Engineer: you have already applied for this role'), findsOneWidget);
    final ids = api.sent('POST', '/api/applications').map((c) => (c.data as Map)['submissionId']).toSet();
    expect(ids, hasLength(1));
    expect(data.applicationIds, ['recAPP1']);
  }, skip: AppConfig.demoMode);
}
