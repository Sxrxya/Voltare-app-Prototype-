import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/theme/voltare_theme.dart';
import '../models/career_article.dart';
import '../providers/voltare_providers.dart';
import '../widgets/career_reads.dart';
import '../widgets/voltare_loading.dart';
import '../widgets/voltare_logo.dart';
import '../widgets/voltare_ui.dart';

AppBar _careerAppBar(BuildContext context, String fallbackRoute) => AppBar(
      backgroundColor: careerBurgundy,
      foregroundColor: careerCream,
      scrolledUnderElevation: 0,
      titleSpacing: 0,
      leading: BackButton(
        onPressed: () =>
            context.canPop() ? context.pop() : context.go(fallbackRoute),
      ),
      title: const VoltareSymbol(height: 32, color: careerCream),
    );

/// Every Career Reads article, led by the first one the backend returns.
class CareerReadsScreen extends ConsumerWidget {
  const CareerReadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reads = ref.watch(careerReadsProvider);
    final articles = reads.valueOrNull;

    return Scaffold(
      backgroundColor: careerCream,
      appBar: _careerAppBar(context, '/candidate'),
      body: RefreshIndicator(
        color: careerBurgundy,
        onRefresh: () => refreshCareerReads(context, ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(
            bottom: 28 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Container(
              color: careerBurgundy,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
              child: _PageWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Career Reads',
                      style: VoltareTheme.brandSerif(
                        fontSize: 34,
                        color: careerCream,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Perspectives on recruitment, careers and professional '
                      'growth.',
                      style: VoltareTheme.bodySans(
                        fontSize: 13.5,
                        height: 1.5,
                        color: careerCream.withValues(alpha: 0.86),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: _PageWidth(
                child: articles != null && articles.isNotEmpty
                    ? _ArticleListing(articles: articles)
                    : articles != null
                        ? const CareerReadsMessage('No articles yet.')
                        : reads.hasError
                            ? const CareerReadsMessage(
                                'Unable to load articles. '
                                'Pull down to try again.',
                              )
                            : const _LoadingArticles(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keeps line lengths comfortable on tablets and desktop.
class _PageWidth extends StatelessWidget {
  const _PageWidth({required this.child, this.maxWidth = 960});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

class _LoadingArticles extends StatelessWidget {
  const _LoadingArticles();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 64),
      child: Center(child: CircularProgressIndicator(color: careerBurgundy)),
    );
  }
}

class _ArticleListing extends StatelessWidget {
  const _ArticleListing({required this.articles});

  final List<CareerArticle> articles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 680;
        final tileWidth =
            wide ? (constraints.maxWidth - 14) / 2 : constraints.maxWidth;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _FeaturedArticle(article: articles.first, wide: wide),
            if (articles.length > 1) ...[
              const SizedBox(height: 26),
              Text(
                'More Articles',
                style: VoltareTheme.bodySans(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: careerBurgundy,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (final article in articles.skip(1))
                    SizedBox(
                      width: tileWidth,
                      child: _ArticleTile(article: article),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _FeaturedArticle extends StatelessWidget {
  const _FeaturedArticle({required this.article, required this.wide});

  final CareerArticle article;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final meta = careerArticleMeta(article);
    final details = Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'FEATURED',
            style: VoltareTheme.bodySans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: careerBurgundy,
            ).copyWith(letterSpacing: 1.4),
          ),
          const SizedBox(height: 8),
          Text(
            article.title,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: VoltareTheme.brandSerif(
              fontSize: 24,
              color: VoltareColors.ink,
              letterSpacing: 0,
            ).copyWith(height: 1.18),
          ),
          if (article.summary.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              article.summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: VoltareTheme.bodySans(
                fontSize: 13,
                height: 1.5,
                color: VoltareColors.inkSecondary,
              ),
            ),
          ],
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 12),
            _MetaText(meta),
          ],
        ],
      ),
    );
    final cover = CareerCover(url: article.coverUrl);
    return CareerCard(
      article: article,
      child: wide
          ? Row(
              children: [
                Expanded(flex: 6, child: cover),
                Expanded(flex: 5, child: details),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [cover, details],
            ),
    );
  }
}

class _ArticleTile extends StatelessWidget {
  const _ArticleTile({required this.article});

  final CareerArticle article;

  @override
  Widget build(BuildContext context) {
    final meta = careerArticleMeta(article);
    return CareerCard(
      article: article,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 104,
                child: CareerCover(url: article.coverUrl, aspectRatio: 1),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    article.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: VoltareTheme.bodySans(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _MetaText(meta),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaText extends StatelessWidget {
  const _MetaText(this.text);

  static final style = VoltareTheme.bodySans(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.4,
    color: careerBurgundy.withValues(alpha: 0.78),
  );

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

/// A single article, read inside the app.
class CareerArticleScreen extends ConsumerWidget {
  const CareerArticleScreen({super.key, required this.articleId});

  final String articleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reads = ref.watch(careerReadsProvider);
    final article =
        reads.valueOrNull?.where((item) => item.id == articleId).firstOrNull;

    return Scaffold(
      backgroundColor: careerCream,
      appBar: _careerAppBar(context, '/candidate/career-reads'),
      body: reads.isLoading && (article == null || article.isMissingText)
          ? const _ArticleSkeleton()
          : article != null
              ? _ArticleBody(
                  article: article,
                  onRetry: () => ref.invalidate(careerReadsProvider),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: reads.hasError
                      ? EmptyStateCard(
                          icon: Icons.cloud_off_rounded,
                          title: 'Unable to load this article',
                          subtitle: 'Check your connection and try again.',
                          actionLabel: 'Retry',
                          onAction: () => ref.invalidate(careerReadsProvider),
                        )
                      : const CareerReadsMessage(
                          'This article is no longer available.',
                        ),
                ),
    );
  }
}

/// Placeholders laid out like [_ArticleBody].
class _ArticleSkeleton extends StatelessWidget {
  const _ArticleSkeleton();

  @override
  Widget build(BuildContext context) {
    final title = _ArticleBody.titleStyle;
    final heading = _BlockView.headingStyle;
    final body = _BlockView._body;

    Widget paragraph(List<double> lines) => Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final width in lines)
                SkeletonText(style: body, widthFactor: width),
            ],
          ),
        );
    Widget section() => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 12),
          child: SkeletonText(style: heading, widthFactor: 0.6),
        );
    const image = AspectRatio(
      aspectRatio: 3 / 2,
      child: SkeletonBox(radius: 18),
    );

    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: _ArticleBody.paddingOf(context),
      child: _PageWidth(
        maxWidth: 700,
        child: VoltareShimmer(
          semanticLabel: 'Loading article',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonText(style: title),
              SkeletonText(style: title, widthFactor: 0.7),
              const SizedBox(height: 12),
              // Author and publication date share one line.
              SkeletonText(style: _MetaText.style, widthFactor: 0.5),
              const SizedBox(height: 20),
              image,
              const SizedBox(height: 24),
              paragraph(const [1, 0.96, 1, 0.6]),
              section(),
              paragraph(const [1, 0.94, 0.75]),
              const Padding(
                padding: EdgeInsets.only(top: 4, bottom: 22),
                child: image,
              ),
              section(),
              paragraph(const [0.98, 1, 0.92, 0.45]),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArticleBody extends StatelessWidget {
  const _ArticleBody({required this.article, required this.onRetry});

  static final titleStyle = VoltareTheme.brandSerif(
    fontSize: 31,
    color: careerBurgundy,
    letterSpacing: 0,
  ).copyWith(height: 1.14);

  static EdgeInsets paddingOf(BuildContext context) => EdgeInsets.fromLTRB(
        20,
        24,
        20,
        32 + MediaQuery.paddingOf(context).bottom,
      );

  final CareerArticle article;
  final VoidCallback onRetry;

  Future<void> _openOriginal(BuildContext context) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(article.url!),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // Reported below, like a launch that returns false.
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the article.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = careerArticleMeta(article);
    return SingleChildScrollView(
      padding: paddingOf(context),
      child: _PageWidth(
        maxWidth: 700,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(article.title, style: titleStyle),
            if (meta.isNotEmpty) ...[
              const SizedBox(height: 12),
              _MetaText(meta),
            ],
            const SizedBox(height: 20),
            _FullImage(url: article.coverUrl),
            const SizedBox(height: 24),
            for (final block in article.blocks) _BlockView(block: block),
            if (article.blocks.isEmpty)
              Text(
                article.url == null
                    ? 'The full text of this article is not available.'
                    : 'The full text could not be loaded here. '
                        'You can read it on Substack.',
                style: VoltareTheme.bodySans(
                  fontSize: 15,
                  height: 1.7,
                  color: VoltareColors.inkSecondary,
                ),
              ),
            if (article.isMissingText) ...[
              const SizedBox(height: 20),
              ElevatedButton(onPressed: onRetry, child: const Text('Retry')),
            ],
            if (article.url != null) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: careerBurgundy,
                  side: BorderSide(
                    color: careerBurgundy.withValues(alpha: 0.35),
                  ),
                ),
                onPressed: () => _openOriginal(context),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Read on Substack'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// An uncropped image, since many covers are posters containing text.
class _FullImage extends StatelessWidget {
  const _FullImage({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    const placeholder = AspectRatio(
      aspectRatio: 3 / 2,
      child: CareerCoverFallback(),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: url == null
          ? placeholder
          : Image.network(
              url!,
              width: double.infinity,
              fit: BoxFit.fitWidth,
              cacheWidth: 1000,
              excludeFromSemantics: true,
              frameBuilder: (_, child, frame, __) =>
                  frame == null ? placeholder : child,
              errorBuilder: (_, __, ___) => placeholder,
            ),
    );
  }
}

class _BlockView extends StatelessWidget {
  const _BlockView({required this.block});

  final ArticleBlock block;

  static final _body = VoltareTheme.bodySans(fontSize: 15.5, height: 1.75);
  static final headingStyle = VoltareTheme.brandSerif(
    fontSize: 25,
    color: careerBurgundy,
    letterSpacing: 0,
  ).copyWith(height: 1.2);

  @override
  Widget build(BuildContext context) {
    switch (block) {
      case ArticleText(:final style, :final spans):
        return switch (style) {
          ArticleTextStyle.heading => Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 12),
              child: _RichSpans(
                spans,
                style: headingStyle,
              ),
            ),
          ArticleTextStyle.subheading => Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 10),
              child: _RichSpans(
                spans,
                style: VoltareTheme.bodySans(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
            ),
          ArticleTextStyle.paragraph => Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: _RichSpans(spans, style: _body),
            ),
          ArticleTextStyle.quote => Container(
              margin: const EdgeInsets.only(bottom: 18),
              padding: const EdgeInsets.only(left: 16),
              decoration: const BoxDecoration(
                border: Border(
                  left: BorderSide(color: careerBurgundy, width: 3),
                ),
              ),
              child: _RichSpans(
                spans,
                style: _body.copyWith(fontStyle: FontStyle.italic),
              ),
            ),
        };
      case ArticleListItem(:final marker, :final spans, :final depth):
        return Padding(
          padding: EdgeInsets.only(left: 4 + depth * 18, bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 24),
                child: Text(
                  marker,
                  style: _body.copyWith(
                    color: careerBurgundy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(child: _RichSpans(spans, style: _body)),
            ],
          ),
        );
      case ArticleImage(:final url, :final caption):
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _FullImage(url: url),
              if (caption != null) ...[
                const SizedBox(height: 8),
                Text(
                  caption,
                  style: VoltareTheme.bodySans(
                    fontSize: 12,
                    height: 1.5,
                    color: VoltareColors.inkSecondary,
                  ),
                ),
              ],
            ],
          ),
        );
      case ArticleDivider():
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Divider(color: careerBurgundy.withValues(alpha: 0.18)),
        );
    }
  }
}

class _RichSpans extends StatefulWidget {
  const _RichSpans(this.spans, {required this.style});

  final List<ArticleSpan> spans;
  final TextStyle style;

  @override
  State<_RichSpans> createState() => _RichSpansState();
}

class _RichSpansState extends State<_RichSpans> {
  final _recognizers = <String, TapGestureRecognizer>{};

  TapGestureRecognizer _recognizerFor(String href) => _recognizers.putIfAbsent(
        href,
        () => TapGestureRecognizer()
          ..onTap = () => launchUrl(
                Uri.parse(href),
                mode: LaunchMode.externalApplication,
              ).ignore(),
      );

  @override
  void dispose() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          for (final span in widget.spans)
            TextSpan(
              text: span.text,
              recognizer: span.href == null ? null : _recognizerFor(span.href!),
              style: TextStyle(
                fontWeight: span.bold ? FontWeight.w700 : null,
                fontStyle: span.italic ? FontStyle.italic : null,
                color: span.href == null ? null : careerBurgundy,
                decoration: span.href == null ? null : TextDecoration.underline,
              ),
            ),
        ],
      ),
      style: widget.style,
    );
  }
}
