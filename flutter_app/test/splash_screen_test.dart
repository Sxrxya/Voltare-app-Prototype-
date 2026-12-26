import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/splash_screen.dart';
import 'package:voltare_app/widgets/voltare_logo.dart';

import 'support/fake_video_player.dart';

class _Auth extends AuthController {
  _Auth(super.ref);
  int completions = 0;

  @override
  void completeSplash() {
    completions++;
    super.completeSplash();
  }
}

/// Disposal awaits a stream cancellation, which runs outside the fake clock.
Future<void> _flushDisposal(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
}

void main() {
  late _Auth auth;

  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith((ref) => auth = _Auth(ref))],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          // Kept after completion, to catch anything that fires twice.
          home: Consumer(
            builder: (_, ref, __) {
              ref.watch(authProvider);
              return const SplashScreen();
            },
          ),
        ),
      ),
    );
  }

  testWidgets('a video that never loads shows the brand, then times out',
      (tester) async {
    final video = FakeVideoPlayer.install();
    await open(tester, textScale: 2);
    expect(find.text('VOLTARE'), findsOneWidget);
    expect(find.byType(VoltareSymbol), findsOneWidget);
    expect(find.byType(VideoPlayer), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(milliseconds: 4900));
    expect(auth.completions, 0);
    await tester.pump(const Duration(milliseconds: 200));
    expect(auth.completions, 1);

    // Loading after the timeout must not start playback or finish again.
    video.load();
    await tester.pump(const Duration(seconds: 30));
    expect(video.playing, isFalse);
    expect(auth.completions, 1);
    await tester.pumpWidget(const SizedBox());
    await _flushDisposal(tester);
    expect(video.disposed, isTrue);
  });

  testWidgets('a video that cannot load completes the splash', (tester) async {
    final video = FakeVideoPlayer.install();
    await open(tester);
    await tester.pump();
    video.fail();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(auth.completions, 1);
    await tester.pump(const Duration(seconds: 30));
    expect(auth.completions, 1);
  });

  testWidgets('the video replaces the brand and finishes once at its end',
      (tester) async {
    final video = FakeVideoPlayer.install();
    await open(tester);
    await tester.pump();
    video.load();
    await tester.pump();
    await tester.pump();
    expect(find.byType(VideoPlayer), findsOneWidget);
    expect(find.text('VOLTARE'), findsNothing);
    expect(video.playing, isTrue);

    // Past the start limit: a playing video is not cut short.
    video.position = const Duration(seconds: 6);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(auth.completions, 0);

    video.position = FakeVideoPlayer.length;
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(auth.completions, 1);
    await tester.tap(find.byType(SplashScreen));
    await tester.pump(const Duration(seconds: 30));
    expect(auth.completions, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('a stalled or broken video still completes the splash',
      (tester) async {
    for (final breaks in [false, true]) {
      final video = FakeVideoPlayer.install();
      await open(tester);
      await tester.pump();
      video.load();
      await tester.pump();
      await tester.pump();
      expect(video.playing, isTrue);
      if (breaks) {
        video.fail();
        await tester.pump();
      } else {
        await tester.pump(const Duration(seconds: 12));
        expect(auth.completions, 0);
        await tester.pump(const Duration(seconds: 2));
      }
      expect(auth.completions, 1);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    }
  });

  testWidgets('leaving while the video loads is safe', (tester) async {
    final video = FakeVideoPlayer.install();
    await open(tester);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    video.load();
    await tester.pump(const Duration(seconds: 30));
    await _flushDisposal(tester);
    expect(video.disposed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
