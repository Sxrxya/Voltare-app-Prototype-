import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/college_shell.dart';

class _FixedAuthController extends AuthController {
  _FixedAuthController(super.ref, AuthUser user) {
    state = AuthSessionState(
      user: user,
      splashCompleted: true,
      isRestoring: false,
    );
  }
}

void main() {
  group('AuthUser college approval status helpers', () {
    test('distinguishes pending, approved, and rejected states accurately', () {
      final pending = AuthUser.fromJson(const {
        'id': 'col-1',
        'email': 'tpo@example.edu',
        'role': 'college',
        'fullName': 'Coordinator',
        'collegeVerified': false,
        'collegeApprovalStatus': 'pending',
      });
      expect(pending.isCollegePending, isTrue);
      expect(pending.isCollegeApproved, isFalse);
      expect(pending.isCollegeRejected, isFalse);

      final rejected = AuthUser.fromJson(const {
        'id': 'col-2',
        'email': 'tpo@example.edu',
        'role': 'college',
        'fullName': 'Coordinator',
        'collegeVerified': false,
        'collegeApprovalStatus': 'rejected',
      });
      expect(rejected.isCollegeRejected, isTrue);
      expect(rejected.isCollegeApproved, isFalse);
      expect(rejected.isCollegePending, isFalse);

      final approved = AuthUser.fromJson(const {
        'id': 'col-3',
        'email': 'tpo@example.edu',
        'role': 'college',
        'fullName': 'Coordinator',
        'collegeVerified': true,
        'collegeApprovalStatus': 'approved',
      });
      expect(approved.isCollegeApproved, isTrue);
      expect(approved.isCollegeRejected, isFalse);
      expect(approved.isCollegePending, isFalse);
    });
  });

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

      expect(find.text('Partnership Request Submitted!'), findsOneWidget);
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
