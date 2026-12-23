import 'dart:async';
import 'dart:convert';

// Keep the SDK's Material library while it remains available in this toolchain.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/recovery_status.dart';

import '../../app_config.dart';
import '../accounts_session/connected_learner.dart';
import '../auth/auth_presentation.dart';
import '../courses_repository/fixture_courses_repository.dart';
import '../courses_contract/course_responses.dart' hide CourseTerm;
import 'course.dart';
import 'connected_course_access.dart';
import 'connected_guest_catalogue_repository.dart';
import 'course_contract_presentation.dart';
import 'course_curriculum.dart';
import 'course_details_metadata.dart';
import 'course_details_access.dart';
import 'course_details_page.dart';
import 'course_discovery_tile.dart';
import 'dynamic_catalogue_repository.dart';
import 'dynamic_catalogue_status.dart';
import 'public_course_details_repository.dart';
import 'production_course_catalogue.dart';
import 'repository.dart';
import 'local_public_catalogue_page.dart';
import 'local_course_client.dart' show LocalCourseGet;
import 'cached_catalogue_repository.dart';
import '../../shared/debug_local_https_transport.dart' show localCoursesHost;
import '../courses_contract/course_fixture_adapter.dart';

part 'live_course_catalogue.dart';

const savedCatalogueUnavailableMessage =
    'The saved JMC Study Hub catalogue is unavailable.';

class CataloguePage extends StatefulWidget {
  const CataloguePage({
    super.key,
    required this.repository,
    required this.source,
    this.syntheticDetailsByCourseId = const {},
    this.syntheticCurriculum = const {},
    this.curriculumViewer = CurriculumViewer.guest,
    this.contractFixtures = const {},
    this.authFixture,
    this.accessRepository,
    this.guestDemo = false,
    this.nativeDetails,
    this.publicDetails,
    this.learner,
    this.showAppBar = true,
    this.onTaxonomy,
  });

  final CourseRepository repository;
  final CatalogueSource source;
  final Map<int, CourseDetailsMetadata> syntheticDetailsByCourseId;
  final Map<int, List<FixtureTopic>> syntheticCurriculum;
  final CurriculumViewer curriculumViewer;
  final Map<int, CourseContractFixture> contractFixtures;
  final FixtureAuthFlow? authFixture;
  final CoursesRepository? accessRepository;
  final bool guestDemo;
  final NativeCourseDetailsRepository? nativeDetails;
  final PublicCourseDetailsRepository? publicDetails;
  final ConnectedLearner? learner;
  final bool showAppBar;
  final ValueChanged<CourseTaxonomyFilter>? onTaxonomy;

  @override
  CataloguePageState createState() => CataloguePageState();

  CourseContractFixture? _contractFor(Course course) {
    final fixture = source == CatalogueSource.fixture
        ? contractFixtures[course.id]
        : null;
    return fixture?.catalogueSlug == course.slug ? fixture : null;
  }

  bool _isBuiltInFixture(Course course) =>
      source == CatalogueSource.fixture &&
      repository is FixtureCourseRepository &&
      FixtureCourseRepository.snapshot.courses.any(
        (card) => identical(card, course),
      );

  bool _isPaid(Course course, CourseDetailsPresentation? details) {
    if (details?.paid == true) return true;
    if (!_isBuiltInFixture(course)) return false;
    final fixture = _contractFor(course);
    return FixtureCourseRepository.isPaidCourse(course) ||
        (fixture != null &&
            accessRepository?.presentation(fixture.courseId)?.paid == true);
  }

  bool showDiscoveryNotice(Course course) {
    final fixture = _contractFor(course);
    final details = fixture == null
        ? null
        : CourseContractPresentation(fixture).details.data;
    // Signed-in learners check access on Course Details when a fixture
    // entitlement endpoint exists for this course.
    return _isPaid(course, details) &&
        (fixture == null ||
            accessRepository?.presentation(fixture.courseId) == null ||
            authFixture?.session.accountScope == null);
  }

  Future<void> openEnrolledDetails(
    BuildContext context,
    LearningCourseCard entry,
  ) async {
    final session = learner?.session;
    final authorization = session?.authorizationContext;
    if (authorization == null) return;
    final localLearningEntry = learner?.localLearning != null;
    Course? course;
    if (!localLearningEntry) {
      try {
        final catalogue = await repository.fetch();
        course = catalogue.courses
            .where((item) => item.id == entry.id)
            .firstOrNull;
      } on Exception {
        // The authenticated listing can still supply the course card.
      }
    }
    final enrollmentPage = learner?.courses?.retainedEnrollmentPage(entry.id);
    if (!context.mounted ||
        authorization != session!.authorizationContext ||
        enrollmentPage == null)
      return;
    await _openDetails(
      context,
      course ??
          Course.fromJson({
            'ID': entry.id,
            'post_title': entry.title,
            'post_name': entry.slug,
            'thumbnail_url': entry.thumbnailUrl,
            'course_category': [
              for (final term in entry.categories)
                {'term_id': term.id, 'name': term.name, 'slug': term.slug},
            ],
            'course_tag': [
              for (final term in entry.tags)
                {'term_id': term.id, 'name': term.name, 'slug': term.slug},
            ],
          }),
      localLearningEntry: localLearningEntry,
      enrolledAuthorization: authorization,
      enrollmentPage: enrollmentPage,
    );
  }

  Future<void> openDetails(
    BuildContext context,
    Course course, {
    ValueChanged<CourseTaxonomyFilter>? applyTaxonomy,
  }) => _openDetails(context, course, applyTaxonomy: applyTaxonomy);

  Future<void> _openDetails(
    BuildContext context,
    Course course, {
    bool localLearningEntry = false,
    bool savedOnly = false,
    ({int scope, int revision})? enrolledAuthorization,
    int? enrollmentPage,
    ValueChanged<CourseTaxonomyFilter>? applyTaxonomy,
  }) {
    final fixtureMode = source == CatalogueSource.fixture;
    final fixture = _contractFor(course);
    final presentation = fixture == null
        ? null
        : CourseContractPresentation(fixture);
    final paid = _isPaid(course, presentation?.details.data);
    final auth = authFixture;
    final access = accessRepository;
    final fixtureAccess =
        _isBuiltInFixture(course) &&
            presentation != null &&
            fixture != null &&
            auth != null &&
            access != null &&
            access.presentation(fixture.courseId) != null
        ? CourseDetailsAccess(
            courseId: fixture.courseId,
            courseTitle: presentation.details.data?.title ?? course.title,
            auth: auth,
            repository: access,
            paid: paid,
          )
        : null;
    final loadDetails = !localLearningEntry && !savedOnly;
    final public = loadDetails ? publicDetails?.open(course) : null;
    final details =
        (loadDetails ? public?.native ?? nativeDetails?.fetch(course.id) : null)
          ?..ignore();
    final description = public?.description?..ignore();
    final applyTaxonomyFilter = !savedOnly
        ? localLearningEntry
              ? applyTaxonomy
              : onTaxonomy ?? applyTaxonomy
        : null;
    Widget page(BuildContext pageContext) => CourseDetailsPage(
      course: course,
      onTaxonomy: applyTaxonomyFilter == null
          ? null
          : (filter) {
              Navigator.of(pageContext).pop();
              applyTaxonomyFilter(filter);
            },
      showPublicThumbnail: !localLearningEntry,
      guestDemo: guestDemo,
      nativeMetadata: details,
      wordpressDescription: description,
      reloadDetails: loadDetails && publicDetails != null
          ? () => publicDetails!.open(course)
          : null,
      contract: presentation,
      fixtureAccess: savedOnly
          ? const Text(
              'Saved course information. Check My Learning for access.',
            )
          : learner == null
          ? fixtureAccess
          : ConnectedCourseAccess(
              learner: learner!,
              course: course,
              localLearningEntry: localLearningEntry,
              enrolledLearningEntry: enrolledAuthorization != null,
            ),
      paid: paid,
      curriculum: fixtureMode
          ? syntheticCurriculum[course.id] ?? const []
          : const [],
      curriculumViewer: curriculumViewer,
      syntheticMetadata: fixtureMode
          ? syntheticDetailsByCourseId[course.id]
          : null,
    );
    final session = learner?.session;
    final courses = learner?.courses;
    var checkedRevision = enrolledAuthorization?.revision;
    Future<void>? recheck;
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (pageContext) =>
            enrolledAuthorization == null || session == null || courses == null
            ? page(pageContext)
            : ListenableBuilder(
                listenable: Listenable.merge([session, courses]),
                builder: (context, _) {
                  final authorization = session.authorizationContext;
                  if (authorization?.scope == enrolledAuthorization.scope &&
                      (courses.productionRichReading ||
                          authorization == enrolledAuthorization)) {
                    if (courses.hasRetainedEnrollment(course.id)) {
                      return page(pageContext);
                    }
                    if (enrollmentPage != null &&
                        authorization!.revision != checkedRevision) {
                      checkedRevision = authorization.revision;
                      recheck = Future<void>.microtask(() async {
                        if (pageContext.mounted &&
                            session.authorizationContext == authorization) {
                          await courses.learning(
                            page: enrollmentPage,
                            force: false,
                          );
                        }
                      });
                    }
                  }
                  return Scaffold(
                    appBar: AppBar(title: const Text('Course details')),
                    body: FutureBuilder<void>(
                      future: recheck,
                      builder: (context, snapshot) => Center(
                        child: StatusPanel(
                          icon: Icons.school_outlined,
                          message:
                              session.accountScope !=
                                  enrolledAuthorization.scope
                              ? 'Reopen this course from My Learning.'
                              : session.accessRecoveryMessage ??
                                    (snapshot.connectionState ==
                                            ConnectionState.waiting
                                        ? 'Checking course access…'
                                        : 'Course access could not be verified. Check My Learning.'),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class CataloguePageState extends State<CataloguePage> {
  Future<CourseCatalogue>? _catalogue;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _resultsScroll = ScrollController();
  CourseTaxonomyFilter? _taxonomy;
  late final _LiveCourses _live = _LiveCourses(
    widget.learner?.localServerCatalogue,
    _productionDiscovery,
  );
  ProductionCourseCatalogue? get _productionDiscovery =>
      widget.learner?.localServerCatalogue == null
      ? _connected?.discovery
      : null;
  bool get _usesLive =>
      widget.learner?.localServerCatalogue != null ||
      _productionDiscovery != null;
  late final _savedFallback =
      (widget.repository is CachedCatalogueRepository
              ? widget.repository
              : CachedCatalogueRepository.bundled())
          .fetch();
  late final _productionFallback = widget.repository.fetch();
  bool get _controlled => widget.source == CatalogueSource.controlledLive;
  bool get _cached => widget.source == CatalogueSource.cached;
  ConnectedGuestCatalogueRepository? get _connected =>
      widget.repository is ConnectedGuestCatalogueRepository
      ? widget.repository as ConnectedGuestCatalogueRepository
      : null;

  @override
  void initState() {
    super.initState();
    if (_usesLive) {
      _live.reload();
    } else if (_connected case final connected?) {
      connected.start().ignore();
    } else if (_cached || widget.source == CatalogueSource.fixture) {
      _catalogue = Future<CourseCatalogue>.sync(widget.repository.fetch)
        ..ignore();
    }
  }

  @override
  void dispose() {
    if (_usesLive) _live.dispose();
    _search.dispose();
    _searchFocus.dispose();
    _resultsScroll.dispose();
    super.dispose();
  }

  void focusSearch() {
    if (_resultsScroll.hasClients) _resultsScroll.jumpTo(0);
    _searchFocus.requestFocus();
  }

  void showTaxonomy(CourseTaxonomyFilter filter) {
    _searchFocus.unfocus();
    if (_resultsScroll.hasClients) _resultsScroll.jumpTo(0);
    if (_usesLive) {
      if (_productionDiscovery != null) {
        _live.select(filter, _search.text);
      } else {
        focusSearch();
      }
      return;
    }
    setState(() {
      _taxonomy = filter;
    });
  }

  void _sendOnce() {
    if (_catalogue != null) return;
    setState(() {
      _catalogue = Future<CourseCatalogue>.sync(widget.repository.fetch)
        ..ignore();
    });
  }

  Future<void> _refresh() async {
    if (_controlled || _cached) return;
    final request = Future<CourseCatalogue>.sync(widget.repository.fetch);
    setState(() {
      _catalogue = request;
    });
    // FutureBuilder renders the failure and offers a manual retry.
    await request.then<void>((_) {}, onError: (Object _, StackTrace _) {});
  }

  @override
  Widget build(BuildContext context) {
    final appBar = widget.showAppBar
        ? AppBar(title: const Text('Course catalogue'))
        : null;
    if (_usesLive) {
      return Scaffold(
        appBar: appBar,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: _live,
            builder: (_, _) => this._liveResults(),
          ),
        ),
      );
    }
    if (widget.source == CatalogueSource.controlledDynamic) {
      final repository = widget.repository as DynamicCatalogueRepository;
      return Scaffold(
        appBar: appBar,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: repository,
            builder: (context, _) {
              final catalogue = repository.catalogue;
              final status = DynamicCatalogueStatus(repository: repository);
              return catalogue == null
                  ? ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [status],
                    )
                  : _results(
                      catalogue,
                      refresh: repository.refresh,
                      header: status,
                    );
            },
          ),
        ),
      );
    }
    return Scaffold(
      appBar: appBar,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                _controlled
                    ? 'LIVE CATALOGUE — CONTROLLED TEST'
                    : _cached
                    ? 'Saved JMC Study Hub catalogue'
                    : 'Fixture data',
              ),
            ),
            Expanded(
              child: _connected != null
                  ? ListenableBuilder(
                      listenable: _connected!,
                      builder: (context, _) {
                        final repository = _connected!;
                        final snapshot = repository.snapshot;
                        if (snapshot != null) {
                          return _results(
                            snapshot,
                            refresh: () => repository.refresh(force: true),
                          );
                        }
                        return repository.initialUnavailable
                            ? _scrollable([
                                RecoveryStatus(
                                  message: savedCatalogueUnavailableMessage,
                                  onRetry: () =>
                                      repository.refresh(force: true),
                                ),
                              ])
                            : const Center(
                                child: CircularProgressIndicator(
                                  semanticsLabel: 'Loading courses',
                                ),
                              );
                      },
                    )
                  : FutureBuilder<CourseCatalogue>(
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
                          if (_cached) {
                            return const Center(
                              child: Padding(
                                padding: EdgeInsets.all(16),
                                child: Text(savedCatalogueUnavailableMessage),
                              ),
                            );
                          }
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
                            RecoveryStatus(
                              message: catalogueFailureMessage(snapshot.error),
                              onRetry: _refresh,
                            ),
                          ]);
                        }

                        return _results(
                          snapshot.requireData,
                          refresh: _controlled || _cached ? null : _refresh,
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
    Widget? header,
  }) {
    final courses = catalogue.courses;
    final categories = catalogue.categoryFilters;
    final taxonomy = _taxonomy;
    final matches = filterCourses(
      courses,
      query: _search.text,
      taxonomy: taxonomy,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            constraints.maxWidth >= 560 &&
                MediaQuery.textScalerOf(context).scale(16) <= 20
            ? 2
            : 1;
        final grid = ListView.builder(
          key: const PageStorageKey('course-catalogue-results'),
          controller: _resultsScroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          itemCount: matches.isEmpty
              ? 2
              : 1 + (matches.length + columns - 1) ~/ columns,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ?header,
                  _filters(categories, taxonomy),
                  const SizedBox(height: 8),
                ],
              );
            }
            if (matches.isEmpty) {
              return courses.isNotEmpty
                  ? RecoveryStatus(
                      message: 'No matching courses.',
                      retryLabel: 'Clear filters',
                      onRetry: () => setState(() {
                        _search.clear();
                        _taxonomy = null;
                      }),
                    )
                  : StatusPanel(
                      message: catalogue.isPartial
                          ? 'No courses returned on the first page.'
                          : 'No courses available.',
                    );
            }
            final start = (index - 1) * columns;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var col = 0; col < columns; col++) ...[
                    if (col > 0) const SizedBox(width: 12),
                    Expanded(
                      child: start + col < matches.length
                          ? _courseCard(context, matches[start + col])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            );
          },
        );
        return refresh == null
            ? grid
            : RefreshIndicator(onRefresh: refresh, child: grid);
      },
    );
  }

  Widget _courseCard(
    BuildContext context,
    Course course, {
    bool fromLocal = false,
    bool savedFallback = false,
  }) => CourseDiscoveryTile(
    key: ValueKey(course.id),
    course: course,
    vertical: true,
    onTaxonomy: savedFallback
        ? null
        : fromLocal
        ? _selectLiveTaxonomy
        : showTaxonomy,
    showWebsiteInformation: widget.showDiscoveryNotice(course),
    onTap: () {
      _searchFocus.unfocus();
      if (fromLocal) {
        widget._openDetails(
          context,
          course,
          localLearningEntry: true,
          applyTaxonomy: _selectLiveTaxonomy,
        );
      } else if (savedFallback) {
        widget._openDetails(context, course, savedOnly: true);
      } else {
        widget.openDetails(context, course, applyTaxonomy: showTaxonomy);
      }
    },
  );

  void _selectLiveTaxonomy(CourseTaxonomyFilter filter) {
    _searchFocus.unfocus();
    if (_resultsScroll.hasClients) _resultsScroll.jumpTo(0);
    _live.select(filter, _search.text);
  }

  Widget _filters(
    List<CourseTaxonomyFilter> categories,
    CourseTaxonomyFilter? filter,
  ) {
    return Column(
      children: [
        TextFormField(
          controller: _search,
          focusNode: _searchFocus,
          textInputAction: TextInputAction.search,
          onFieldSubmitted: (_) => _searchFocus.unfocus(),
          onTapOutside: (_) => _searchFocus.unfocus(),
          decoration: const InputDecoration(
            labelText: 'Search loaded courses',
            prefixIcon: Icon(Icons.search),
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (filter != null)
          InputChip(
            label: Text('${filter.isTag ? 'Tag' : 'Category'}: ${filter.name}'),
            onDeleted: _clearTaxonomy,
          ),
        if (categories.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('All categories'),
                  selected: filter == null,
                  onSelected: (_) => _clearTaxonomy(),
                ),
                for (final term in categories)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: ChoiceChip(
                      label: Text(term.name),
                      selected: filter?.id == term.id && filter?.isTag == false,
                      onSelected: (selected) =>
                          selected ? showTaxonomy(term) : _clearTaxonomy(),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  void _clearTaxonomy() => setState(() {
    _taxonomy = null;
  });

  Widget _scrollable(List<Widget> children) => RefreshIndicator(
    onRefresh: _refresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: children,
    ),
  );
}
