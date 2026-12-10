import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/auth_presentation.dart';
import '../courses_access/fixture_course_access_controller.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_responses.dart';
import '../courses_repository/fixture_courses_repository.dart';
import '../learner/enrolled_curriculum_page.dart';
import '../learner/reading_lesson_preview.dart';
import 'consumption_only.dart';

/// Course Details owns the selection. The shell shares the fixture repository
/// and Accounts session so both entry routes see the same authoritative data.
class CourseDetailsAccess extends StatefulWidget {
  const CourseDetailsAccess({
    super.key,
    required this.courseId,
    required this.courseTitle,
    required this.auth,
    required this.repository,
    this.paid = false,
  });

  final int courseId;
  final String courseTitle;
  final FixtureAuthFlow auth;
  final CoursesRepository repository;
  final bool paid;

  @override
  State<CourseDetailsAccess> createState() => _CourseDetailsAccessState();
}

class _CourseDetailsAccessState extends State<CourseDetailsAccess>
    with AutomaticKeepAliveClientMixin<CourseDetailsAccess> {
  late FixtureCourseAccessController _controller;
  int? _scope;
  bool _expired = false;
  bool _loginOpen = false;
  bool _previewOpen = false;
  bool _enrolling = false;
  bool _acknowledged = false;
  int _revision = 0;
  String? _notice;
  String? _lastAccessCode;

  bool get _signedIn =>
      widget.auth.session.accountScope != null &&
      !widget.auth.session.accessTokenExpired;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(CourseDetailsAccess oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.courseId != widget.courseId ||
        oldWidget.auth != widget.auth ||
        oldWidget.repository != widget.repository) {
      oldWidget.auth.session.removeListener(_sessionChanged);
      _controller.dispose();
      _reset();
      _loginOpen = false;
      _attach();
    }
  }

  void _attach() {
    _controller = FixtureCourseAccessController(
      repository: widget.repository,
      accounts: widget.auth.session,
    )..selectCourse(widget.courseId);
    _scope = widget.auth.session.accountScope;
    _expired = widget.auth.session.accessTokenExpired;
    widget.auth.session.addListener(_sessionChanged);
    if (_signedIn) unawaited(_checkAccess());
  }

  void _reset() {
    _revision++;
    _enrolling = false;
    _acknowledged = false;
    _notice = null;
    _lastAccessCode = null;
  }

  void _sessionChanged() {
    final session = widget.auth.session;
    final scope = session.accountScope;
    final expired = session.accessTokenExpired;
    if (_scope == scope && _expired == expired) return;
    setState(() {
      _scope = scope;
      _expired = expired;
      _reset();
    });
    if (_signedIn && !_loginOpen) unawaited(_checkAccess());
  }

  Future<void> _checkAccess() async {
    if (!_signedIn || _enrolling) return;
    final revision = ++_revision;
    final request = _controller.checkEntitlement();
    setState(() => _lastAccessCode = null);
    final result = await request;
    if (mounted && revision == _revision) {
      setState(() {
        _lastAccessCode = result is CoursesFailure<EntitlementResponse>
            ? result.code
            : null;
        if (_acknowledged) _notice = _acknowledgementMessage();
      });
    }
  }

  Future<void> _openLogin() async {
    if (_loginOpen) return;
    _loginOpen = true;
    final auth = widget.auth;
    final id = widget.courseId;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => LoginPage(
          fixture: auth,
          onContinue: () => Navigator.of(context).pop(),
        ),
      ),
    );
    if (!mounted || widget.auth != auth || widget.courseId != id) return;
    _loginOpen = false;
    if (_signedIn) await _checkAccess();
  }

  bool get _canEnrol {
    final result = _controller.entitlement;
    return _signedIn &&
        !_enrolling &&
        !_acknowledged &&
        !widget.paid &&
        _controller.coursePresentation?.paid != true &&
        _controller.coursePresentation?.offerFreeEnrollment == true &&
        result is CoursesSuccess<EntitlementResponse> &&
        !result.data.entitled &&
        result.data.reason == 'ENROLLMENT_REQUIRED';
  }

  Future<void> _enrol() async {
    if (!_canEnrol) return;
    final revision = ++_revision;
    setState(() {
      _enrolling = true;
      _notice = null;
      _lastAccessCode = null;
    });
    final result = await _controller.enroll();
    if (!mounted || revision != _revision) return;
    setState(() {
      _enrolling = false;
      _acknowledged = result is CoursesSuccess<EnrollmentResponse>;
      if (result is CoursesFailure<EnrollmentResponse> &&
          _signInErrors.contains(result.code)) {
        _lastAccessCode = result.code;
      }
      _notice = switch (result) {
        CoursesSuccess<EnrollmentResponse>() => _acknowledgementMessage(),
        CoursesFailure<EnrollmentResponse>(:final code) => _enrolmentFailure(
          code,
        ),
        null => 'The simulated enrolment response could not be verified.',
      };
    });
  }

  String _acknowledgementMessage() =>
      _controller.access == FixtureCourseAccess.entitled
      ? 'Simulated enrolment acknowledged.'
      : 'Simulated enrolment acknowledged. Course entitlement is still unconfirmed.';

  Future<void> _openCurriculum() async {
    if (!_signedIn || _controller.access != FixtureCourseAccess.entitled)
      return;
    final revision = _revision;
    await openFixtureCurriculum(
      context,
      courseId: widget.courseId,
      courseTitle: widget.courseTitle,
      session: widget.auth.session,
      repository: widget.repository,
    );
    if (mounted && revision == _revision) await _checkAccess();
  }

  Future<void> _openReadingPreview() async {
    final controller = _controller;
    final lessonId = controller.coursePresentation?.readingPreviewLessonId;
    if (_previewOpen || lessonId == null) return;
    _previewOpen = true;
    final session = widget.auth.session;
    final scope = session.accountScope;
    final selection = controller.selection.value;
    final courseId = widget.courseId;
    final changes = Listenable.merge([session, controller.selection]);
    var invalidated = false;
    final request = controller.preview(lessonId);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ListenableBuilder(
          listenable: changes,
          builder: (_, _) {
            invalidated =
                invalidated ||
                session.accountScope != scope ||
                controller.selection.value != selection ||
                session.accessTokenExpired ||
                controller.actorRevoked;
            return FutureBuilder<CoursesResult<ReadingPreviewResponse>?>(
              future: request,
              builder: (_, snapshot) {
                final result = snapshot.data;
                if (!invalidated &&
                    result is CoursesSuccess<ReadingPreviewResponse> &&
                    result.data.courseId == courseId &&
                    result.data.id == lessonId &&
                    result.data.accessMode == PreviewAccessMode.preview &&
                    !result.data.canComplete) {
                  return ReadingLessonPreview.publicPreview(
                    lesson: result.data,
                  );
                }
                final loading =
                    !invalidated &&
                    snapshot.connectionState != ConnectionState.done;
                return Scaffold(
                  appBar: AppBar(title: const Text('Reading preview')),
                  body: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: loading
                          ? const LinearProgressIndicator(
                              semanticsLabel: 'Loading fixture reading preview',
                            )
                          : const Text(
                              'The fixture reading preview is unavailable.',
                            ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
    _previewOpen = false;
  }

  @override
  void dispose() {
    widget.auth.session.removeListener(_sessionChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final access = _controller.access;
    final result = _controller.entitlement;
    final code = switch (result) {
      CoursesSuccess<EntitlementResponse>(:final data) => data.reason,
      CoursesFailure<EntitlementResponse>(:final code) => code,
      null => _lastAccessCode,
    };
    final needsLogin = !_signedIn || _signInErrors.contains(code);
    final paid = widget.paid || _controller.coursePresentation?.paid == true;
    final showWebsiteInformation =
        paid &&
        (!_signedIn ||
            (access == FixtureCourseAccess.denied &&
                result is CoursesSuccess<EntitlementResponse> &&
                !result.data.entitled &&
                code != 'CONTENT_LOCKED'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Course access simulation',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (showWebsiteInformation) const Text(websitePurchaseInformation),
        if (_controller.coursePresentation?.readingPreviewLessonId != null)
          OutlinedButton(
            onPressed: _enrolling ? null : _openReadingPreview,
            child: const Text('Open fixture reading preview'),
          ),
        if (_enrolling) ...[
          const Text('Simulated enrolment in progress.'),
          const LinearProgressIndicator(
            semanticsLabel: 'Simulated enrolment in progress',
          ),
          const FilledButton(
            onPressed: null,
            child: Text('Simulate free enrolment'),
          ),
        ] else ...[
          Semantics(
            liveRegion: true,
            child: Text(
              needsLogin
                  ? 'Sign in with the sample account to check course access.'
                  : _accessMessage(access, code),
            ),
          ),
          if (access == FixtureCourseAccess.checking && !needsLogin)
            const LinearProgressIndicator(
              semanticsLabel: 'Checking fixture entitlement',
            ),
          if (needsLogin)
            OutlinedButton(
              onPressed: _openLogin,
              child: const Text('Sign in for fixture access'),
            )
          else if (_canEnrol)
            FilledButton(
              onPressed: _enrol,
              child: const Text('Simulate free enrolment'),
            )
          else if (access == FixtureCourseAccess.entitled)
            OutlinedButton(
              onPressed: _openCurriculum,
              child: const Text('Start Learning'),
            )
          else if (access == FixtureCourseAccess.offline ||
              access == FixtureCourseAccess.unavailable ||
              access == FixtureCourseAccess.unchecked ||
              _acknowledged)
            OutlinedButton(
              onPressed: _checkAccess,
              child: const Text('Check fixture access'),
            ),
        ],
        if (_notice case final notice?)
          Semantics(liveRegion: true, child: Text(notice)),
      ],
    );
  }
}

const _signInErrors = {'AUTH_REQUIRED', 'SESSION_REVOKED', 'TOKEN_EXPIRED'};

String _accessMessage(
  FixtureCourseAccess access,
  String? code,
) => switch (access) {
  FixtureCourseAccess.unchecked => 'Course entitlement has not been confirmed.',
  FixtureCourseAccess.checking => 'Checking course entitlement.',
  FixtureCourseAccess.entitled =>
    'Fixture enrolment confirmed for this course.',
  FixtureCourseAccess.denied => switch (code) {
    'ENROLLMENT_REQUIRED' =>
      'This sample account is not enrolled in the course.',
    'CONTENT_LOCKED' => 'This course is locked or coming soon in the fixture.',
    'ENTITLEMENT_UNCONFIRMED' => 'Course entitlement could not be confirmed.',
    _ => 'This sample account was denied course access.',
  },
  FixtureCourseAccess.offline => 'The course access fixture is offline.',
  FixtureCourseAccess.unavailable => switch (code) {
    'DEPENDENCY_UNAVAILABLE' => 'A course access dependency is unavailable.',
    'RESOURCE_NOT_FOUND' => 'The course is unavailable in the fixture.',
    null => 'The fixture entitlement response could not be verified.',
    _ => 'Fixture entitlement is unavailable.',
  },
};

String _enrolmentFailure(String code) => switch (code) {
  'ENROLLMENT_PENDING' => 'Simulated enrolment is pending.',
  'ENROLLMENT_NOT_CONFIRMED' => 'Simulated enrolment was not confirmed.',
  'ACCESS_DENIED' => 'Simulated enrolment was denied.',
  'OPERATION_IN_PROGRESS' =>
    'A simulated enrolment operation is already in progress.',
  'DEPENDENCY_UNAVAILABLE' =>
    'A simulated enrolment dependency is unavailable.',
  _ => 'The simulated enrolment request is unavailable.',
};
