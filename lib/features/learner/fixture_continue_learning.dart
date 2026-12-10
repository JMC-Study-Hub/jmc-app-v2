// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_session/fixture_session_controller.dart';
import '../courses_access/fixture_course_access_controller.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_responses.dart';
import '../courses_repository/fixture_courses_repository.dart';
import 'guarded_fixture_lesson.dart';

class FixtureContinueLearning extends StatefulWidget {
  const FixtureContinueLearning({
    super.key,
    required this.courseId,
    required this.session,
    required this.repository,
    this.onStart,
  });

  final int courseId;
  final FixtureSessionController session;
  final CoursesRepository repository;
  final VoidCallback? onStart;

  @override
  State<FixtureContinueLearning> createState() =>
      _FixtureContinueLearningState();
}

class _FixtureContinueLearningState extends State<FixtureContinueLearning> {
  late final FixtureCourseAccessController _controller =
      FixtureCourseAccessController(
        repository: widget.repository,
        accounts: widget.session,
      )..selectCourse(widget.courseId);
  Future<CoursesResult<CurriculumResponse>?>? _request;
  bool _current = false;
  bool _opening = false;

  bool get _sessionValid =>
      widget.session.accountScope != null &&
      !widget.session.accessTokenExpired &&
      !_controller.actorRevoked;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (current && !_current && _sessionValid) {
      _request = _controller.loadCurriculum();
    }
    _current = current;
  }

  Future<void> _open(int lessonId) async {
    if (_opening ||
        !_sessionValid ||
        _controller.access != FixtureCourseAccess.entitled)
      return;
    _opening = true;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GuardedFixtureLesson(
          courseId: widget.courseId,
          lessonId: lessonId,
          kind: FixtureLessonKind.reading,
          resume: true,
          session: widget.session,
          controller: _controller,
        ),
      ),
    );
    _opening = false;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<CoursesResult<CurriculumResponse>?>(
        future: _request,
        builder: (_, snapshot) {
          final response = snapshot.data;
          final confirmed =
              _sessionValid &&
              snapshot.connectionState == ConnectionState.done &&
              _controller.access == FixtureCourseAccess.entitled;
          final curriculum =
              confirmed &&
                  response is CoursesSuccess<CurriculumResponse> &&
                  response.data.courseId == widget.courseId
              ? response.data
              : null;
          final lessonId = curriculum?.nextLessonId;
          final start =
              lessonId == null &&
                  curriculum != null &&
                  curriculum.progressPercent == 0 &&
                  curriculum.items.isNotEmpty
              ? widget.onStart
              : null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (start != null)
                FilledButton(
                  onPressed: start,
                  child: const Text('Start Learning'),
                )
              else
                FilledButton(
                  onPressed: lessonId == null ? null : () => _open(lessonId),
                  child: const Text('Continue Learning'),
                ),
              if (lessonId == null && start == null)
                Text(
                  snapshot.connectionState == ConnectionState.waiting
                      ? 'Checking the next fixture lesson.'
                      : 'No verified next reading lesson.',
                ),
            ],
          );
        },
      );
}
