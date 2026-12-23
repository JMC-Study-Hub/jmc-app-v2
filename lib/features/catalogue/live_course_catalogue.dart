part of 'catalogue_page.dart';

class _LiveCourses extends ChangeNotifier {
  _LiveCourses(this.get, this.production);

  final LocalCourseGet? get;
  final ProductionCourseCatalogue? production;
  final items = <int, Course>{};
  final categories = <int, CourseTerm>{};
  final tags = <int, CourseTerm>{};
  CourseTaxonomyFilter? category, tag;
  LearningPagination? pagination;
  String query = '';
  String? validation;
  bool loading = true;
  int? failedPage;
  int _generation = 0;
  Timer? _debounce;

  void select(CourseTaxonomyFilter filter, String search) {
    if (filter.isTag) {
      tag = filter;
    } else {
      category = filter;
    }
    searchFor(search);
  }

  Future<void> searchFor(String search, {bool debounce = false}) async {
    _debounce?.cancel();
    final generation = ++_generation;
    query = search.trim();
    pagination = null;
    items.clear();
    failedPage = null;
    validation =
        utf8.encode(query).length > 320 ||
            RegExp(r'[\x00-\x1f\x7f]').hasMatch(query)
        ? 'Use a shorter search term without line breaks (320 bytes maximum).'
        : null;
    loading = validation == null;
    notifyListeners();
    if (!loading) return;
    if (debounce) {
      _debounce = Timer(
        const Duration(milliseconds: 350),
        () => _load(1, generation),
      );
    } else {
      await _load(1, generation);
    }
  }

  Future<void> reload() {
    production?.invalidateTaxonomy();
    return searchFor(query);
  }

  bool get hasMore =>
      pagination != null &&
      pagination!.page < pagination!.totalPages &&
      (production != null || pagination!.page < 500);

  void loadMore() {
    if (loading || validation != null || (failedPage == null && !hasMore))
      return;
    final page = failedPage ?? (pagination?.page ?? 0) + 1;
    loading = true;
    failedPage = null;
    notifyListeners();
    unawaited(_load(page, ++_generation));
  }

  Future<void> _load(int page, int generation) async {
    try {
      if (production case final catalogue?) {
        final result = await catalogue.courses(
          page,
          search: query,
          category: category?.id,
          tag: tag?.id,
        );
        if (generation != _generation) return;
        final terms = await catalogue.taxonomy();
        if (generation != _generation) return;
        categories
          ..clear()
          ..addAll(terms.categories);
        tags
          ..clear()
          ..addAll(terms.tags);
        if (category case final selected?) {
          category =
              taxonomyChoices(
                categories.values,
                isTag: false,
              ).where((term) => term.id == selected.id).firstOrNull ??
              selected;
        }
        if (tag case final selected?) {
          tag =
              taxonomyChoices(
                tags.values,
                isTag: true,
              ).where((term) => term.id == selected.id).firstOrNull ??
              selected;
        }
        pagination = result.pagination;
        for (final course in result.courses) {
          items[course.id] = course;
        }
        return;
      }
      final route = LocalPublicCataloguePage.routeFor(
        page,
        search: query,
        category: category?.id,
        tag: tag?.id,
      );
      final payload = await get!(
        Uri(
          scheme: 'https',
          host: localCoursesHost,
          path: route.path,
          query: route.query,
        ),
      );
      if (generation != _generation) return;
      final response = CoursesFixtureAdapter.decoded(
        200,
        payload,
      ).publicCatalogue(page: page, perPage: 20);
      if (response is! CoursesSuccess<PublicCatalogueResponse>) {
        throw const FormatException('Catalogue response unavailable');
      }
      pagination = response.data.pagination;
      for (final row in response.data.items) {
        final course = Course.fromJson({
          'ID': row.id,
          'post_title': row.title,
          'post_name': row.slug,
          'thumbnail_url': row.thumbnailUrl,
          'course_category': [
            for (final term in row.categories)
              {'term_id': term.id, 'name': term.name, 'slug': term.slug},
          ],
          'course_tag': [
            for (final term in row.tags)
              {'term_id': term.id, 'name': term.name, 'slug': term.slug},
          ],
        });
        items[course.id] = course;
        for (final term in course.categories) {
          categories[term.id] = term;
        }
        for (final term in course.tags) {
          tags[term.id] = term;
        }
      }
    } catch (error) {
      if (error is! Exception && error is! ParallelWaitError) rethrow;
      if (generation != _generation) return;
      failedPage = page;
    } finally {
      if (generation == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _generation++;
    super.dispose();
  }
}

extension on CataloguePageState {
  Widget _liveResults() {
    final live = _live;
    final fallback = live.failedPage == 1;
    if (!fallback ||
        (_productionDiscovery != null &&
            (live.query.isNotEmpty ||
                live.category != null ||
                live.tag != null))) {
      return _liveGrid(live.items.values.toList());
    }
    return FutureBuilder<CourseCatalogue>(
      future: _productionDiscovery != null
          ? _productionFallback
          : _savedFallback,
      builder: (_, snapshot) {
        if (snapshot.hasError) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _liveHeader(false),
              RecoveryStatus(
                message:
                    'Live courses and the saved catalogue are unavailable.',
                onRetry: live.reload,
              ),
            ],
          );
        }
        return _liveGrid(snapshot.data?.courses ?? const [], saved: true);
      },
    );
  }

  Widget _liveGrid(List<Course> courses, {bool saved = false}) => LayoutBuilder(
    builder: (context, box) {
      final columns =
          box.maxWidth >= 560 &&
              MediaQuery.textScalerOf(context).scale(16) <= 20
          ? 2
          : 1;
      final rows = (courses.length + columns - 1) ~/ columns;
      final list = ListView.builder(
        controller: _resultsScroll,
        physics: _productionDiscovery == null
            ? null
            : const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        itemCount: rows + 2,
        itemBuilder: (context, index) {
          if (index == 0) return _liveHeader(saved);
          if (index == rows + 1) return _liveFooter(saved, courses.isEmpty);
          final offset = (index - 1) * columns;
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var col = 0; col < columns; col++) ...[
                  if (col > 0) const SizedBox(width: 12),
                  Expanded(
                    child: offset + col < courses.length
                        ? _courseCard(
                            context,
                            courses[offset + col],
                            fromLocal: !saved && _productionDiscovery == null,
                            savedFallback: saved,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          );
        },
      );
      return _productionDiscovery == null
          ? list
          : RefreshIndicator(onRefresh: _live.reload, child: list);
    },
  );

  Widget _liveHeader(bool saved) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      TextField(
        controller: _search,
        focusNode: _searchFocus,
        textInputAction: TextInputAction.search,
        onChanged: (value) => _live.searchFor(value, debounce: true),
        onSubmitted: (value) {
          _searchFocus.unfocus();
          _live.searchFor(value);
        },
        decoration: InputDecoration(
          labelText: 'Search courses',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _search.clear();
                    _live.searchFor('');
                  },
                ),
          border: const OutlineInputBorder(),
          errorText: _live.validation,
        ),
      ),
      if (_live.categories.isNotEmpty ||
          _live.tags.isNotEmpty ||
          _live.category != null ||
          _live.tag != null)
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: [
            if (_live.categories.isNotEmpty || _live.category != null)
              _facet(false),
            if (_live.tags.isNotEmpty || _live.tag != null) _facet(true),
          ],
        ),
      if (saved)
        RecoveryStatus(
          message:
              'Live courses are unavailable. Showing the saved JMC Study Hub catalogue. Live filters do not apply to these cards.',
          onRetry: _live.reload,
        )
      else if (_live.pagination case final pagination?)
        Semantics(
          liveRegion: true,
          child: Text(
            pagination.countsAreCandidates
                ? '${_live.items.length} courses shown'
                : '${_live.items.length} of ${pagination.totalItems} courses shown',
          ),
        ),
      if (_live.loading && _live.items.isEmpty)
        const LinearProgressIndicator(semanticsLabel: 'Searching courses'),
      const SizedBox(height: 4),
    ],
  );

  Widget _facet(bool isTag) {
    final name = isTag ? 'Tag' : 'Category';
    final selected = isTag ? _live.tag : _live.category;
    return ActionChip(
      label: Text(
        selected == null ? name : '$name: ${selected.name}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      avatar: const Icon(Icons.tune, size: 18),
      onPressed: () async {
        final options = taxonomyChoices(
          (isTag ? _live.tags : _live.categories).values,
          isTag: isTag,
        );
        final choice = await showModalBottomSheet<int>(
          context: context,
          builder: (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text('All ${isTag ? 'tags' : 'categories'}'),
                  onTap: () => Navigator.pop(context, 0),
                ),
                for (final filter in options)
                  ListTile(
                    title: Text(filter.name),
                    selected: filter.id == selected?.id,
                    onTap: () => Navigator.pop(context, filter.id),
                  ),
              ],
            ),
          ),
        );
        if (!mounted || choice == null) return;
        final filter = options.where((term) => term.id == choice).firstOrNull;
        if (isTag) {
          _live.tag = filter;
        } else {
          _live.category = filter;
        }
        _live.searchFor(_search.text);
      },
    );
  }

  Widget _liveFooter(bool saved, bool empty) {
    if (saved || _live.validation != null) return const SizedBox.shrink();
    if (_live.loading) {
      return empty
          ? const SizedBox.shrink()
          : const LinearProgressIndicator(
              semanticsLabel: 'Loading more courses',
            );
    }
    if (_live.failedPage != null) {
      return RecoveryStatus(
        message: _live.failedPage == 1
            ? 'Could not load courses. Your search and filters are still selected.'
            : 'Could not load more courses.',
        onRetry: _live.loadMore,
      );
    }
    if (_live.hasMore) {
      return OutlinedButton(
        onPressed: _live.loadMore,
        child: const Text('Load more courses'),
      );
    }
    if (empty) {
      return const StatusPanel(
        message: 'No courses match your search and filters.',
      );
    }
    return const SizedBox.shrink();
  }
}
