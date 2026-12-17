import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/config/app_config.dart';
import 'core/theme/voltare_theme.dart';
import 'router/app_router.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Only initialize Firebase when DEMO_MODE=false (Production Mode).
  // In DEMO_MODE=true, isolated local demo adapters run without requiring
  // google-services.json or GoogleService-Info.plist on device.
  if (!AppConfig.demoMode) {
    try {
      if (AppConfig.hasFirebaseWebOptions) {
        await Firebase.initializeApp(
          options: const FirebaseOptions(
            apiKey: AppConfig.firebaseApiKey,
            appId: AppConfig.firebaseAppId,
            messagingSenderId: AppConfig.firebaseMessagingSenderId,
            projectId: AppConfig.firebaseProjectId,
            storageBucket: AppConfig.firebaseStorageBucket,
          ),
        );
      } else {
        await Firebase.initializeApp();
      }
    } catch (err) {
      debugPrint('Firebase production initialization skipped/failed: $err');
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
