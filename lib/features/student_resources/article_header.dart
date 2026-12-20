import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../catalogue/guest_thumbnail_cache.dart';
import 'article_repository.dart';

class ArticleHeader extends StatelessWidget {
  const ArticleHeader({
    super.key,
    required this.article,
    required this.categories,
    required this.images,
    required this.onCategory,
    required this.onTag,
  });

  final Article article;
  final EditorialCategories categories;
  final GuestThumbnailCache images;
  final ValueChanged<int> onCategory;
  final ValueChanged<ArticleTag> onTag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final author = article.author;
    final date = article.publishedDate;
    final terms = [
      for (final id in article.categories.toSet())
        if (categories.byId[id] case final category?
            when category.name.isNotEmpty && !categories.excluded.contains(id))
          category,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(article.title, style: theme.textTheme.headlineSmall),
        if (author != null || date != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                if (author?.avatar case final avatar?)
                  _AuthorAvatar(
                    key: ValueKey(avatar),
                    url: avatar,
                    images: images,
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (author != null)
                        Text(author.name, style: theme.textTheme.titleSmall),
                      if (date != null)
                        Text(
                          MaterialLocalizations.of(
                            context,
                          ).formatMediumDate(date),
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (terms.isNotEmpty)
          _ArticleTerms(
            title: 'Categories',
            chips: [
              for (final term in terms)
                if (categories.allowsFilter(term.id))
                  ActionChip(
                    label: Text(term.name),
                    onPressed: () => onCategory(term.id),
                  )
                else
                  Chip(label: Text(term.name)),
            ],
          ),
        if (article.tags.isNotEmpty)
          _ArticleTerms(
            title: 'Tags',
            horizontal: true,
            chips: [
              for (final tag in article.tags)
                ActionChip(label: Text(tag.name), onPressed: () => onTag(tag)),
            ],
          ),
      ],
    );
  }
}

class _ArticleTerms extends StatelessWidget {
  const _ArticleTerms({
    required this.title,
    required this.chips,
    this.horizontal = false,
  });

  final String title;
  final List<Widget> chips;
  final bool horizontal;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.labelMedium),
        if (horizontal)
          SingleChildScrollView(
            key: const ValueKey('article-tags'),
            scrollDirection: Axis.horizontal,
            child: Row(spacing: 8, children: chips),
          )
        else
          Wrap(spacing: 8, children: chips),
      ],
    ),
  );
}

class _AuthorAvatar extends StatefulWidget {
  const _AuthorAvatar({super.key, required this.url, required this.images});

  final Uri url;
  final GuestThumbnailCache images;

  @override
  State<_AuthorAvatar> createState() => _AuthorAvatarState();
}

class _AuthorAvatarState extends State<_AuthorAvatar> {
  late final Future<Uint8List?> _bytes = widget.images.loadAuthorAvatar(
    widget.url,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _bytes,
    builder: (context, snapshot) {
      final image = snapshot.data;
      if (image == null || image.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ClipOval(
          child: Image.memory(
            image,
            width: 32,
            height: 32,
            fit: BoxFit.cover,
            cacheWidth: 96,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      );
    },
  );
}
