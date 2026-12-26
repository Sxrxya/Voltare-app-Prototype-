import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/router/app_router.dart';
import 'package:voltare_app/screens/candidate_shell.dart';
import 'package:voltare_app/screens/my_applications_page.dart';

AuthSessionState _as(UserRole? role, {String? college}) => AuthSessionState(
      splashCompleted: true, isRestoring: false,
      user: role == null ? null : AuthUser(id: 'u1', email: 'a@example.com', role: role, fullName: 'A Person',
          collegeVerified: college == 'approved', collegeApprovalStatus: college),
    );

/// Follows redirects the way the router does.
String _land(AuthSessionState auth, String path, {bool isWeb = true}) {
  for (var i = 0; i < 6; i++) {
    final next = appRedirect(auth, Uri.parse(path), isWeb: isWeb);
    if (next == null) return path;
    path = next;
  }
  fail('redirect loop at $path');
}

class _Auth extends AuthController {
  _Auth(super.ref, AuthSessionState session) {
    state = session;
  }
}

class _Data extends VoltareDataController {
  _Data(super.ref) {
    state = VoltareDataState(applications: [
      for (final (id, owner) in [('recA', 'u1'), ('recB', 'someone-else')])
        ApplicationRecord.fromJson({'applicationId': id, 'candidateId': owner, 'wixJobRecordId': '', 'jobId': 'J', 'jobTitleSnapshot': 'Role $id',
          'companyNameSnapshot': 'Acme', 'applicationStatus': 'Rejected', 'submittedAt': '2026-12-20T00:00:00Z', 'stage': 'Screening',
          'decision': 'Rejected', 'results': {'screening': 'Rejected', 'round1': '', 'round2': ''}}),
    ]);
  }
  @override
  Future<void> refreshAll() async {}
  @override
  Future<bool> refreshApplications({bool force = false}) async => true;
}

void main() {
  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);

  const pages = ['/candidate', '/candidate/applications', '/candidate/profile', '/candidate/edit-profile', '/candidate/career-reads',
    '/candidate/career-reads/1', '/college', '/recruiter', '/admin', '/jobs/x1'];

  test('each role reaches its own pages and nobody else\'s', () {
    final roles = {
      UserRole.candidate: ('/candidate', _as(UserRole.candidate)),
      UserRole.college: ('/college', _as(UserRole.college, college: 'approved')),
      UserRole.recruiter: ('/recruiter', _as(UserRole.recruiter)),
      UserRole.superAdmin: ('/admin', _as(UserRole.superAdmin)),
    };
    for (final (home, auth) in roles.values) {
      for (final start in ['/', '/auth', '/splash', '/admin/login', '/admin-unavailable']) {
        expect(_land(auth, start), home, reason: '$home from $start');
      }
      for (final page in pages) {
        final own = page.startsWith(home) || page.startsWith('/jobs/');
        expect(_land(auth, page), own ? page : home, reason: '$home asks for $page');
      }
    }
  });

  test('signed-out visitors only reach the two sign-in pages', () {
    for (final page in [...pages, '/', '/splash']) {
      expect(_land(_as(null), page), '/auth', reason: page);
    }
    expect(_land(_as(null), '/admin/login'), '/admin/login');
  });

  test('colleges without approval stay on the review screen', () {
    for (final status in ['pending', 'rejected']) {
      for (final page in pages) {
        expect(_land(_as(UserRole.college, college: status), page), '/college', reason: '$status asks for $page');
      }
    }
  });

  test('administration is website-only', () {
    expect(_land(_as(UserRole.superAdmin), '/admin', isWeb: false), '/admin-unavailable');
    expect(_land(_as(null), '/admin/login', isWeb: false), '/auth');
  });

  test('a direct link or refresh survives the splash screen, within the role\'s limits', () {
    const loading = AuthSessionState(splashCompleted: false, isRestoring: true);
    String open(String page, AuthSessionState then) => _land(then, _land(loading, page));
    expect(open('/admin/login', _as(null)), '/admin/login');
    expect(open('/candidate/applications', _as(null)), '/auth');
    expect(open('/candidate/applications', _as(UserRole.candidate)), '/candidate/applications');
    expect(open('/jobs/x1', _as(UserRole.candidate)), '/jobs/x1');
    expect(open('/admin', _as(UserRole.candidate)), '/candidate');
    expect(open('/', _as(UserRole.recruiter)), '/recruiter');
    for (final bad in ['//example.com', 'https://example.com', '/splash?from=/splash']) {
      expect(_land(_as(UserRole.candidate), Uri(path: '/splash', queryParameters: {'from': bad}).toString()), '/candidate', reason: bad);
    }
  });

  Future<GoRouter> open(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late GoRouter router;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authProvider.overrideWith((ref) => _Auth(ref, _as(UserRole.candidate))),
        voltareDataProvider.overrideWith(_Data.new),
        careerReadsProvider.overrideWith((ref) async => []),
      ],
      child: Consumer(builder: (_, ref, __) {
        router = ref.watch(goRouterProvider);
        return MaterialApp.router(theme: VoltareTheme.buildTheme(), routerConfig: router);
      }),
    ));
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('My Applications opens by link, shows only this candidate and goes back home', (tester) async {
    final router = await open(tester);
    expect(find.byType(CandidateShell), findsOneWidget);
    router.go('/candidate/applications');
    await tester.pumpAndSettle();
    expect(find.byType(MyApplicationsPage), findsOneWidget);
    expect(find.text('Role recA'), findsOneWidget);
    expect(find.text('Screening decision: Rejected'), findsOneWidget);
    expect(find.text('Role recB'), findsNothing, reason: 'another candidate\'s application');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(MyApplicationsPage), findsNothing);
    expect(find.byType(CandidateShell), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every link in the code leads to a real page', (tester) async {
    final router = await open(tester);
    final link = RegExp(r"\.(?:go|push|replace)(?:<\w+>)?\(\s*'([^']+)'");
    final found = <String>{};
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final match in link.allMatches(file.readAsStringSync())) {
        found.add(match[1]!.replaceAll(RegExp(r'\$\{.*\}|\$\w+'), 'x1'));
      }
    }
    expect(found, containsAll(['/candidate/applications', '/jobs/x1', '/admin', '/auth']));
    for (final path in found.where((p) => p != '/')) { // "/" is redirected to the role's home
      expect(router.configuration.findMatch(Uri.parse(path)).isError, isFalse, reason: path);
    }
    router.go('/');
    await tester.pumpAndSettle();
    expect(find.byType(CandidateShell), findsOneWidget);
  });
}
