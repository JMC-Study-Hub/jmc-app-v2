import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/recovery_status.dart';
import '../../shared/rich_content.dart';
import '../../shared/pilot_diagnostics.dart';
import '../catalogue/course.dart';
import '../catalogue/guest_thumbnail_cache.dart';
import 'article_repository.dart';

/// Owned by the navigation shell so revisiting Articles retains its state.
class ArticleBrowseSession {
  ArticleQuery _query = (search: '', category: null);
  EditorialCategories? _categories;
  final _pages = <int, ArticlePage>{};
  String _typedSearch = '';
  double _offset = 0;
}

class LiveArticlesPage extends StatefulWidget {
  const LiveArticlesPage({
    super.key,
    required this.repository,
    required this.session,
    required this.images,
  });

  final ArticleRepository repository;
  final ArticleBrowseSession session;
  final GuestThumbnailCache images;

  @override
  State<LiveArticlesPage> createState() => _LiveArticlesPageState();
}

class _LiveArticlesPageState extends State<LiveArticlesPage> {
  late final TextEditingController _search;
  late final ScrollController _scroll;
  Timer? _debounce;
  var _revision = 0;
  bool _loading = false;
  bool _failed = false;

  ArticleBrowseSession get _feed => widget.session;
  ArticleRepository get _repository => widget.repository;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: _feed._typedSearch);
    final typed = _search.text.trim();
    if (typed != _feed._query.search) {
      _feed._query = (search: typed, category: _feed._query.category);
      _feed._pages.clear();
      _feed._offset = 0;
    }
    _scroll = ScrollController(initialScrollOffset: _feed._offset)
      ..addListener(_saveScroll);
    unawaited(_load());
  }

  void _saveScroll() {
    if (_scroll.hasClients) _feed._offset = _scroll.offset;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _searchChanged(String text) {
    _feed._typedSearch = text;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _changeQuery((search: text.trim(), category: _feed._query.category));
    });
  }

  void _changeQuery(ArticleQuery query) {
    if (query == _feed._query) return;
    _debounce?.cancel();
    setState(() {
      _feed._query = query;
      _feed._pages.clear();
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _feed._offset = 0;
    });
    unawaited(_load());
  }

  bool _current(int revision) => mounted && revision == _revision;

  Future<void> _load({bool refresh = false, bool next = false}) async {
    final revision = ++_revision;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      var categories =
          _feed._categories ?? await _repository.cachedCategories();
      if (!_current(revision)) return;
      if (_feed._categories == null && categories != null) {
        final saved = categories;
        setState(() => _feed._categories = saved);
      }
      if (next && categories != null) {
        final page = _feed._pages.length + 1;
        final result = await _repository.page(_feed._query, page, categories);
        if (_current(revision)) setState(() => _feed._pages[page] = result);
        return;
      }
      final selected = _feed._query.category;
      if (categories != null &&
          _feed._pages.isEmpty &&
          (selected == null || categories.allowsFilter(selected))) {
        final cached = await _repository.cachedPage(
          _feed._query,
          1,
          categories,
        );
        if (!_current(revision)) return;
        if (cached != null) setState(() => _feed._pages[1] = cached);
      }
      categories = await _repository.categories(refresh: refresh);
      if (!_current(revision)) return;
      final policy = categories;
      setState(() {
        _feed._categories = policy;
        final category = _feed._query.category;
        if (category != null && !policy.allowsFilter(category)) {
          _feed._query = (search: _feed._query.search, category: null);
          _feed._pages.clear();
        }
      });
      final page = await _repository.page(
        _feed._query,
        1,
        policy,
        refresh: refresh,
      );
      if (!_current(revision)) return;
      setState(() {
        final previous = _feed._pages[1];
        if (previous != null && !_sameIds(previous, page)) {
          _feed._pages.clear();
        }
        _feed._pages[1] = page;
      });
    } on Exception {
      if (_current(revision)) setState(() => _failed = true);
    } finally {
      if (_current(revision)) setState(() => _loading = false);
    }
  }

  bool _sameIds(ArticlePage a, ArticlePage b) {
    if (a.articles.length != b.articles.length || a.hasMore != b.hasMore)
      return false;
    return a.articles.indexed.every(
      (item) => item.$2.id == b.articles[item.$1].id,
    );
  }

  @override
  Widget build(BuildContext context) {
    final categories = _feed._categories;
    final ids = <int>{};
    final posts = [
      for (final page in _feed._pages.values)
        for (final article in page.articles)
          if (categories != null &&
              categories.allows(article) &&
              ids.add(article.id))
            article,
    ];
    final more = _feed._pages.values.lastOrNull?.hasMore ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Blog and articles')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                children: [
                  TextField(
                    controller: _search,
                    maxLength: 80,
                    textInputAction: TextInputAction.search,
                    onChanged: _searchChanged,
                    onSubmitted: (text) => _changeQuery((
                      search: text.trim(),
                      category: _feed._query.category,
                    )),
                    decoration: const InputDecoration(
                      labelText: 'Search articles',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                  ),
                  if (categories != null)
                    DropdownButton<int>(
                      value: _feed._query.category ?? 0,
                      isExpanded: true,
                      items: [
                        const DropdownMenuItem(
                          value: 0,
                          child: Text('All categories'),
                        ),
                        for (final category in categories.filters)
                          DropdownMenuItem(
                            value: category.id,
                            child: Text(
                              category.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (selected) => _changeQuery((
                        search: _search.text.trim(),
                        category: selected == 0 ? null : selected,
                      )),
                    ),
                ],
              ),
            ),
            if (_loading && posts.isEmpty)
              const LinearProgressIndicator(semanticsLabel: 'Loading articles'),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _load(refresh: true),
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: posts.length + 1,
                  itemBuilder: (context, index) {
                    if (index == posts.length)
                      return _status(posts.isEmpty, more);
                    final post = posts[index];
                    final labels = [
                      for (final id in post.categories)
                        if (categories!.byId[id] case final category?)
                          category.name,
                    ];
                    return Card(
                      key: ValueKey(post.id),
                      child: ListTile(
                        title: Text(post.title),
                        subtitle: Text(
                          [
                            if (labels.isNotEmpty) labels.join(' • '),
                            if (post.summary.isNotEmpty) post.summary,
                          ].join('\n'),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        leading: post.mediaId == null
                            ? null
                            : _FeaturedImage(
                                id: post.mediaId!,
                                repository: _repository,
                                images: widget.images,
                                thumbnail: true,
                              ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          FocusManager.instance.primaryFocus?.unfocus();
                          Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => _ReadArticlePage(
                                summary: post,
                                categories: categories!,
                                repository: _repository,
                                images: widget.images,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _status(bool empty, bool more) {
    if (_loading) return const SizedBox.shrink();
    if (_failed)
      return RecoveryStatus(
        message: empty
            ? 'Articles could not be loaded.'
            : 'Articles could not be updated.',
        onRetry: () => _load(refresh: !more, next: more),
      );
    if (more)
      return TextButton(
        onPressed: () => _load(next: true),
        child: const Text('Load more articles'),
      );
    if (empty)
      return const Padding(
        padding: EdgeInsets.only(top: 16),
        child: Text('No matching articles.'),
      );
    return const SizedBox.shrink();
  }
}

class _FeaturedImage extends StatefulWidget {
  const _FeaturedImage({
    required this.id,
    required this.repository,
    required this.images,
    this.thumbnail = false,
  });

  final int id;
  final ArticleRepository repository;
  final GuestThumbnailCache images;
  final bool thumbnail;

  @override
  State<_FeaturedImage> createState() => _FeaturedImageState();
}

class _FeaturedImageState extends State<_FeaturedImage> {
  late Future<ArticleMedia?> _media = widget.repository.media(widget.id);

  @override
  void didUpdateWidget(_FeaturedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id ||
        oldWidget.repository != widget.repository) {
      _media = widget.repository.media(widget.id);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ArticleMedia?>(
    future: _media,
    builder: (context, snapshot) {
      final media = snapshot.data;
      if (media == null)
        return widget.thumbnail
            ? const SizedBox(width: 72, child: Icon(Icons.image_outlined))
            : const SizedBox.shrink();
      if (!widget.thumbnail)
        return RichContentImage(
          bytes: widget.images.load(media.url),
          alt: media.alt,
          aspectRatio: 1.6,
        );
      return SizedBox(
        width: 72,
        height: 52,
        child: FutureBuilder(
          future: widget.images.load(media.url),
          builder: (context, snapshot) {
            final bytes = snapshot.data;
            const placeholder = Icon(Icons.image_outlined);
            if (bytes == null || bytes.isEmpty) return placeholder;
            return Image.memory(
              bytes,
              fit: BoxFit.cover,
              cacheWidth: 216,
              semanticLabel: media.alt.isEmpty ? null : media.alt,
              errorBuilder: (context, error, stack) => placeholder,
            );
          },
        ),
      );
    },
  );
}

class _ReadArticlePage extends StatefulWidget {
  const _ReadArticlePage({
    required this.summary,
    required this.categories,
    required this.repository,
    required this.images,
  });

  final Article summary;
  final EditorialCategories categories;
  final ArticleRepository repository;
  final GuestThumbnailCache images;

  @override
  State<_ReadArticlePage> createState() => _ReadArticlePageState();
}

class _ReadArticlePageState extends State<_ReadArticlePage> {
  ScrollController? _scroll;
  double? _readingOffset;
  Article? _article;
  bool _loading = true;
  bool _failed = false;
  Stopwatch? _opening;
  bool _warm = false;

  @override
  void initState() {
    super.initState();
    _opening = pilotTimer();
    final id = widget.summary.id;
    _article = widget.repository.readyArticle(id, widget.categories);
    _warm = _article != null;
    if (_warm) {
      _attachScroll(widget.repository.readyReadingOffset(id) ?? 0);
    }
    unawaited(_load());
  }

  void _attachScroll(double offset) {
    _scroll ??= ScrollController(initialScrollOffset: offset)
      ..addListener(() => _readingOffset = _scroll!.offset);
  }

  Future<void> _load() async {
    final id = widget.summary.id;
    try {
      if (_article == null) {
        setState(() {
          _loading = true;
          _failed = false;
        });
        final (offset, cached) = await (
          widget.repository.readingOffset(id),
          widget.repository.cachedArticle(id, widget.categories),
        ).wait;
        if (!mounted) return;
        _attachScroll(offset);
        if (cached != null) setState(() => _article = cached);
      }
      final result = await widget.repository.article(id, widget.categories);
      if (mounted) setState(() => _article = result);
    } on Exception {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    if (_readingOffset case final offset?) {
      unawaited(widget.repository.saveReadingOffset(widget.summary.id, offset));
    }
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final article = _article;
    if (_opening case final timer? when article != null) {
      _opening = null;
      pilotFrame(
        timer,
        _warm ? 'article.warm' : 'article.cold',
        valid: () => mounted,
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Article')),
      body: SafeArea(
        child: article == null
            ? Center(
                child: _loading
                    ? const CircularProgressIndicator(
                        semanticsLabel: 'Loading article',
                      )
                    : _failed
                    ? RecoveryStatus(
                        message: 'This article could not be loaded.',
                        onRetry: _load,
                      )
                    : const Text('This article is unavailable.'),
              )
            : SelectionArea(
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      article.title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    if (article.mediaId case final id?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _FeaturedImage(
                          id: id,
                          repository: widget.repository,
                          images: widget.images,
                        ),
                      ),
                    RichContent(
                      markup: article.markup!,
                      base: article.link ?? Uri.https('jmcstudyhub.com', '/'),
                      imageUrl: (candidate) =>
                          verifiedCatalogueThumbnail(candidate.toString()),
                      loadImage: widget.images.load,
                      openLink: openRichContentLink,
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
