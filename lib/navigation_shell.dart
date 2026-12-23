// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'features/accounts_contract/account_lifecycle.dart';
import 'features/accounts_contract/accounts_endpoints.dart';
import 'features/accounts_contract/accounts_responses.dart';
import 'features/accounts_session/fixture_session_controller.dart';
import 'features/accounts_session/connected_learner.dart';
import 'features/auth/auth_presentation.dart';
import 'features/auth/connected_login.dart';
import 'features/catalogue/catalogue_page.dart';
import 'features/catalogue/catalogue_storage.dart';
import 'features/catalogue/connected_guest_catalogue_repository.dart';
import 'features/catalogue/course.dart';
import 'features/catalogue/course_access_scenario.dart';
import 'features/catalogue/dynamic_catalogue_repository.dart';
import 'features/catalogue/dynamic_catalogue_status.dart';
import 'features/catalogue/guest_thumbnail_cache.dart';
import 'features/catalogue/repository.dart';
import 'features/courses_contract/course_fixture_adapter.dart';
import 'features/courses_contract/course_responses.dart';
import 'features/courses_repository/fixture_courses_repository.dart';
import 'features/home/home_page.dart';
import 'features/learner/account_support_page.dart';
import 'features/learner/authenticated_my_learning.dart';
import 'features/learner/enrolled_curriculum_page.dart';
import 'features/learner/fixture_my_learning_content.dart';
import 'features/learner/fixture_continue_learning.dart';
import 'features/learner/guest_my_learning.dart';
import 'features/learner/learner_presentation.dart';
import 'features/learner/order_history_page.dart';
import 'features/notifications/notification_page.dart';
import 'features/quiz/local_quiz_overview.dart';
import 'features/mock_tests/mock_test_pages.dart';
import 'features/student_resources/articles_page.dart';
import 'features/student_resources/article_repository.dart';
import 'features/student_resources/certificates_page.dart';
import 'features/student_resources/live_class_schedule_page.dart';
import 'features/student_resources/live_articles_page.dart';
import 'shared/jmc_logo.dart';
import 'shared/pilot_diagnostics.dart';
import 'shared/recovery_status.dart';

enum _Destination {
  home('Home', Icons.home_outlined),
  courses('Courses', Icons.menu_book_outlined),
  tests('Tests', Icons.assignment_outlined),
  myLearning('My Learning', Icons.school_outlined),
  account('Account', Icons.person_outline);

  const _Destination(this.label, this.icon);

  final String label;
  final IconData icon;
}

class NavigationShell extends StatefulWidget {
  const NavigationShell({
    super.key,
    required this.buildCatalogue,
    this.fixtureMode = false,
    this.learnerPresentation = LearnerPresentation.guest,
    this.notificationPresentation = NotificationPresentation.empty,
    this.orderHistoryPresentation = OrderHistoryPresentation.populated,
    this.curriculumFixtures = enrolledCurriculumFixtures,
    this.dynamicCatalogue,
    this.savedCatalogue,
    this.authFixtureScenario,
    this.courseAccessScenario,
    this.guestDemo = false,
    this.connectedLearner,
    this.articles,
  });

  final CataloguePage Function(
    Key key,
    FixtureAuthFlow? authFixture,
    CoursesRepository? accessRepository,
    ValueChanged<CourseTaxonomyFilter> onTaxonomy,
  )
  buildCatalogue;
  final bool fixtureMode;
  final LearnerPresentation learnerPresentation;
  final NotificationPresentation notificationPresentation;
  final OrderHistoryPresentation orderHistoryPresentation;
  final Map<int, CoursesFixtureResponse> curriculumFixtures;
  final DynamicCatalogueRepository? dynamicCatalogue;
  final CourseRepository? savedCatalogue;
  final AuthFixtureScenario? authFixtureScenario;
  final CourseAccessScenario? courseAccessScenario;
  final bool guestDemo;
  final ConnectedLearner? connectedLearner;
  final ArticleRepository? articles;

  @override
  State<NavigationShell> createState() => _NavigationShellState();
}

class _NavigationShellState extends State<NavigationShell>
    with WidgetsBindingObserver {
  _Destination _selected = _Destination.home;
  bool _openedCourses = false;
  final _catalogueKey = GlobalKey<CataloguePageState>();
  final _myLearningKey = GlobalKey<AuthenticatedMyLearningState>();
  final _notificationInbox = FixtureNotificationInbox();
  final _articleFeed = ArticleBrowseSession();
  late final _articleImages = GuestThumbnailCache(
    directory: FileCatalogueStorage.articleDirectory,
    failureCooldown: const Duration(seconds: 30),
  );
  Future<CourseCatalogue>? _savedCatalogue;
  FixtureAuthFlow? _authFixture;
  CoursesRepository? _accessRepository;
  int _signOutAttempt = 0;
  bool _loginOpen = false;
  DateTime? _backgroundedAt;
  String? _signOutNotice;

  @override
  void initState() {
    super.initState();
    if (widget.connectedLearner != null ||
        widget.savedCatalogue is ConnectedGuestCatalogueRepository)
      WidgetsBinding.instance.addObserver(this);
    final learner = widget.connectedLearner;
    if (learner?.productionAccounts == true) learner!.bootstrap().ignore();
    learner?.restoreSession().ignore();
    widget.dynamicCatalogue?.restore();
    final savedCatalogue = widget.savedCatalogue;
    if (savedCatalogue is ConnectedGuestCatalogueRepository) {
      savedCatalogue.start().ignore();
    } else if (savedCatalogue != null) {
      _savedCatalogue = Future<CourseCatalogue>.sync(savedCatalogue.fetch)
        ..ignore();
    }
    if (!widget.fixtureMode) return;
    final courseAccess = widget.courseAccessScenario;
    _accessRepository = courseAccess?.createRepository();
    final scenario =
        widget.authFixtureScenario ??
        (courseAccess == null ? null : AuthFixtureScenario.demo);
    if (scenario != null) _authFixture = FixtureAuthFlow(scenario);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authFixture?.dispose();
    widget.connectedLearner?.dispose();
    _notificationInbox.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _backgroundedAt ??= DateTime.now();
    }
    if (state == AppLifecycleState.resumed) {
      if (_backgroundedAt != null) {
        final learner = widget.connectedLearner;
        final started = _backgroundedAt;
        _backgroundedAt = null;
        if (learner?.productionAccounts == true && started != null) {
          final now = DateTime.now();
          final session = learner!.session;
          debugPrint(
            'JMC_SESSION resume time=${now.toUtc().toIso8601String()} '
            'background_ms=${now.difference(started).inMilliseconds} '
            'generation=${session.sessionGeneration} '
            'revision=${session.authorizationRevision} expired=${session.accessTokenExpired}',
          );
        }
        learner?.revalidateOnResume().ignore();
      }
      if (widget.savedCatalogue
          case final ConnectedGuestCatalogueRepository catalogue) {
        catalogue.refresh().ignore();
      }
    }
  }

  void _select(_Destination destination) {
    if (destination == _selected) return;
    final timer = pilotTimer();
    if (destination == _Destination.courses) widget.dynamicCatalogue?.start();
    if (widget.savedCatalogue
        case final ConnectedGuestCatalogueRepository catalogue
        when destination == _Destination.courses ||
            destination == _Destination.home) {
      catalogue.refresh().ignore();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _selected = destination;
      if (destination == _Destination.courses) _openedCourses = true;
    });
    pilotFrame(
      timer,
      'tab.${destination.name}',
      valid: () => mounted && _selected == destination,
    );
  }

  Future<void> _openPage(Widget page) {
    return Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => page));
  }

  void _returnFromLogin() => Navigator.of(context).pop();

  FixtureSessionController? get _session =>
      widget.connectedLearner?.session ?? _authFixture?.session;

  void _openLogin() {
    if (_loginOpen || ModalRoute.of(context)?.isCurrent == false) return;
    _loginOpen = true;
    _signOutAttempt++;
    _signOutNotice = null;
    final opening = switch (widget.connectedLearner) {
      final learner? => openConnectedLogin(context, learner),
      null => _openPage(
        LoginPage(fixture: _authFixture, onContinue: _returnFromLogin),
      ),
    };
    opening.whenComplete(() => _loginOpen = false).ignore();
  }

  Future<void> _switchAccount() async {
    if (_session?.accountScope == null) return;
    await _signOut(false);
    if (mounted &&
        _session?.presentation.status == FixtureSessionStatus.guest) {
      _openLogin();
    }
  }

  void _openRegistration() {
    _signOutAttempt++;
    _signOutNotice = null;
    _openPage(
      RegistrationPage(
        fixture: _authFixture,
        onLoginContinue: _returnFromLogin,
      ),
    );
  }

  void _openGuestSignUp() {
    if (_session?.accountScope != null) return;
    final learner = widget.connectedLearner;
    if (learner == null) {
      _openRegistration();
    } else {
      Navigator.of(context)
          .push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => ConnectedLifecyclePage(
                learner: learner,
                operation: AccountLifecycle.registration,
              ),
            ),
          )
          .then((signIn) {
            if (mounted && signIn == true) _openGuestSignIn();
          });
    }
  }

  void _openGuestSignIn() {
    if (_session?.accountScope == null) _openLogin();
  }

  Future<void> _signOut(bool all) async {
    final session = _session;
    if (session == null || session.accountScope == null) return;
    final attempt = ++_signOutAttempt;
    setState(() => _signOutNotice = null);
    final result = await session.signOut(all: all);
    if (!mounted ||
        attempt != _signOutAttempt ||
        session.presentation.status != FixtureSessionStatus.guest) {
      return;
    }
    final remoteConfirmed =
        result is AccountsSuccess<LogoutResponse> && result.data.revoked;
    setState(() {
      _signOutNotice = session.persistenceUnavailable
          ? 'Signed out. The saved session could not be cleared. Try clearing it again.'
          : widget.connectedLearner != null
          ? remoteConfirmed
                ? (all ? 'Signed out from all sessions.' : 'Signed out.')
                : 'Signed out on this device. Server revocation could not be confirmed.'
          : remoteConfirmed
          ? all
                ? 'Signed out locally. Fixture revocation confirmed for all sessions.'
                : 'Signed out locally. Fixture revocation confirmed for this session.'
          : 'Signed out locally. Fixture revocation could not be confirmed.';
    });
  }

  void _openAccountDestination(AccountDestination destination) {
    final session = _session;
    if (destination.requiresLearner && session != null) {
      final scope = session.accountScope;
      if (scope == null) return;
      _openPage(
        AccountSupportPage(
          destination: destination,
          session: session,
          accountScope: scope,
          onSignOut: _signOut,
          connected: widget.connectedLearner,
        ),
      );
      return;
    }
    if (destination.requiresLearner &&
        (!widget.fixtureMode ||
            widget.learnerPresentation == LearnerPresentation.guest)) {
      return;
    }
    _openPage(AccountSupportPage(destination: destination));
  }

  void _openOrderHistory(FixtureSessionController session) {
    final scope = session.accountScope;
    if (scope == null ||
        session.presentation.status != FixtureSessionStatus.authenticated) {
      return;
    }
    _openPage(
      OrderHistoryPage(
        session: session,
        accountScope: scope,
        presentation: widget.orderHistoryPresentation,
      ),
    );
  }

  void _openCertificates(FixtureSessionController session) {
    final scope = session.accountScope;
    if (scope == null || !hasCertificateFixture(session)) return;
    _openPage(CertificatesPage(session: session, accountScope: scope));
  }

  void _openCurriculumPreview(SyntheticLearnerCourse course) {
    if (!widget.fixtureMode ||
        widget.learnerPresentation != LearnerPresentation.enrolled) {
      return;
    }
    _openPage(
      EnrolledCurriculumPage(
        courseTitle: course.title,
        courseId: course.id,
        fixture: widget.curriculumFixtures[course.id],
      ),
    );
  }

  void _openCourses(void Function(CataloguePageState) onOpen) {
    _select(_Destination.courses);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final catalogue = _catalogueKey.currentState;
      if (mounted && _selected == _Destination.courses && catalogue != null) {
        onOpen(catalogue);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return session == null
        ? _buildShell(context, null)
        : ListenableBuilder(
            listenable: session,
            builder: (context, _) {
              final learner = widget.connectedLearner;
              if (learner == null ||
                  !learner.acceptedLifecycle.contains(
                    AccountLifecycle.registration,
                  )) {
                return _buildShell(context, session.presentation);
              }
              final guest = session.accountScope == null;
              return FutureBuilder<BootstrapResponse?>(
                future: guest ? learner.bootstrap() : null,
                builder: (context, snapshot) => _buildShell(
                  context,
                  session.presentation,
                  connectedSignUp:
                      guest &&
                      learner.lifecycleAvailable(
                        AccountLifecycle.registration,
                        snapshot.data,
                      ),
                ),
              );
            },
          );
  }

  Widget _buildShell(
    BuildContext context,
    FixtureSessionPresentation? session, {
    bool connectedSignUp = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final catalogue = widget.buildCatalogue(
      _catalogueKey,
      _authFixture,
      widget.courseAccessScenario == null ? null : _accessRepository,
      (filter) => _openCourses((page) => page.showTaxonomy(filter)),
    );
    final dynamicCatalogue = widget.dynamicCatalogue;
    final access = widget.courseAccessScenario == null
        ? null
        : _accessRepository;
    final fixtureSession = _authFixture?.session;
    final connected = widget.connectedLearner;
    final connectedCourses = connected?.courses;
    final identity =
        connected != null && connected.session.authorizationContext == null
        ? null
        : session?.identity;
    final learnerPreview = widget.fixtureMode
        ? widget.learnerPresentation
        : LearnerPresentation.guest;
    final accountPresentation = session == null
        ? learnerPreview
        : session.identity == null
        ? LearnerPresentation.guest
        : LearnerPresentation.registered;
    final learningPresentation = learnerPreview == LearnerPresentation.enrolled
        ? LearnerPresentation.enrolled
        : accountPresentation;
    final showGuestLearning =
        learningPresentation == LearnerPresentation.guest && access == null;
    final authorization = _session?.authorizationContext;
    final signedIn =
        authorization != null &&
        session?.status == FixtureSessionStatus.authenticated;
    final guestSignIn = _session != null && _session?.accountScope == null
        ? _openGuestSignIn
        : null;
    final fixtureSignUp =
        fixtureSession != null &&
        widget.authFixtureScenario != AuthFixtureScenario.websiteRegistration;
    final guestSignUp =
        _session?.accountScope == null && (connectedSignUp || fixtureSignUp)
        ? _openGuestSignUp
        : null;
    void openVerifiedAccount(AccountDestination page) {
      if (_session?.authorizationContext == authorization) {
        _openAccountDestination(page);
      }
    }

    Widget? learningActions(
      LearningCourseCard course, {
      bool resumeOnly = false,
    }) {
      final learning =
          connected?.localLearningFor(course.id) ??
          connected?.remoteLearning?.call(course.id);
      if (learning == null) return null;
      return LocalLearningActions(
        key: ValueKey((connected!.session.accountScope, course.id)),
        repository: learning,
        courseTitle: course.title,
        resumeOnly: resumeOnly,
        enrolledCard: true,
        requiresListedEnrollment: true,
        active:
            _selected ==
            (resumeOnly ? _Destination.home : _Destination.myLearning),
      );
    }

    String? thumbnailFallback(int id) {
      final saved = widget.savedCatalogue;
      if (saved is! ConnectedGuestCatalogueRepository) return null;
      return saved.snapshot?.courses
          .where((course) => course.id == id)
          .firstOrNull
          ?.thumbnailUrl
          ?.toString();
    }

    Widget home(CourseCatalogue? snapshot, {Widget? status}) => HomePage(
      presentation: learningPresentation,
      restoringSession: connected?.session.restoring == true,
      onSignIn: connected != null && connected.session.accountScope == null
          ? _openLogin
          : null,
      authenticatedResume:
          connectedCourses != null &&
              (connected?.localLearning != null ||
                  connected?.remoteMyLearningAvailable?.call() == true) &&
              !connectedCourses.accountOutsideLearningScope &&
              identity != null
          ? AuthenticatedMyLearning(
              repository: connectedCourses,
              active: _selected == _Destination.home,
              resumeOnly: true,
              thumbnailFallback: thumbnailFallback,
              courseActions: (course) =>
                  learningActions(course, resumeOnly: true),
            )
          : null,
      fixtureResume:
          access != null &&
              fixtureSession != null &&
              fixtureSession.accountScope != null &&
              access.presentation(101)?.offerHomeResume == true
          ? FixtureContinueLearning(
              key: ValueKey(fixtureSession.accountScope),
              courseId: 101,
              session: fixtureSession,
              repository: access,
            )
          : null,
      welcomeName: identity?.displayName,
      catalogue: snapshot,
      catalogueStatus: status,
      onBrowse: () => _select(_Destination.courses),
      onSearch: () => _openCourses((page) => page.focusSearch()),
      onCategory: (category) =>
          _openCourses((page) => page.showTaxonomy(category)),
      onLearning: () => _select(_Destination.myLearning),
      onTests: () => _select(_Destination.tests),
      onCourse: (course) => catalogue.openDetails(context, course),
      showCourseWebsiteInformation: catalogue.showDiscoveryNotice,
      articlePreview: !widget.fixtureMode && widget.articles != null
          ? HomeArticlePreview(
              repository: widget.articles!,
              images: _articleImages,
            )
          : null,
      onArticles: () => _openPage(
        widget.fixtureMode
            ? const ArticlesPage.fixture()
            : widget.articles != null
            ? ArticlesPage.live(
                repository: widget.articles!,
                session: _articleFeed,
                images: _articleImages,
              )
            : const ArticlesPage(),
      ),
    );
    return PopScope<void>(
      canPop: _selected == _Destination.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selected != _Destination.home) {
          _select(_Destination.home);
        }
      },
      child: Scaffold(
        appBar: JmcTabHeader(
          destination: _selected.label,
          actions: [
            if (_selected == _Destination.home &&
                connected?.remoteMyLearningAvailable == null)
              IconButton(
                tooltip: 'Notifications',
                icon: const Icon(Icons.notifications_outlined),
                onPressed: () => _openPage(
                  NotificationPage(
                    presentation: widget.fixtureMode
                        ? widget.notificationPresentation
                        : null,
                    inbox: _notificationInbox,
                  ),
                ),
              ),
            JmcProfileMenu(
              name: signedIn ? identity?.displayName : null,
              onSignIn: guestSignIn,
              onSignUp: guestSignUp,
              onSupport: !signedIn
                  ? () => _openAccountDestination(AccountDestination.support)
                  : null,
              onProfile: signedIn
                  ? () => openVerifiedAccount(AccountDestination.profile)
                  : null,
              onSettings: signedIn
                  ? () => openVerifiedAccount(AccountDestination.settings)
                  : null,
              onSignOut: signedIn
                  ? () {
                      if (_session?.authorizationContext == authorization) {
                        _signOut(false).ignore();
                      }
                    }
                  : null,
            ),
          ],
        ),
        body: IndexedStack(
          index: _selected.index,
          children: [
            for (final destination in _Destination.values)
              TickerMode(
                enabled: destination == _selected,
                child: ExcludeFocus(
                  excluding: destination != _selected,
                  child: switch (destination) {
                    _Destination.home =>
                      widget.savedCatalogue is ConnectedGuestCatalogueRepository
                          ? ListenableBuilder(
                              listenable:
                                  widget.savedCatalogue!
                                      as ConnectedGuestCatalogueRepository,
                              builder: (_, _) {
                                final repository =
                                    widget.savedCatalogue!
                                        as ConnectedGuestCatalogueRepository;
                                return home(
                                  repository.snapshot,
                                  status: Text(
                                    repository.snapshot != null
                                        ? 'Saved JMC Study Hub catalogue'
                                        : repository.initialUnavailable
                                        ? savedCatalogueUnavailableMessage
                                        : 'Loading saved catalogue.',
                                  ),
                                );
                              },
                            )
                          : _savedCatalogue != null
                          ? FutureBuilder<CourseCatalogue>(
                              future: _savedCatalogue,
                              builder: (_, snapshot) => home(
                                snapshot.data,
                                status: Text(
                                  snapshot.hasData
                                      ? 'Saved JMC Study Hub catalogue'
                                      : snapshot.hasError
                                      ? savedCatalogueUnavailableMessage
                                      : 'Loading saved catalogue.',
                                ),
                              ),
                            )
                          : dynamicCatalogue != null
                          ? ListenableBuilder(
                              listenable: dynamicCatalogue,
                              builder: (_, _) => home(
                                dynamicCatalogue.catalogue,
                                status: DynamicCatalogueStatus(
                                  repository: dynamicCatalogue,
                                  showRefresh: false,
                                ),
                              ),
                            )
                          : widget.fixtureMode
                          ? home(FixtureCourseRepository.snapshot)
                          : home(
                              null,
                              status: const Text(
                                savedCatalogueUnavailableMessage,
                              ),
                            ),
                    _Destination.courses =>
                      _openedCourses ? catalogue : const SizedBox.shrink(),
                    _Destination.tests => _LandingPage(
                      child: switch (connected?.localQuiz) {
                        final quiz? when quiz.isApprovedStudent =>
                          _selected == _Destination.tests
                              ? LocalQuizOverview(repository: quiz)
                              : const SizedBox.shrink(),
                        _ => switch (connected?.mockTests) {
                          final repository? when repository.available =>
                            _selected == _Destination.tests
                                ? MockTestCatalogue(repository: repository)
                                : const SizedBox.shrink(),
                          _ => const _TestsComingSoon(),
                        },
                      },
                    ),
                    _Destination.myLearning => _LandingPage(
                      centerContent: showGuestLearning,
                      onRefresh:
                          connectedCourses == null ||
                              _session?.accountScope == null
                          ? null
                          : () async => _myLearningKey.currentState?.refresh(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showGuestLearning) ...[
                            GuestMyLearning(
                              onSignIn: guestSignIn,
                              onSignUp: guestSignUp,
                            ),
                            if (_signOutNotice case final notice?)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(notice),
                                ),
                              ),
                          ] else ...[
                            if (fixtureSession != null &&
                                hasCertificateFixture(fixtureSession))
                              ListTile(
                                title: const Text('Certificates'),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _openCertificates(fixtureSession),
                              ),
                            if (connected != null &&
                                connected.localStageACourses.isNotEmpty) ...[
                              if (authorization != null)
                                for (final entry
                                    in connected.localStageACourses.entries)
                                  if (connected.localLearningFor(entry.key)
                                      case final repository?)
                                    Card(
                                      child: Column(
                                        children: [
                                          ListTile(title: Text(entry.value)),
                                          LocalLearningActions(
                                            key: ValueKey((
                                              authorization.scope,
                                              entry.key,
                                            )),
                                            courseTitle: entry.value,
                                            repository: repository,
                                          ),
                                        ],
                                      ),
                                    ),
                            ] else if (connected?.localQuiz case final quiz?
                                when (quiz.attemptRoutesEnabled ||
                                        quiz.fullCurriculum) &&
                                    quiz.isApprovedStudent &&
                                    authorization != null)
                              LocalQuizLearningCard(
                                key: ValueKey(authorization),
                                repository: quiz,
                              )
                            else if (connectedCourses
                                    ?.accountOutsideLearningScope ==
                                true)
                              const Text(
                                'My Learning is unavailable for this LocalWP account.',
                              )
                            else if (connected?.remoteMyLearningAvailable
                                        ?.call() ==
                                    false &&
                                session?.identity != null)
                              const Text(
                                'My Learning is unavailable in this environment.',
                              )
                            else if (connectedCourses != null)
                              AuthenticatedMyLearning(
                                key: _myLearningKey,
                                active: _selected == _Destination.myLearning,
                                repository: connectedCourses,
                                courseActions: learningActions,
                                thumbnailFallback: thumbnailFallback,
                                onOpenCourse: (course) => catalogue
                                    .openEnrolledDetails(context, course),
                                onSignIn: _openLogin,
                                onBrowseCourses: () =>
                                    _select(_Destination.courses),
                              )
                            else if (connected != null) ...[
                              const Text(
                                'Sign-in and My Learning are unavailable in this environment.',
                              ),
                              FilledButton(
                                onPressed: _openLogin,
                                child: const Text('Sign in'),
                              ),
                            ] else if (access != null &&
                                fixtureSession != null &&
                                learnerPreview != LearnerPresentation.enrolled)
                              FixtureMyLearningContent(
                                active: _selected == _Destination.myLearning,
                                session: fixtureSession,
                                repository: access,
                                onBrowseCourses: () =>
                                    _select(_Destination.courses),
                                onSignIn: _openLogin,
                              )
                            else
                              MyLearningContent(
                                presentation: learningPresentation,
                                simulationEnabled: session != null,
                                onBrowseCourses: () =>
                                    _select(_Destination.courses),
                                onSignIn: _openLogin,
                                onCurriculumPreview: _openCurriculumPreview,
                              ),
                          ],
                        ],
                      ),
                    ),
                    _Destination.account => _LandingPage(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (connected?.session.restoring == true)
                            const Text('Checking your saved sign-in.'),
                          if (connected?.session.restorationPending ==
                              true) ...[
                            const Text(
                              'Your saved sign-in could not be verified.',
                            ),
                            TextButton(
                              onPressed: () =>
                                  connected!.restoreSession(retry: true),
                              child: const Text('Retry saved sign-in'),
                            ),
                          ],
                          if (connected?.session.persistenceUnavailable ==
                                  true &&
                              session?.identity != null)
                            const Text(
                              'Secure session storage is unavailable. You may need to sign in again when you reopen the app.',
                            ),
                          if (connected != null &&
                              session?.identity == null &&
                              (connected.session.restorationPending ||
                                  connected.session.persistenceUnavailable))
                            TextButton(
                              onPressed: () async {
                                await connected.session.signOut();
                                if (mounted &&
                                    !connected.session.persistenceUnavailable) {
                                  setState(() => _signOutNotice = null);
                                }
                              },
                              child: const Text('Clear saved sign-in'),
                            ),
                          if (connected?.session.restoring != true ||
                              session?.identity != null)
                            AccountContent(
                              presentation: accountPresentation,
                              fixtureSession: session,
                              accessRecoveryMessage:
                                  connected?.session.accessRecoveryMessage,
                              identityVerified:
                                  connected == null ||
                                  connected.session.authorizationContext !=
                                      null,
                              signOutNotice: _signOutNotice,
                              onSignOut: _signOut,
                              onSignIn: widget.guestDemo ? null : _openLogin,
                              guestDemo: widget.guestDemo,
                              connected: connected != null,
                              onSwitchAccount: connected != null
                                  ? _switchAccount
                                  : null,
                              onRegister: _openRegistration,
                              onOpenDestination: _openAccountDestination,
                              onOrderHistory:
                                  fixtureSession != null &&
                                      session?.status ==
                                          FixtureSessionStatus.authenticated
                                  ? () => _openOrderHistory(fixtureSession)
                                  : null,
                              onLiveClassSchedule: () => _openPage(
                                LiveClassSchedulePage(
                                  showFixtures: widget.fixtureMode,
                                ),
                              ),
                            ),
                          if (connected?.session.accessTokenExpired == true ||
                              connected?.session.authorizationSuspended == true)
                            TextButton(
                              onPressed: () =>
                                  connected!.revalidateOnResume(explicit: true),
                              child: const Text('Refresh session'),
                            ),
                        ],
                      ),
                    ),
                  },
                ),
              ),
          ],
        ),
        bottomNavigationBar: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark.copyWith(
            systemNavigationBarColor: colors.surface,
            systemNavigationBarIconBrightness: Brightness.dark,
            systemNavigationBarContrastEnforced: false,
          ),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.outlineVariant)),
            ),
            child: NavigationBar(
              animationDuration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : null,
              selectedIndex: _selected.index,
              onDestinationSelected: (index) =>
                  _select(_Destination.values[index]),
              destinations: [
                for (final destination in _Destination.values)
                  NavigationDestination(
                    icon: Icon(destination.icon),
                    label: destination.label,
                    tooltip: destination.label,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TestsComingSoon extends StatelessWidget {
  const _TestsComingSoon();

  @override
  Widget build(BuildContext context) => StatusPanel(
    icon: _Destination.tests.icon,
    title: 'Coming Soon',
    message: 'Practice tests are currently unavailable.',
  );
}

class _LandingPage extends StatelessWidget {
  const _LandingPage({
    required this.child,
    this.onRefresh,
    this.centerContent = false,
  });

  final Widget child;
  final Future<void> Function()? onRefresh;
  final bool centerContent;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: centerContent
          ? LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Align(
                    alignment: const Alignment(0, -0.35),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: child,
                    ),
                  ),
                ),
              ),
            )
          : onRefresh == null
          ? _list()
          : RefreshIndicator(onRefresh: onRefresh!, child: _list()),
    ),
  );

  Widget _list() => ListView(
    physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(16),
    children: [child],
  );
}
