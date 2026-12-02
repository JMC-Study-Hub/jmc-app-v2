// Keep the SDK's Material library while it remains available in this toolchain.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../app_config.dart';
import 'course.dart';
import 'course_contract_presentation.dart';
import 'course_curriculum.dart';
import 'course_details_metadata.dart';
import 'course_details_page.dart';
import 'dynamic_catalogue_repository.dart';
import 'dynamic_catalogue_status.dart';
import 'repository.dart';

class CataloguePage extends StatefulWidget {
  const CataloguePage({
    super.key,
    required this.repository,
    required this.source,
    this.syntheticDetailsByCourseId = const {},
    this.syntheticCurriculum = const {},
    this.curriculumViewer = CurriculumViewer.guest,
    this.contractFixtures = const {},
  });

  final CourseRepository repository;
  final CatalogueSource source;
  final Map<int, CourseDetailsMetadata> syntheticDetailsByCourseId;
  final Map<int, List<FixtureTopic>> syntheticCurriculum;
  final CurriculumViewer curriculumViewer;
  final Map<int, CourseContractFixture> contractFixtures;

  @override
  CataloguePageState createState() => CataloguePageState();

  void openDetails(BuildContext context, Course course) {
    final fixtureMode = source == CatalogueSource.fixture;
    final fixture = fixtureMode ? contractFixtures[course.id] : null;
    final presentation = fixture != null && fixture.catalogueSlug == course.slug
        ? CourseContractPresentation(fixture)
        : null;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CourseDetailsPage(
          course: course,
          contract: presentation,
          curriculum: fixtureMode
              ? syntheticCurriculum[course.id] ?? const []
              : const [],
          curriculumViewer: curriculumViewer,
          syntheticMetadata: fixtureMode
              ? syntheticDetailsByCourseId[course.id]
              : null,
        ),
      ),
    );
  }
}

class CataloguePageState extends State<CataloguePage> {
  Future<CourseCatalogue>? _catalogue;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String? _category;
  bool get _controlled => widget.source == CatalogueSource.controlledLive;

  @override
  void initState() {
    super.initState();
    if (widget.source == CatalogueSource.fixture) {
      _catalogue = widget.repository.fetch();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void focusSearch() => _searchFocus.requestFocus();

  void showCategory(String category) {
    setState(() {
      _search.clear();
      _category = category;
    });
  }

  void _sendOnce() {
    if (_catalogue != null) return;
    setState(() {
      _catalogue = widget.repository.fetch();
    });
  }

  Future<void> _refresh() async {
    if (_controlled) return;
    final request = widget.repository.fetch();
    setState(() {
      _catalogue = request;
    });
    // FutureBuilder renders the failure and offers a manual retry.
    await request.then<void>((_) {}, onError: (Object _, StackTrace _) {});
  }

  @override
  Widget build(BuildContext context) {
    if (widget.source == CatalogueSource.controlledDynamic) {
      final repository = widget.repository as DynamicCatalogueRepository;
      return Scaffold(
        appBar: AppBar(title: const Text('Course catalogue')),
        body: SafeArea(
          child: ListenableBuilder(
            listenable: repository,
            builder: (context, _) {
              final catalogue = repository.catalogue;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: DynamicCatalogueStatus(repository: repository),
                  ),
                  if (catalogue != null)
                    Expanded(
                      child: _results(catalogue, refresh: repository.refresh),
                    ),
                ],
              );
            },
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Course catalogue')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                _controlled
                    ? 'LIVE CATALOGUE — CONTROLLED TEST'
                    : 'Fixture data',
              ),
            ),
            Expanded(
              child: FutureBuilder<CourseCatalogue>(
                future: _catalogue,
                builder: (context, snapshot) {
                  if (_catalogue == null) {
                    return Center(
                      child: FilledButton(
                        onPressed: _sendOnce,
                        child: const Text('Send one catalogue request'),
                      ),
                    );
                  }
                  if (snapshot.connectionState != ConnectionState.done &&
                      !snapshot.hasData) {
                    return const Center(
                      child: CircularProgressIndicator(
                        semanticsLabel: 'Loading courses',
                      ),
                    );
                  }
                  if (snapshot.hasError) {
                    if (_controlled) {
                      return Center(
                        child: Text(switch (snapshot.error) {
                          FormatException() =>
                            'Unexpected catalogue response. Test stopped.',
                          _ => 'Catalogue request failed. Test stopped.',
                        }),
                      );
                    }
                    return _scrollable([
                      const Text('Could not load courses.'),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton(
                          onPressed: _refresh,
                          child: const Text('Retry'),
                        ),
                      ),
                    ]);
                  }

                  return _results(
                    snapshot.requireData,
                    refresh: _controlled ? null : _refresh,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _results(
    CourseCatalogue catalogue, {
    Future<void> Function()? refresh,
  }) {
    final courses = catalogue.courses;
    final categories = catalogue.categoryNames;
    final category = categories.contains(_category) ? _category : null;
    final matches = filterCourses(
      courses,
      query: _search.text,
      category: category,
    );
    final results = ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      itemCount: matches.isEmpty ? 1 : matches.length,
      itemBuilder: (context, index) {
        if (matches.isEmpty) {
          return Text(
            courses.isEmpty
                ? catalogue.isPartial
                      ? 'No courses returned on the first page.'
                      : 'No courses available.'
                : 'No matching courses.',
          );
        }
        final course = matches[index];
        return _CourseTile(
          course: course,
          onTap: () => widget.openDetails(context, course),
        );
      },
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextFormField(
            controller: _search,
            focusNode: _searchFocus,
            decoration: const InputDecoration(
              labelText: 'Search loaded courses',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        if (categories.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('All categories'),
                  selected: category == null,
                  onSelected: (_) => setState(() => _category = null),
                ),
                for (final name in categories)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: ChoiceChip(
                      label: Text(name),
                      selected: category == name,
                      onSelected: (selected) =>
                          setState(() => _category = selected ? name : null),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: refresh == null
              ? results
              : RefreshIndicator(onRefresh: refresh, child: results),
        ),
      ],
    );
  }

  Widget _scrollable(List<Widget> children) => RefreshIndicator(
    onRefresh: _refresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: children,
    ),
  );
}

class _CourseTile extends StatelessWidget {
  const _CourseTile({required this.course, required this.onTap});

  final Course course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: const SizedBox(
          width: 56,
          height: 48,
          child: Center(child: Icon(Icons.image_not_supported_outlined)),
        ),
        title: Text(course.title),
        subtitle: course.categories.isEmpty
            ? null
            : Text(course.categories.map((term) => term.name).join(', ')),
      ),
    );
  }
}
