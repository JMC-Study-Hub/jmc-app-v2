import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/recovery_status.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../catalogue/course.dart';
import '../catalogue/course_thumbnail.dart';
import '../courses_contract/course_responses.dart';
import '../courses_repository/session_courses_repository.dart';

class AuthenticatedMyLearning extends StatefulWidget {
  const AuthenticatedMyLearning({
    super.key,
    required this.repository,
    required this.active,
    this.onSignIn,
    this.onBrowseCourses,
    this.courseActions,
    this.resumeOnly = false,
    this.onOpenCourse,
    this.thumbnailFallback,
  });

  final SessionCoursesRepository repository;
  final bool active;
  final VoidCallback? onSignIn;
  final VoidCallback? onBrowseCourses;
  final Widget? Function(LearningCourseCard course)? courseActions;
  final bool resumeOnly;
  final Future<void> Function(LearningCourseCard)? onOpenCourse;
  final String? Function(int courseId)? thumbnailFallback;

  @override
  AuthenticatedMyLearningState createState() => AuthenticatedMyLearningState();
}

class AuthenticatedMyLearningState extends State<AuthenticatedMyLearning> {
  int? _scope;
  ({int scope, int revision})? _authorization;
  int _revision = 0;
  int _page = 1;
  bool _loading = false;
  bool _routeCurrent = false;
  String? _failure;
  Timer? _revalidate;
  bool get _showing => widget.active && _routeCurrent;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    final session = widget.repository.session;
    _scope = session.accountScope;
    _authorization = session.authorizationContext;
    widget.repository.addListener(_repositoryChanged);
    if (_showing && _scope != null) unawaited(_load(1));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    if (_routeCurrent == routeCurrent) return;
    _routeCurrent = routeCurrent;
    if (_showing) {
      if (!widget.repository.productionRichReading ||
          widget.repository.cachedLearning(_page) == null) {
        unawaited(_load(_page));
      }
    } else {
      _revalidate?.cancel();
    }
  }

  @override
  void didUpdateWidget(AuthenticatedMyLearning oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      oldWidget.repository.removeListener(_repositoryChanged);
      _clear();
      _attach();
    } else if (widget.active && !oldWidget.active && _scope != null) {
      unawaited(_load(_page));
    } else if (!widget.active) {
      _revalidate?.cancel();
    }
  }

  void _repositoryChanged() {
    if (!mounted) return;
    final session = widget.repository.session;
    final scope = session.accountScope;
    final authorization = session.authorizationContext;
    final changedAccount = scope != _scope;
    final changedAuthorization = authorization != _authorization;
    final recovered = authorization != null && authorization != _authorization;
    setState(() {
      _scope = scope;
      _authorization = authorization;
      if (changedAccount) {
        _clear();
      } else if (changedAuthorization) {
        _revision++;
        _loading = false;
        _failure = null;
      }
    });
    if (_showing && scope != null && (changedAccount || recovered)) {
      unawaited(_load(_page));
    }
  }

  void _clear() {
    _revalidate?.cancel();
    _revision++;
    _page = 1;
    _loading = false;
    _failure = null;
  }

  Future<void> refresh() => _load(_page, force: true);
  Future<void> _load(int page, {bool force = false}) async {
    final repository = widget.repository;
    final scope = repository.session.accountScope;
    if (!_showing || _loading || scope == null || scope != _scope) return;
    final session = repository.session;
    if (!force && session.authorizationContext == null) return;
    if (repository.productionRichReading &&
        !force &&
        page == _page &&
        repository.hasFreshLearning(page)) {
      return;
    }
    final revision = ++_revision;
    setState(() {
      _page = page;
      _loading = true;
      _failure = null;
    });
    _revalidate?.cancel();
    if (force &&
        (session.authorizationSuspended || session.accessTokenExpired)) {
      await session.currentUser();
    }
    if (!mounted || revision != _revision) return;
    final result = await widget.repository.learning(page: page, force: force);
    if (!mounted ||
        revision != _revision ||
        scope != widget.repository.session.accountScope)
      return;
    setState(() {
      _loading = false;
      if (result is! AccountsSuccess<LearningResponse>) {
        _failure = result?.status == 503
            ? 'My Learning is temporarily unavailable.'
            : 'My Learning could not be loaded.';
      }
    });
    if (_showing &&
        !repository.productionRichReading &&
        result is AccountsSuccess<LearningResponse>) {
      _revalidate = Timer(
        SessionCoursesRepository.learningFreshness,
        () => unawaited(_load(_page)),
      );
    }
  }

  Future<void> _openCourse(LearningCourseCard course) async {
    if (!(widget.repository.cachedLearning(_page)?.items.contains(course) ??
        false)) {
      return;
    }
    await widget.onOpenCourse?.call(course);
  }

  Widget _courseCard(LearningCourseCard course, {Widget? actions}) {
    final thumbnail =
        verifiedCatalogueThumbnail(course.thumbnailUrl) ??
        verifiedCatalogueThumbnail(widget.thumbnailFallback?.call(course.id));
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (thumbnail != null)
            CourseFeaturedImage.fromListing(
              courseId: course.id,
              thumbnailUrl: thumbnail.toString(),
              rounded: false,
            ),
          ListTile(
            title: Text(
              course.title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            onTap: widget.onOpenCourse == null
                ? null
                : () => _openCourse(course),
            subtitle: course.categories.isEmpty
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      course.categories.map((term) => term.name).join(' · '),
                    ),
                  ),
            trailing: widget.onOpenCourse == null
                ? null
                : const Icon(Icons.chevron_right),
          ),
          if (actions != null) actions,
        ],
      ),
    );
  }

  @override
  void dispose() {
    _revalidate?.cancel();
    widget.repository.removeListener(_repositoryChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.repository.session;
    final signedIn = _scope != null && session.accountScope == _scope;
    final listing = widget.repository.cachedLearning(_page);
    final empty =
        listing?.items.isEmpty == true && listing?.pagination.totalItems == 0;
    if (widget.resumeOnly) {
      if (!signedIn || listing == null) return const SizedBox.shrink();
      final cards = [
        for (final course in listing.items)
          if (widget.courseActions?.call(course) case final actions?)
            _courseCard(course, actions: actions),
      ];
      if (cards.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Continue learning',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            ...cards,
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!signedIn) ...[
          const Text('Sign in to view your courses.'),
          if (widget.onSignIn != null)
            FilledButton(
              onPressed: widget.onSignIn,
              child: const Text('Sign in'),
            ),
        ] else if (session.accessRecoveryMessage == null &&
            (_loading || session.coordinating) &&
            (listing == null || empty))
          const _LearningCardSkeleton()
        else if (listing == null || (empty && _failure != null)) ...[
          Semantics(
            liveRegion: true,
            child: StatusPanel(
              icon: Icons.info_outline,
              message:
                  session.accessRecoveryMessage ??
                  _failure ??
                  'Your enrolled courses are not available yet.',
              action: TextButton(
                onPressed: session.foregroundChecking ? null : refresh,
                child: const Text('Retry'),
              ),
            ),
          ),
        ] else ...[
          if (_loading)
            const LoadingPulse(
              label: 'Refreshing My Learning',
              child: LoadingShape(height: 4),
            ),
          if (_failure case final failure? when !empty)
            StatusPanel(
              message: failure,
              action: TextButton(
                onPressed: refresh,
                child: const Text('Retry'),
              ),
            ),
          if (empty) ...[
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: StatusPanel(
                icon: Icons.school_outlined,
                title: 'Start your learning journey',
                message:
                    "You haven't enrolled in any courses yet. Explore our courses and find the right one for you.",
                action: widget.onBrowseCourses == null
                    ? null
                    : FilledButton(
                        onPressed: widget.onBrowseCourses,
                        child: const Text('Browse Courses'),
                      ),
              ),
            ),
          ] else if (listing.items.isEmpty)
            const Text('No courses were returned on this page.'),
          for (final course in listing.items)
            _courseCard(course, actions: widget.courseActions?.call(course)),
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
          TextButton(
            onPressed: _loading ? null : refresh,
            child: const Text('Refresh My Learning'),
          ),
        ],
      ],
    );
  }
}

class _LearningCardSkeleton extends StatelessWidget {
  const _LearningCardSkeleton();

  @override
  Widget build(BuildContext context) => LoadingPulse(
    label: 'Loading My Learning',
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            child: const AspectRatio(
              aspectRatio: 16 / 9,
              child: LoadingShape(height: 80),
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              spacing: 10,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LoadingShape(width: 200, height: 20),
                LoadingShape(width: 100, height: 12),
                LoadingShape(height: 6),
                LoadingShape(height: 48),
                LoadingShape(height: 48),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
