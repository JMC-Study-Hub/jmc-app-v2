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
    );
    return source == CatalogueSource.controlledLive
        ? catalogue(null, null, null)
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

Widget buildJmcApplication(Widget home) => Builder(
  builder: (context) => MaterialApp(
    title: 'JMC Study Hub',
    theme: _applicationTheme(
      reduceMotion: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
    ),
    home: home,
  ),
);

ThemeData _applicationTheme({required bool reduceMotion}) {
  const navy = Color(0xFF142D47);
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: navy).copyWith(
      primary: navy,
      onPrimary: Colors.white,
      secondaryContainer: const Color(0xFFF2D94E),
      onSecondaryContainer: navy,
      surface: Colors.white,
    ),
    scaffoldBackgroundColor: const Color(0xFFFFFDEB),
    pageTransitionsTheme: reduceMotion
        ? PageTransitionsTheme(
            builders: {
              for (final platform in TargetPlatform.values)
                platform: const _ReducedMotionTransitions(),
            },
          )
        : null,
  );
}

class _ReducedMotionTransitions extends PageTransitionsBuilder {
  const _ReducedMotionTransitions();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

class ApplicationStartup extends StatefulWidget {
  const ApplicationStartup({
    super.key,
    required this.initialize,
    this.guestDemo = false,
  });

  final FutureOr<JmcApp> Function() initialize;
  final bool guestDemo;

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
    FutureBuilder<JmcApp>(
      future: _startup,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData) {
          return snapshot.requireData._buildHome();
        }
        final failed =
            snapshot.connectionState == ConnectionState.done &&
            snapshot.hasError;
        return Scaffold(
          appBar: AppBar(title: const Text('JMC Study Hub')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                if (failed) ...[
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
                                  repository:
                                      CachedCatalogueRepository.android(),
                                )
                              : JmcApp(
                                  repository:
                                      CachedCatalogueRepository.android(),
                                  source: CatalogueSource.cached,
                                ),
                        );
                      }),
                      child: const Text('Open offline catalogue'),
                    ),
                  ),
                ] else
                  Center(
                    child: Semantics(
                      liveRegion: true,
                      child: const Text('Starting JMC Study Hub'),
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
