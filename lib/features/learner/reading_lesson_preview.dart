// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/plain_fixture_text.dart';
import '../courses_contract/course_fixture_adapter.dart';

enum ReadingLessonScenario { preview, enrolled }

/// Standalone SCR-15 fixture. This widget is not registered in app navigation.
class ReadingLessonPreview extends StatelessWidget {
  const ReadingLessonPreview({
    super.key,
    required this.scenario,
    required this.courseId,
    required this.lessonId,
    this.fixture,
  });

  final ReadingLessonScenario scenario;
  final int courseId;
  final int lessonId;
  final CoursesFixtureResponse? fixture;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Reading lesson')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Synthetic reading lesson · Development fixture'),
          const SizedBox(height: 12),
          ..._lessonContent(context),
        ],
      ),
    ),
  );

  List<Widget> _lessonContent(BuildContext context) {
    final response = fixture;
    if (response == null)
      return const [Text('Reading lesson fixture is missing.')];
    final adapter = CoursesFixtureAdapter(response);
    try {
      return switch (scenario) {
        ReadingLessonScenario.preview => _present(
          context,
          adapter.preview(courseId: courseId, lessonId: lessonId),
          (data) =>
              (title: data.title, html: data.contentHtml, completed: null),
        ),
        ReadingLessonScenario.enrolled => _present(
          context,
          adapter.protectedLesson(courseId: courseId, lessonId: lessonId),
          (data) => (
            title: data.title,
            html: data.contentHtml,
            completed: data.completed,
          ),
        ),
      };
    } on FormatException {
      return const [Text('Reading lesson fixture could not be verified.')];
    }
  }

  List<Widget> _present<T>(
    BuildContext context,
    CoursesResult<T> result,
    ({String title, String html, bool? completed}) Function(T) project,
  ) {
    if (result case CoursesFailure<T>(:final status, :final code)) {
      return [
        Text(switch ((status, code)) {
          (401, 'AUTH_REQUIRED') => 'Authentication required.',
          (403, 'ENROLLMENT_REQUIRED') => 'Enrollment required.',
          (403, 'CONTENT_LOCKED') => 'Content locked.',
          (503, 'DEPENDENCY_UNAVAILABLE') =>
            'Reading lesson dependency unavailable.',
          _ => 'Reading lesson unavailable.',
        }),
      ];
    }
    final lesson = project((result as CoursesSuccess<T>).data);
    final body = plainFixtureText(lesson.html);
    return [
      Text(lesson.title, style: Theme.of(context).textTheme.titleLarge),
      if (lesson.completed case final completed?) ...[
        const Text('Enrolled reading fixture'),
        Text(
          completed
              ? 'Sample completion: complete'
              : 'Sample completion: incomplete',
        ),
        const OutlinedButton(onPressed: null, child: Text('Mark complete')),
      ] else ...[
        const Text('Reading preview fixture'),
        const Text('Completion is unavailable in this preview.'),
      ],
      const SizedBox(height: 16),
      Text(body ?? 'Reading text is unavailable in this fixture.'),
    ];
  }
}
