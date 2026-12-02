// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_responses.dart';

const enrolledCurriculumFixtures = <int, CoursesFixtureResponse>{
  901: CoursesFixtureResponse(200, '''
{
  "success": true,
  "meta": {"request_id": "enrolled-fixture-901"},
  "data": {
    "course_id": 901,
    "items": [
      {"id": 911, "topic_id": 910, "title": "Sample introduction", "type": "lesson",
       "accessible": true, "reason": null, "mobile_available": true, "completed": true},
      {"id": 912, "topic_id": 910, "title": "Sample core lesson", "type": "lesson",
       "accessible": false, "reason": "CONTENT_LOCKED", "mobile_available": true, "completed": false},
      {"id": 913, "topic_id": 910, "title": "Sample practice quiz", "type": "quiz",
       "accessible": false, "reason": "DEPENDENCY_UNAVAILABLE", "mobile_available": false, "completed": null}
    ],
    "next_lesson_id": null,
    "resume_strategy": "first_incomplete_accessible",
    "progress_percent": 25
  }
}
'''),
};

class EnrolledCurriculumPage extends StatelessWidget {
  EnrolledCurriculumPage({
    super.key,
    required this.courseTitle,
    required int courseId,
    required CoursesFixtureResponse? fixture,
  }) : _presentation = _readCurriculum(courseId, fixture);

  final String courseTitle;
  final ({CurriculumResponse? data, String? message}) _presentation;

  @override
  Widget build(BuildContext context) {
    final data = _presentation.data;
    return Scaffold(
      appBar: AppBar(title: const Text('Enrolled curriculum')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(courseTitle, style: Theme.of(context).textTheme.titleLarge),
            const Text('Synthetic curriculum · Development fixture'),
            const Text(
              'Lesson and quiz actions are unavailable in this preview.',
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => _LearningProgressPage(
                    courseTitle: courseTitle,
                    curriculum: data,
                    fixtureMessage: _presentation.message,
                  ),
                ),
              ),
              child: const Text(
                'Learning progress preview (development fixture)',
              ),
            ),
            if (data == null)
              Text(_presentation.message!)
            else ...[
              Text('Sample progress ${data.progressPercent}%'),
              if (data.items.isEmpty)
                const Text('No curriculum items in this fixture.'),
              for (final item in data.items) _CurriculumRow(item: item),
            ],
          ],
        ),
      ),
    );
  }
}

class _LearningProgressPage extends StatelessWidget {
  const _LearningProgressPage({
    required this.courseTitle,
    required this.curriculum,
    required this.fixtureMessage,
  });

  final String courseTitle;
  final CurriculumResponse? curriculum;
  final String? fixtureMessage;

  @override
  Widget build(BuildContext context) {
    final data = curriculum;
    return Scaffold(
      appBar: AppBar(title: const Text('Learning progress')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(courseTitle, style: Theme.of(context).textTheme.titleLarge),
            const Text('Synthetic learning progress · Development fixture'),
            const Text(
              'Learning progress synchronization is unavailable in this fixture.',
            ),
            const SizedBox(height: 12),
            if (data == null) ...[
              const Text('Sample progress unavailable.'),
              if (fixtureMessage case final message?) Text(message),
            ] else ...[
              Text('Sample progress ${data.progressPercent}%'),
              if (data.progressPercent == 100)
                const Text(
                  'Course completion and certificate eligibility are unverified.',
                ),
              if (data.items.isEmpty)
                const Text('No curriculum items in this fixture.'),
              for (final item in data.items) _CurriculumRow(item: item),
            ],
          ],
        ),
      ),
    );
  }
}

({CurriculumResponse? data, String? message}) _readCurriculum(
  int courseId,
  CoursesFixtureResponse? fixture,
) {
  if (fixture == null) {
    return (data: null, message: 'Curriculum fixture is missing.');
  }
  try {
    return switch (CoursesFixtureAdapter(
      fixture,
    ).curriculum(courseId: courseId)) {
      CoursesSuccess<CurriculumResponse>(:final data) => (
        data: data,
        message: null,
      ),
      CoursesFailure<CurriculumResponse>() => (
        data: null,
        message: 'Curriculum is unavailable in this fixture.',
      ),
    };
  } on FormatException {
    return (data: null, message: 'Curriculum fixture could not be verified.');
  }
}

class _CurriculumRow extends StatelessWidget {
  const _CurriculumRow({required this.item});

  final CurriculumItem item;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(item.title),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(item.type == CourseItemType.lesson ? 'Lesson' : 'Quiz'),
        Text(
          item.accessible
              ? 'Sample access: accessible'
              : 'Sample access: restricted',
        ),
        Text(item.mobileAvailable ? 'Mobile available' : 'Mobile unavailable'),
        Text(switch (item.completed) {
          true => 'Completed',
          false => 'Incomplete',
          null => 'Completion unavailable',
        }),
        if (item.reason case final reason?)
          Text(switch (reason) {
            'CONTENT_LOCKED' => 'Content locked',
            'DEPENDENCY_UNAVAILABLE' => 'Dependency unavailable',
            _ => 'Reason unavailable',
          }),
      ],
    ),
  );
}
