// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/recovery_status.dart';
import '../catalogue/guest_thumbnail_cache.dart';
import 'article_repository.dart';
import 'live_articles_page.dart';
import 'resource_page.dart';

typedef ArticleFixture = ({
  String title,
  String category,
  String summary,
  List<String> paragraphs,
});

const _articleFixtures = <ArticleFixture>[
  (
    title: 'Build a weekly revision plan',
    category: 'Study skills',
    summary: 'Organise short study sessions around what you need to remember.',
    paragraphs: [
      'Pick two topics at the start of the week. Write one question you want to be able to answer about each of them.',
      'After you study, close your notes and answer those questions from memory. Revisit the questions a few days later and spend extra time on anything you missed.',
    ],
  ),
  (
    title: 'Read a graph one axis at a time',
    category: 'Mathematics',
    summary: 'Use the axes and scale before interpreting a trend.',
    paragraphs: [
      'Read the labels and units on both axes. Check how much each tick mark represents before comparing points.',
      'Describe what changes as you move along the horizontal axis. Use two labelled points to support your description.',
    ],
  ),
  (
    title: 'Keep a record of practice mistakes',
    category: 'Study skills',
    summary: 'Turn mistakes into specific prompts for the next session.',
    paragraphs: [
      'After a practice session, write down one mistake and what led to it. Include a short example you can solve again without looking at the answer.',
      'Review your record after a few sessions. Look for one recurring pattern and choose a way to check for it next time.',
    ],
  ),
];

Future<List<ArticleFixture>> _loadArticles() async => _articleFixtures;

class ArticlesPage extends StatefulWidget {
  const ArticlesPage({super.key, this.loadArticles})
    : repository = null,
      session = null,
      images = null;
  const ArticlesPage.fixture({super.key})
    : loadArticles = _loadArticles,
      repository = null,
      session = null,
      images = null;
  const ArticlesPage.live({
    super.key,
    required this.repository,
    required this.session,
    required this.images,
  }) : loadArticles = null;

  final Future<List<ArticleFixture>> Function()? loadArticles;
  final ArticleRepository? repository;
  final ArticleBrowseSession? session;
  final GuestThumbnailCache? images;

  @override
  State<ArticlesPage> createState() => _ArticlesPageState();
}

class _ArticlesPageState extends State<ArticlesPage> {
  final _search = TextEditingController();
  String? _category;
  Future<List<ArticleFixture>>? _articles;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final loadArticles = widget.loadArticles;
    if (loadArticles != null) {
      _articles = Future<List<ArticleFixture>>.sync(loadArticles)..ignore();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.repository != null
      ? LiveArticlesPage(
          repository: widget.repository!,
          session: widget.session!,
          images: widget.images!,
        )
      : _articles == null
      ? const ResourcePage(
          title: 'Blog and articles',
          children: [Text('Articles are currently unavailable.')],
        )
      : FutureBuilder<List<ArticleFixture>>(
          future: _articles,
          builder: (context, snapshot) => ResourcePage(
            title: 'Blog and articles',
            children: [
              const Text('Sample articles'),
              if (snapshot.connectionState != ConnectionState.done)
                const Center(
                  child: CircularProgressIndicator(
                    semanticsLabel: 'Loading articles',
                  ),
                )
              else if (snapshot.hasError)
                RecoveryStatus(
                  message: 'Articles are unavailable.',
                  onRetry: () => setState(_load),
                )
              else if (snapshot.requireData.isEmpty)
                const Text('No articles available.')
              else
                ..._articleList(snapshot.requireData),
            ],
          ),
        );

  List<Widget> _articleList(List<ArticleFixture> articles) {
    final categories = articles.map((article) => article.category).toSet();
    final query = _search.text.trim().toLowerCase();
    final matches = articles.where(
      (article) =>
          (_category == null || article.category == _category) &&
          (article.title.toLowerCase().contains(query) ||
              article.summary.toLowerCase().contains(query) ||
              article.category.toLowerCase().contains(query)),
    );
    return [
      const SizedBox(height: 12),
      TextField(
        controller: _search,
        textInputAction: TextInputAction.search,
        onTapOutside: (_) => FocusScope.of(context).unfocus(),
        decoration: const InputDecoration(
          labelText: 'Search articles',
          prefixIcon: Icon(Icons.search),
          border: OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: const Text('All categories'),
            selected: _category == null,
            onSelected: (_) => setState(() => _category = null),
          ),
          for (final category in categories)
            ChoiceChip(
              label: Text(category),
              selected: category == _category,
              onSelected: (selected) =>
                  setState(() => _category = selected ? category : null),
            ),
        ],
      ),
      if (matches.isEmpty)
        RecoveryStatus(
          message: 'No matching articles.',
          retryLabel: 'Clear filters',
          onRetry: () => setState(() {
            _search.clear();
            _category = null;
          }),
        ),
      for (final article in matches)
        Card(
          child: ListTile(
            title: Text(article.title),
            subtitle: Text('${article.category}\n${article.summary}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              FocusScope.of(context).unfocus();
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => _ArticlePage(article: article),
                ),
              );
            },
          ),
        ),
    ];
  }
}

class _ArticlePage extends StatelessWidget {
  const _ArticlePage({required this.article});

  final ArticleFixture article;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return ResourcePage(
      title: 'Article',
      children: [
        const Text('Sample article'),
        Text(article.category, style: textTheme.labelLarge),
        const SizedBox(height: 8),
        Text(article.title, style: textTheme.headlineSmall),
        const SizedBox(height: 12),
        Text(article.summary, style: textTheme.titleMedium),
        for (final paragraph in article.paragraphs)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(paragraph),
          ),
      ],
    );
  }
}
