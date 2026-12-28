import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/config/app_config.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/router/app_router.dart';
import 'package:voltare_app/screens/auth_screens.dart';
import 'package:voltare_app/screens/candidate_details_screen.dart';
import 'package:voltare_app/screens/candidate_profile_screen.dart';
import 'package:voltare_app/screens/candidate_shell.dart';
import 'package:voltare_app/screens/vci_report_view.dart';
import 'package:voltare_app/services/adapters/production_adapters.dart';
import 'package:voltare_app/services/auth_errors.dart';
import 'package:voltare_app/widgets/candidate_id_card.dart';

import 'support/fake_api.dart';

const _answers = CandidateDetails(fullName: 'Asha R', phone: '9876543210', collegeName: 'KL University', degree: 'B.Tech',
    department: 'CSE', graduationYear: 2027, registrationNumber: '2100030042');

class _Auth extends AuthController {
  _Auth(super.ref, {bool signedIn = true}) {
    state = AuthSessionState(splashCompleted: true, isRestoring: false, user: signedIn ? _user(true) : null);
  }
  static AuthUser _user(bool required) => AuthUser(id: 'u1', email: 'asha@example.com', role: UserRole.candidate,
      fullName: 'Asha R', detailsRequired: required);
  CandidateDetails? saved;
  CandidateDetails? registered;

  @override
  Future<Map<String, dynamic>> loadCandidateDetails() async =>
      {'fullName': 'Asha R', 'phone': '', 'collegeName': '', 'degree': 'BTECH', 'graduationYear': ''};
  @override
  Future<String?> saveCandidateDetails(CandidateDetails details) async {
    saved = details;
    state = state.copyWith(user: _user(false));
    return null;
  }

  @override
  Future<bool> registerCandidate({required CandidateDetails details, required String email, required String password}) async {
    registered = details;
    return false;
  }
}

class _Data extends VoltareDataController {
  _Data(super.ref) {
    state = const VoltareDataState();
  }
  @override
  Future<void> refreshAll() async {}
  @override
  Future<bool> refreshApplications({bool force = false}) async => true;
}

void main() {
  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);

  void phone(WidgetTester tester, [double height = 740]) {
    tester.view
      ..physicalSize = Size(360, height)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> type(WidgetTester tester, String label, String value) async {
    final field = find.widgetWithText(TextFormField, label);
    await tester.ensureVisible(field);
    await tester.enterText(field, value);
    await tester.pump();
  }

  Future<void> choose(WidgetTester tester, String label, String value) async {
    final field = find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is DropdownButtonFormField)).first;
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(value).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(value).last);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String label) async {
    final button = find.widgetWithText(ElevatedButton, label);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('after Google, nothing opens until every detail is given', (tester) async {
    phone(tester);
    late GoRouter router;
    late _Auth auth;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authProvider.overrideWith((ref) => auth = _Auth(ref)),
        voltareDataProvider.overrideWith(_Data.new),
        careerReadsProvider.overrideWith((ref) async => []),
      ],
      child: Consumer(builder: (_, ref, __) {
        router = ref.watch(goRouterProvider);
        return MaterialApp.router(theme: VoltareTheme.buildTheme(), routerConfig: router);
      }),
    ));
    await tester.pumpAndSettle();
    for (final page in ['/candidate', '/candidate/profile', '/candidate/applications', '/jobs/x1']) {
      router.go(page);
      await tester.pumpAndSettle();
      expect(find.byType(CandidateDetailsScreen), findsOneWidget, reason: page);
    }
    expect(find.text('B.Tech'), findsOneWidget, reason: 'a known answer is filled in');
    await press(tester, 'Save and continue');
    expect(auth.saved, isNull);
    for (final message in ['Enter a valid phone number.', 'Enter your college name.', 'Enter your full college registration number.',
      'Enter your department.', 'Choose your graduation year.']) {
      expect(find.text(message), findsOneWidget, reason: message);
    }
    expect(tester.takeException(), isNull);

    await type(tester, 'Phone number', '98765 43210');
    await type(tester, 'College name', 'KL University');
    await type(tester, 'College registration number', '2100030042');
    await type(tester, 'Department', 'CSE');
    await choose(tester, 'Graduation year', '${DateTime.now().year + 1}');
    await press(tester, 'Save and continue');
    expect(auth.saved!.toJson(), {'fullName': 'Asha R', 'phone': '98765 43210', 'collegeName': 'KL University', 'degree': 'B.Tech',
      'department': 'CSE', 'graduationYear': DateTime.now().year + 1, 'registrationNumber': '2100030042', 'linkedinUrl': ''});
    expect(find.byType(CandidateShell), findsOneWidget);
    router.go('/candidate/details');
    await tester.pumpAndSettle();
    expect(find.byType(CandidateDetailsScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('email sign-up asks the same questions and has nothing filled in for you', (tester) async {
    phone(tester);
    late _Auth auth;
    await tester.pumpWidget(ProviderScope(
      overrides: [authProvider.overrideWith((ref) => auth = _Auth(ref, signedIn: false))],
      child: MaterialApp(theme: VoltareTheme.buildTheme(), home: const AuthScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sign Up'));
    await tester.tap(find.text('Sign Up'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Xavier'), findsNothing);
    final fields = tester.widgetList<TextFormField>(find.byType(TextFormField));
    expect(fields.every((f) => f.controller!.text.isEmpty), isTrue);

    await type(tester, 'Full name', 'Asha R');
    await type(tester, 'Email address', 'asha@example.com');
    await type(tester, 'Phone number', '9876543210');
    await type(tester, 'College name', 'KL University');
    await type(tester, 'College registration number', '2100030042');
    await choose(tester, 'Degree', 'Other');
    await type(tester, 'Your degree', 'B.Arch');
    await choose(tester, 'Graduation year', '${DateTime.now().year}');
    final passwords = find.byWidgetPredicate((w) => w is TextField && w.obscureText);
    for (var i = 0; i < 2; i++) {
      await tester.ensureVisible(passwords.at(i));
      await tester.enterText(passwords.at(i), 'Secret@2026');
    }
    final accept = find.byType(Checkbox).first;
    await tester.ensureVisible(accept);
    await tester.tap(accept);
    await tester.pumpAndSettle();
    final submit = find.byType(ElevatedButton).last;
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(auth.registered, isNull, reason: 'the department is missing');
    await type(tester, 'Department', 'Architecture');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(auth.registered!.degree, 'B.Arch');
    expect(auth.registered!.registrationNumber, '2100030042');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  test('the live app loads and saves the details, and passes on the reason for a refusal', () async {
    var status = 200;
    final api = FakeApi((r) => status != 200
        ? (status, {'error': 'DETAILS_SAVED', 'message': 'Your details are already saved.'})
        : r.method == 'GET'
            ? (200, {'details': {'degree': 'B.E'}, 'missing': ['phone']})
            : (200, {'user': {'id': 'u1', 'email': 'a@example.com', 'role': 'candidate', 'fullName': 'Asha R', 'detailsRequired': false}}));
    final adapter = ProductionFirebaseAuthAdapter(api.client());
    expect(await adapter.loadCandidateDetails(), {'degree': 'B.E'});
    expect((await adapter.saveCandidateDetails(_answers)).detailsRequired, isFalse);
    expect(api.sent('PUT', '/api/candidate/details').single.data, _answers.toJson());
    status = 409;
    await expectLater(adapter.saveCandidateDetails(_answers),
        throwsA(predicate((e) => detailsErrorMessage(e!) == 'Your details are already saved.')));
  });

  testWidgets('VCI explains each step and offers the one thing to do', (tester) async {
    phone(tester, 1700);
    for (final (data, title) in [
      ({'status': 'verify_email'}, 'Confirm your email address'),
      ({'status': 'details_required'}, 'Add your college details'),
      ({'status': 'id_review', 'reason': 'ID_INCOMPLETE'}, 'We are checking your candidate ID'),
      ({'status': 'pending', 'requested': false, 'candidateId': 'ID-1'}, 'Request your VCI assessment'),
      ({'status': 'pending', 'requested': true, 'requestStatus': 'Pending', 'candidateId': 'ID-1'}, 'Your request was sent'),
      ({'status': 'pending', 'requested': true, 'requestStatus': 'Scheduled', 'candidateId': 'ID-1'}, 'Your assessment is scheduled'),
      ({'status': 'pending', 'requested': false, 'requestStatus': 'Rejected', 'candidateId': 'ID-1'}, 'Your last request was not approved'),
      ({'status': 'unavailable', 'requested': false, 'candidateId': 'ID-1'}, 'Your report is being matched'),
    ]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: VciProgressView(data, onRefresh: () {}, action: const Text('ACTION')))));
      expect(find.text(title), findsOneWidget);
      expect(find.text('ACTION'), findsOneWidget);
      expect(find.text('ID-1'), data.containsKey('candidateId') ? findsOneWidget : findsNothing);
      for (final part in ['WHAT YOUR REPORT SHOWS', 'Leadership Skills', 'Project Work & Expertise']) {
        expect(find.text(part), findsOneWidget);
      }
      expect(tester.takeException(), isNull, reason: title);
    }
  });

  testWidgets('the ID card shows, copies and explains the ID', (tester) async {
    phone(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final pressed = <String>[];
    Future<void> show(Map? data, {bool failed = false}) => tester.pumpWidget(MaterialApp(home: Scaffold(body: CandidateIdCard(data: data, failed: failed,
        onRetry: () => pressed.add('retry'), onVerifyEmail: () => pressed.add('email'), onCorrection: () => pressed.add('correction')))));
    const id = '2026-IND-B1-B.Tech-Mechanical Engineering-0042';
    await show({'id': id, 'review': false, 'state': 'ready'});
    expect(find.text(id), findsOneWidget);
    await tester.tap(find.byTooltip('Copy candidate ID'));
    await tester.pump();
    expect(copied, id);
    await tester.tap(find.text('Request a correction'));
    await show({'id': id, 'review': true, 'state': 'review'});
    expect(find.text('Under review'), findsOneWidget);
    await show({'id': null, 'review': false, 'state': 'verify_email'});
    await tester.tap(find.text('Confirm email'));
    await show(null, failed: true);
    await tester.tap(find.text('Try again'));
    expect(pressed, ['correction', 'email', 'retry']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live: the VCI page and the profile follow the server from email check to request', (tester) async {
    phone(tester, 1500);
    Map<String, Object?> vci = {'status': 'verify_email'};
    Map<String, Object?> identity = {'id': null, 'review': false, 'state': 'verify_email'};
    const id = '2026-IND-B1-B.Tech-CSE-0042';
    final api = FakeApi((r) => (200, switch ((r.method, r.path)) {
          ('GET', '/api/vci') => vci,
          ('GET', '/api/candidate-id') => identity,
          ('POST', '/api/vci/review') => {'requested': true},
          _ => {'items': []},
        }));
    Future<void> show(Widget page) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(ProviderScope(
        overrides: [
          dioClientProvider.overrideWithValue(api.client()),
          authProvider.overrideWith(_Auth.new),
          voltareDataProvider.overrideWith(_Data.new),
        ],
        child: MaterialApp(theme: VoltareTheme.buildTheme(), home: page),
      ));
      await tester.pumpAndSettle();
    }

    const report = Scaffold(body: VciReportView(user: AuthUser(id: 'u1', email: 'asha@example.com', role: UserRole.candidate, fullName: 'Asha R')));
    await show(report);
    expect(find.text('Confirm your email address'), findsOneWidget);
    expect(find.byType(VciVerifyEmailButton), findsOneWidget);
    await show(const CandidateProfileScreen());
    expect(find.text('Confirm email'), findsOneWidget);
    expect(tester.takeException(), isNull);

    vci = {'status': 'pending', 'requested': false, 'candidateId': id};
    identity = {'id': id, 'review': false, 'state': 'ready'};
    await show(const CandidateProfileScreen());
    expect(find.text(id), findsOneWidget);
    await show(report);
    expect(find.text('Request your VCI assessment'), findsOneWidget);
    vci = {'status': 'pending', 'requested': true, 'requestStatus': 'Pending', 'candidateId': id};
    await tester.tap(find.byType(FilledButton).first);
    await tester.pumpAndSettle();
    expect(api.sent('POST', '/api/vci/review'), hasLength(1));
    expect(find.text('Your request was sent'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }, skip: AppConfig.demoMode);
}
