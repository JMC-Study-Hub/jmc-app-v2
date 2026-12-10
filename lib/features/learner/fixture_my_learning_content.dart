import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_session/fixture_session_controller.dart';
import '../courses_access/fixture_course_access_controller.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_responses.dart';
import '../courses_repository/fixture_courses_repository.dart';
import 'enrolled_curriculum_page.dart';
import 'fixture_continue_learning.dart';

class FixtureMyLearningContent extends StatefulWidget {
  const FixtureMyLearningContent({
    super.key,
    required this.active,
    required this.session,
    required this.repository,
    required this.onSignIn,
    required this.onBrowseCourses,
  });

  final bool active;
  final FixtureSessionController session;
  final CoursesRepository repository;
  final VoidCallback onSignIn;
  final VoidCallback onBrowseCourses;

  @override
  State<FixtureMyLearningContent> createState() =>
      _FixtureMyLearningContentState();
}

class _FixtureMyLearningContentState extends State<FixtureMyLearningContent> {
  late FixtureCourseAccessController _controller;
  int? _scope;
  int _request = 0;
  int _page = 1;
  bool _loading = false;
  LearningResponse? _listing;
  String? _failure;
  bool _needsSignIn = false;

  bool get _signedIn =>
      widget.session.accountScope != null && !widget.session.accessTokenExpired;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    _controller = FixtureCourseAccessController(
      repository: widget.repository,
      accounts: widget.session,
    );
    _scope = widget.session.accountScope;
    widget.session.addListener(_sessionChanged);
    if (widget.active && _signedIn) unawaited(_load());
  }

  @override
  void didUpdateWidget(FixtureMyLearningContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session ||
        oldWidget.repository != widget.repository) {
      oldWidget.session.removeListener(_sessionChanged);
      _controller.dispose();
      _clear();
      _attach();
    } else if (oldWidget.active != widget.active) {
      _clear();
      if (widget.active && _signedIn) unawaited(_load());
    }
  }

  void _sessionChanged() {
    final scope = widget.session.accountScope;
    if (_scope == scope && _signedIn) return;
    setState(() {
      _scope = scope;
      _clear();
    });
    if (widget.active && _signedIn) unawaited(_load());
  }

  void _clear() {
    _request++;
    _page = 1;
    _listing = null;
    _loading = false;
    _failure = null;
    _needsSignIn = false;
  }

  Future<void> _load([int page = 1]) async {
    if (!widget.active || !_signedIn || _loading) return;
    final scope = widget.session.accountScope;
    final request = ++_request;
    setState(() {
      _page = page;
      _listing = null;
      _loading = true;
      _failure = null;
      _needsSignIn = false;
    });
    final result = await _controller.loadLearning(page: page);
    if (!mounted || request != _request || scope != widget.session.accountScope)
      return;
    setState(() {
      _loading = false;
      if (result is CoursesSuccess<LearningResponse>) {
        _listing = result.data;
      } else {
        final code = result is CoursesFailure<LearningResponse>
            ? result.code
            : null;
        _needsSignIn =
            _controller.actorRevoked ||
            const {
              'AUTH_REQUIRED',
              'SESSION_REVOKED',
              'TOKEN_EXPIRED',
            }.contains(code);
        _failure = switch (code) {
          'DEPENDENCY_UNAVAILABLE' =>
            'A My Learning fixture dependency is unavailable.',
          null when _controller.readIssue == FixtureCoursesReadIssue.offline =>
            'The My Learning fixture is offline.',
          null => 'The My Learning fixture response could not be verified.',
          _ => 'The My Learning fixture is unavailable.',
        };
      }
    });
  }

  Future<void> _openCourse(LearningCourseCard card) async {
    if (!_signedIn ||
        _needsSignIn ||
        _scope != widget.session.accountScope ||
        !(_listing?.items.contains(card) ?? false))
      return;
    await openFixtureCurriculum(
      context,
      courseId: card.id,
      courseTitle: card.title,
      session: widget.session,
      repository: widget.repository,
    );
  }

  @override
  void dispose() {
    widget.session.removeListener(_sessionChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final listing = _signedIn && widget.session.accountScope == _scope
        ? _listing
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('My Learning simulation'),
        if (!_signedIn || _needsSignIn) ...[
          const Text('Sign in with a sample account to try My Learning.'),
          FilledButton(
            onPressed: widget.onSignIn,
            child: const Text('Sign in'),
          ),
        ] else if (_loading) ...[
          const Text('Loading sample courses.'),
          const LinearProgressIndicator(
            semanticsLabel: 'Loading sample courses',
          ),
        ] else if (_failure case final failure?) ...[
          Semantics(liveRegion: true, child: Text(failure)),
          OutlinedButton(
            onPressed: () => _load(_page),
            child: const Text('Retry My Learning'),
          ),
        ] else if (listing != null) ...[
          Text(_summary(listing)),
          for (final course in listing.items)
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: Text(course.title),
                    subtitle: course.categories.isEmpty
                        ? null
                        : Text(
                            course.categories
                                .map((term) => term.name)
                                .join(', '),
                          ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openCourse(course),
                  ),
                  FixtureContinueLearning(
                    key: ValueKey((widget.session.accountScope, course.id)),
                    courseId: course.id,
                    session: widget.session,
                    repository: widget.repository,
                    onStart: () => _openCourse(course),
                  ),
                ],
              ),
            ),
          if (listing.items.isEmpty)
            FilledButton(
              onPressed: widget.onBrowseCourses,
              child: const Text('Browse courses'),
            ),
          if (listing.pagination.totalPages > 1) ...[
            Text(
              'Candidate page ${listing.pagination.page} of ${listing.pagination.totalPages}',
            ),
            Wrap(
              children: [
                TextButton(
                  onPressed: _page > 1 ? () => _load(_page - 1) : null,
                  child: const Text('Previous page'),
                ),
                TextButton(
                  onPressed:
                      _page < listing.pagination.totalPages && _page < 500
                      ? () => _load(_page + 1)
                      : null,
                  child: const Text('Next page'),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}

String _summary(LearningResponse listing) {
  final candidates = listing.pagination.totalItems;
  if (candidates == 0) return 'The fixture returned zero candidate records.';
  if (listing.items.isEmpty) {
    return 'No courses were returned on this page. Candidate records remain.';
  }
  return 'Courses on this page: ${listing.items.length}. Total candidate records: $candidates.';
}
