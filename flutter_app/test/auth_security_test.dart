import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:voltare_app/core/config/app_config.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/auth_screens.dart';
import 'package:voltare_app/services/adapters/service_interfaces.dart';
import 'package:voltare_app/widgets/account_actions.dart';

void main() {
  testWidgets(
      'Candidate login shows Google sign-in and College login hides Google sign-in',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: AuthScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Candidate tab is selected by default on web/Android
    if (AppConfig.supportsGoogleSignIn) {
      expect(find.text('Continue with Google'), findsOneWidget);
    }

    // Switch to College tab
    await tester.tap(find.text('College'));
    await tester.pumpAndSettle();

    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('Continue with Organisation Google'), findsNothing);
  });

  testWidgets(
      'Candidate signup renders confirm password and privacy policy acceptance',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: AuthScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Sign Up'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign Up'));
    await tester.pumpAndSettle();

    expect(find.text('Confirm Password'), findsOneWidget);
    expect(
      find.text('I accept the Voltare Terms of Service and Privacy Policy.'),
      findsOneWidget,
    );
  });

  group('a sign-in without a VOLTARE account', () {
    Future<_Choices> open(WidgetTester tester, String code) async {
      late _Choices auth;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => auth = _Choices(ref, code)),
        ],
        child: const MaterialApp(home: AuthScreen()),
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'a@example.com');
      await tester.enterText(find.byType(TextField).at(1), 'secret-pass');
      final submit = find.widgetWithText(ElevatedButton, 'Login');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      return auth;
    }

    testWidgets('asks which account is meant instead of creating a candidate', (tester) async {
      final auth = await open(tester, AccountChoiceCode.newAccount);
      expect(find.text('How will you use VOLTARE?'), findsOneWidget);
      expect(auth.calls, isEmpty);
      await tester.tap(find.text('I represent a college'));
      await tester.pumpAndSettle();
      expect(auth.calls, ['college']);
    });

    testWidgets('creates nothing when cancelled', (tester) async {
      final auth = await open(tester, AccountChoiceCode.newAccount);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(auth.calls, ['cancel']);
    });

    testWidgets('sends a wrongly registered college to the administrator', (tester) async {
      final auth = await open(tester, AccountChoiceCode.candidateAccount);
      await tester.tap(find.text('Ask for correction'));
      await tester.pump();
      expect(find.text('Enter the name of your institution.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'College / Institution Name'), 'Hill College');
      await tester.tap(find.text('Ask for correction'));
      await tester.pumpAndSettle();
      expect(auth.calls, ['request Hill College', 'cancel']);
      expect(find.textContaining('Sent to the administrator'), findsOneWidget);
    });
  });

  testWidgets('an account is deleted only after confirming, and a wrong password keeps it', (tester) async {
    late _Choices auth;
    await tester.pumpWidget(ProviderScope(
      overrides: [authProvider.overrideWith((ref) => auth = _Choices(ref, ''))],
      child: MaterialApp(home: Scaffold(body: Builder(
        builder: (context) => TextButton(onPressed: () => showDeleteAccountDialog(context), child: const Text('open'))))),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final delete = find.widgetWithText(FilledButton, 'Delete account');
    await tester.enterText(find.byType(TextField), 'wrong');
    await tester.pump();
    expect(tester.widget<FilledButton>(delete).onPressed, isNull);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Wrong password.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'right');
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Your account has been deleted.'), findsOneWidget);
    expect(auth.calls, ['delete wrong', 'delete right']);
  });

  for (final (name, enabled, text) in [
    ('is switched off', false, 'You cannot delete your account in the app yet.'),
    ('cannot be checked', null, 'Could not check whether deletion is available.'),
  ]) {
    testWidgets('deletion is not offered when it $name', (tester) async {
      late _Choices auth;
      await tester.pumpWidget(ProviderScope(
        overrides: [authProvider.overrideWith((ref) => auth = _Choices(ref, '', enabled: enabled))],
        child: MaterialApp(home: Scaffold(body: Builder(
          builder: (context) => TextButton(onPressed: () => showDeleteAccountDialog(context), child: const Text('open'))))),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
      expect(find.text('Delete account'), findsNothing);
      expect(find.text('Contact Administrator'), enabled == false ? findsOneWidget : findsNothing);
      expect(auth.calls, isEmpty);
    });
  }

  testWidgets('policy links appear only for published https addresses', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: PolicyLinks(
        privacyUrl: 'https://example.com/privacy', termsUrl: 'http://example.com/terms'))));
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('Terms'), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: PolicyLinks(privacyUrl: '', termsUrl: ''))));
    expect(find.byType(TextButton), findsNothing);
  });
}

class _Choices extends AuthController {
  _Choices(super.ref, this.code, {this.enabled = true}) {
    state = const AuthSessionState(splashCompleted: true, isRestoring: false);
  }
  final String code;
  final bool? enabled;
  final calls = <String>[];

  @override
  Future<bool> accountDeletionEnabled() async => enabled ?? (throw StateError('offline'));
  @override
  bool get signsInWithPassword => true;
  @override
  Future<bool> signInWithEmail(String email, String password) async {
    state = state.copyWith(accountChoice: code);
    return false;
  }

  @override
  Future<bool> continueAsCollege() async {
    calls.add('college');
    state = state.copyWith();
    return false;
  }

  @override
  Future<void> cancelPendingCollegeRegistration() async => calls.add('cancel');
  @override
  Future<String?> requestCollegeAccount(String institutionName) async {
    calls.add('request $institutionName');
    return null;
  }

  @override
  Future<String?> deleteAccount({String? password}) async {
    calls.add('delete $password');
    return password == 'right' ? null : 'Wrong password.';
  }
}
