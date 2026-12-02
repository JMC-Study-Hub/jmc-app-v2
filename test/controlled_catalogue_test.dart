import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/course_curriculum.dart';
import 'package:jmc_app_v2/features/catalogue/course_curriculum_fixture.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_page.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/main.dart';

import 'fixtures/course_metadata_preview.dart' as preview;

Map<String, Object?> readResponse() =>
    jsonDecode(
          File(
            'test/fixtures/CATALOGUE_POSTMAN_2026-12-01.json',
          ).readAsStringSync(),
        )
        as Map<String, Object?>;

void main() {
  test('memoizes in-flight and failed attempts even after a timeout', () async {
    var requests = 0;
    final result = Completer<CourseCatalogue>();
    final repository = ControlledCatalogueRepository(() {
      requests++;
      return result.future;
    });
    final first = repository.fetch();
    expect(repository.fetch(), same(first));
    final assertion = expectLater(first, throwsA(isA<TimeoutException>()));
    result.completeError(TimeoutException('Controlled test timed out'));
    await assertion;
    expect(repository.fetch(), same(first));
    expect(requests, 1);
  });

  test('accepts reviewed fields and rejects unexpected nested fields', () {
    final raw = readResponse();
    expect(parseControlledCatalogue(raw).courses, hasLength(12));
    final data = raw['data'] as Map<String, Object?>;
    final first =
        (data['posts'] as List<Object?>).first as Map<String, Object?>;
    final author = first['post_author'] as Map<String, Object?>;
    author['unexpected_field'] = 'synthetic';
    expect(() => parseControlledCatalogue(raw), throwsFormatException);
  });

  testWidgets('requires a tap and never fetches thumbnails or refreshes', (
    tester,
  ) async {
    var requests = 0;
    final catalogue = parseControlledCatalogue(readResponse());
    final repository = ControlledCatalogueRepository(() async {
      requests++;
      return catalogue;
    });
    final app = JmcApp(
      repository: repository,
      source: CatalogueSource.controlledLive,
      syntheticDetailsByCourseId: {
        catalogue.courses.first.id: preview.syntheticDetailsByCourseId[1]!,
      },
      syntheticCurriculum: {
        catalogue.courses.first.id: syntheticCurriculumByCourseId[1]!,
      },
      curriculumViewer: CurriculumViewer.enrolled,
    );
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(requests, 0);
    expect(find.text('LIVE CATALOGUE — CONTROLLED TEST'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Browse courses'), findsNothing);

    final send = find.text('Send one catalogue request');
    await tester.tap(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.image_not_supported_outlined), findsWidgets);
    expect(find.byType(RefreshIndicator), findsNothing);
    final course = catalogue.courses.first;
    await tester.tap(find.text(course.title));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CourseDetailsPage>(find.byType(CourseDetailsPage)).course,
      same(course),
    );
    expect(find.text(course.categories.single.name), findsOneWidget);
    expect(
      find.text(course.tags.map((term) => term.name).join(', ')),
      findsOneWidget,
    );
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    expect(find.text('Synthetic fixture metadata'), findsNothing);
    expect(
      find.text('Curriculum unavailable for this course.'),
      findsOneWidget,
    );
    expect(find.text('1. Reading an equation'), findsNothing);
    expect(requests, 1);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(RefreshIndicator), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(requests, 1);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(requests, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(requests, 1);
  });
}
