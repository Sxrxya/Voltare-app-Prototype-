import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:voltare_app/core/config/app_config.dart';
import 'package:voltare_app/screens/auth_screens.dart';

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
}
