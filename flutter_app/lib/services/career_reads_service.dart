import 'package:dio/dio.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:intl/intl.dart';
import '../models/career_article.dart';
import '../models/voltare_models.dart' show AppSessionException;
import 'dio_client.dart';

/// Loads Career Reads. The backend lists the articles: every Substack post,
/// with its cover, date and author, and what was published from the app before.
/// The public feed only adds the full text for reading inside the app.
class CareerReadsService {
  CareerReadsService(this._client, {Dio? feedClient})
      // A separate client, so Voltare credentials never reach Substack.
      : _feed = feedClient ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 8),
                receiveTimeout: const Duration(seconds: 8),
                responseType: ResponseType.plain,
              ),
            );

  static const feedUrl = 'https://voltare.substack.com/feed';

  final VoltareDioClient _client;
  final Dio _feed;

  /// [refresh] asks the backend to look for new posts now. It still checks
  /// Substack at most once a minute.
  Future<List<CareerArticle>> load({bool refresh = false}) async {
    final feed = _loadFeed();
    final response = await _client.raw.get<Map>(
      '/api/blogs',
      queryParameters: refresh ? const {'refresh': 'true'} : null,
      options: VoltareDioClient.inlineErrors(),
    );
    final items = response.data?['items'] as List? ?? const [];
    final substack = response.data?['substack'];
    if (items.isEmpty && substack is Map && substack['available'] == false) {
      // "No articles yet" would be wrong: they could not be read.
      throw AppSessionException('Substack is unavailable.');
    }
    return mergeCareerArticles(items, await feed);
  }

  Future<Map<String, CareerArticle>> _loadFeed() async {
    try {
      final response = await _feed.get<String>(feedUrl);
      return parseCareerFeed(response.data ?? '');
    } catch (_) {
      // Optional detail only: articles still list without it.
      return const {};
    }
  }
}

List<CareerArticle> mergeCareerArticles(
  List items,
  Map<String, CareerArticle> feed,
) {
  final articles = <CareerArticle>[];
  for (final item in items.whereType<Map>()) {
    final title = _clean('${item['title'] ?? ''}');
    if (title.isEmpty) continue;
    final url = item['url'] as String?;
    final body = '${item['body'] ?? ''}'.trim();
    final byline = _authorFrom(body);
    final text = byline == null ? body : '';
    final match = url == null ? null : feed[url];
    articles.add(
      CareerArticle(
        id: url == null
            ? '${item['id'] ?? title}'
            : Uri.parse(url).pathSegments.last,
        title: title,
        summary: _clean(text),
        author: _text(item['author']) ?? byline ?? match?.author,
        url: url,
        // The feed also lists a smaller copy of the same picture.
        coverUrl: match?.coverUrl ?? _httpsUrl(_text(item['coverUrl'])),
        publishedAt: DateTime.tryParse(_text(item['publishedAt']) ?? '') ??
            match?.publishedAt,
        blocks: match != null && match.blocks.isNotEmpty
            ? match.blocks
            : _plainTextBlocks(text),
      ),
    );
  }
  return articles;
}

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

/// Parses the feed into articles keyed by their public URL.
Map<String, CareerArticle> parseCareerFeed(String xml) {
  final articles = <String, CareerArticle>{};
  for (final match in RegExp(r'<item>([\s\S]*?)</item>').allMatches(xml)) {
    final item = match.group(1)!;
    final url = _field(item, 'link');
    if (url.isEmpty) continue;

    final content = html.parseFragment(_field(item, 'content:encoded'));
    final enclosure =
        RegExp(r'<enclosure\b[^>]*?\burl="([^"]+)"').firstMatch(item)?.group(1);
    final original = enclosure == null ? null : _httpsUrl(_decode(enclosure));
    final coverImage = original == null
        ? null
        : content
            .querySelectorAll('img')
            .where(
              (img) =>
                  _assetName(img.attributes['src'] ?? '') ==
                  _assetName(original),
            )
            .firstOrNull;

    articles[url] = CareerArticle(
      id: url,
      title: _clean(_field(item, 'title')),
      author: _authorFrom(_field(item, 'description')),
      url: url,
      coverUrl: _mobileSource(coverImage) ?? original,
      publishedAt: _parseDate(_field(item, 'pubDate')),
      blocks: _parseContent(content, coverImage),
    );
  }
  return articles;
}

String _field(String item, String name) {
  final raw = RegExp('<$name(?:\\s[^>]*)?>([\\s\\S]*?)</$name>')
          .firstMatch(item)
          ?.group(1)
          ?.trim() ??
      '';
  final cdata = RegExp(r'^<!\[CDATA\[([\s\S]*)\]\]>$').firstMatch(raw);
  return cdata?.group(1) ?? _decode(raw);
}

String _decode(String value) => html.parseFragment(value).text ?? '';

String _clean(String value) => value.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Voltare articles carry their author as a "By: Name" description.
String? _authorFrom(String value) => RegExp(
      r'^by(?:\s*:\s*|\s+)([^\n]{2,60})$',
      caseSensitive: false,
    ).firstMatch(value.trim())?.group(1)?.trim();

DateTime? _parseDate(String value) {
  try {
    return DateFormat('EEE, dd MMM yyyy HH:mm:ss', 'en_US')
        .parseUtc(value.replaceFirst(RegExp(r'\s*(GMT|UTC|\+0000)$'), ''));
  } on FormatException {
    return null;
  }
}

String? _httpsUrl(String? value) {
  final uri = Uri.tryParse(value ?? '');
  return uri != null && uri.isScheme('https') && uri.host.isNotEmpty
      ? value
      : null;
}

String _assetName(String url) => url.split(RegExp(r'%2F|/')).last;

/// The feed's originals can be several megabytes, so prefer the roughly
/// 848px wide rendition it also lists.
String? _mobileSource(dom.Element? image) {
  if (image == null) return null;
  for (final entry
      in (image.attributes['srcset'] ?? '').split(RegExp(r',\s+'))) {
    final parts = entry.trim().split(RegExp(r'\s+'));
    if (parts.length == 2 && parts[1] == '848w') return _httpsUrl(parts[0]);
  }
  return _httpsUrl(image.attributes['src']);
}

List<ArticleBlock> _plainTextBlocks(String text) => [
      for (final paragraph in text.split(RegExp(r'\n\s*\n')))
        if (paragraph.trim().isNotEmpty)
          ArticleText(
            ArticleTextStyle.paragraph,
            [ArticleSpan(paragraph.trim())],
          ),
    ];

const _ignoredTags = {
  'form', 'button', 'input', 'script', 'style', 'svg', 'iframe', //
};
const _blockTags = {
  'p', 'div', 'section', 'figure', 'blockquote', 'ul', 'ol', 'hr', 'img', //
  'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'pre', 'table',
};

List<ArticleBlock> _parseContent(
  dom.DocumentFragment content,
  dom.Element? cover,
) {
  final blocks = <ArticleBlock>[];

  void addText(ArticleTextStyle style, Iterable<dom.Node> nodes) {
    final spans = _spans(nodes);
    if (spans.isNotEmpty) blocks.add(ArticleText(style, spans));
  }

  void addList(dom.Element list, int depth) {
    var number = int.tryParse(list.attributes['start'] ?? '') ?? 1;
    for (final item in list.children.where((e) => e.localName == 'li')) {
      bool isList(dom.Node node) =>
          node is dom.Element &&
          (node.localName == 'ul' || node.localName == 'ol');
      final spans = _spans(item.nodes.where((node) => !isList(node)));
      if (spans.isNotEmpty) {
        blocks.add(
          ArticleListItem(
            list.localName == 'ol' ? '${number++}.' : '•',
            spans,
            depth: depth,
          ),
        );
      }
      for (final nested in item.nodes.where(isList)) {
        addList(nested as dom.Element, depth + 1);
      }
    }
  }

  void visit(Iterable<dom.Node> nodes, ArticleTextStyle style) {
    final inline = <dom.Node>[];
    void flush() {
      addText(style, inline);
      inline.clear();
    }

    for (final node in nodes) {
      if (node is! dom.Element) {
        inline.add(node);
        continue;
      }
      final tag = node.localName;
      if (_ignoredTags.contains(tag) ||
          node.className.contains('subscription-widget')) {
        continue;
      }
      if (!_blockTags.contains(tag) &&
          node.querySelector(_blockTags.join(',')) == null) {
        inline.add(node);
        continue;
      }
      flush();
      switch (tag) {
        case 'h1' || 'h2':
          addText(ArticleTextStyle.heading, node.nodes);
        case 'h3' || 'h4' || 'h5' || 'h6':
          addText(ArticleTextStyle.subheading, node.nodes);
        case 'ul' || 'ol':
          addList(node, 0);
        case 'hr':
          blocks.add(const ArticleDivider());
        case 'img':
          final source = _mobileSource(node);
          if (node != cover && source != null) blocks.add(ArticleImage(source));
        case 'figure':
          final image = node.querySelector('img');
          final source = _mobileSource(image);
          if (image != cover && source != null) {
            final caption =
                _clean(node.querySelector('figcaption')?.text ?? '');
            blocks.add(
              ArticleImage(source, caption: caption.isEmpty ? null : caption),
            );
          }
        case 'blockquote':
          visit(node.nodes, ArticleTextStyle.quote);
        default:
          visit(node.nodes, style);
      }
    }
    flush();
  }

  visit(content.nodes, ArticleTextStyle.paragraph);
  return blocks;
}

List<ArticleSpan> _spans(Iterable<dom.Node> nodes) {
  final spans = <ArticleSpan>[];

  void walk(dom.Node node, bool bold, bool italic, String? href) {
    if (node is dom.Text) {
      final text = node.data.replaceAll(RegExp(r'[ \t\r\n]+'), ' ');
      if (text.isNotEmpty) {
        spans.add(ArticleSpan(text, bold: bold, italic: italic, href: href));
      }
      return;
    }
    if (node is! dom.Element || _ignoredTags.contains(node.localName)) return;
    final tag = node.localName;
    if (tag == 'br') {
      spans.add(const ArticleSpan('\n'));
      return;
    }
    for (final child in node.nodes) {
      walk(
        child,
        bold || tag == 'strong' || tag == 'b',
        italic || tag == 'em' || tag == 'i',
        tag == 'a' ? _httpsUrl(node.attributes['href']) ?? href : href,
      );
    }
  }

  for (final node in nodes) {
    walk(node, false, false, null);
  }
  return spans.every((span) => span.text.trim().isEmpty) ? const [] : spans;
}
