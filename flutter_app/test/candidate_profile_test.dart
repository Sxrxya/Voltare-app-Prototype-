import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/data/demo_database.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/candidate_profile_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    VoltareTheme.useSystemFontsForTest = true;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await DemoDatabase.instance.resetToSeed();
    await DemoDatabase.instance.saveActiveSessionUserId(null);
  });

  Future<ProviderContainer> pumpProfile(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.runAsync(() => container
        .read(authProvider.notifier)
        .signInWithEmail('candidate@voltare.example', DemoDatabase.demoPassword));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: VoltareTheme.buildTheme(),
          home: const CandidateProfileScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  for (final size in const [Size(320, 568), Size(360, 740), Size(430, 932)]) {
    testWidgets('profile renders all rows without overflow at $size',
        (tester) async {
      final container = await pumpProfile(tester, size);
      final user = container.read(authProvider).user!;

      expect(find.text('My Profile'), findsOneWidget);
      expect(find.text(user.fullName), findsOneWidget);
      expect(find.text(user.email), findsOneWidget);
      for (final label in const [
        'My Applications',
        'Edit Profile',
        'Notifications',
        'Resume',
        'LinkedIn Profile',
        'VCI Assessment',
        'Logout',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // The demo toggle is gone; a status indicator replaces it.
      expect(find.byType(Switch), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('VCI status reflects the user record, not a hardcoded value',
      (tester) async {
    final container = await pumpProfile(tester, const Size(360, 740));
    expect(container.read(authProvider).user!.hasCompletedVci, isTrue);
    expect(find.text('Completed'), findsOneWidget);

    await tester.runAsync(
        () => container.read(authProvider.notifier).toggleVciAssessment());
    await tester.pumpAndSettle();
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Completed'), findsNothing);
  });

  testWidgets('Logout asks for confirmation and Cancel keeps the session',
      (tester) async {
    final container = await pumpProfile(tester, const Size(360, 740));

    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();
    expect(find.text('Log out?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(container.read(authProvider).user, isNotNull);

    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log out'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(container.read(authProvider).user, isNull);
  });
}
