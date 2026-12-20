import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/debug_local_https_transport.dart';
import '../../shared/recovery_status.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import '../student_resources/resource_page.dart';
import 'local_course_client.dart';

class LocalPublicCataloguePage extends StatefulWidget {
  const LocalPublicCataloguePage({
    super.key,
    required this.get,
    this.onSyntheticCourse,
    this.filtersEnabled = false,
  });

  static const route = (
    path: '${CoursesRequest.namespace}/courses',
    method: 'GET',
    query: 'page=1&per_page=20',
    bearer: false,
    body: false,
  );
  static DebugLocalRoute routeFor(
    int page, {
    String search = '',
    int? category,
    int? tag,
  }) {
    if (page < 1 || page > 500) throw ArgumentError.value(page, 'page');
    return (
      path: route.path,
      method: route.method,
      query: Uri(
        queryParameters: {
          'page': '$page',
          'per_page': '20',
          if (search.isNotEmpty) 'search': search,
          if (category != null) 'category_id': '$category',
          if (tag != null) 'tag_id': '$tag',
        },
      ).query,
      bearer: route.bearer,
      body: route.body,
    );
  }

  final LocalCourseGet get;
  final VoidCallback? onSyntheticCourse;
  final bool filtersEnabled;

  static bool allowsFilteredRoute(DebugLocalRoute request) {
    if (request.path != route.path ||
        request.method != 'GET' ||
        request.body ||
        request.bearer ||
        request.query == null)
      return false;
    try {
      final fields = Uri.splitQueryString(request.query!);
      final page = int.tryParse(fields['page'] ?? '');
      final search = fields['search'] ?? '';
      final category = int.tryParse(fields['category_id'] ?? '');
      final tag = int.tryParse(fields['tag_id'] ?? '');
      if (page == null ||
          page < 1 ||
          page > 500 ||
          utf8.encode(search).length > 320 ||
          RegExp(r'[\x00-\x1f\x7f]').hasMatch(search) ||
          [category, tag].nonNulls.any((id) => id < 1 || id > 9999999999)) {
        return false;
      }
      return routeFor(
            page,
            search: search,
            category: category,
            tag: tag,
          ).query ==
          request.query;
    } on FormatException {
      return false;
    }
  }

  @override
  State<LocalPublicCataloguePage> createState() =>
      _LocalPublicCataloguePageState();
}

class _LocalPublicCataloguePageState extends State<LocalPublicCataloguePage> {
  final _items = <int, LearningCourseCard>{};
  LearningPagination? _pagination;
  int _generation = 0;
  bool _busy = true;
  int? _failedPage;
  final _search = TextEditingController();
  final _categories = <int, String>{};
  final _tags = <int, String>{};
  String _query = '';
  int? _category, _tag;
  String? _searchError;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _filter() {
    final value = _search.text.trim();
    if (utf8.encode(value).length > 320) {
      setState(
        () => _searchError = 'Use a shorter search term (320 bytes maximum).',
      );
      return;
    }
    _searchError = null;
    _query = value;
    _items.clear();
    _pagination = null;
    _load(1);
  }

  @override
  void initState() {
    super.initState();
    _load(1);
  }

  Future<void> _load(int page) async {
    if (page != 1 && _busy) return;
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _failedPage = null;
    });
    PublicCatalogueResponse? loaded;
    try {
      final route = LocalPublicCataloguePage.routeFor(
        page,
        search: _query,
        category: _category,
        tag: _tag,
      );
      final json = await widget.get(
        Uri(
          scheme: 'https',
          host: localCoursesHost,
          path: route.path,
          query: route.query,
        ),
      );
      final response = CoursesFixtureAdapter.decoded(
        200,
        json,
      ).publicCatalogue(page: page, perPage: 20);
      if (response is CoursesSuccess<PublicCatalogueResponse>)
        loaded = response.data;
    } on Exception {
      // Keep the previous results available when a page cannot be loaded.
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _busy = false;
      if (loaded case final data?) {
        if (page == 1) _items.clear();
        for (final course in data.items) {
          _items[course.id] = course;
          for (final term in course.categories) {
            _categories[term.id] = term.name;
          }
          for (final term in course.tags) {
            _tags[term.id] = term.name;
          }
        }
        _pagination = data.pagination;
      } else {
        _failedPage = page;
      }
    });
  }

  @override
  Widget build(BuildContext context) => ResourcePage(
    title: 'Local public catalogue',
    children: [
      if (widget.filtersEnabled) ...[
        TextField(
          controller: _search,
          decoration: InputDecoration(
            labelText: 'Search catalogue',
            errorText: _searchError,
          ),
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _filter(),
        ),
        Wrap(
          spacing: 12,
          children: [
            _filterMenu('Category', _category, _categories, (id) {
              _category = id;
              _filter();
            }),
            _filterMenu('Tag', _tag, _tags, (id) {
              _tag = id;
              _filter();
            }),
          ],
        ),
        FilledButton(onPressed: _filter, child: const Text('Search courses')),
      ],
      if (_pagination case final pagination?)
        Text(
          pagination.countsAreCandidates
              ? '${_items.length} courses shown'
              : '${_items.length} of ${pagination.totalItems} courses shown',
        ),
      for (final course in _items.values)
        ListTile(
          title: Text(course.title),
          subtitle: course.categories.isEmpty
              ? null
              : Text(course.categories.map((term) => term.name).join(', ')),
          onTap: course.id == localSyntheticCourseId
              ? widget.onSyntheticCourse
              : null,
        ),
      if (_busy)
        const LinearProgressIndicator(
          semanticsLabel: 'Loading local public courses',
        )
      else if (_failedPage case final failed?)
        RecoveryStatus(
          message: 'The catalogue page could not be loaded.',
          onRetry: () => _load(failed),
        )
      else if (_items.isEmpty)
        StatusPanel(
          message: widget.filtersEnabled
              ? 'No courses match these filters.'
              : 'No courses are available.',
        ),
      if (_pagination case final pagination?)
        if (!_busy &&
            _failedPage == null &&
            pagination.page < pagination.totalPages &&
            pagination.page < 500)
          OutlinedButton(
            onPressed: () => _load(pagination.page + 1),
            child: const Text('Load more courses'),
          ),
      if (_pagination != null)
        TextButton(
          onPressed: () => _load(1),
          child: const Text('Refresh catalogue'),
        ),
    ],
  );

  Widget _filterMenu(
    String label,
    int? value,
    Map<int, String> terms,
    ValueChanged<int?> change,
  ) => DropdownButton<int>(
    value: value,
    hint: Text(label),
    onChanged: change,
    items: [
      DropdownMenuItem<int>(
        value: null,
        child: Text('All ${label.toLowerCase()} filters'),
      ),
      for (final entry in terms.entries)
        DropdownMenuItem<int>(value: entry.key, child: Text(entry.value)),
    ],
  );
}
