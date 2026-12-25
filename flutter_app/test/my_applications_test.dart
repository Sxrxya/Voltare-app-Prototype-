import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/config/app_config.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/candidate_shell.dart';
import 'package:voltare_app/screens/job_detail_screen.dart';
import 'package:voltare_app/screens/my_applications_page.dart';
import 'package:voltare_app/services/voltare_repository.dart';

const _user = AuthUser(id: 'u1', email: 'a@example.com', role: UserRole.candidate, fullName: 'A Person');
const _job = JobRecord(wixRecordId: 'wix1', jobId: 'JOB-1', jobTitle: 'Data Analyst', companyName: 'Acme', domain: 'Data',
    location: 'Chennai', jobType: 'Full-time', summary: '', isOpen: true, closingDate: '', postedAt: '');

ApplicationRecord _app(String status, {String screening = '', String round1 = ''}) => ApplicationRecord.fromJson({
      'applicationId': 'recAPP1', 'candidateId': 'u1', 'wixJobRecordId': 'wix1', 'jobId': 'JOB-1', 'jobTitleSnapshot': 'Data Analyst',
      'companyNameSnapshot': 'Acme', 'applicationStatus': status, 'submittedAt': '2026-12-20T00:00:00.000Z', 'stage': 'Screening',
      'decision': round1.isEmpty ? screening : round1, 'results': {'screening': screening, 'round1': round1, 'round2': ''},
    });

class _Auth extends AuthController {
  _Auth(super.ref) {
    state = const AuthSessionState(user: _user, splashCompleted: true, isRestoring: false);
  }
}

class _Data extends VoltareDataController {
  _Data(super.ref) {
    state = VoltareDataState(jobs: const [_job], applications: [_app('Under Review')]);
  }
  @override
  Future<void> refreshAll() async {}
}

/// Stands in for the backend's current view of Teable.
class _Repo implements VoltareRepository {
  List<ApplicationRecord>? inTeable = [_app('Under Review')];
  int loads = 0;
  @override
  Future<List<ApplicationRecord>> loadApplications({AuthUser? forUser, bool inlineErrors = false}) async {
    loads++;
    expect(inlineErrors, isTrue, reason: 'a background check must not replace the app with an error page');
    return inTeable ?? (throw StateError('offline'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);

  Future<_Repo> open(WidgetTester tester, Widget page, {_Repo? repo}) async {
    tester.view
      ..physicalSize = const Size(360, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = repo ?? _Repo();
    await tester.pumpWidget(ProviderScope(overrides: [
      authProvider.overrideWith(_Auth.new),
      voltareDataProvider.overrideWith(_Data.new),
      voltareRepositoryProvider.overrideWithValue(backend),
      careerReadsProvider.overrideWith((ref) async => []),
    ], child: MaterialApp(theme: VoltareTheme.buildTheme(), home: page)));
    await tester.pumpAndSettle();
    return backend;
  }

  testWidgets('opening the page and pulling down show the latest decision', (tester) async {
    final repo = await open(tester, const MyApplicationsPage(),
        repo: _Repo()..inTeable = [_app('Shortlisted', screening: 'Selected')]);
    expect(find.text('Screening decision: Selected'), findsOneWidget);
    expect(find.text('Shortlisted'), findsNWidgets(2), reason: 'filter chip and status');

    repo.inTeable = [_app('Rejected', screening: 'Selected', round1: 'Rejected')];
    await tester.fling(find.text('Data Analyst'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Screening decision: Selected'), findsOneWidget);
    expect(find.text('Round 1 result: Rejected'), findsOneWidget);

    repo.inTeable = null;
    await tester.fling(find.text('Data Analyst'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Could not refresh applications. Please try again.'), findsOneWidget);
    expect(find.text('Round 1 result: Rejected'), findsOneWidget, reason: 'the last known list stays');
    expect(tester.takeException(), isNull);
  });

  testWidgets('status filters work', (tester) async {
    await open(tester, const MyApplicationsPage());
    Future<void> pick(String status) async {
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, status));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, status));
    }

    await pick('Submitted');
    await tester.pumpAndSettle();
    expect(find.text('No applications found'), findsOneWidget);
    await pick('Under Review');
    await tester.pumpAndSettle();
    expect(find.text('Data Analyst'), findsOneWidget);
  });

  testWidgets('returning to the app checks for decisions', (tester) async {
    final repo = await open(tester, const CandidateShell());
    expect(repo.loads, 0);
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
        AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(repo.loads, 1);
  });

  testWidgets('the job page shows the decision', (tester) async {
    await open(tester, const JobDetailScreen(jobIdOrRecordId: 'wix1'),
        repo: _Repo()..inTeable = [_app('Shortlisted', screening: 'Selected')]);
    expect(find.textContaining('Screening decision: Selected'), findsOneWidget);
    expect(find.text('Shortlisted'), findsOneWidget);
  });

  testWidgets('an open page follows Teable by itself', (tester) async {
    final repo = await open(tester, const MyApplicationsPage());
    expect(find.text('Screening decision: Selected'), findsNothing);
    repo.inTeable = [_app('Shortlisted', screening: 'Selected')];
    await tester.pump(const Duration(seconds: 61));
    await tester.pumpAndSettle();
    expect(find.text('Screening decision: Selected'), findsOneWidget);
    expect(repo.loads, 2);
    await tester.pumpWidget(const SizedBox());
  }, skip: AppConfig.demoMode);
}
