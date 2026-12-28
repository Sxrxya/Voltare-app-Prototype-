import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/models/career_article.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/career_reads_screen.dart';
import 'package:voltare_app/services/career_reads_service.dart';
import 'package:voltare_app/widgets/career_reads.dart';

import 'support/fake_api.dart';

const _url = 'https://voltare.substack.com/p/test-article';
const _feed = '''
<rss><channel><title>Voltare</title><item>
<title><![CDATA[  Skills & Degrees ]]></title>
<description><![CDATA[By: Asha R]]></description>
<link>$_url</link>
<pubDate>Sat, 31 Oct 2026 03:30:57 GMT</pubDate>
<enclosure url="https://cdn.example/f_auto,q_auto:good/https%3A%2F%2Fs3%2Fcover.png" length="0" type="image/jpeg"/>
<content:encoded><![CDATA[
<p>Plain <strong>bold</strong> <a href="https://example.com/a">link</a>
<a href="javascript:alert(1)">unsafe</a></p>
<div class="captioned-image-container"><figure><img
 src="https://cdn.example/w_1456/https%3A%2F%2Fs3%2Fcover.png"
 srcset="https://cdn.example/w_424,c_limit/https%3A%2F%2Fs3%2Fcover.png 424w, https://cdn.example/w_848,c_limit/https%3A%2F%2Fs3%2Fcover.png 848w"></figure></div>
<h2>Heading</h2><h3>Subheading</h3>
<div class="subscription-widget-wrap-editor"><p>Subscribe now</p></div>
<ol><li><p>First</p><ul><li>Nested</li></ul></li><li>Second</li></ol>
<blockquote><p>Quoted</p></blockquote><hr>
<figure><img src="https://cdn.example/other.png"><figcaption>Caption</figcaption></figure>
]]></content:encoded></item></channel></rss>
''';

String _text(ArticleBlock block) => switch (block) {
      ArticleText(:final spans) ||
      ArticleListItem(:final spans) =>
        spans.map((span) => span.text).join().trim(),
      _ => '',
    };

void main() {
  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);

  group('Career Reads data', () {
    test('completes a listed article from the feed', () {
      final article = mergeCareerArticles(
        [
          {'title': 'Skills & Degrees', 'url': _url, 'body': 'By: Asha R'},
        ],
        parseCareerFeed(_feed),
      ).single;

      expect(article.id, 'test-article');
      expect(article.title, 'Skills & Degrees');
      expect(article.author, 'Asha R');
      expect(article.summary, isEmpty);
      expect(article.publishedAt, DateTime.utc(2026, 10, 31, 3, 30, 57));
      expect(article.coverUrl, contains('w_848'));

      final blocks = article.blocks;
      expect(blocks.map(_text).join('|'), isNot(contains('Subscribe')));
      expect(
        blocks.whereType<ArticleText>().map((block) => block.style),
        [
          ArticleTextStyle.paragraph,
          ArticleTextStyle.heading,
          ArticleTextStyle.subheading,
          ArticleTextStyle.quote,
        ],
      );
      expect(
        blocks
            .whereType<ArticleListItem>()
            .map((item) => '${item.marker}${item.depth}${_text(item)}'),
        ['1.0First', '•1Nested', '2.0Second'],
      );
      // The cover is not repeated in the body, and only https links survive.
      expect(blocks.whereType<ArticleImage>().single.caption, 'Caption');
      expect(
        (blocks.first as ArticleText).spans.map((s) => s.href).nonNulls,
        ['https://example.com/a'],
      );
    });

    test('keeps articles that the feed does not cover', () {
      final articles = mergeCareerArticles(
        [
          {'id': 'rec1', 'title': 'Internal', 'body': 'One.\n\nTwo.'},
          {'id': 'rec2', 'title': 'No body', 'url': null},
          {'id': 'rec3', 'title': ' '},
        ],
        const {},
      );

      expect(articles.map((article) => article.id), ['rec1', 'rec2']);
      expect(articles.first.blocks.map(_text), ['One.', 'Two.']);
      expect(articles.first.author, isNull);
      expect(articles.last.blocks, isEmpty);
    });
  });

  group('Career Reads loading', () {
    FakeApi feed(int status, String body) => FakeApi((_) => (status, body));
    Dio raw(FakeApi api) => Dio()..httpClientAdapter = api;
    const post = {
      'id': _url, 'title': 'Skills', 'url': _url, 'body': '', 'external': true, 'author': 'Asha',
      'publishedAt': '2026-10-31T03:30:57.000Z', 'coverUrl': 'https://substackcdn.com/a.png',
    };

    test('uses the picture, date and author from the backend when the feed cannot be read directly', () async {
      final api = FakeApi((_) => (200, {'items': [post], 'substack': {'available': true}}));
      final service = CareerReadsService(api.client(), feedClient: raw(feed(503, '')));
      final article = (await service.load(refresh: true)).single;
      expect(article.coverUrl, 'https://substackcdn.com/a.png');
      expect(article.author, 'Asha');
      expect(article.publishedAt, DateTime.utc(2026, 10, 31, 3, 30, 57));
      expect(article.url, _url);
      expect(api.calls.single.queryParameters, {'refresh': 'true'});
      await service.load();
      expect(api.calls.last.queryParameters, isEmpty);
    });

    test('tells an empty list apart from Substack being unavailable', () async {
      Object? reply = {'items': [], 'substack': {'available': true}};
      final api = FakeApi((_) => (200, reply));
      final service = CareerReadsService(api.client(), feedClient: raw(feed(503, '')));
      expect(await service.load(), isEmpty);
      reply = {'items': [], 'substack': {'available': false}};
      await expectLater(service.load(), throwsA(anything));
    });
  });

  group('Career Reads screens', () {
    final articles = [
      CareerArticle(
        id: 'first',
        title: 'A very long article title ' * 8,
        author: 'An Author With A Remarkably Long Name Indeed',
        summary: 'A summary of the article. ' * 12,
        publishedAt: DateTime.utc(2026, 10, 31),
        blocks: const [
          ArticleText(ArticleTextStyle.heading, [ArticleSpan('Section')]),
          ArticleText(ArticleTextStyle.paragraph, [ArticleSpan('Body text')]),
          ArticleListItem('•', [ArticleSpan('A point')]),
        ],
      ),
      const CareerArticle(id: 'second', title: 'Short'),
    ];

    Future<void> pumpReads(
      WidgetTester tester,
      Future<List<CareerArticle>> Function() load, {
      Size size = const Size(320, 640),
      double textScale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/candidate',
        routes: [
          GoRoute(
            path: '/candidate',
            builder: (_, __) => Scaffold(
              body: ListView(children: const [CareerReadsPreview()]),
            ),
          ),
          GoRoute(
            path: '/candidate/career-reads',
            builder: (_, __) => const CareerReadsScreen(),
          ),
          GoRoute(
            path: '/candidate/career-reads/:id',
            builder: (_, state) =>
                CareerArticleScreen(articleId: state.pathParameters['id']!),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [careerReadsProvider.overrideWith((ref) => load())],
          child: MaterialApp.router(
            theme: VoltareTheme.buildTheme(),
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final (size, scale) in const [
      (Size(320, 640), 1.0),
      (Size(360, 740), 1.6),
      (Size(1000, 800), 1.0),
    ]) {
      testWidgets(
          'home, listing and article fit ${size.width.toInt()}px at ${scale}x '
          'text and navigate back', (tester) async {
        await pumpReads(
          tester,
          () async => articles,
          size: size,
          textScale: scale,
        );
        expect(find.text('Career Reads'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('View All →'));
        await tester.pumpAndSettle();
        expect(find.byType(CareerReadsScreen), findsOneWidget);
        expect(find.text('FEATURED'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Tapping the image, not just the text, opens the article.
        await tester.tapAt(
          tester.getTopLeft(find.byType(CareerCard).first) +
              const Offset(40, 40),
        );
        await tester.pumpAndSettle();
        expect(find.byType(CareerArticleScreen), findsOneWidget);
        expect(find.text('Body text', findRichText: true), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(CareerReadsPreview), findsOneWidget);
      });
    }

    testWidgets('refresh recovers from errors and keeps loaded articles',
        (tester) async {
      var fail = true;
      await pumpReads(
        tester,
        () async => fail ? throw Exception('offline') : articles,
      );
      expect(
          find.text('Unable to load. Tap refresh to retry.'), findsOneWidget);

      fail = false;
      await tester.tap(find.byTooltip('Refresh Career Reads'));
      await tester.pumpAndSettle();
      expect(find.text('Short'), findsOneWidget);

      fail = true;
      await tester.tap(find.byTooltip('Refresh Career Reads'));
      await tester.pumpAndSettle();
      expect(find.text('Short'), findsOneWidget);
      expect(find.textContaining('Could not refresh'), findsOneWidget);
    });

    testWidgets('empty list and missing article show a message',
        (tester) async {
      await pumpReads(tester, () async => []);
      expect(find.text('No articles yet.'), findsOneWidget);
      tester
          .element(find.byType(CareerReadsPreview))
          .push('/candidate/career-reads/gone');
      await tester.pumpAndSettle();
      expect(find.text('This article is no longer available.'), findsOneWidget);
    });
  });
}
