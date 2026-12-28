import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/candidate_shell.dart';
import 'package:voltare_app/widgets/voltare_logo.dart';

class _TestAuthController extends AuthController {
  _TestAuthController(super.ref, AuthUser user) {
    state = AuthSessionState(
      user: user,
      splashCompleted: true,
      isRestoring: false,
    );
  }
}

class _TestDataController extends VoltareDataController {
  _TestDataController(super.ref, VoltareDataState initial) {
    state = initial;
  }

  @override
  Future<void> refreshAll() async {}
}

void main() {
  setUpAll(() {
    VoltareTheme.useSystemFontsForTest = true;
  });

  const testCandidate = AuthUser(
    id: 'cand-1',
    email: 'candidate@example.com',
    role: UserRole.candidate,
    fullName: 'Rahul Sharma',
    hasCompletedVci: true,
  );

  final testJobs = [
    const JobRecord(
      wixRecordId: 'rec-1',
      jobId: 'VLT-201',
      jobTitle: 'Product Design Associate (UI/UX)',
      companyName: 'Kora Mobility Studio',
      domain: 'Design',
      location: 'Bengaluru',
      jobType: 'Full-time',
      compensation: '₹8 LPA',
      summary: 'Design mobile interfaces.',
      isOpen: true,
      closingDate: '2027-02-28',
      postedAt: '2026-12-01T00:00:00.000Z',
    ),
    const JobRecord(
      wixRecordId: 'rec-2',
      jobId: 'VLT-202',
      jobTitle: 'Data & Decision Analyst',
      companyName: 'Meridian Health Analytics',
      domain: 'Analytics',
      location: 'Hyderabad',
      jobType: 'Internship',
      compensation: '₹25k/mo',
      summary: 'Analyze product metrics.',
      isOpen: true,
      closingDate: '2027-02-28',
      postedAt: '2026-12-02T00:00:00.000Z',
    ),
  ];

  final testApps = [
    const ApplicationRecord(
      applicationId: 'app-1',
      candidateId: 'cand-1',
      candidateName: 'Rahul Sharma',
      candidateEmail: 'candidate@example.com',
      wixJobRecordId: 'rec-1',
      jobId: 'VLT-201',
      jobTitleSnapshot: 'Product Design Associate (UI/UX)',
      companyNameSnapshot: 'Kora Mobility Studio',
      resumeName: 'Resume.pdf',
      applicationStatus: ApplicationStatus.submitted,
      submissionSource: 'native',
      submittedAt: '2026-12-05T00:00:00.000Z',
      updatedAt: '2026-12-05T00:00:00.000Z',
    ),
  ];

  Widget buildHarness() {
    return ProviderScope(
      overrides: [
        authProvider.overrideWith(
          (ref) => _TestAuthController(ref, testCandidate),
        ),
        voltareDataProvider.overrideWith(
          (ref) => _TestDataController(
            ref,
            VoltareDataState(
              jobs: testJobs,
              applications: testApps,
            ),
          ),
        ),
      ],
      child: MaterialApp(
        theme: VoltareTheme.buildTheme(),
        home: const CandidateShell(),
      ),
    );
  }

  for (final size in [const Size(360, 740), const Size(412, 915)]) {
    testWidgets(
        'Candidate Home matches luxury layout and live stats at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      // Removed greeting & demo banner
      expect(find.textContaining('Hello,'), findsNothing);
      expect(find.text('DEMO MODE'), findsNothing);

      // Header & Hero
      expect(find.text('VOLTARE'), findsNothing);
      expect(find.byType(VoltareSymbol), findsOneWidget);
      expect(find.text('YOUR NEXT'), findsOneWidget);
      expect(find.text('Opportunity\nAwaits'), findsOneWidget);
      expect(find.text('Explore jobs. Build your career.'), findsOneWidget);

      // Live stats (2 jobs, 1 application)
      expect(find.text('New Jobs'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Applications'), findsWidgets);
      expect(find.text('1'), findsOneWidget);

      // Resume builder banner (no raw URL shown)
      expect(find.text('Create Your Professional Resume'), findsOneWidget);
      expect(
        find.text('Build, customize and download your resume.'),
        findsOneWidget,
      );
      expect(find.text('Open Vitae'), findsOneWidget);
      expect(find.textContaining('vitae.voltare.in'), findsNothing);

      // Latest Jobs & navigation (scroll into view for smaller viewports)
      await tester.scrollUntilVisible(
        find.text('Data & Decision Analyst'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Latest Jobs'), findsOneWidget);
      expect(find.text('Product Design Associate (UI/UX)'), findsOneWidget);
      expect(find.text('Data & Decision Analyst'), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Jobs'), findsOneWidget);
      expect(find.text('VCI'), findsOneWidget);

      // Verify 3 nav destinations have equal width
      final homeBox = tester.getSize(find
          .ancestor(
            of: find.text('Home'),
            matching: find.byType(InkWell),
          )
          .first);
      final jobsBox = tester.getSize(find
          .ancestor(
            of: find.text('Jobs'),
            matching: find.byType(InkWell),
          )
          .first);
      final vciBox = tester.getSize(find
          .ancestor(
            of: find.text('VCI'),
            matching: find.byType(InkWell),
          )
          .first);
      expect((homeBox.width - jobsBox.width).abs(), lessThan(1.5));
      expect((jobsBox.width - vciBox.width).abs(), lessThan(1.5));

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Candidate Jobs page renders luxury search, filters, and job cards without hero at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Jobs'));
      await tester.pumpAndSettle();

      expect(find.text('Explore Jobs'), findsOneWidget);
      expect(find.text('Discover Your Next Opportunity'), findsNothing);
      expect(find.text('Explore jobs that match your skills.'), findsNothing);
      expect(find.text('Applications'), findsNothing);

      expect(find.text('Search role or city...'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Full-time'), findsWidgets);
      expect(find.text('Internship'), findsWidgets);
      expect(find.text('Remote'), findsOneWidget);

      expect(find.text('Product Design Associate (UI/UX)'), findsOneWidget);
      expect(find.text('₹8 LPA'), findsOneWidget);
      expect(find.text('Apply Now'), findsWidgets);

      // Filter by Internship
      await tester.tap(find.text('Internship').first);
      await tester.pumpAndSettle();
      expect(find.text('Product Design Associate (UI/UX)'), findsNothing);
      expect(find.text('Data & Decision Analyst'), findsOneWidget);
      expect(find.text('₹25k/mo'), findsOneWidget);

      // Reset to All and search
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'Kora',
      );
      await tester.pumpAndSettle();
      expect(find.text('Product Design Associate (UI/UX)'), findsNothing,
          reason: 'client names cannot be searched');
      await tester.enterText(find.byType(TextField).first, 'product design');
      await tester.pumpAndSettle();
      expect(find.textContaining('Kora'), findsNothing);
      expect(find.text('Product Design Associate (UI/UX)'), findsOneWidget);
      expect(find.text('Data & Decision Analyst'), findsNothing);

      expect(tester.takeException(), isNull);
    });
  }
}
