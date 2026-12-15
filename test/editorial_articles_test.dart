import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/student_resources/article_repository.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

Map<String, Object?> term(int id, {int parent = 0}) => {
  'id': id,
  'parent': parent,
  'name': 'Category $id',
  'count': 1,
};

Map<String, Object?> post(
  int id,
  List<int> categories, {
  bool protected = false,
}) => {
  'id': id,
  'categories': categories,
  'featured_media': 901,
  'link': 'https://jmcstudyhub.com/article-$id/',
  'title': {'rendered': 'पत्रकारिता &amp; media $id'},
  'excerpt': {'rendered': '<p>Public summary</p>', 'protected': false},
  'content': {'rendered': '<p>लेख का पाठ</p>', 'protected': protected},
};

void main() {
  late Directory directory;
  late DateTime now;
  late List<Uri> calls;
  late Future<WordPressPage> Function(Uri) respond;
  late ArticleRepository repository;

  ArticleRepository create({
    bool quickRevision = true,
    bool jmcSahitya = true,
  }) => ArticleRepository(
    directory: () async => directory,
    clock: () => now,
    quickRevision: quickRevision,
    jmcSahitya: jmcSahitya,
    get: (uri) {
      calls.add(uri);
      expect(uri.origin, 'https://jmcstudyhub.com');
      expect(uri.queryParameters['_fields'], isNotEmpty);
      return respond(uri);
    },
  );

  const all = (search: '', category: null);
  const journalism = (search: 'पत्रकारिता', category: 20);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('editorial-test-');
    now = DateTime.utc(2026, 12, 12);
    calls = [];
    respond = (uri) async {
      final page = uri.queryParameters['page'];
      return switch (uri.pathSegments.last) {
        'categories' when page == '1' => (
          payload: [
            ...[
              1770,
              20,
              228,
              2460,
              2972,
              278628,
              283813,
              279564,
            ].map((id) => term(id)),
            term(51, parent: 2972),
            for (var id = 100; id < 191; id++) term(id),
          ],
          totalPages: 2,
        ),
        'categories' => (
          payload: [
            term(52, parent: 51),
            term(53, parent: 278628),
            term(54, parent: 283813),
            term(55, parent: 279564),
          ],
          totalPages: 2,
        ),
        'posts' when page == '1' => (
          payload: [
            post(1, [20]),
            post(2, [20, 52]),
            post(3, [53]),
            post(4, [54]),
            post(5, [279564]),
            post(6, [999]),
            post(7, [1770]),
            post(8, [55]),
          ],
          totalPages: 2,
        ),
        'posts' => (
          payload: [
            post(9, [20]),
            post(10, [20, 51]),
          ],
          totalPages: 2,
        ),
        '1' => (payload: post(1, [20]), totalPages: null),
        '2' => (payload: post(2, [20, 52]), totalPages: null),
        '3' => (payload: post(3, [20], protected: true), totalPages: null),
        '4' => (payload: post(1, [20]), totalPages: null),
        '901' => (
          payload: {
            'id': 901,
            'alt_text': 'समाचार',
            'source_url':
                'https://jmcstudyhub.com/wp-content/uploads/2026/news.jpg',
            'media_details': {
              'sizes': {
                'medium': {
                  'source_url':
                      'https://jmcstudyhub.com/wp-content/uploads/2026/news-300.jpg',
                },
              },
            },
          },
          totalPages: null,
        ),
        _ => throw StateError('Unexpected request'),
      };
    };
    repository = create();
  });

  tearDown(() => directory.delete(recursive: true));

  test(
    'complete hierarchy excludes descendants across pages and configures editorial sections independently',
    () async {
      final categories = await repository.categories();
      expect(categories.byId.length, 104);
      expect(categories.excluded, {
        2972,
        278628,
        283813,
        279564,
        51,
        52,
        53,
        54,
      });
      expect(categories.allowsFilter(55), isTrue);
      expect(categories.allowsFilter(20), isTrue);
      expect(
        calls.every((uri) => uri.queryParameters['hide_empty'] == 'false'),
        isTrue,
      );

      final noRevision = await create(quickRevision: false).categories();
      final noSahitya = await create(jmcSahitya: false).categories();
      expect(noRevision.allowsFilter(228), isFalse);
      expect(noRevision.allowsFilter(2460), isTrue);
      expect(noSahitya.allowsFilter(228), isTrue);
      expect(noSahitya.allowsFilter(2460), isFalse);
      expect(calls, hasLength(2));
    },
  );

  test(
    'unknown ancestry fails closed before any feed can be requested',
    () async {
      respond = (_) async => (payload: [term(51, parent: 52)], totalPages: 1);
      await expectLater(repository.categories(), throwsFormatException);
      expect(await repository.cachedCategories(), isNull);
      expect(calls.single.pathSegments.last, 'categories');
    },
  );

  test(
    'lists editorial categories beyond Blog and guards search, pagination and direct filters',
    () async {
      final categories = await repository.categories();
      final first = await repository.page(all, 1, categories);
      expect(first.hasMore, isTrue);
      expect(first.articles.map((p) => p.id), [1, 7, 8]);
      expect(first.articles.first.title, 'पत्रकारिता & media 1');
      final result = await repository.page(journalism, 1, categories);
      expect(result.articles.map((p) => p.id), [1]);
      final second = await repository.page(journalism, 2, categories);
      expect(second.articles.map((p) => p.id), [9]);
      expect(second.hasMore, isFalse);
      expect(calls.last.queryParameters['search'], 'पत्रकारिता');
      expect(calls.last.queryParameters['categories'], '20');
      expect(calls.last.queryParameters['page'], '2');
      expect(
        calls.last.queryParameters['categories_exclude']!
            .split(',')
            .map(int.parse)
            .toSet(),
        categories.excluded,
      );
      expect(calls.last.queryParameters['_fields'], isNot(contains('content')));
      final requests = calls.length;
      final excluded = await repository.page(
        (search: 'media', category: 52),
        1,
        categories,
      );
      expect(excluded.articles, isEmpty);
      expect(calls, hasLength(requests));
    },
  );

  test(
    'public detail validates ID and category and never serves protected HTML',
    () async {
      final categories = await repository.categories();
      expect(
        (await repository.article(1, categories))?.markup,
        '<p>लेख का पाठ</p>',
      );
      expect(await repository.article(2, categories), isNull);
      expect(await repository.article(3, categories), isNull);
      await expectLater(
        repository.article(4, categories),
        throwsFormatException,
      );
      expect(await repository.cachedArticle(3, categories), isNull);

      now = now.add(const Duration(minutes: 20));
      respond = (uri) async => throw JsonHttpException(403, uri: uri);
      expect(await repository.article(1, categories), isNull);
      expect(await repository.cachedArticle(1, categories), isNull);
    },
  );

  test(
    'single-flight listing and media share requests and survive offline restart',
    () async {
      final categories = await repository.categories();
      final listings = await Future.wait([
        repository.page(all, 1, categories),
        repository.page(all, 1, categories),
      ]);
      expect(
        listings[0].articles.map((p) => p.id),
        listings[1].articles.map((p) => p.id),
      );
      expect(
        calls.where((uri) => uri.pathSegments.last == 'posts'),
        hasLength(1),
      );
      final assets = await Future.wait([
        repository.media(901),
        repository.media(901),
        repository.media(901),
      ]);
      expect(assets.first?.alt, 'समाचार');
      expect(assets.first?.url.path, endsWith('news-300.jpg'));
      expect(
        calls.where((uri) => uri.pathSegments.last == '901'),
        hasLength(1),
      );
      await repository.article(1, categories);
      await repository.saveReadingOffset(1, 540);

      now = now.add(const Duration(days: 10));
      respond = (_) async => throw const SocketException('offline');
      final restarted = create();
      final saved = (await restarted.cachedCategories())!;
      expect(saved.excluded, categories.excluded);
      expect(
        (await restarted.cachedPage(all, 1, saved))?.articles,
        hasLength(3),
      );
      expect(
        (await restarted.categories(refresh: true)).excluded,
        categories.excluded,
      );
      expect(
        (await restarted.page(all, 1, saved, refresh: true)).articles,
        hasLength(3),
      );
      expect(await restarted.media(901), assets.first);
      expect((await restarted.article(1, saved))?.markup, '<p>लेख का पाठ</p>');
      expect(await restarted.readingOffset(1), 540);
    },
  );

  test(
    'reapplies a changed category hierarchy to cached posts immediately',
    () async {
      final categories = await repository.categories();
      await repository.page(all, 1, categories);
      respond = (uri) async => (
        payload: [term(2972), term(20, parent: 2972), term(1770), term(55)],
        totalPages: 1,
      );
      final updated = await repository.categories(refresh: true);
      expect(
        (await repository.cachedPage(
          all,
          1,
          updated,
        ))?.articles.map((p) => p.id),
        [7, 8],
      );
    },
  );

  test(
    'parses dated bylines and matching embedded tags, including offline',
    () async {
      final categories = await repository.categories();
      const avatar =
          'https://secure.gravatar.com/avatar/0123456789abcdef0123456789abcdef';
      respond = (uri) async {
        expect(uri.queryParameters['_embed'], 'author,wp:term');
        expect(
          uri.queryParameters['_fields']!.split(','),
          containsAll(['date', 'author', 'tags', '_embedded', '_links']),
        );
        return (
          payload: {
            ...post(1, [20]),
            'date': '2024-04-24T00:22:08',
            'author': 5,
            'tags': [8, 9, 8, -1, 'bad'],
            '_embedded': {
              'author': [
                {'id': 99, 'name': 'Other author'},
                {
                  'id': 5,
                  'name': 'Rashmi &amp; team',
                  'avatar_urls': {
                    '96': 'https://untrusted.example/avatar.png',
                    '48': '$avatar?s=48&d=mm',
                  },
                },
              ],
              'wp:term': [
                [
                  {
                    'id': 8,
                    'name': 'Category collision',
                    'taxonomy': 'category',
                  },
                ],
                [
                  {'id': 8, 'name': 'क़िताब समीक्षा', 'taxonomy': 'post_tag'},
                  {'id': 90, 'name': 'Not assigned', 'taxonomy': 'post_tag'},
                ],
              ],
            },
          },
          totalPages: null,
        );
      };
      final results = await Future.wait([
        repository.article(1, categories),
        repository.article(1, categories),
      ]);
      expect(calls.where((uri) => uri.pathSegments.last == '1'), hasLength(1));
      final article = results.first!;
      expect(article.author?.name, 'Rashmi & team');
      expect(article.author?.avatar.toString(), '$avatar?s=96&d=404&r=g');
      expect(article.publishedDate, DateTime.utc(2024, 4, 24));
      expect(categories.byId[article.categories.single]?.name, 'Category 20');
      expect(article.tags, [(id: 8, name: 'क़िताब समीक्षा')]);

      now = now.add(const Duration(days: 1));
      respond = (_) async => throw const SocketException('offline');
      final offline = await create().article(1, categories);
      expect(offline?.author, article.author);
      expect(offline?.publishedDate, article.publishedDate);
      expect(offline?.tags, article.tags);
      expect(offline?.markup, article.markup);
    },
  );

  test('optional or invalid metadata leaves public content usable', () {
    final article = Article.fromJson({
      ...post(1, [20]),
      'date': '2026-02-30T08:00:00',
      'author': 1,
      '_embedded': {
        'author': [
          {'id': 2, 'name': 'Unmatched author'},
        ],
        'wp:term': {'id': 19, 'name': 'Unexpected shape'},
      },
    }, detail: true);
    expect(article.markup, isNotEmpty);
    expect(article.author, isNull);
    expect(article.publishedDate, isNull);
    expect(article.tags, isEmpty);
    expect(Article.fromJson(post(1, [20]), detail: true).author, isNull);
  });

  test(
    'tag navigation rechecks tag membership and exclusions on every page',
    () async {
      final categories = await repository.categories();
      await repository.page(all, 1, categories);
      respond = (uri) async {
        expect(uri.queryParameters['tags'], '8');
        expect(uri.queryParameters['categories'], '20');
        expect(uri.queryParameters['search'], journalism.search);
        expect(
          uri.queryParameters['categories_exclude']!.split(','),
          containsAll(['52', '53', '54', '279564']),
        );
        return (
          payload: [
            {
              ...post(1, [20]),
              'tags': [8],
            },
            {
              ...post(2, [20, 52]),
              'tags': [8],
            },
            {
              ...post(3, [20, 279564]),
              'tags': [8],
            },
            {
              ...post(4, [20]),
              'tags': [9],
            },
            {
              ...post(5, [1770]),
              'tags': [8],
            },
          ],
          totalPages: 2,
        );
      };
      expect(
        (await repository.page(journalism, 1, categories, tag: 8)).hasMore,
        isTrue,
      );
      expect(
        (await repository.page(
          journalism,
          2,
          categories,
          tag: 8,
        )).articles.map((item) => item.id),
        [1],
      );
      expect(
        (await repository.cachedPage(
          journalism,
          2,
          categories,
          tag: 8,
        ))?.articles.map((item) => item.id),
        [1],
      );
      expect(
        await repository.cachedPage(journalism, 2, categories, tag: 9),
        isNull,
      );
      expect(
        (await repository.cachedPage(all, 1, categories))!.articles,
        hasLength(3),
      );
      final requests = calls.length;
      expect(
        (await repository.page(
          (search: '', category: 52),
          1,
          categories,
          tag: 8,
        )).articles,
        isEmpty,
      );
      expect(calls, hasLength(requests));
    },
  );
}
