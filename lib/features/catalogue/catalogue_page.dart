// Keep the SDK's Material library while it remains available in this toolchain.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../app_config.dart';
import 'course.dart';
import 'course_contract_presentation.dart';
import 'course_curriculum.dart';
import 'course_details_metadata.dart';
import 'course_details_page.dart';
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
  State<CataloguePage> createState() => _CataloguePageState();
}

class _CataloguePageState extends State<CataloguePage> {
  Future<CourseCatalogue>? _catalogue;
  String _query = '';
  String? _category;
  bool get _controlled => widget.source == CatalogueSource.controlledLive;

  @override
  void initState() {
    super.initState();
    if (!_controlled) _catalogue = widget.repository.fetch();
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

                  final courses = snapshot.requireData.courses;
                  final categories = {
                    for (final course in courses)
                      for (final term in course.categories) term.name,
                  }.toList()..sort();
                  final category = categories.contains(_category)
                      ? _category
                      : null;
                  final matches = filterCourses(
                    courses,
                    query: _query,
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
                              ? 'No courses available.'
                              : 'No matching courses.',
                        );
                      }
                      final course = matches[index];
                      return _CourseTile(
                        course: course,
                        onTap: () {
                          final fixture = _controlled
                              ? null
                              : widget.contractFixtures[course.id];
                          final presentation =
                              fixture != null &&
                                  fixture.catalogueSlug == course.slug
                              ? CourseContractPresentation(fixture)
                              : null;
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => CourseDetailsPage(
                                course: course,
                                contract: presentation,
                                curriculum: _controlled
                                    ? const []
                                    : widget.syntheticCurriculum[course.id] ??
                                          const [],
                                curriculumViewer: widget.curriculumViewer,
                                syntheticMetadata: _controlled
                                    ? null
                                    : widget.syntheticDetailsByCourseId[course
                                          .id],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  );

                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: TextFormField(
                          initialValue: _query,
                          decoration: const InputDecoration(
                            labelText: 'Search loaded courses',
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (query) => setState(() => _query = query),
                        ),
                      ),
                      if (categories.isNotEmpty)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              ChoiceChip(
                                label: const Text('All categories'),
                                selected: category == null,
                                onSelected: (_) =>
                                    setState(() => _category = null),
                              ),
                              for (final name in categories)
                                Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: ChoiceChip(
                                    label: Text(name),
                                    selected: category == name,
                                    onSelected: (selected) => setState(
                                      () => _category = selected ? name : null,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      Expanded(
                        child: _controlled
                            ? results
                            : RefreshIndicator(
                                onRefresh: _refresh,
                                child: results,
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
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
