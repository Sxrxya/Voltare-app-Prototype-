import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/admin_shell.dart';
import 'package:voltare_app/services/auth_errors.dart';

import 'support/fake_api.dart';

const _all = ['candidates', 'recruiters', 'colleges', 'jobs', 'applications', 'vci', 'career_reads'];

class _Auth extends AuthController {
  _Auth(super.ref, AdminAccess access) {
    state = AuthSessionState(
      splashCompleted: true,
      isRestoring: false,
      user: AuthUser(id: 'me', email: 'me@voltare.in', role: UserRole.superAdmin, fullName: 'Me', adminAccess: access),
    );
  }

  final confirmed = <String?>[];
  int links = 0;
  (String, String)? chosen;

  @override
  Future<void> confirmAdminIdentity({String? password}) async {
    if (password != 'right') throw AppSessionException('Check your email and password and try again.');
    confirmed.add(password);
  }

  @override
  bool get signsInWithPassword => true;

  @override
  Future<void> sendAdminVerificationEmail() async => links++;

  @override
  Future<void> reloadAdmin() async =>
      updateAdminAccess(const AdminAccess(level: 'admin', modules: _all, state: 'change_password'));

  @override
  Future<void> chooseAdminPassword({required String temporary, required String password}) async =>
      chosen = (temporary, password);
}

Map<String, Object?> _admin(String id, String name, String level,
        {bool primary = false, String status = 'active', List<String> modules = _all, String state = 'active'}) =>
    {
      'id': id, 'email': '$id@voltare.in', 'fullName': name, 'designation': 'HR Lead', 'employeeId': 'VLT-$id', 'accessType': level,
      'modules': modules, 'primary': primary, 'status': status, 'state': state, 'createdAt': '2026-12-01T00:00:00Z', 'lastLoginAt': id == 'new' ? '' : '2026-12-28T00:00:00Z',
    };

FakeReply _reply(RequestOptions r) => (200, switch (r.path) {
      '/api/admin/administrators' when r.method == 'GET' => {
          'items': [
            _admin('primary', 'Primary Person', 'super_admin', primary: true),
            _admin('me', 'Me', 'super_admin'),
            _admin('asha', 'Asha Rao', 'admin', modules: ['jobs', 'colleges']),
            _admin('new', 'Ravi Kumar', 'view_only', state: 'verify_email'),
            _admin('gone', 'Old Person', 'admin', status: 'inactive'),
          ],
          'modules': [for (final key in _all) {'key': key, 'label': readable(key)}],
        },
      '/api/admin/users' => {'items': [{'id': 'c1', 'email': 'c1@example.com', 'fullName': 'Candidate One', 'role': 'candidate', 'status': 'active', 'providers': ['password'], 'createdAt': '2026-12-20T00:00:00Z'}]},
      '/api/admin/colleges' => {'items': [{'id': 'k1', 'email': 'k1@klu.ac.in', 'fullName': 'Officer', 'role': 'college', 'status': 'active', 'collegeName': 'Hill College', 'collegeApprovalStatus': 'pending', 'emailVerified': true, 'providers': ['password'], 'createdAt': '2026-12-20T00:00:00Z', 'submittedAt': '2026-12-20T00:00:00Z'}]},
      '/api/admin/overview' => {'counts': <String, Object?>{}, 'recentRegistrations': [], 'recentActivity': []},
      '/api/jobs' => {'items': [{'wixRecordId': 'w1', 'jobId': 'J1', 'jobTitle': 'Data Analyst', 'companyName': 'Acme'}]},
      '/api/blogs' => {'items': [{'id': 'b1', 'title': 'Old post', 'body': 'Text'}], 'substack': {'available': true}},
      '/api/admin/action-queue' => {'groups': <String, Object?>{}},
      _ => <String, Object?>{'items': []},
    });

String readable(String key) => '${key[0].toUpperCase()}${key.substring(1).replaceAll('_', ' ')}';

void main() {
  setUpAll(() async {
    VoltareTheme.useSystemFontsForTest = true;
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    await (FontLoader('Roboto')..addFont(File('$fonts/Roboto-Regular.ttf').readAsBytes().then(ByteData.sublistView))).load();
  });

  late _Auth auth;
  Future<FakeApi> open(WidgetTester tester,
      {Size size = const Size(1366, 1500),
      AdminAccess access = const AdminAccess(level: 'super_admin', modules: _all),
      FakeReply? Function(RequestOptions)? answer}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeApi((r) => answer?.call(r) ?? _reply(r));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dioClientProvider.overrideWithValue(api.client()),
        authProvider.overrideWith((ref) => auth = _Auth(ref, access)),
      ],
      child: MaterialApp(theme: VoltareTheme.buildTheme(), home: const AdminShell()),
    ));
    await tester.pumpAndSettle();
    return api;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder within(String name, String text) => find.descendant(
      of: find.ancestor(of: find.text(name), matching: find.byType(Card)), matching: find.text(text));
  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('the list shows, finds and filters administrators, and protects the primary', (tester) async {
    await open(tester);
    await tap(tester, find.text('Admin Management').first);
    expect(find.text('5 of 5 administrators'), findsOneWidget);
    expect(find.text('Permissions: Colleges, Jobs').evaluate().length + find.text('Permissions: Jobs, Colleges').evaluate().length, 1);
    expect(find.text('Waiting for them to confirm the email address'), findsOneWidget);
    expect(find.textContaining('Last login never'), findsOneWidget);
    for (final action in ['Edit Access', 'Reset Password', 'Deactivate']) {
      expect(within('Primary Person', action), findsNothing, reason: action);
      expect(within('Asha Rao', action), findsOneWidget, reason: action);
    }
    expect(within('Old Person', 'Activate'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'vlt-asha');
    await tester.pumpAndSettle();
    expect(find.text('1 of 5 administrators'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '');
    await tap(tester, find.byType(DropdownButtonFormField<String>).last);
    await tap(tester, find.text('Inactive').last);
    expect(find.text('Old Person'), findsOneWidget);
    expect(find.text('Asha Rao'), findsNothing);
  });

  testWidgets('Add Admin checks every field and sends what was entered', (tester) async {
    final api = await open(tester);
    await tap(tester, find.text('Admin Management').first);
    await tap(tester, find.text('Add Admin'));
    await tap(tester, find.text('Create Admin'));
    for (final message in ['Enter the full name.', 'Enter the designation.', 'Enter a valid email address.', 'Enter the employee ID.']) {
      expect(find.text(message), findsOneWidget, reason: message);
    }
    expect(find.textContaining('at least 12 characters'), findsOneWidget);
    expect(api.sent('POST', '/api/admin/administrators'), isEmpty);
    await tester.enterText(field('Full Name'), 'Meera S');
    await tester.enterText(field('Designation'), 'Recruiter');
    await tester.enterText(field('Email ID'), 'meera@voltare.in');
    await tester.enterText(field('Employee ID'), 'VLT-7');
    await tap(tester, find.text('Create a strong one'));
    final password = tester.widget<TextFormField>(field('Temporary Password')).controller!.text;
    expect(password.length, 16);
    await tap(tester, find.widgetWithText(ChoiceChip, 'View Only'));
    await tap(tester, find.widgetWithText(FilterChip, 'Candidates'));
    await tap(tester, find.text('Create Admin'));
    expect(api.sent('POST', '/api/admin/administrators').single.data, {
      'accessType': 'view_only', 'fullName': 'Meera S', 'designation': 'Recruiter', 'employeeId': 'VLT-7',
      'modules': _all.where((key) => key != 'candidates').toList(), 'email': 'meera@voltare.in', 'temporaryPassword': password,
    });
    expect(find.textContaining('Administrator created'), findsOneWidget);
  });

  testWidgets('a refusal stays in the form, and an old sign-in asks for the password first', (tester) async {
    final answers = [
      (409, {'error': 'EMPLOYEE_ID_IN_USE', 'message': 'Another administrator already has this employee ID.'}),
      (403, {'error': 'REAUTH_REQUIRED', 'message': 'Enter your password again.'}),
      (200, <String, Object?>{}),
    ];
    final api = await open(tester, answer: (r) => r.method == 'PATCH' ? answers.removeAt(0) : null);
    await tap(tester, find.text('Admin Management').first);
    await tap(tester, within('Asha Rao', 'Edit Access'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Super Admin'));
    await tap(tester, find.text('Save access'));
    expect(find.text('Another administrator already has this employee ID.'), findsOneWidget);
    // The form behind the question keeps its progress circle, so nothing settles.
    Future<void> press(String label) async {
      await tester.tap(find.text(label));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    await press('Save access');
    expect(find.text('Confirm it is you'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Your password'), 'wrong');
    await press('Confirm');
    expect(find.textContaining('Check your email and password'), findsOneWidget);
    expect(answers.length, 1);
    await tester.enterText(find.widgetWithText(TextField, 'Your password'), 'right');
    await press('Confirm');
    await tester.pumpAndSettle();
    expect(answers, isEmpty);
    expect(find.text('Edit Access').hitTestable(), findsWidgets);
    expect(api.sent('PATCH', '/api/admin/administrators/asha').last.data['accessType'], 'super_admin');
  });

  testWidgets('deactivating is confirmed first', (tester) async {
    final api = await open(tester);
    await tap(tester, find.text('Admin Management').first);
    await tap(tester, within('Asha Rao', 'Deactivate'));
    expect(api.sent('PATCH', '/api/admin/administrators/asha/status'), isEmpty);
    await tap(tester, find.widgetWithText(FilledButton, 'Deactivate'));
    expect(api.sent('PATCH', '/api/admin/administrators/asha/status').single.data, {'status': 'inactive'});
  });

  testWidgets('Admin edits without deleting; View Only only reads; neither asks for closed data', (tester) async {
    for (final (level, edits) in [('admin', true), ('view_only', false)]) {
      final api = await open(tester, access: AdminAccess(level: level, modules: _all));
      for (final hidden in ['Admin Management', 'Activity Log', 'Data Retention']) {
        expect(find.text(hidden), findsNothing, reason: '$level: $hidden');
      }
      expect(api.sent('GET', '/api/admin/activity'), isEmpty);
      await tap(tester, find.text('Manage Jobs').first);
      expect(find.byTooltip('Delete from Wix'), findsNothing);
      expect(find.byTooltip('Edit Wix job'), edits ? findsOneWidget : findsNothing);
      expect(find.text('Create Wix job'), edits ? findsOneWidget : findsNothing);
      await tap(tester, find.text('Candidates').first);
      expect(find.text('Suspend'), edits ? findsOneWidget : findsNothing);
      await tap(tester, find.text('College Approvals').first);
      expect(find.text('Hill College'), findsOneWidget);
      expect(find.text('Approve'), edits ? findsOneWidget : findsNothing);
      await tap(tester, find.text('Career Reads').first);
      expect(find.byTooltip('Remove from the app'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('only the given modules open, and a change reaches the open page', (tester) async {
    var modules = ['jobs'];
    final api = await open(tester, access: const AdminAccess(level: 'admin', modules: ['jobs']), answer: (r) =>
        r.path == '/api/admin/action-queue'
            ? (200, {'groups': <String, Object?>{}, 'access': {'level': 'admin', 'modules': modules, 'primary': false, 'state': 'active'}})
            : null);
    expect(find.text('Manage Jobs'), findsOneWidget);
    expect(find.text('Candidates'), findsNothing);
    expect(api.calls.where((r) => r.path == '/api/admin/users' || r.path == '/api/admin/colleges'), isEmpty);
    modules = ['candidates'];
    await tap(tester, find.text('Manage Jobs'));
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text('Manage Jobs'), findsNothing);
    expect(find.text('Candidates'), findsWidgets);
  });

  testWidgets('a new administrator confirms the email, then chooses a password', (tester) async {
    final api = await open(tester, size: const Size(390, 844), access: const AdminAccess(level: 'admin', modules: _all, state: 'verify_email'));
    expect(find.text('Confirm your email address'), findsOneWidget);
    expect(auth.links, 1);
    expect(api.calls, isEmpty, reason: 'nothing is loaded before the portal opens');
    await tap(tester, find.text('I have opened the link'));
    expect(find.text('Choose your own password'), findsOneWidget);
    await tester.enterText(field('Temporary password'), 'Temp0rary!Pass');
    await tester.enterText(field('New password'), 'Temp0rary!Pass');
    await tester.enterText(field('Repeat the new password'), 'x');
    await tap(tester, find.text('Save and open the portal'));
    expect(find.textContaining('different from the temporary'), findsOneWidget);
    expect(find.text('The two passwords are not the same.'), findsOneWidget);
    expect(auth.chosen, isNull);
    for (final label in ['New password', 'Repeat the new password']) {
      await tester.enterText(field(label), 'MyOwn!Passw0rd9');
    }
    await tap(tester, find.text('Save and open the portal'));
    expect(auth.chosen, ('Temp0rary!Pass', 'MyOwn!Passw0rd9'));
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(1920, 950), Size(1024, 560), Size(360, 740)]) {
    testWidgets('the page and its form fit at $size', (tester) async {
      await open(tester, size: size);
      await tap(tester, find.text('Admin Management').first);
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('Add Admin'));
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('Cancel'));
      await tester.scrollUntilVisible(find.text('Old Person'), 300,
          scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
      expect(tester.takeException(), isNull);
    });
  }

  test('a session replaced by another device says so', () {
    final options = RequestOptions(path: '/x');
    String message(String code) => authErrorMessage(DioException(
        requestOptions: options, response: Response(requestOptions: options, statusCode: 401, data: {'error': code})));
    expect(message('SESSION_REPLACED'), contains('another device'));
    expect(message('TOKEN_REVOKED'), 'Your session has ended. Please sign in again.');
  });
}
