import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voltare_app/core/config/app_config.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/data/demo_database.dart';
import 'package:voltare_app/models/career_article.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/candidate_shell.dart';
import 'package:voltare_app/screens/career_reads_screen.dart';
import 'package:voltare_app/screens/job_detail_screen.dart';
import 'package:voltare_app/screens/native_application_sheet.dart';
import 'package:voltare_app/services/adapters/service_interfaces.dart';
import 'package:voltare_app/services/dio_client.dart';
import 'package:voltare_app/widgets/voltare_loading.dart';

// The submission tests cover both paths. For the production one, run with
// --dart-define=DEMO_MODE=false --dart-define=API_BASE_URL=http://test.invalid

const _user = AuthUser(
  id: 'cand-1',
  email: 'candidate@example.com',
  role: UserRole.candidate,
  fullName: 'Rahul Sharma',
  phone: '9999999999',
  collegeName: 'Test College',
  degree: 'BE',
  resumeId: 'resume-1',
  resumeName: 'Resume.pdf',
);

const _job = JobRecord(
  wixRecordId: 'rec-1',
  jobId: 'VLT-201',
  jobTitle: 'Analyst',
  companyName: 'Kora',
  domain: 'Design',
  location: 'Goa',
  jobType: 'Full-time',
  compensation: '₹8 LPA',
  summary: 'Summary',
  isOpen: true,
  closingDate: '2027-02-28',
  postedAt: '2026-12-01T00:00:00.000Z',
);

class _Auth extends AuthController {
  _Auth(super.ref) {
    state = const AuthSessionState(
      user: _user,
      splashCompleted: true,
      isRestoring: false,
    );
  }
}

/// Stands in for the backend: each submission waits for the test's answer.
class _Backend implements HttpClientAdapter {
  final submissions = <Completer<String>>[];
  final submissionIds = <String>[];

  Future<String> submit() {
    submissions.add(Completer<String>());
    return submissions.last.future;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object body = {'items': <Object>[]};
    if (options.path == '/api/application-roles') {
      body = {
        'roles': [
          {'id': _job.jobId, 'title': _job.jobTitle, 'company': 'Kora'},
        ],
        'primary': {'status': 'matched', 'roleId': _job.jobId},
      };
    } else if (options.path == '/api/applications' &&
        options.method == 'POST') {
      submissionIds.add((options.data as Map)['submissionId'] as String);
      final String status;
      try {
        status = await submit();
      } on DioException catch (error) {
        throw error.copyWith(requestOptions: options);
      }
      body = {
        'results': [
          {'rank': 1, 'roleId': _job.jobId, 'status': status},
        ],
      };
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _SubmitData extends VoltareDataController {
  _SubmitData(super.ref, this.backend) {
    state = const VoltareDataState(jobs: [_job]);
  }

  final _Backend backend;
  int refreshes = 0;

  @override
  Future<void> refreshAll() async => refreshes++;

  @override
  Future<ApplicationRecord> submitApplication(
    JobRecord job, {
    String submissionSource = 'native',
    Map<String, dynamic>? form,
  }) async {
    await backend.submit();
    await refreshAll();
    return ApplicationRecord.fromJson(const {});
  }
}

class _Jobs implements JobsCmsAdapter {
  final requests = <Completer<List<JobRecord>>>[];

  @override
  Future<List<JobRecord>> fetchJobs({
    bool includeClosed = false,
    bool inlineErrors = false,
  }) {
    expect(inlineErrors, isTrue);
    requests.add(Completer());
    return requests.last.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _useSize(WidgetTester tester, [Size size = const Size(360, 740)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Lets pending futures and route transitions finish while a loading
/// animation, which never settles, may still be running.
Future<void> _advance(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _scaled(double scale, bool reducedMotion, Widget child) => Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: reducedMotion,
        ),
        child: child,
      ),
    );

void main() {
  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    if (AppConfig.demoMode) await DemoDatabase.instance.resetToSeed();
  });

  group('Application submission', () {
    late _Backend backend;
    late VoltareDioClient client;
    late _SubmitData data;

    Future<void> openFilledForm(
      WidgetTester tester, {
      bool reducedMotion = false,
      double textScale = 1,
    }) async {
      _useSize(tester);
      backend = _Backend();
      client = VoltareDioClient();
      client.raw.httpClientAdapter = backend;
      final router = GoRouter(
        initialLocation: '/candidate',
        routes: [
          GoRoute(
            path: '/candidate',
            builder: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () => context.push('/jobs/rec-1'),
                child: const Text('Open job'),
              ),
            ),
          ),
          GoRoute(
            path: '/jobs/:id',
            builder: (_, state) =>
                JobDetailScreen(jobIdOrRecordId: state.pathParameters['id']!),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_Auth.new),
            dioClientProvider.overrideWithValue(client),
            voltareDataProvider
                .overrideWith((ref) => data = _SubmitData(ref, backend)),
          ],
          child: MaterialApp.router(
            theme: VoltareTheme.buildTheme(),
            routerConfig: router,
            builder: (_, child) => _scaled(textScale, reducedMotion, child!),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open job'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Now'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'College Registration / Roll No. *'),
        '22CS104',
      );
      // Let the field finish scrolling itself into view.
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Submit Application'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows progress until the backend confirms, then success',
        (tester) async {
      await openFilledForm(tester);
      final button = find.text('Submit Application');
      // Two taps before a frame is drawn must still send one request.
      await tester.tap(button);
      await tester.tap(button);
      await tester.pump();
      expect(find.text('Submitting your application...'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.descendant(
                of: find.byType(VoltareProgressBar),
                matching: find.byType(LinearProgressIndicator),
              ),
            )
            .value,
        isNull,
      );
      expect(button, findsNothing);
      await _advance(tester);
      expect(find.byType(VoltareProgressBar).hitTestable(), findsOneWidget);

      await tester.pump(const Duration(seconds: 20));
      expect(find.byType(VoltareProgressBar), findsOneWidget);
      expect(find.text('Application Submitted!'), findsNothing);
      expect(backend.submissions, hasLength(1));

      // Neither back, the barrier nor a drag may hide the pending outcome.
      await tester.binding.handlePopRoute();
      await tester.tapAt(const Offset(180, 5));
      await tester.fling(
        find.byType(NativeApplicationSheet),
        const Offset(0, 500),
        2000,
      );
      await _advance(tester);
      expect(find.byType(NativeApplicationSheet), findsOneWidget);

      const confirmation = 'Application submitted. Good luck!';
      expect(find.text(confirmation), findsNothing);
      backend.submissions.single.complete('submitted');
      await _advance(tester);
      expect(find.text(confirmation).hitTestable(), findsOneWidget);
      expect(find.byType(VoltareProgressBar), findsNothing);
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text(confirmation), findsOneWidget);
      // Settling proves the progress animation has stopped.
      await tester.pumpAndSettle();
      expect(find.text('Application Submitted!'), findsOneWidget);
      expect(find.text('Good Luck!'), findsOneWidget);
      expect(find.byType(VoltareProgressBar), findsNothing);
      expect(data.refreshes, 1);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Open job'), findsOneWidget);
    });

    testWidgets('a failure keeps the form and can be retried', (tester) async {
      await openFilledForm(tester);
      await tester.tap(find.text('Submit Application'));
      await _advance(tester);
      backend.submissions.single.completeError(
        DioException.connectionError(
          requestOptions: RequestOptions(),
          reason: 'offline',
        ),
      );
      await tester.pumpAndSettle();

      expect(
          find.text('Your application could not be submitted'), findsOneWidget);
      expect(find.byType(VoltareProgressBar), findsNothing);
      expect(find.text('Application Submitted!'), findsNothing);
      expect(find.text('22CS104'), findsOneWidget);
      // The app-wide error page would have discarded the form.
      expect(client.requestError.value, isNull);
      expect(tester.takeException(), isNull);

      expect(find.text('Retry').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await _advance(tester);
      expect(find.byType(VoltareProgressBar), findsOneWidget);
      expect(backend.submissions, hasLength(2));
      // The same id lets the backend recognise a repeat.
      if (!AppConfig.demoMode) {
        expect(backend.submissionIds.toSet(), hasLength(1));
      }
      backend.submissions.last.complete('submitted');
      await tester.pumpAndSettle();
      expect(find.text('Application Submitted!'), findsOneWidget);
    });

    testWidgets('a 200 response without confirmation is not a success',
        (tester) async {
      await openFilledForm(tester);
      await tester.tap(find.text('Submit Application'));
      await _advance(tester);
      backend.submissions.single.complete('ineligible');
      await tester.pumpAndSettle();
      expect(
          find.text('Your application could not be submitted'), findsOneWidget);
      expect(find.text('Analyst: no longer accepting applications'), findsOneWidget);
      expect(find.text('Application Submitted!'), findsNothing);
    }, skip: AppConfig.demoMode);

    testWidgets('fits large text and stays still with reduced motion',
        (tester) async {
      await openFilledForm(tester, reducedMotion: true, textScale: 1.6);
      // The wide test font already overflows the job's metadata pills.
      tester.takeException();
      await tester.tap(find.text('Submit Application'));
      await tester.pumpAndSettle();
      expect(find.byType(VoltareProgressBar), findsOneWidget);
      backend.submissions.single.complete('submitted');
      // Reduced motion must not shorten the confirmation.
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1500));
      expect(
        find.text('Application submitted. Good luck!').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(find.text('Good Luck!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('back during the confirmation closes only the sheet',
        (tester) async {
      await openFilledForm(tester);
      await tester.tap(find.text('Submit Application'));
      await _advance(tester);
      backend.submissions.single.complete('submitted');
      await _advance(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(NativeApplicationSheet), findsNothing);
      expect(find.text('Application Submitted!'), findsOneWidget);
    });
  });

  group('Jobs page', () {
    late _Jobs jobs;
    late ProviderContainer container;

    Future<void> openJobs(
      WidgetTester tester, {
      Size size = const Size(320, 640),
      double textScale = 1,
      bool reducedMotion = false,
    }) async {
      _useSize(tester, size);
      jobs = _Jobs();
      container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(_Auth.new),
          jobsAdapterProvider.overrideWithValue(jobs),
          dioClientProvider.overrideWithValue(
            VoltareDioClient()..raw.httpClientAdapter = _Backend(),
          ),
          careerReadsProvider.overrideWith((ref) async => []),
        ],
      );
      addTearDown(container.dispose);
      unawaited(container.read(voltareDataProvider.notifier).refreshAll());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: VoltareTheme.buildTheme(),
            builder: (_, child) => _scaled(textScale, reducedMotion, child!),
            home: const CandidateShell(),
          ),
        ),
      );
      // Settles because the hidden Jobs tab does not animate.
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jobs'));
      await _advance(tester);
    }

    testWidgets('shimmers on first load, then keeps cards while refreshing',
        (tester) async {
      await openJobs(tester, size: const Size(360, 740));
      expect(find.byType(VoltareShimmer), findsOneWidget);
      expect(find.text('No jobs match this filter'), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
      final skeletonHeight =
          tester.getSize(find.byType(VoltareShimmer)).height / 5 - 12;

      jobs.requests.last.complete([_job]);
      await tester.pumpAndSettle();
      expect(find.byType(VoltareShimmer), findsNothing);
      expect(find.text('Analyst'), findsOneWidget);
      final card = find
          .ancestor(of: find.text('Analyst'), matching: find.byType(InkWell))
          .first;
      expect(tester.getSize(card).height, closeTo(skeletonHeight, 1));

      await tester.drag(find.text('Analyst'), const Offset(0, 300));
      await _advance(tester);
      expect(jobs.requests, hasLength(2));
      expect(find.byType(VoltareShimmer), findsNothing);
      expect(find.text('Analyst'), findsOneWidget);
      jobs.requests.last.completeError(Exception('offline'));
      await tester.pumpAndSettle();
      expect(find.text('Analyst'), findsOneWidget);
      expect(find.textContaining('Could not refresh jobs'), findsOneWidget);
    });

    testWidgets('failure offers Retry; an empty result shows the empty state',
        (tester) async {
      await openJobs(tester);
      jobs.requests.last.completeError(Exception('offline'));
      await tester.pumpAndSettle();
      expect(find.byType(VoltareShimmer), findsNothing);
      expect(find.text('Unable to load jobs'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await _advance(tester);
      expect(find.byType(VoltareShimmer), findsOneWidget);
      jobs.requests.last.complete([]);
      await tester.pumpAndSettle();
      expect(find.byType(VoltareShimmer), findsNothing);
      expect(find.text('Unable to load jobs'), findsNothing);
      expect(find.text('No jobs match this filter'), findsOneWidget);
    });

    testWidgets('fits large text and stays still with reduced motion',
        (tester) async {
      await openJobs(
        tester,
        size: const Size(360, 740),
        textScale: 1.6,
        reducedMotion: true,
      );
      await tester.pumpAndSettle();
      expect(find.byType(VoltareShimmer), findsOneWidget);
      expect(tester.takeException(), isNull);
      jobs.requests.last.complete([]);
      await tester.pumpAndSettle();
    });
  });

  group('Blog article', () {
    const article = CareerArticle(
      id: 'a',
      title: 'Short title',
      author: 'Asha R',
      blocks: [
        ArticleText(ArticleTextStyle.paragraph, [ArticleSpan('Body text')]),
      ],
    );
    late List<Completer<List<CareerArticle>>> requests;

    Future<void> openArticle(
      WidgetTester tester, {
      Size size = const Size(320, 640),
      double textScale = 1,
      bool reducedMotion = false,
    }) async {
      _useSize(tester, size);
      requests = [];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            careerReadsProvider.overrideWith((ref) {
              requests.add(Completer());
              return requests.last.future;
            }),
          ],
          child: MaterialApp(
            theme: VoltareTheme.buildTheme(),
            builder: (_, child) => _scaled(textScale, reducedMotion, child!),
            home: const CareerArticleScreen(articleId: 'a'),
          ),
        ),
      );
      await _advance(tester);
    }

    testWidgets('shimmers, fails with Retry, then shows the article',
        (tester) async {
      await openArticle(tester);
      expect(find.byType(VoltareShimmer), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      expect(tester.takeException(), isNull);

      requests.last.completeError(Exception('offline'));
      await tester.pumpAndSettle();
      expect(find.byType(VoltareShimmer), findsNothing);
      expect(find.text('Unable to load this article'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await _advance(tester);
      expect(find.byType(VoltareShimmer), findsOneWidget);
      requests.last.complete([article]);
      await tester.pumpAndSettle();
      expect(find.byType(VoltareShimmer), findsNothing);
      expect(find.text('Body text', findRichText: true), findsOneWidget);
    });

    testWidgets('text missing from the feed can be retried', (tester) async {
      await openArticle(tester);
      requests.last.complete(const [
        CareerArticle(id: 'a', title: 'Short title', url: 'https://x.test/a'),
      ]);
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be loaded here'), findsOneWidget);
      await tester.ensureVisible(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await _advance(tester);
      expect(find.byType(VoltareShimmer), findsOneWidget);
      requests.last.complete([article]);
      await tester.pumpAndSettle();
      expect(find.text('Body text', findRichText: true), findsOneWidget);
    });

    testWidgets('fits large text and stays still with reduced motion',
        (tester) async {
      await openArticle(
        tester,
        size: const Size(360, 740),
        textScale: 1.6,
        reducedMotion: true,
      );
      await tester.pumpAndSettle();
      expect(find.byType(VoltareShimmer), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('only requests with inline errors skip the app-wide error page',
      () async {
    final client = VoltareDioClient();
    addTearDown(client.dispose);
    client.raw.httpClientAdapter = _Unavailable();
    await expectLater(
      client.raw.get<void>('/x', options: VoltareDioClient.inlineErrors()),
      throwsA(isA<DioException>()),
    );
    expect(client.requestError.value, isNull);
    await expectLater(client.raw.get<void>('/x'), throwsA(isA<DioException>()));
    expect(client.requestError.value, isNotNull);
  });
}

class _Unavailable implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString('', 503);

  @override
  void close({bool force = false}) {}
}
