// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/course_curriculum.dart';
import 'package:jmc_app_v2/features/catalogue/course_curriculum_fixture.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_metadata.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/main.dart';

/// Synthetic values for the local fixture course with ID 1.
final syntheticDetailsByCourseId = <int, CourseDetailsMetadata>{
  1: syntheticCourseMetadata(
    duration: ' 2 hours ',
    level: 'Beginner',
    benefits: [
      'Practice solving equations',
      'Recognize common function patterns',
    ],
    requirements: ['Basic arithmetic'],
    targetAudience: ['Learners new to algebra'],
  ),
};

// This accepts deliberately malformed test inputs without defining API keys.
CourseDetailsMetadata syntheticCourseMetadata({
  Object? duration,
  Object? level,
  Object? benefits,
  Object? requirements,
  Object? targetAudience,
}) => CourseDetailsMetadata(
  duration: duration is String ? duration : null,
  level: level is String ? level : null,
  benefits: _strings(benefits),
  requirements: _strings(requirements),
  targetAudience: _strings(targetAudience),
);

Iterable<String> _strings(Object? value) =>
    value is Iterable<Object?> ? value.whereType<String>() : const [];

// An explicit offline entrypoint for physical-device preview.
void main() => runApp(
  JmcApp(
    repository: const FixtureCourseRepository(),
    source: CatalogueSource.fixture,
    syntheticDetailsByCourseId: syntheticDetailsByCourseId,
    syntheticCurriculum: syntheticCurriculumByCourseId,
    curriculumViewer: CurriculumViewer.values.byName(
      const String.fromEnvironment('CURRICULUM_VIEWER', defaultValue: 'guest'),
    ),
  ),
);
