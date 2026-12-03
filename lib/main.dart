// Keep the SDK's Material library while it remains available in this toolchain.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

import 'app_config.dart';
import 'features/auth/auth_presentation.dart' show AuthFixtureScenario;
import 'features/catalogue/catalogue_page.dart';
import 'features/catalogue/catalogue_storage.dart';
import 'features/catalogue/dynamic_catalogue_repository.dart';
import 'features/catalogue/course_contract_fixtures.dart';
import 'features/catalogue/course_contract_presentation.dart';
import 'features/catalogue/course_curriculum.dart';
import 'features/catalogue/course_curriculum_fixture.dart';
import 'features/catalogue/course_details_metadata.dart';
import 'features/catalogue/repository.dart';
import 'features/courses_contract/course_fixture_adapter.dart';
import 'features/learner/enrolled_curriculum_page.dart';
import 'features/learner/learner_presentation.dart';
import 'features/notifications/notification_page.dart';
import 'navigation_shell.dart';
import 'shared/json_client.dart';

void main() {
  final config = AppConfig.fromEnvironment();
  final repository = switch (config.catalogueSource) {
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
  runApp(
    JmcApp(
      repository: repository,
      source: config.catalogueSource,
      authFixtureScenario: kDebugMode
          ? AuthFixtureScenario.fromEnvironment()
          : null,
      contractFixtures: config.catalogueSource == CatalogueSource.fixture
          ? courseContractFixtures
          : const {},
      syntheticCurriculum: config.catalogueSource == CatalogueSource.fixture
          ? syntheticCurriculumByCourseId
          : const {},
    ),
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
    this.curriculumFixtures = enrolledCurriculumFixtures,
    this.authFixtureScenario,
  });

  final CourseRepository repository;
  final CatalogueSource source;
  final Map<int, CourseDetailsMetadata> syntheticDetailsByCourseId;
  final Map<int, List<FixtureTopic>> syntheticCurriculum;
  final CurriculumViewer curriculumViewer;
  final Map<int, CourseContractFixture> contractFixtures;
  final LearnerPresentation learnerPresentation;
  final NotificationPresentation notificationPresentation;
  final Map<int, CoursesFixtureResponse> curriculumFixtures;
  final AuthFixtureScenario? authFixtureScenario;

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF142D47);
    const yellow = Color(0xFFF2D94E);
    const paleLemon = Color(0xFFFFFDEB);
    CataloguePage catalogue([Key? key]) => CataloguePage(
      key: key,
      repository: repository,
      source: source,
      syntheticDetailsByCourseId: syntheticDetailsByCourseId,
      syntheticCurriculum: syntheticCurriculum,
      curriculumViewer: curriculumViewer,
      contractFixtures: contractFixtures,
    );
    return MaterialApp(
      title: 'JMC Study Hub',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: navy).copyWith(
          primary: navy,
          onPrimary: Colors.white,
          secondaryContainer: yellow,
          onSecondaryContainer: navy,
          surface: Colors.white,
        ),
        scaffoldBackgroundColor: paleLemon,
      ),
      home: source == CatalogueSource.controlledLive
          ? catalogue()
          : NavigationShell(
              buildCatalogue: catalogue,
              learnerPresentation: learnerPresentation,
              notificationPresentation: notificationPresentation,
              curriculumFixtures: curriculumFixtures,
              authFixtureScenario:
                  kDebugMode && source == CatalogueSource.fixture
                  ? authFixtureScenario
                  : null,
              dynamicCatalogue: source == CatalogueSource.controlledDynamic
                  ? repository as DynamicCatalogueRepository
                  : null,
            ),
    );
  }
}
