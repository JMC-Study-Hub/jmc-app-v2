import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_session/fixture_session_controller.dart';
import '../courses_access/fixture_course_access_controller.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_responses.dart';
import 'reading_lesson_preview.dart';
import 'video_lesson_preview.dart';

enum FixtureLessonKind { reading, unavailableVideo }

FixtureLessonKind? fixtureLessonKind(
  CurriculumItem item, {
  required bool videoAnnotated,
}) {
  if (item.type != CourseItemType.lesson ||
      !item.accessible ||
      item.reason != null) {
    return null;
  }
  if (item.mobileAvailable) return FixtureLessonKind.reading;
  return videoAnnotated ? FixtureLessonKind.unavailableVideo : null;
}

/// This route checks the current authority before instantiating either lesson
/// component. Reading data is discarded when the route loses its scope.
class GuardedFixtureLesson extends StatefulWidget {
  const GuardedFixtureLesson({
    super.key,
    required this.courseId,
    required this.lessonId,
    required this.kind,
    required this.session,
    required this.controller,
    this.resume = false,
  });

  final int courseId;
  final int lessonId;
  final FixtureLessonKind kind;
  final FixtureSessionController session;
  final FixtureCourseAccessController controller;
  final bool resume;

  @override
  State<GuardedFixtureLesson> createState() => _GuardedFixtureLessonState();
}

typedef _VerifiedLesson = ({String title, ProtectedLessonResponse? reading});

class _GuardedFixtureLessonState extends State<GuardedFixtureLesson> {
  static const _signIn =
      'Sign in again and reopen the lesson from the curriculum.';
  static const _selectionChanged =
      'Course selection changed. Reopen the lesson from the curriculum.';

  late final int? _accountScope;
  late final int _selection;
  bool _checking = false;
  String? _invalidated;
  String? _failure;
  _VerifiedLesson? _lesson;
  bool _completing = false;
  bool _completionAttempted = false;
  String? _completionNotice;

  String? get _scopeFailure {
    if (widget.controller.courseId != widget.courseId ||
        widget.controller.selection.value != _selection) {
      return _selectionChanged;
    }
    if (_accountScope == null ||
        widget.session.accountScope != _accountScope ||
        widget.session.accessTokenExpired ||
        widget.session.presentation.status == FixtureSessionStatus.refreshing ||
        widget.controller.actorRevoked) {
      return _signIn;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _accountScope = widget.session.accountScope;
    _selection = widget.controller.selection.value;
    widget.session.addListener(_scopeChanged);
    widget.controller.selection.addListener(_scopeChanged);
    if (_scopeFailure == null) unawaited(_verify());
  }

  void _scopeChanged() {
    final failure = _scopeFailure;
    if (failure == null || _invalidated != null) return;
    setState(() {
      _invalidated = failure;
      _lesson = null;
      _checking = false;
    });
  }

  Future<void> _verify() async {
    setState(() => _checking = true);
    final curriculum = await widget.controller.loadCurriculum();
    if (!_canApply()) return;
    if (curriculum is! CoursesSuccess<CurriculumResponse>) {
      _reject(_messageFor(curriculum));
      return;
    }
    if (curriculum.data.courseId != widget.courseId) {
      _reject('The fixture response was for a different course.');
      return;
    }
    final item = curriculum.data.items
        .where((item) => item.id == widget.lessonId)
        .firstOrNull;
    if (item == null ||
        item.type != CourseItemType.lesson ||
        (widget.resume &&
            (curriculum.data.nextLessonId != item.id ||
                item.completed != false))) {
      _reject('The selected lesson is unavailable in this curriculum.');
      return;
    }
    final kind = fixtureLessonKind(
      item,
      videoAnnotated: widget.controller.isVideoPresentation(item.id),
    );
    if (kind != widget.kind) {
      _reject(switch (item.reason) {
        'CONTENT_LOCKED' => 'Content locked.',
        'DEPENDENCY_UNAVAILABLE' => 'Lesson access evaluation is unavailable.',
        _ => 'The selected lesson is unavailable for this presentation.',
      });
      return;
    }

    if (kind == FixtureLessonKind.unavailableVideo) {
      _accept(title: item.title);
      return;
    }

    final result = await widget.controller.readLesson(item.id);
    if (!_canApply()) return;
    if (result is! CoursesSuccess<ProtectedLessonResponse>) {
      _reject(_messageFor(result));
      return;
    }
    final lesson = result.data;
    if (lesson.courseId != widget.courseId || lesson.id != widget.lessonId) {
      _reject('The fixture response was for a different course or lesson.');
      return;
    }
    _accept(title: lesson.title, reading: lesson);
  }

  bool _canApply() {
    if (!mounted || _invalidated != null) return false;
    final failure = _scopeFailure;
    if (failure == null) return true;
    _scopeChanged();
    return false;
  }

  void _accept({required String title, ProtectedLessonResponse? reading}) {
    if (widget.controller.access != FixtureCourseAccess.entitled) {
      _reject('Course entitlement could not be confirmed.');
      return;
    }
    setState(() {
      _lesson = (title: title, reading: reading);
      _checking = false;
    });
  }

  void _reject(String message) {
    setState(() {
      _failure = message;
      _checking = false;
    });
  }

  bool get _canComplete =>
      !_completionAttempted &&
      _lesson?.reading?.completed == false &&
      widget.controller.coursePresentation?.simulateLessonCompletionId ==
          widget.lessonId &&
      widget.controller.access == FixtureCourseAccess.entitled;

  Future<void> _completeLesson() async {
    if (!_canComplete || !_canApply()) return;
    setState(() {
      _completionAttempted = true;
      _completing = true;
    });
    final controller = widget.controller;
    final current = await controller.loadCurriculum();
    if (!_canApply()) return;
    final item = current is CoursesSuccess<CurriculumResponse>
        ? current.data.items
              .where((item) => item.id == widget.lessonId)
              .firstOrNull
        : null;
    if (item == null ||
        fixtureLessonKind(item, videoAnnotated: false) !=
            FixtureLessonKind.reading) {
      setState(() {
        _lesson = null;
        _completing = false;
        _failure = item?.reason == 'CONTENT_LOCKED'
            ? 'Content locked.'
            : item?.reason == 'DEPENDENCY_UNAVAILABLE'
            ? 'A lesson fixture dependency is unavailable.'
            : _messageFor(current);
      });
      return;
    }
    if (item.completed == true) {
      _finishCompletion('Lesson already completed.', completed: true);
      return;
    }
    final result = await controller.completeLesson(widget.lessonId);
    if (!_canApply()) return;
    if (result is CoursesSuccess<LessonCompletionResponse>) {
      final verified = controller.curriculum?.items
          .where((item) => item.id == widget.lessonId)
          .firstOrNull;
      if (verified == null ||
          fixtureLessonKind(verified, videoAnnotated: false) !=
              FixtureLessonKind.reading) {
        setState(() {
          _lesson = null;
          _completing = false;
          _failure =
              'Completion acknowledged. Current lesson access or progress could not be verified.';
        });
        return;
      }
      _finishCompletion(
        'Simulated lesson completion acknowledged.',
        completed: verified.completed,
      );
    } else {
      _finishCompletion(
        fixtureCompletionNotice(result, controller.readIssue) ??
            _messageFor(result),
      );
    }
  }

  void _finishCompletion(String notice, {bool? completed}) {
    setState(() {
      final reading = _lesson?.reading;
      if (reading != null && completed != null) {
        _lesson = (
          title: reading.title,
          reading: (
            id: reading.id,
            courseId: reading.courseId,
            title: reading.title,
            contentHtml: reading.contentHtml,
            completed: completed,
            richContent: reading.richContent,
            videoPlayback: reading.videoPlayback,
          ),
        );
      }
      _completing = false;
      _completionNotice = notice;
    });
  }

  String _messageFor(CoursesResult<Object?>? result) {
    final code = result is CoursesFailure<Object?>
        ? result.code
        : switch (widget.controller.entitlement) {
            CoursesFailure<EntitlementResponse>(:final code) => code,
            CoursesSuccess<EntitlementResponse>(:final data) => data.reason,
            null => null,
          };
    return switch (code) {
      'AUTH_REQUIRED' || 'TOKEN_EXPIRED' || 'SESSION_REVOKED' => _signIn,
      'ENROLLMENT_REQUIRED' ||
      'ACCESS_DENIED' => 'This sample account does not have lesson access.',
      'ENTITLEMENT_UNCONFIRMED' => 'Course entitlement could not be confirmed.',
      'CONTENT_LOCKED' => 'Content locked.',
      'DEPENDENCY_UNAVAILABLE' => 'A lesson fixture dependency is unavailable.',
      'RESOURCE_NOT_FOUND' =>
        'The selected lesson is unavailable in this curriculum.',
      _ => switch (widget.controller.readIssue) {
        FixtureCoursesReadIssue.offline => 'The lesson fixture is offline.',
        FixtureCoursesReadIssue.wrongCourse =>
          'The fixture response was for a different course.',
        FixtureCoursesReadIssue.wrongLesson =>
          'The fixture response was for a different lesson.',
        FixtureCoursesReadIssue.malformed =>
          'The lesson fixture response could not be verified.',
        null => 'Lesson access could not be verified.',
      },
    };
  }

  @override
  void dispose() {
    widget.session.removeListener(_scopeChanged);
    widget.controller.selection.removeListener(_scopeChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final invalidated = _invalidated ??= _scopeFailure;
    if (invalidated != null ||
        (!_completing &&
            widget.controller.access != FixtureCourseAccess.entitled)) {
      _lesson = null;
    }
    final lesson = _lesson;
    if (invalidated == null &&
        !_completing &&
        widget.controller.access == FixtureCourseAccess.entitled &&
        lesson != null) {
      return switch (widget.kind) {
        FixtureLessonKind.reading => ReadingLessonPreview.guarded(
          lesson: lesson.reading!,
          completionAction: _canComplete ? _completeLesson : null,
          completionNotice: _completionNotice,
        ),
        FixtureLessonKind.unavailableVideo => VideoLessonPreview(
          scenario: VideoLessonScenario.unavailable,
          title: lesson.title,
        ),
      };
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Lesson access')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Lesson access simulation'),
              if ((_checking || _completing) && invalidated == null) ...[
                Text(
                  _completing
                      ? 'Submitting simulated completion.'
                      : 'Checking lesson access.',
                ),
                const LinearProgressIndicator(
                  semanticsLabel: 'Checking lesson access',
                ),
              ] else
                Semantics(
                  liveRegion: true,
                  child: Text(
                    invalidated ??
                        _failure ??
                        _completionNotice ??
                        'Lesson access could not be verified.',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String? fixtureCompletionNotice(
  CoursesResult<Object?>? result,
  FixtureCoursesReadIssue? issue,
) {
  final code = result is CoursesFailure<Object?> ? result.code : null;
  return switch (code) {
    'ACCESS_DENIED' => 'Simulated completion was denied.',
    'CONTENT_LOCKED' => 'Content locked.',
    'DEPENDENCY_UNAVAILABLE' =>
      'A completion fixture dependency is unavailable.',
    'COMPLETION_REQUIREMENTS_UNMET' =>
      'Course completion requirements are unmet.',
    'COMPLETION_NOT_CONFIRMED' => 'Simulated completion was not confirmed.',
    'OPERATION_IN_PROGRESS' => 'A completion operation is already in progress.',
    _ when issue == FixtureCoursesReadIssue.offline =>
      'The completion fixture is offline.',
    _ when issue != null => 'The completion response could not be verified.',
    _ => null,
  };
}
