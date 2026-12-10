// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'dynamic_catalogue_repository.dart';

class DynamicCatalogueStatus extends StatelessWidget {
  const DynamicCatalogueStatus({
    super.key,
    required this.repository,
    this.showRefresh = true,
  });

  final DynamicCatalogueRepository repository;
  final bool showRefresh;

  @override
  Widget build(BuildContext context) {
    final catalogue = repository.catalogue;
    final issue = switch (repository.issue) {
      CatalogueIssue.offline => 'Offline or connection failed.',
      CatalogueIssue.server => 'The catalogue server returned an error.',
      CatalogueIssue.invalidResponse => 'The catalogue response was invalid.',
      CatalogueIssue.rateLimited => 'Catalogue requests are rate limited.',
      CatalogueIssue.milestoneExhausted =>
        'The verification request budget is exhausted.',
      CatalogueIssue.cooldown => 'Catalogue refresh is on cooldown.',
      CatalogueIssue.storage => 'Catalogue request storage is unavailable.',
      CatalogueIssue.clock =>
        'Catalogue requests are paused because the device clock changed.',
      CatalogueIssue.halted => null,
      null => null,
    };
    final retryAt = repository.retryAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Controlled dynamic catalogue'),
        if (repository.loading)
          Text(
            catalogue == null ? 'Loading catalogue…' : 'Refreshing catalogue…',
          ),
        if (catalogue != null)
          Text(
            repository.stale
                ? 'Stale cached catalogue'
                : repository.fromCache
                ? 'Cached catalogue'
                : 'Current catalogue',
          ),
        if (issue != null) Semantics(liveRegion: true, child: Text(issue)),
        if (catalogue?.isPartial == true)
          const Text(
            'Partial catalogue. Search and categories cover the first page only.',
          ),
        if (repository.halted)
          const Text('Catalogue requests stopped. Await operator review.'),
        if (retryAt != null)
          Text(
            repository.halted
                ? 'Server backoff until ${retryAt.toLocal()}'
                : 'Retry after ${retryAt.toLocal()}',
          ),
        if (showRefresh)
          TextButton(
            onPressed: repository.loading || repository.halted
                ? null
                : repository.refresh,
            child: const Text('Refresh catalogue'),
          ),
      ],
    );
  }
}
