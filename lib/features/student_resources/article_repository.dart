import 'dart:convert';
import 'dart:io';

import '../../shared/json_client.dart';
import '../../shared/rich_content.dart';
import '../catalogue/catalogue_storage.dart';
import '../catalogue/course.dart';
import '../catalogue/guest_thumbnail_cache.dart';

typedef WordPressPage = ({Object? payload, int? totalPages});
typedef ArticleQuery = ({String search, int? category});
typedef EditorialCategory = ({int id, int parent, String name, int count});
typedef ArticleTag = ({int id, String name});
typedef ArticleAuthor = ({String name, Uri? avatar});

class EditorialCategories {
  EditorialCategories(
    List<EditorialCategory> categories, {
    required bool quickRevision,
    required bool jmcSahitya,
  }) : byId = {for (final category in categories) category.id: category} {
    if (byId.length != categories.length) {
      throw const FormatException('Duplicate WordPress category');
    }
    const blockedRoots = {2972, 278628, 283813};
    excluded.addAll({
      ...blockedRoots,
      279564,
      if (!quickRevision) 228,
      if (!jmcSahitya) 2460,
    });
    for (final category in categories) {
      final visited = <int>{category.id};
      var parent = category.parent;
      while (parent != 0) {
        final ancestor = byId[parent];
        if (ancestor == null || !visited.add(parent)) {
          throw const FormatException('Incomplete WordPress category tree');
        }
        if (blockedRoots.contains(parent)) excluded.add(category.id);
        parent = ancestor.parent;
      }
    }
  }

  final Map<int, EditorialCategory> byId;
  final excluded = <int>{};

  List<EditorialCategory> get filters =>
      byId.values.where((category) => allowsFilter(category.id)).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  bool allowsFilter(int id) =>
      (byId[id]?.count ?? 0) > 0 && !excluded.contains(id);

  bool allows(Article article) => article.categories.every(
    (id) => byId.containsKey(id) && !excluded.contains(id),
  );
}

class Article {
  Article._({
    required this.id,
    required this.title,
    required this.summary,
    required this.categories,
    required this.mediaId,
    required this.link,
    required this.markup,
    required this.tagIds,
    required this.tags,
    required this.author,
    required this.publishedDate,
  });

  static Article fromJson(Object? value, {bool detail = false}) {
    final row = _object(value);
    final id = row['id'];
    final terms = row['categories'];
    if (id is! int ||
        id <= 0 ||
        terms is! List ||
        terms.any((id) => id is! int || id <= 0)) {
      throw const FormatException('Invalid WordPress article identity');
    }
    final title = richContentPlainText(_rendered(row['title']));
    final excerpt = row['excerpt'];
    final content = row['content'];
    final media = row['featured_media'];
    final tagIds = _tagIds(row['tags']);
    final embedded = row['_embedded'];
    return Article._(
      id: id,
      title: title,
      summary: excerpt is Map && excerpt['protected'] == false
          ? richContentPlainText(_rendered(excerpt))
          : '',
      categories: List<int>.unmodifiable(terms.cast<int>().toSet()),
      mediaId: media is int && media > 0 ? media : null,
      link: safeRichContentLink(row['link']),
      markup: detail && content is Map && content['protected'] == false
          ? _rendered(content)
          : null,
      tagIds: tagIds,
      tags: detail ? _tags(embedded, tagIds) : const [],
      author: _author(embedded, row['author']),
      publishedDate: _publicationDate(row['date']),
    );
  }

  final int id;
  final String title;
  final String summary;
  final List<int> categories;
  final int? mediaId;
  final Uri? link;
  final String? markup;
  final Set<int> tagIds;
  final List<ArticleTag> tags;
  final ArticleAuthor? author;
  final DateTime? publishedDate;

  static Set<int> _tagIds(Object? tags) => tags is List
      ? Set.unmodifiable(tags.whereType<int>().where((id) => id > 0))
      : const {};

  static ArticleAuthor? _author(Object? embedded, Object? authorId) {
    final authors = embedded is Map ? embedded['author'] : null;
    if (authorId is! int || authorId <= 0 || authors is! List) return null;
    for (final author in authors) {
      if (author is! Map || author['id'] != authorId) continue;
      final name = _metadataName(author['name']);
      if (name.isEmpty) continue;
      final avatars = author['avatar_urls'];
      return (
        name: name,
        avatar: avatars is Map
            ? verifiedAuthorAvatar(avatars['96']) ??
                  verifiedAuthorAvatar(avatars['48']) ??
                  verifiedAuthorAvatar(avatars['24'])
            : null,
      );
    }
    return null;
  }

  static List<ArticleTag> _tags(Object? embedded, Set<int> ids) {
    final groups = embedded is Map ? embedded['wp:term'] : null;
    if (groups is! List || ids.isEmpty) return const [];
    final names = <int, String>{};
    for (final group in groups.whereType<List>()) {
      for (final term in group.whereType<Map>()) {
        final id = term['id'];
        if (term['taxonomy'] != 'post_tag' || id is! int || !ids.contains(id)) {
          continue;
        }
        final name = _metadataName(term['name']);
        if (name.isNotEmpty) names.putIfAbsent(id, () => name);
      }
    }
    return List.unmodifiable([
      for (final id in ids)
        if (names[id] case final name?) (id: id, name: name),
    ]);
  }

  static String _metadataName(Object? value) =>
      value is String ? richContentPlainText(value).trim() : '';

  static DateTime? _publicationDate(Object? value) {
    // WordPress `date` uses site-local time. Preserve its calendar day.
    if (value is! String ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$').hasMatch(value)) {
      return null;
    }
    final parsed = DateTime.tryParse('${value}Z');
    if (parsed == null ||
        parsed.year == 0 ||
        !parsed.toIso8601String().startsWith(value)) {
      return null;
    }
    return DateTime.utc(parsed.year, parsed.month, parsed.day);
  }
}

typedef ArticlePage = ({List<Article> articles, bool hasMore});
typedef ArticleMedia = ({Uri url, String alt});

/// Anonymous WordPress reads. Category policy is checked again on every
/// response, including cached pages, individual posts, and search results.
class ArticleRepository {
  factory ArticleRepository.production() => ArticleRepository(
    directory: FileCatalogueStorage.articleDirectory,
    quickRevision: const bool.fromEnvironment(
      'JMC_ARTICLES_QUICK_REVISION',
      defaultValue: true,
    ),
    jmcSahitya: const bool.fromEnvironment(
      'JMC_ARTICLES_JMC_SAHITYA',
      defaultValue: true,
    ),
  );

  ArticleRepository({
    required Future<Directory> Function() directory,
    Future<WordPressPage> Function(Uri)? get,
    DateTime Function()? clock,
    this.quickRevision = true,
    this.jmcSahitya = true,
  }) : _cache = _ArticleCache(directory, clock ?? DateTime.now),
       _get = get ?? const JsonClient().getWordPressPage;

  static const _host = 'jmcstudyhub.com';
  static const _fields = 'id,title,excerpt,categories,featured_media,link';
  static const _feedFields =
      'id,title,categories,link,date,author,_links,_embedded';
  static const _pageSize = 20;
  static const _feedAge = Duration(minutes: 15);
  static const _categoryAge = Duration(hours: 4);
  static const _mediaAge = Duration(days: 7);

  final _ArticleCache _cache;
  final Future<WordPressPage> Function(Uri) _get;
  final bool quickRevision;
  final bool jmcSahitya;

  Future<EditorialCategories?> cachedCategories() async {
    final entry = await _cache.read('categories');
    return entry == null ? null : _parseCategories(entry.value);
  }

  Future<EditorialCategories> categories({bool refresh = false}) async {
    final result = await _cache.load(
      'categories',
      _categoryAge,
      refresh: refresh,
      fetch: () async {
        const limit = 100;
        final rows = <Object?>[];
        var page = 1;
        int? lastPage;
        do {
          final result = await _get(
            _uri('categories', {
              '_fields': 'id,parent,name,count',
              'per_page': '$limit',
              'page': '$page',
              'hide_empty': 'false',
              'orderby': 'id',
              'order': 'asc',
            }),
          );
          final batch = _list(result.payload);
          final total = _totalPages(result, batch.length, limit, page);
          if (lastPage != null && lastPage != total) {
            throw const FormatException(
              'WordPress category page count changed',
            );
          }
          lastPage = total;
          rows.addAll(batch);
          page++;
        } while (page <= lastPage);
        _parseCategories(rows);
        return rows;
      },
    );
    return _parseCategories(result);
  }

  Future<ArticlePage?> cachedPage(
    ArticleQuery query,
    int page,
    EditorialCategories categories, {
    int? tag,
  }) async {
    if (!_allowedQuery(query, categories, tag))
      return (articles: const <Article>[], hasMore: false);
    final entry = await _cache.read(_pageKey(query, page, tag));
    return entry == null
        ? null
        : _parsePage(entry.value, query, categories, tag);
  }

  Future<ArticlePage> page(
    ArticleQuery query,
    int page,
    EditorialCategories categories, {
    bool refresh = false,
    int? tag,
  }) async {
    if (!_allowedQuery(query, categories, tag))
      return (articles: const <Article>[], hasMore: false);
    final exclusions = categories.excluded.toList()..sort();
    final value = await _cache.load(
      _pageKey(query, page, tag),
      _feedAge,
      refresh: refresh,
      // A changed policy must trigger a new server query even within the TTL.
      isCurrent: (value) =>
          _object(value)['exclusions'] == exclusions.join(','),
      fetch: () async {
        final result = await _get(
          _uri('posts', {
            '_fields': tag == null ? _feedFields : '$_feedFields,tags',
            '_embed': 'author',
            'per_page': '$_pageSize',
            'page': '$page',
            'categories_exclude': exclusions.join(','),
            if (query.category case final id?) 'categories': '$id',
            if (tag != null) 'tags': '$tag',
            if (query.search.isNotEmpty) 'search': query.search,
          }),
        );
        final rows = _list(result.payload);
        final value = {
          'rows': rows,
          'more': page < _totalPages(result, rows.length, _pageSize, page),
          'exclusions': exclusions.join(','),
        };
        _parsePage(value, query, categories, tag);
        return value;
      },
    );
    return _parsePage(value, query, categories, tag);
  }

  Future<Article?> cachedArticle(int id, EditorialCategories categories) async {
    final entry = await _cache.read('article-$id');
    return entry == null ? null : _detail(entry.value, id, categories);
  }

  Article? readyArticle(int id, EditorialCategories categories) {
    try {
      return _detail(_cache.peek('article-$id')?.value, id, categories);
    } on FormatException {
      return null;
    }
  }

  Future<Article?> article(int id, EditorialCategories categories) async {
    if (id <= 0) return null;
    try {
      final value = await _cache.load(
        'article-$id',
        _feedAge,
        invalidateOnClientError: true,
        isCurrent: (value) =>
            value == null || _object(value)['metadataVersion'] == 1,
        fetch: () async {
          final value = (await _get(
            _uri('posts/$id', {
              '_fields': '$_fields,content,date,author,tags,_links,_embedded',
              '_embed': 'author,wp:term',
            }),
          )).payload;
          // Unavailable content replaces any previous cached body.
          if (_detail(value, id, categories) == null) return null;
          return {..._object(value), 'metadataVersion': 1}..remove('_links');
        },
      );
      return _detail(value, id, categories);
    } on JsonHttpException catch (error) {
      if ({401, 403, 404, 410}.contains(error.status)) return null;
      rethrow;
    }
  }

  Future<ArticleMedia?> media(int id) async {
    if (id <= 0) return null;
    try {
      final value = await _cache.load(
        'media-$id',
        _mediaAge,
        invalidateOnClientError: true,
        fetch: () async {
          final row = _object(
            (await _get(
              _uri('media/$id', {
                '_fields':
                    'id,alt_text,source_url,media_details.sizes.medium.source_url',
              }),
            )).payload,
          );
          if (row['id'] != id) throw const FormatException('Wrong media ID');
          final details = row['media_details'];
          final sizes = details is Map ? details['sizes'] : null;
          final medium = sizes is Map ? sizes['medium'] : null;
          return {
            'url':
                (verifiedCatalogueThumbnail(
                          medium is Map ? medium['source_url'] : null,
                        ) ??
                        verifiedCatalogueThumbnail(row['source_url']))
                    ?.toString(),
            'alt': row['alt_text'] is String ? row['alt_text'] : '',
          };
        },
      );
      final row = _object(value);
      final url = verifiedCatalogueThumbnail(row['url']);
      return url == null ? null : (url: url, alt: row['alt'] as String);
    } on Exception {
      return null;
    }
  }

  Future<double> readingOffset(int id) async {
    final value = (await _cache.read('position-$id'))?.value;
    return _validOffset(value) ?? 0;
  }

  double? readyReadingOffset(int id) =>
      _validOffset(_cache.peek('position-$id')?.value);

  static double? _validOffset(Object? value) =>
      value is num && value.isFinite && value >= 0 ? value.toDouble() : null;

  Future<void> saveReadingOffset(int id, double offset) =>
      _cache.write('position-$id', offset);

  EditorialCategories _parseCategories(Object? value) => EditorialCategories(
    _list(value).map((item) {
      final row = _object(item);
      if (row case {
        'id': final int id,
        'parent': final int parent,
        'name': final String name,
        'count': final int count,
      } when id > 0 && parent >= 0 && count >= 0) {
        return (
          id: id,
          parent: parent,
          name: richContentPlainText(name),
          count: count,
        );
      }
      throw const FormatException('Invalid WordPress category');
    }).toList(),
    quickRevision: quickRevision,
    jmcSahitya: jmcSahitya,
  );

  static ArticlePage _parsePage(
    Object? value,
    ArticleQuery query,
    EditorialCategories categories,
    int? tag,
  ) {
    final row = _object(value);
    final ids = <int>{};
    return (
      articles: [
        for (final item in _list(row['rows']).map(Article.fromJson))
          if (categories.allows(item) &&
              (query.category == null ||
                  item.categories.contains(query.category)) &&
              (tag == null || item.tagIds.contains(tag)) &&
              ids.add(item.id))
            item,
      ],
      hasMore: row['more'] == true,
    );
  }

  static Article? _detail(
    Object? value,
    int id,
    EditorialCategories categories,
  ) {
    if (value == null) return null;
    final post = Article.fromJson(value, detail: true);
    if (post.id != id) throw const FormatException('Wrong article ID');
    return post.markup == null || !categories.allows(post) ? null : post;
  }

  static bool _allowedQuery(
    ArticleQuery query,
    EditorialCategories categories,
    int? tag,
  ) =>
      (tag == null || tag > 0) &&
      (query.category == null || categories.allowsFilter(query.category!));

  static String _pageKey(ArticleQuery query, int page, int? tag) {
    final key = 'page-$page-${query.category}-${query.search}';
    return tag == null ? key : 'tag-$tag-$key';
  }

  static Uri _uri(String path, Map<String, String> params) =>
      Uri.https(_host, '/wp-json/wp/v2/$path', params);

  static int _totalPages(
    WordPressPage response,
    int rows,
    int limit,
    int page,
  ) {
    final pages = response.totalPages;
    if (pages != null &&
        (pages >= page || (page == 1 && rows == 0 && pages == 0))) {
      return pages;
    }
    if (pages == null && rows < limit) return page;
    throw const FormatException('Invalid WordPress pagination');
  }
}

Map<String, Object?> _object(Object? value) => value is Map<String, Object?>
    ? value
    : throw const FormatException('Expected WordPress object');
List<Object?> _list(Object? value) => value is List<Object?>
    ? value
    : throw const FormatException('Expected WordPress list');
String _rendered(Object? value) => value is Map && value['rendered'] is String
    ? value['rendered'] as String
    : '';

typedef _CachedArticleData = ({DateTime savedAt, Object? value});

class _ArticleCache {
  _ArticleCache(this._directory, this._clock);

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;
  final _memory = <String, _CachedArticleData>{};
  final _inFlight = <String, Future<Object?>>{};

  _CachedArticleData? peek(String key) => _memory[key];

  Future<File> _file(String key) async {
    final root = await _directory();
    // The key is also stored in the envelope and verified on every disk read.
    var hash = 0;
    for (final byte in utf8.encode(key)) {
      hash = (31 * hash + byte) & 0x7fffffff;
    }
    return File('${root.path}/editorial-v1/${hash.toRadixString(16)}.json');
  }

  Future<_CachedArticleData?> read(String key) async {
    final memory = _memory[key];
    if (memory != null) return memory;
    try {
      final file = await _file(key);
      final stat = await file.stat();
      if (stat.size <= 0 || stat.size > 2 * JsonClient.maxResponseBytes)
        return null;
      final value = jsonDecode(await file.readAsString());
      if (value case {
        'key': final String stored,
        'timestamp': final int time,
        'value': final data,
      } when stored == key) {
        final entry = (
          savedAt: DateTime.fromMillisecondsSinceEpoch(time),
          value: data,
        );
        _remember(key, entry);
        return entry;
      }
    } on Exception {
      // Public content remains usable when storage is unavailable.
    }
    return null;
  }

  void _remember(String key, _CachedArticleData entry) {
    _memory.remove(key);
    _memory[key] = entry;
    if (_memory.length > 128) _memory.remove(_memory.keys.first);
  }

  Future<void> write(String key, Object? value) async {
    final time = _clock();
    _remember(key, (savedAt: time, value: value));
    try {
      final file = await _file(key);
      await file.parent.create(recursive: true);
      // Distinct simultaneous writes cannot share a temporary file.
      final temporary = File('${file.path}.${identityHashCode(Object())}.tmp');
      try {
        await temporary.writeAsString(
          jsonEncode({
            'key': key,
            'timestamp': time.millisecondsSinceEpoch,
            'value': value,
          }),
          flush: true,
        );
        await temporary.rename(file.path);
      } finally {
        if (await temporary.exists()) await temporary.delete();
      }
    } on Exception {
      // Keep the in-memory response.
    }
  }

  Future<Object?> load(
    String key,
    Duration freshness, {
    required Future<Object?> Function() fetch,
    bool refresh = false,
    bool invalidateOnClientError = false,
    bool Function(Object?)? isCurrent,
  }) => _inFlight.putIfAbsent(key, () async {
    try {
      final cached = await read(key);
      final age = cached == null ? null : _clock().difference(cached.savedAt);
      if (!refresh &&
          age != null &&
          !age.isNegative &&
          age < freshness &&
          (isCurrent?.call(cached!.value) ?? true)) {
        return cached!.value;
      }
      try {
        final value = await fetch();
        await write(key, value);
        return value;
      } on Exception catch (error) {
        if (error is JsonHttpException &&
            error.status >= 400 &&
            error.status < 500 &&
            error.status != 429) {
          if (invalidateOnClientError) await write(key, null);
          rethrow;
        }
        if (cached != null) return cached.value;
        rethrow;
      }
    } finally {
      _inFlight.remove(key);
    }
  });
}
