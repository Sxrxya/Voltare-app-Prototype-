import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/voltare_theme.dart';
import '../models/career_article.dart';
import '../providers/voltare_providers.dart';
import 'voltare_logo.dart';

const careerBurgundy = Color(0xFF7D1128);
const careerCream = Color(0xFFF7F3EF);

void openCareerArticle(BuildContext context, CareerArticle article) =>
    context.push('/candidate/career-reads/${Uri.encodeComponent(article.id)}');

/// Reloads the articles, keeping the current ones on screen if it fails.
Future<void> refreshCareerReads(BuildContext context, WidgetRef ref) async {
  final asked = ref.read(careerReadsRefreshProvider.notifier);
  asked.state = true;
  ref.invalidate(careerReadsProvider);
  try {
    await ref.read(careerReadsProvider.future);
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Could not refresh Career Reads. Please try again.'),
      ),
    );
  } finally {
    asked.state = false;
  }
}

/// Author and date, skipping whichever the article does not have.
String careerArticleMeta(CareerArticle article) => [
      if (article.author != null) 'By ${article.author}',
      if (article.publishedAt != null)
        DateFormat('d\u00A0MMM\u00A0yyyy')
            .format(article.publishedAt!.toLocal()),
    ].join('  ·  ');

BoxDecoration careerCardDecoration() => BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: careerBurgundy.withValues(alpha: 0.10)),
      boxShadow: [
        BoxShadow(
          color: careerBurgundy.withValues(alpha: 0.05),
          blurRadius: 14,
          offset: const Offset(0, 5),
        ),
      ],
    );

/// A white rounded card that is tappable across its whole surface.
class CareerCard extends StatelessWidget {
  const CareerCard({super.key, required this.article, required this.child});

  final CareerArticle article;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: DecoratedBox(
        decoration: careerCardDecoration(),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                child,
                // Above the cover, so the ripple is visible over the image too.
                Positioned.fill(
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: () => openCareerArticle(context, article),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cropped article cover, with a branded placeholder when there is no image.
class CareerCover extends StatelessWidget {
  const CareerCover({super.key, required this.url, this.aspectRatio = 16 / 9});

  final String? url;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: aspectRatio,
      child: url == null
          ? const CareerCoverFallback()
          : Image.network(
              url!,
              fit: BoxFit.cover,
              // Portrait covers keep their subject slightly above centre.
              alignment: const Alignment(0, -0.3),
              cacheWidth: 1000,
              excludeFromSemantics: true,
              frameBuilder: (_, child, frame, __) =>
                  frame == null ? const CareerCoverFallback() : child,
              errorBuilder: (_, __, ___) => const CareerCoverFallback(),
            ),
    );
  }
}

class CareerCoverFallback extends StatelessWidget {
  const CareerCoverFallback({super.key});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            careerCream,
            Color.alphaBlend(
              careerBurgundy.withValues(alpha: 0.12),
              careerCream,
            ),
          ],
        ),
      ),
      child: Center(
        child: FractionallySizedBox(
          heightFactor: 0.36,
          child: VoltareSymbol(color: careerBurgundy.withValues(alpha: 0.28)),
        ),
      ),
    );
  }
}

/// Message shown in place of articles when none can be displayed.
class CareerReadsMessage extends StatelessWidget {
  const CareerReadsMessage(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: careerCardDecoration(),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: VoltareTheme.bodySans(
          fontSize: 13,
          color: VoltareColors.inkSecondary,
        ),
      ),
    );
  }
}

/// Home screen preview: heading, refresh, "View All" and an article carousel.
class CareerReadsPreview extends ConsumerWidget {
  const CareerReadsPreview({super.key});

  static const _maxArticles = 6;
  static const _cardWidth = 236.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reads = ref.watch(careerReadsProvider);
    final articles = reads.valueOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: careerBurgundy,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Career Reads',
                style: VoltareTheme.bodySans(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: careerBurgundy.withValues(alpha: 0.92),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Refresh Career Reads',
              color: careerBurgundy,
              iconSize: 20,
              onPressed: reads.isLoading
                  ? null
                  : () => refreshCareerReads(context, ref),
              icon: reads.isLoading
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: careerBurgundy,
                      ),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
            TextButton(
              onPressed: () => context.push('/candidate/career-reads'),
              child: Text(
                'View All →',
                style: VoltareTheme.bodySans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: careerBurgundy,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (articles != null && articles.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            // Equal-height cards at any system text size.
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, article)
                      in articles.take(_maxArticles).indexed) ...[
                    if (index > 0) const SizedBox(width: 12),
                    SizedBox(
                      width: _cardWidth,
                      child: _PreviewCard(article: article),
                    ),
                  ],
                ],
              ),
            ),
          )
        else if (articles != null)
          const CareerReadsMessage('No articles yet.')
        else if (reads.hasError)
          const CareerReadsMessage('Unable to load. Tap refresh to retry.')
        else
          Container(
            width: _cardWidth,
            decoration: careerCardDecoration(),
            clipBehavior: Clip.antiAlias,
            child: const CareerCover(url: null),
          ),
      ],
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.article});

  final CareerArticle article;

  @override
  Widget build(BuildContext context) {
    return CareerCard(
      article: article,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CareerCover(url: article.coverUrl),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  article.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: VoltareTheme.bodySans(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
                if (article.author != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'By ${article.author}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VoltareTheme.bodySans(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: careerBurgundy.withValues(alpha: 0.78),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
