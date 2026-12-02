// Keep the SDK's Material library while it remains available in this toolchain.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'app_config.dart';
import 'features/catalogue/catalogue_page.dart';
import 'features/catalogue/course_curriculum.dart';
import 'features/catalogue/course_curriculum_fixture.dart';
import 'features/catalogue/course_details_metadata.dart';
import 'features/catalogue/repository.dart';
import 'shared/json_client.dart';

void main() {
  final config = AppConfig.fromEnvironment();
  final repository = switch (config.catalogueSource) {
    CatalogueSource.fixture => const FixtureCourseRepository(),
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
  });

  final CourseRepository repository;
  final CatalogueSource source;
  final Map<int, CourseDetailsMetadata> syntheticDetailsByCourseId;
  final Map<int, List<FixtureTopic>> syntheticCurriculum;
  final CurriculumViewer curriculumViewer;

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF142D47);
    const yellow = Color(0xFFF2D94E);
    const paleLemon = Color(0xFFFFFDEB);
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
      home: CataloguePage(
        repository: repository,
        source: source,
        syntheticDetailsByCourseId: syntheticDetailsByCourseId,
        syntheticCurriculum: syntheticCurriculum,
        curriculumViewer: curriculumViewer,
      ),
    );
  }
}
