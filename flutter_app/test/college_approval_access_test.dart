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
    await tap(tester, 'Check Status');
    expect(find.text('Your registration is still being reviewed.'), findsOneWidget);
    server = null;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    await tap(tester, 'Check Status');
    expect(find.text('Could not check the status. Please try again.'), findsOneWidget);
    expect(find.text('Review pending'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('approval opens the five-tab portal on refresh, and losing it closes the portal', (tester) async {
    var server = _college('approved');
    var reply = (200, empty as Object?);
    await open(tester, const CollegeShell(), _college('pending'), () => server, () => reply);
    expect(find.byType(LiveCollegePortal), findsNothing);
    await tap(tester, 'Check Status');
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

  test('every status is told apart, and an unknown one never opens the portal', () {
    AuthUser user(String? status, {bool verified = false}) => AuthUser.fromJson({
          'id': 'col-1', 'role': 'college', 'collegeVerified': verified, 'collegeApprovalStatus': status});
    for (final status in ['awaiting_email_verification', 'pending', 'needs_info', 'rejected', 'suspended', 'approved']) {
      expect(user(status).effectiveCollegeApprovalStatus, status);
      expect(user(status).isCollegeApproved, status == 'approved');
    }
    expect(user('something_new').isCollegeApproved, isFalse);
    expect(user(null).isCollegeApproved, isFalse);
  });

  testWidgets('each status has its own message and the right actions', (tester) async {
    for (final (status, title, action, resubmit, reason) in [
      ('awaiting_email_verification', 'Verify your email', 'Send the Email Again', false, false),
      ('pending', 'Review pending', 'Check Status', false, false),
      ('needs_info', 'More information needed', 'Check Status', true, true),
      ('rejected', 'College Registration Rejected', 'Check Status', true, true),
      ('suspended', 'College access suspended', 'Check Status', false, true),
    ]) {
      final user = AuthUser.fromJson({..._college(status).toJson(), 'collegeStatusReason': 'Send your AICTE letter'});
      await open(tester, CollegeShell(key: ValueKey(status)), user, () => user, () => (403, {}));
      expect(find.text(title), findsOneWidget, reason: status);
      expect(find.text(action), findsOneWidget, reason: status);
      expect(find.text('Contact Administrator'), findsOneWidget);
      expect(find.text('Delete account'), findsOneWidget);
      expect(find.text('Edit Details & Resubmit'), resubmit ? findsOneWidget : findsNothing, reason: status);
      expect(find.text('Send your AICTE letter'), reason ? findsOneWidget : findsNothing, reason: status);
      expect(find.byType(LiveCollegePortal), findsNothing);
      expect(tester.takeException(), isNull, reason: status);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('coming back from the mail app checks the status by itself', (tester) async {
    var server = _college('awaiting_email_verification');
    await open(tester, const CollegeShell(), server, () => server, () => (403, {}));
    server = _college('pending');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Review pending'), findsOneWidget);
  });

  testWidgets('an approved college edits its own details, and only what changed is sent', (tester) async {
    final user = AuthUser.fromJson({..._college('approved').toJson(), 'phone': '100', 'city': 'Ooty'});
    var reply = (200, empty as Object?);
    final api = await open(tester, const CollegeShell(), user, () => user, () => reply);
    await tester.tap(find.text('Profile').last);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Example College'), findsAtLeast(1));
    expect(find.text('Ooty'), findsOneWidget);
    await tap(tester, 'Edit details');
    expect(find.widgetWithText(TextField, 'Institution name'), findsNothing, reason: 'verified by the administrator');
    reply = (200, {'user': {...user.toJson(), 'phone': '200'}});
    await tester.enterText(find.widgetWithText(TextField, 'Phone'), '200');
    await tap(tester, 'Save');
    await tester.pump(const Duration(seconds: 1));
    expect(api.sent('PATCH', '/api/profile').single.data, {'phone': '200'});
    expect(find.text('200'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: AppConfig.demoMode);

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
