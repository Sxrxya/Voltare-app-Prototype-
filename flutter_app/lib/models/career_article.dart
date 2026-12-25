/// A Career Reads article as listed by `/api/blogs`, optionally completed with
/// the cover, date and full text published in the Voltare Substack feed.
class CareerArticle {
  const CareerArticle({
    required this.id,
    required this.title,
    this.summary = '',
    this.author,
    this.url,
    this.coverUrl,
    this.publishedAt,
    this.blocks = const [],
  });

  final String id;
  final String title;
  final String summary;
  final String? author;
  final String? url;
  final String? coverUrl;
  final DateTime? publishedAt;
  final List<ArticleBlock> blocks;

  /// Whether the full text exists elsewhere but was not loaded.
  bool get isMissingText => blocks.isEmpty && url != null;
}

/// A run of inline text sharing the same formatting.
class ArticleSpan {
  const ArticleSpan(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.href,
  });

  final String text;
  final bool bold;
  final bool italic;
  final String? href;
}

sealed class ArticleBlock {
  const ArticleBlock();
}

enum ArticleTextStyle { heading, subheading, paragraph, quote }

class ArticleText extends ArticleBlock {
  const ArticleText(this.style, this.spans);

  final ArticleTextStyle style;
  final List<ArticleSpan> spans;
}

class ArticleListItem extends ArticleBlock {
  const ArticleListItem(this.marker, this.spans, {this.depth = 0});

  final String marker;
  final List<ArticleSpan> spans;
  final int depth;
}

class ArticleImage extends ArticleBlock {
  const ArticleImage(this.url, {this.caption});

  final String url;
  final String? caption;
}

class ArticleDivider extends ArticleBlock {
  const ArticleDivider();
}
