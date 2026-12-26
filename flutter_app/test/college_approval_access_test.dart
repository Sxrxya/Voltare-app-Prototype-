import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/core/config/app_config.dart';
import 'package:voltare_app/screens/college_shell.dart';
import 'package:voltare_app/screens/live_college_portal.dart';
import 'package:voltare_app/services/dio_client.dart';
import 'package:voltare_app/services/voltare_repository.dart';

import 'support/fake_api.dart';

class _FixedAuthController extends AuthController {
  _FixedAuthController(super.ref, AuthUser user) {
    state = AuthSessionState(
      user: user,
      splashCompleted: true,
      isRestoring: false,
    );
  }
}

AuthUser _college(String status, {String? reason}) => AuthUser(
      id: 'col-1', email: 'tpo@example.edu', role: UserRole.college, fullName: 'Coordinator', collegeId: 'col-1',
      collegeName: 'Example College', collegeVerified: status == 'approved', collegeApprovalStatus: status, collegeRejectionReason: reason);

/// A signed-in college whose saved status changes on the server.
class _LiveAuth extends _FixedAuthController {
  _LiveAuth(super.ref, super.user, this.onServer);
  final AuthUser? Function() onServer;
  @override
  Future<void> refreshUserSession() async {
    final user = onServer();
    if (user == null) throw StateError('offline');
    state = state.copyWith(user: user);
  }
}

class _Data extends VoltareDataController {
  _Data(super.ref);
  @override
  Future<void> refreshAll() async {}
}

class _Repo implements VoltareRepository {
  _Repo(this.dioClient);
  @override
  final VoltareDioClient dioClient;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<FakeApi> open(WidgetTester tester, Widget page, AuthUser user, AuthUser? Function() onServer, FakeReply Function() reply) async {
    tester.view
      ..physicalSize = const Size(360, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeApi((_) => reply());
    final client = api.client();
    await tester.pumpWidget(ProviderScope(overrides: [
      dioClientProvider.overrideWithValue(client),
      voltareRepositoryProvider.overrideWithValue(_Repo(client)),
      authProvider.overrideWith((ref) => _LiveAuth(ref, user, onServer)),
      voltareDataProvider.overrideWith(_Data.new),
    ], child: MaterialApp(home: page)));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    return api;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pump();
    await tester.tap(find.text(text));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  const empty = {'students': [], 'averages': [], 'invites': []};
  const tabs = ['Home', 'Students', 'Jobs', 'Analytics', 'Profile'];

  testWidgets('a pending college is told when nothing has changed or the check failed', (tester) async {
    AuthUser? server = _college('pending');
    await open(tester, const CollegeShell(), _college('pending'), () => server, () => (403, {}));
    expect(find.byType(LinearProgressIndicator), findsNothing, reason: 'nothing is loading');
    await tap(tester, 'Check Verification Status');
    expect(find.text('Your registration is still being reviewed.'), findsOneWidget);
    server = null;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    await tap(tester, 'Check Verification Status');
    expect(find.text('Could not check the status. Please try again.'), findsOneWidget);
    expect(find.text('Review pending'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('approval opens the five-tab portal on refresh, and losing it closes the portal', (tester) async {
    var server = _college('approved');
    var reply = (200, empty as Object?);
    await open(tester, const CollegeShell(), _college('pending'), () => server, () => reply);
    expect(find.byType(LiveCollegePortal), findsNothing);
    await tap(tester, 'Check Verification Status');
    expect(find.byType(LiveCollegePortal), findsOneWidget);
    for (final tab in tabs) {
      expect(find.text(tab), findsAtLeast(1), reason: tab);
    }

    server = _college('rejected', reason: 'Closed');
    reply = (403, {'error': 'FORBIDDEN'});
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LiveCollegePortal), findsNothing);
    expect(find.text('College Registration Rejected'), findsOneWidget);
    expect(find.text('Closed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: AppConfig.demoMode);

  testWidgets('a rejected college sees the reason, corrects its details and returns to review', (tester) async {
    var reply = (500, {} as Object?);
    final api = await open(tester, const CollegeShell(), _college('rejected', reason: 'Name does not match'),
        () => _college('rejected'), () => reply);
    expect(find.text('Name does not match'), findsOneWidget);
    await tap(tester, 'Edit Details & Resubmit');
    await tester.enterText(find.widgetWithText(TextField, 'Institution name'), 'Example College of Arts');
    await tap(tester, 'Send for review');
    expect(find.text('Could not send your details. Please try again.'), findsOneWidget);

    reply = (200, {'user': _college('pending').toJson()});
    await tap(tester, 'Send for review');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Review pending'), findsOneWidget);
    expect(api.sent('POST', '/api/profile/college-resubmit').last.data, {
      'fullName': 'Coordinator', 'institutionName': 'Example College of Arts', 'collegeName': 'Example College of Arts',
    }, reason: 'blank answers are not sent, so they keep their saved values');
    expect(tester.takeException(), isNull);
  });

  group('AuthUser college approval status helpers', () {
    test('distinguishes pending, approved, and rejected states accurately', () {
      final pending = AuthUser.fromJson(const {
        'id': 'col-1',
        'email': 'tpo@example.edu',
        'role': 'college',
        'fullName': 'Coordinator',
        'collegeVerified': false,
        'collegeApprovalStatus': 'pending',
      });
      expect(pending.isCollegePending, isTrue);
      expect(pending.isCollegeApproved, isFalse);
      expect(pending.isCollegeRejected, isFalse);

      final rejected = AuthUser.fromJson(const {
        'id': 'col-2',
        'email': 'tpo@example.edu',
        'role': 'college',
        'fullName': 'Coordinator',
        'collegeVerified': false,
        'collegeApprovalStatus': 'rejected',
      });
      expect(rejected.isCollegeRejected, isTrue);
      expect(rejected.isCollegeApproved, isFalse);
      expect(rejected.isCollegePending, isFalse);

      final approved = AuthUser.fromJson(const {
        'id': 'col-3',
        'email': 'tpo@example.edu',
        'role': 'college',
        'fullName': 'Coordinator',
        'collegeVerified': true,
        'collegeApprovalStatus': 'approved',
      });
      expect(approved.isCollegeApproved, isTrue);
      expect(approved.isCollegeRejected, isFalse);
      expect(approved.isCollegePending, isFalse);
    });
  });

  group('CollegeShell access gating', () {
    testWidgets('shows pending screen and blocks dashboard when pending',
        (tester) async {
      const pendingUser = AuthUser(
        id: 'col-p',
        email: 'tpo@example.edu',
        role: UserRole.college,
        fullName: 'Coordinator',
        collegeId: 'col-p',
        collegeName: 'Example College',
        collegeVerified: false,
        collegeApprovalStatus: 'pending',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _FixedAuthController(ref, pendingUser),
            ),
          ],
          child: const MaterialApp(home: CollegeShell()),
        ),
      );
      await tester.pump();

      expect(find.text('Review pending'), findsOneWidget);
      expect(find.text('Welcome, College!'), findsNothing);
    });

    testWidgets('shows rejected screen and blocks dashboard when rejected',
        (tester) async {
      const rejectedUser = AuthUser(
        id: 'col-r',
        email: 'tpo@example.edu',
        role: UserRole.college,
        fullName: 'Coordinator',
        collegeId: 'col-r',
        collegeName: 'Example College',
        collegeVerified: false,
        collegeApprovalStatus: 'rejected',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _FixedAuthController(ref, rejectedUser),
            ),
          ],
          child: const MaterialApp(home: CollegeShell()),
        ),
      );
      await tester.pump();

      expect(find.text('College Registration Rejected'), findsOneWidget);
      expect(find.text('Contact Administrator'), findsOneWidget);
      expect(find.text('Welcome, College!'), findsNothing);
    });
  });
}
