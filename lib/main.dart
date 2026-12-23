import 'dart:async';

// Keep the SDK's Material library while it remains available in this toolchain.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

import 'app_config.dart';
import 'features/accounts_session/connected_learner.dart';
import 'features/auth/auth_presentation.dart'
    show AuthFixtureScenario, FixtureAuthFlow;
import 'features/catalogue/catalogue_page.dart';
import 'features/catalogue/cached_catalogue_repository.dart';
import 'features/catalogue/catalogue_storage.dart';
import 'features/catalogue/dynamic_catalogue_repository.dart';
import 'features/catalogue/course_contract_fixtures.dart';
import 'features/catalogue/course_contract_presentation.dart';
import 'features/catalogue/course_curriculum.dart';
import 'features/catalogue/course_curriculum_fixture.dart';
import 'features/catalogue/course_details_metadata.dart';
import 'features/catalogue/course_access_scenario.dart';
import 'features/catalogue/repository.dart';
import 'features/catalogue/public_course_details_repository.dart';
import 'features/courses_contract/course_fixture_adapter.dart';
import 'features/courses_repository/fixture_courses_repository.dart';
import 'features/learner/enrolled_curriculum_page.dart';
import 'features/learner/learner_presentation.dart';
import 'features/learner/order_history_page.dart';
import 'features/notifications/notification_page.dart';
import 'features/student_resources/article_repository.dart';
import 'navigation_shell.dart';
import 'features/catalogue/course.dart' show CourseTaxonomyFilter;
import 'shared/branded_startup.dart';
import 'shared/appearance.dart';
import 'shared/jmc_theme.dart';
import 'shared/json_client.dart';
import 'shared/recovery_status.dart';

void main() => runApp(ApplicationStartup(initialize: _initializeApplication));

JmcApp _initializeApplication() {
  final config = AppConfig.fromEnvironment();
  final repository = switch (config.catalogueSource) {
    CatalogueSource.cached => CachedCatalogueRepository.android(),
    CatalogueSource.fixture => const FixtureCourseRepository(),
    CatalogueSource.controlledDynamic => DynamicCatalogueRepository(
      storage: FileCatalogueStorage.android(),
      transport: JsonClient().get,
    ),
    CatalogueSource.controlledLive => ControlledCatalogueRepository.production(
      const JsonClient(),
      onResponse: (status, elapsed) => debugPrint(
        'JMC_CONTROLLED HTTP=$status elapsed_ms=${elapsed.inMilliseconds}',
      ),
      onParsed: (catalogue) {
        final categories = {
          for (final course in catalogue.courses)
            for (final term in course.categories) term.name,
        };
        debugPrint(
          'JMC_CONTROLLED parsed=${catalogue.courses.length} '
          'categories=${categories.length} '
          'total_course=${catalogue.totalCourses} total_page=${catalogue.totalPages}',
        );
      },
    ),
  };
  return JmcApp(
    repository: repository,
    source: config.catalogueSource,
    articles: config.catalogueSource == CatalogueSource.cached
        ? ArticleRepository.production()
        : null,
    orderHistoryPresentation: kDebugMode
        ? OrderHistoryPresentation.fromEnvironment()
        : OrderHistoryPresentation.populated,
    notificationPresentation:
        kDebugMode && config.catalogueSource == CatalogueSource.fixture
        ? NotificationPresentation.fromEnvironment()
        : NotificationPresentation.empty,
    authFixtureScenario: kDebugMode
        ? AuthFixtureScenario.fromEnvironment()
        : null,
    courseAccessScenario: kDebugMode
        ? CourseAccessScenario.fromEnvironment()
        : null,
    contractFixtures: config.catalogueSource == CatalogueSource.fixture
        ? courseContractFixtures
        : const {},
    syntheticCurriculum: config.catalogueSource == CatalogueSource.fixture
        ? syntheticCurriculumByCourseId
        : const {},
  );
}

class JmcApp extends StatelessWidget {
  const JmcApp({
    super.key,
    required this.repository,
    required this.source,
    this.syntheticDetailsByCourseId = const {},
    this.syntheticCurriculum = const {},
    this.curriculumViewer = CurriculumViewer.guest,
    this.contractFixtures = const {},
    this.learnerPresentation = LearnerPresentation.guest,
    this.notificationPresentation = NotificationPresentation.empty,
    this.orderHistoryPresentation = OrderHistoryPresentation.populated,
    this.curriculumFixtures = enrolledCurriculumFixtures,
    this.authFixtureScenario,
    this.courseAccessScenario,
    this.nativeDetails,
    this.articles,
  }) : guestDemo = false,
       connectedLearner = null,
       publicCourseDetails = null;

  const JmcApp.guestDemo({
    super.key,
    required this.repository,
    this.nativeDetails,
    this.publicCourseDetails,
    this.connectedLearner,
    this.articles,
  }) : source = CatalogueSource.cached,
       guestDemo = connectedLearner == null,
       syntheticDetailsByCourseId = const {},
       syntheticCurriculum = const {},
       curriculumViewer = CurriculumViewer.guest,
       contractFixtures = const {},
       learnerPresentation = LearnerPresentation.guest,
       notificationPresentation = NotificationPresentation.empty,
       orderHistoryPresentation = OrderHistoryPresentation.empty,
       curriculumFixtures = const {},
       authFixtureScenario = null,
       courseAccessScenario = null;

  final CourseRepository repository;
  final CatalogueSource source;
  final Map<int, CourseDetailsMetadata> syntheticDetailsByCourseId;
  final Map<int, List<FixtureTopic>> syntheticCurriculum;
  final CurriculumViewer curriculumViewer;
  final Map<int, CourseContractFixture> contractFixtures;
  final LearnerPresentation learnerPresentation;
  final NotificationPresentation notificationPresentation;
  final OrderHistoryPresentation orderHistoryPresentation;
  final Map<int, CoursesFixtureResponse> curriculumFixtures;
  final AuthFixtureScenario? authFixtureScenario;
  final CourseAccessScenario? courseAccessScenario;
  final bool guestDemo;
  final NativeCourseDetailsRepository? nativeDetails;
  final PublicCourseDetailsRepository? publicCourseDetails;
  final ConnectedLearner? connectedLearner;
  final ArticleRepository? articles;

  @override
  Widget build(BuildContext context) => buildJmcApplication(_buildHome());

  Widget _buildHome() {
    final fixtureMode = kDebugMode && source == CatalogueSource.fixture;
    final selectedAccess = fixtureMode && repository is FixtureCourseRepository
        ? courseAccessScenario
        : null;
    CataloguePage catalogue(
      Key? key,
      FixtureAuthFlow? authFixture,
      CoursesRepository? accessRepository,
      ValueChanged<CourseTaxonomyFilter>? onTaxonomy,
    ) => CataloguePage(
      key: key,
      repository: repository,
      source: source,
      syntheticDetailsByCourseId: syntheticDetailsByCourseId,
      syntheticCurriculum: syntheticCurriculum,
      curriculumViewer: curriculumViewer,
      contractFixtures: contractFixtures,
      authFixture: authFixture,
      accessRepository: accessRepository,
      guestDemo: guestDemo || connectedLearner != null,
      nativeDetails: nativeDetails,
      publicDetails: publicCourseDetails,
      learner: connectedLearner,
      showAppBar: source == CatalogueSource.controlledLive,
      onTaxonomy: onTaxonomy,
    );
    return source == CatalogueSource.controlledLive
        ? catalogue(null, null, null, null)
        : NavigationShell(
            buildCatalogue: catalogue,
            guestDemo: guestDemo,
            connectedLearner: connectedLearner,
            articles: articles,
            fixtureMode: fixtureMode,
            learnerPresentation: learnerPresentation,
            notificationPresentation: notificationPresentation,
            orderHistoryPresentation: orderHistoryPresentation,
            curriculumFixtures: curriculumFixtures,
            authFixtureScenario: authFixtureScenario,
            courseAccessScenario: selectedAccess,
            dynamicCatalogue: source == CatalogueSource.controlledDynamic
                ? repository as DynamicCatalogueRepository
                : null,
            savedCatalogue: source == CatalogueSource.cached
                ? repository
                : null,
          );
  }
}

Widget buildJmcApplication(Widget home, {bool localEnvironment = false}) =>
    JmcAppearance(
      builder: (context, mode) => MaterialApp(
        title: localEnvironment ? 'JMC LocalWP' : 'JMC Study Hub',
        themeMode: mode,
        darkTheme: jmcTheme(
          reduceMotion: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
          brightness: Brightness.dark,
        ),
        theme: jmcTheme(
          reduceMotion: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
        ),
        builder: localEnvironment
            ? (context, child) => SafeArea(
                top: false,
                child: Column(
                  children: [
                    Expanded(child: child!),
                    if (MediaQuery.viewInsetsOf(context).bottom == 0)
                      const ColoredBox(
                        color: JmcColors.paleLemon,
                        child: SizedBox(
                          width: double.infinity,
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              'LOCALWP',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: JmcColors.navy,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              )
            : null,
        home: home,
      ),
    );

class ApplicationStartup extends StatefulWidget {
  const ApplicationStartup({
    super.key,
    required this.initialize,
    this.guestDemo = false,
    this.localEnvironment = false,
  });

  final FutureOr<JmcApp> Function() initialize;
  final bool guestDemo;
  final bool localEnvironment;

  @override
  State<ApplicationStartup> createState() => _ApplicationStartupState();
}

class _ApplicationStartupState extends State<ApplicationStartup> {
  late Future<JmcApp> _startup;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  void _initialize() {
    // A retry can fail before FutureBuilder subscribes on the next frame.
    _startup = Future<JmcApp>.sync(widget.initialize)..ignore();
  }

  @override
  Widget build(BuildContext context) => buildJmcApplication(
    localEnvironment: widget.localEnvironment,
    FutureBuilder<JmcApp>(
      future: _startup,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const BrandedStartup();
        }
        if (snapshot.hasData) {
          final home = snapshot.requireData._buildHome();
          if (MediaQuery.disableAnimationsOf(context)) return home;
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.94, end: 1),
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            builder: (_, opacity, child) =>
                Opacity(opacity: opacity, child: child),
            child: home,
          );
        }
        return Scaffold(
          appBar: AppBar(title: const Text('JMC Study Hub')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                RecoveryStatus(
                  message: 'JMC Study Hub could not start.',
                  onRetry: () => setState(_initialize),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() {
                      _startup = Future.value(
                        widget.guestDemo
                            ? JmcApp.guestDemo(
                                repository: CachedCatalogueRepository.android(),
                              )
                            : JmcApp(
                                repository: CachedCatalogueRepository.android(),
                                source: CatalogueSource.cached,
                              ),
                      );
                    }),
                    child: const Text('Open offline catalogue'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
