import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/config/app_config.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../screens/admin_login_screen.dart';
import '../screens/admin_shell.dart';
import '../screens/auth_screens.dart';
import '../screens/candidate_profile_screen.dart';
import '../screens/candidate_shell.dart';
import '../screens/career_reads_screen.dart';
import '../screens/college_shell.dart';
import '../screens/job_detail_screen.dart';
import '../screens/recruiter_shell.dart';
import '../screens/splash_screen.dart';
import '../widgets/voltare_error_view.dart';

String homeRouteForRole(UserRole role) {
  switch (role) {
    case UserRole.candidate:
      return '/candidate';
    case UserRole.college:
      return '/college';
    case UserRole.recruiter:
      return '/recruiter';
    case UserRole.superAdmin:
      return AppConfig.isWeb ? '/admin' : '/admin-unavailable';
  }
}

class _RouterRefreshNotifier extends ChangeNotifier {
  _RouterRefreshNotifier(Ref ref) {
    ref.listen<AuthSessionState>(authProvider, (_, __) => notifyListeners());
  }
}

final goRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier(ref);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refreshNotifier,
    errorBuilder: (context, state) => VoltareErrorView(
      message: 'We could not find the page you requested.',
      onRetry: () async => context.go('/'),
    ),
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      final loc = state.matchedLocation;

      if (!AppConfig.isWeb && (loc == '/admin' || loc.startsWith('/admin/'))) {
        return auth.isAuthenticated ? '/admin-unavailable' : '/auth';
      }

      if (!auth.splashCompleted || auth.isRestoring) {
        return loc == '/splash' ? null : '/splash';
      }

      if (!auth.isAuthenticated) {
        return loc == '/auth' || loc == '/admin/login' ? null : '/auth';
      }

      final targetHome = homeRouteForRole(auth.user!.role);

      if (loc == '/splash' || loc == '/auth' || loc == '/') {
        return targetHome;
      }
      if (loc == '/admin/login') return targetHome;
      if (loc == '/admin-unavailable') {
        return auth.user!.role == UserRole.superAdmin && !AppConfig.isWeb
            ? null
            : targetHome;
      }

      // Role isolation guards
      if (loc.startsWith('/candidate') &&
          auth.user!.role != UserRole.candidate) {
        return targetHome;
      }
      if (loc.startsWith('/college') && auth.user!.role != UserRole.college) {
        return targetHome;
      }
      if (loc.startsWith('/college/') &&
          auth.user!.role == UserRole.college &&
          !auth.user!.isCollegeApproved) {
        return '/college';
      }
      if (loc.startsWith('/jobs/') &&
          auth.user!.role == UserRole.college &&
          !auth.user!.isCollegeApproved) {
        return '/college';
      }
      if (loc.startsWith('/recruiter') &&
          auth.user!.role != UserRole.recruiter) {
        return targetHome;
      }
      if (loc.startsWith('/admin') && auth.user!.role != UserRole.superAdmin) {
        return targetHome;
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/auth',
        builder: (context, state) => const AuthScreen(),
      ),
      GoRoute(
        path: '/admin/login',
        builder: (context, state) => const AdminLoginScreen(),
      ),
      GoRoute(
        path: '/admin-unavailable',
        builder: (context, state) => const AdminPlatformBlockedScreen(),
      ),
      GoRoute(
        path: '/candidate',
        builder: (context, state) => const CandidateShell(),
      ),
      GoRoute(
        path: '/candidate/profile',
        builder: (context, state) => const CandidateProfileScreen(),
      ),
      GoRoute(
        path: '/candidate/edit-profile',
        builder: (context, state) => const CandidateEditProfileScreen(),
      ),
      GoRoute(
        path: '/candidate/career-reads',
        builder: (context, state) => const CareerReadsScreen(),
      ),
      GoRoute(
        path: '/candidate/career-reads/:id',
        builder: (context, state) =>
            CareerArticleScreen(articleId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/college',
        builder: (context, state) => const CollegeShell(),
      ),
      GoRoute(
        path: '/recruiter',
        builder: (context, state) => const RecruiterShell(),
      ),
      GoRoute(
        path: '/admin',
        builder: (context, state) => const AdminShell(),
      ),
      GoRoute(
        path: '/jobs/:id',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return JobDetailScreen(jobIdOrRecordId: id);
        },
      ),
    ],
  );
});
