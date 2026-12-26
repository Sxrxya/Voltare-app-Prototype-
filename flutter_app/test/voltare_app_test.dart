import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voltare_app/core/config/app_config.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/data/demo_database.dart';
import 'package:voltare_app/main.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/splash_screen.dart';
import 'package:voltare_app/widgets/voltare_error_view.dart';

import 'support/fake_video_player.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    VoltareTheme.useSystemFontsForTest = true;
  });

  setUp(() async {
    FakeVideoPlayer.installFailing();
    SharedPreferences.setMockInitialValues({});
    if (AppConfig.demoMode) {
      await DemoDatabase.instance.resetToSeed();
      await DemoDatabase.instance.saveActiveSessionUserId(null);
    }
  });

  testWidgets('404 error view displays the supplied illustration',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: VoltareErrorView(
          message: 'Check your connection.',
          onRetry: () async {},
        ),
      ),
    );

    expect(find.text('404'), findsOneWidget);
    expect(find.text('Check your connection.'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });

  group('VOLTARE Demo Mode Authentication & Cross-Role Workflows', () {
    test('Authenticates all four demo roles with Voltare@Demo2026', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      const expected = {
        'admin@voltare.example': UserRole.superAdmin,
        'recruiter@voltare.example': UserRole.recruiter,
        'candidate@voltare.example': UserRole.candidate,
        'college@voltare.example': UserRole.college,
      };

      for (final entry in expected.entries) {
        final ok = await container
            .read(authProvider.notifier)
            .signInWithEmail(entry.key, DemoDatabase.demoPassword);
        expect(ok, isTrue, reason: 'Login should succeed for ${entry.key}');
        expect(container.read(authProvider).user?.role, entry.value);
        await container.read(authProvider.notifier).signOut();
      }
    });

    test('Dedicated demo admin sign-in rejects non-administrator accounts',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final adminSuccess = await container
          .read(authProvider.notifier)
          .signInAsAdmin('admin@voltare.example', DemoDatabase.demoPassword);
      expect(adminSuccess, isTrue);
      expect(container.read(authProvider).user?.role, UserRole.superAdmin);

      await container.read(authProvider.notifier).signOut();
      final candidateSuccess = await container
          .read(authProvider.notifier)
          .signInAsAdmin(
              'candidate@voltare.example', DemoDatabase.demoPassword);
      expect(candidateSuccess, isFalse);
      expect(container.read(authProvider).isAuthenticated, isFalse);
    });

    test('Demo OTP 123456 succeeds and invalid OTP fails', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final bad = await container.read(authProvider.notifier).verifyPhoneOtp(
            phone: '+919820011223',
            code: '000000',
          );
      expect(bad, isFalse);

      final good = await container.read(authProvider.notifier).verifyPhoneOtp(
            phone: '+919820011223',
            code: DemoDatabase.demoOtpCode,
          );
      expect(good, isTrue);
      expect(container.read(authProvider).isAuthenticated, isTrue);
    });

    test(
      'Admin-created job persists and immediately appears in Candidate openJobs; closing removes it',
      () async {
        final adminContainer = ProviderContainer();
        addTearDown(adminContainer.dispose);

        await adminContainer.read(authProvider.notifier).signInWithEmail(
            'admin@voltare.example', DemoDatabase.demoPassword);

        final created =
            await adminContainer.read(voltareDataProvider.notifier).createJob(
                  const JobRecord(
                    wixRecordId: 'wix_test_staff_eng',
                    jobId: 'VLT-909',
                    jobTitle: 'Staff Flutter Engineer',
                    companyName: 'Voltare Core',
                    domain: 'Engineering',
                    location: 'Bengaluru, IN',
                    jobType: 'Full-time',
                    compensation: '₹28 LPA',
                    experience: '3–5 Years',
                    summary:
                        'Lead mobile architecture across Android, iOS, and Web.',
                    isOpen: true,
                    closingDate: '2027-03-15',
                    postedAt: '2026-10-01T10:00:00Z',
                  ),
                );
        expect(created.jobTitle, 'Staff Flutter Engineer');

        final candidateContainer = ProviderContainer();
        addTearDown(candidateContainer.dispose);

        await candidateContainer.read(authProvider.notifier).signInWithEmail(
              'candidate@voltare.example',
              DemoDatabase.demoPassword,
            );

        final openTitles = candidateContainer
            .read(voltareDataProvider)
            .openJobs
            .map((j) => j.jobTitle)
            .toList();
        expect(openTitles, contains('Staff Flutter Engineer'));

        // Close role from Recruiter portal and verify Candidate view hides it
        await adminContainer
            .read(voltareDataProvider.notifier)
            .toggleJobStatus('wix_test_staff_eng', false);
        await candidateContainer
            .read(voltareDataProvider.notifier)
            .refreshAll();

        final openAfterClose = candidateContainer
            .read(voltareDataProvider)
            .openJobs
            .map((j) => j.jobTitle)
            .toList();
        expect(openAfterClose, isNot(contains('Staff Flutter Engineer')));
      },
    );

    test(
      'Candidate application submission + resume upload syncs with Admin status update',
      () async {
        final candContainer = ProviderContainer();
        addTearDown(candContainer.dispose);

        await candContainer.read(authProvider.notifier).signInWithEmail(
              'candidate@voltare.example',
              DemoDatabase.demoPassword,
            );

        await candContainer.read(authProvider.notifier).uploadResume(
              fileName: 'Rahul_Updated_CV.pdf',
              mimeType: 'application/pdf',
              bytes: Uint8List.fromList([37, 80, 68, 70]),
            );
        expect(
          candContainer.read(authProvider).user?.resumeName,
          'Rahul_Updated_CV.pdf',
        );

        final targetJob = candContainer
            .read(voltareDataProvider)
            .openJobs
            .firstWhere((j) => j.wixRecordId == 'wix_job_102');

        final submitted = await candContainer
            .read(voltareDataProvider.notifier)
            .submitApplication(targetJob);
        expect(submitted.applicationStatus, ApplicationStatus.submitted);

        // Admin advances stage to Selected
        final adminContainer = ProviderContainer();
        addTearDown(adminContainer.dispose);
        await adminContainer.read(authProvider.notifier).signInWithEmail(
              'admin@voltare.example',
              DemoDatabase.demoPassword,
            );

        await adminContainer
            .read(voltareDataProvider.notifier)
            .updateApplicationStatus(
              submitted.applicationId,
              ApplicationStatus.selected,
            );

        await candContainer.read(voltareDataProvider.notifier).refreshAll();
        final refreshedApp = candContainer
            .read(voltareDataProvider)
            .applications
            .firstWhere((a) => a.applicationId == submitted.applicationId);
        expect(refreshedApp.applicationStatus, ApplicationStatus.selected);
      },
    );

    test(
      'College registration starts pending, awaits Admin approval, and supports student roster updates',
      () async {
        final colContainer = ProviderContainer();
        addTearDown(colContainer.dispose);

        final started =
            await colContainer.read(authProvider.notifier).registerCollege(
                  representativeName: 'Dr. Kavitha Rao',
                  email: 'tpo@horizon.edu.example',
                  password: DemoDatabase.demoPassword,
                  phone: '+919988776655',
                  institutionName: 'Horizon Institute of Engineering',
                  designation: 'Dean Placements',
                  address: 'Pune, MH',
                );
        expect(started, isFalse);
        expect(colContainer.read(authProvider).pendingCollegeAuth, isNotNull);
        expect(colContainer.read(authProvider).user, isNull);

        final registered = await colContainer
            .read(authProvider.notifier)
            .completeCollegeRegistration(
              representativeName: 'Dr. Kavitha Rao',
              phone: '+919988776655',
              institutionName: 'Horizon Institute of Engineering',
              designation: 'Dean Placements',
              address: 'Pune, MH',
            );
        expect(registered, isTrue);
        expect(colContainer.read(authProvider).user?.collegeVerified, isFalse);

        final newCollegeId = colContainer.read(authProvider).user!.collegeId!;

        final adminContainer = ProviderContainer();
        addTearDown(adminContainer.dispose);
        await adminContainer.read(authProvider.notifier).signInWithEmail(
              'admin@voltare.example',
              DemoDatabase.demoPassword,
            );
        await adminContainer
            .read(voltareDataProvider.notifier)
            .updateCollegeVerification(newCollegeId, 'verified');

        await colContainer.read(authProvider.notifier).refreshUserSession();
        expect(colContainer.read(authProvider).user?.collegeVerified, isTrue);

        await colContainer.read(voltareDataProvider.notifier).saveStudent(
              StudentRecord(
                studentId: 'stu_test_99',
                candidateId: 'cand_test_99',
                collegeId: newCollegeId,
                fullName: 'Meenakshi Iyer',
                email: 'meenakshi@horizon.edu.example',
                department: 'CSE',
                graduationYear: 2026,
                cgpa: '9.15',
                placementStatus: 'Placed',
                applicationsCount: 2,
                placedCompany: 'Aurelia FinTech Systems',
              ),
            );
        final roster = colContainer.read(voltareDataProvider).students;
        expect(
          roster.any((s) => s.fullName == 'Meenakshi Iyer'),
          isTrue,
        );
      },
    );

    test('Validates Fillout HTTPS allowlist safely', () {
      expect(
        AppConfig.isSafeApplyUrl('https://forms.fillout.com/t/voltare-demo'),
        isTrue,
      );
      expect(
        AppConfig.isSafeApplyUrl('http://forms.fillout.com/t/insecure'),
        isFalse,
      );
      expect(
        AppConfig.isSafeApplyUrl('https://evil.example.com/phish'),
        isFalse,
      );
    });

    test('VCI Report builds weighted composite score and toggles cleanly',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(authProvider.notifier).signInWithEmail(
          'candidate@voltare.example', DemoDatabase.demoPassword);

      final user = container.read(authProvider).user!;
      expect(user.hasCompletedVci, isTrue);

      final report = VciReport.forUser(user);
      expect(report.compositeScore, 73.3);
      expect(report.dimensions.length, 5);
      expect(report.competencies.length, 5);

      await container.read(authProvider.notifier).toggleVciAssessment();
      expect(container.read(authProvider).user?.hasCompletedVci, isFalse);
    });
  });

  group('Android Viewport (360x740) & Back Navigation Widget QA', () {
    testWidgets(
      'Boots splash -> auth -> 1-tap Candidate login, switches tabs, handles Android back without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const ProviderScope(
            child: VoltareApp(),
          ),
        );
        expect(find.byType(SplashScreen), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 1200));
        await tester.pumpAndSettle();

        expect(find.text('Your Career. Our Priority.'), findsOneWidget);
        expect(find.text('1-Tap Demo Role Access'), findsOneWidget);
        expect(find.text('Continue with Google'), findsOneWidget);

        // 1-tap Candidate demo login
        await tester.ensureVisible(find.text('candidate@voltare.example'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('candidate@voltare.example'));
        await tester.pumpAndSettle();

        expect(find.text('Hello, Rahul!'), findsNothing);
        expect(find.text('YOUR NEXT'), findsOneWidget);
        expect(find.text('Opportunity\nAwaits'), findsOneWidget);
        expect(find.text('Create Your Professional Resume'), findsOneWidget);
        expect(find.text('Open Vitae'), findsOneWidget);
        expect(find.textContaining('vitae.voltare.in'), findsNothing);
        expect(find.text('New Jobs'), findsOneWidget);
        expect(find.text('Applications'), findsOneWidget);
        await tester.drag(find.byType(ListView).first, const Offset(0,-360));
        await tester.pumpAndSettle();
        expect(find.text('Latest Jobs'), findsOneWidget);
        await tester.drag(find.byType(ListView).first, const Offset(0,360));
        await tester.pumpAndSettle();
        expect(find.text('DEMO MODE'), findsNothing);

        // Navigate to Jobs tab, then VCI tab, then Applications tab
        await tester.tap(find.text('Jobs').last);
        await tester.pumpAndSettle();
        expect(find.text('Explore Jobs'), findsOneWidget);

        await tester.tap(find.text('VCI').last);
        await tester.pumpAndSettle();
        expect(find.text('CANDIDATE INFORMATION'), findsOneWidget);

        // Simulate Android system back button -> should return to Home tab (index 0)
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Opportunity\nAwaits'), findsOneWidget);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'College portal renders at 360x740 and the Admin portal is blocked on mobile',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const ProviderScope(
            child: VoltareApp(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 1200));
        await tester.pumpAndSettle();

        // 1-tap College Admin login
        await tester.ensureVisible(find.text('college@voltare.example'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('college@voltare.example'));
        await tester.pumpAndSettle();

        expect(find.text('Welcome, College!'), findsOneWidget);

        await tester.tap(find.text('Students').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reports').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Profile').last);
        await tester.pumpAndSettle();

        // Logout back to Auth and sign in as Super Admin
        await tester.ensureVisible(find.text('Logout'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Logout'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('admin@voltare.example'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('admin@voltare.example'));
        await tester.pumpAndSettle();

        expect(find.text('Admin dashboard is web-only'), findsOneWidget);
        expect(find.text('Open Roles'), findsNothing);
        await tester.tap(find.text('Sign out'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );
  });
}
