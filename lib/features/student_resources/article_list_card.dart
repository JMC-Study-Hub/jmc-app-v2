import 'package:flutter/material.dart';

class ArticleListCard extends StatelessWidget {
  const ArticleListCard({
    super.key,
    required this.title,
    required this.categories,
    required this.onTap,
    this.author,
    this.publishedDate,
  });

  final String title;
  final List<String> categories;
  final String? author;
  final DateTime? publishedDate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final metadata = [
      if (author case final name?) name,
      if (publishedDate case final date?)
        MaterialLocalizations.of(context).formatMediumDate(date),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (categories.isNotEmpty) ...[
                      Text(
                        categories.join(' · '),
                        style: secondary,
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(title, style: theme.textTheme.titleMedium),
                    if (metadata.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        metadata.join(' · '),
                        style: secondary,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
