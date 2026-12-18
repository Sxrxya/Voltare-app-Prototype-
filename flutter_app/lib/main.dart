import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_config.dart';
import 'core/theme/voltare_theme.dart';
import 'router/app_router.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Google sign-in uses Firebase on Android and web, including in demo mode.
  final initializeFirebase =
      !AppConfig.demoMode || AppConfig.supportsGoogleSignIn;
  if (initializeFirebase) {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );

      debugPrint('Firebase initialized successfully.');
    } catch (err) {
      debugPrint('Firebase initialization failed: $err');
    }
  }

  runApp(
    const ProviderScope(
      child: VoltareApp(),
    ),
  );
}

class VoltareApp extends ConsumerWidget {
  const VoltareApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(goRouterProvider);

    return MaterialApp.router(
      title: 'VOLTARE — Talent, Elevated',
      debugShowCheckedModeBanner: false,
      theme: VoltareTheme.buildTheme(),
      routerConfig: router,
    );
  }
}
