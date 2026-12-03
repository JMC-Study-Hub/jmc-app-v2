// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'features/accounts_contract/accounts_endpoints.dart';
import 'features/accounts_contract/accounts_responses.dart';
import 'features/accounts_session/fixture_session_controller.dart';
import 'features/auth/auth_presentation.dart';
import 'features/catalogue/catalogue_page.dart';
import 'features/catalogue/dynamic_catalogue_repository.dart';
import 'features/catalogue/dynamic_catalogue_status.dart';
import 'features/catalogue/repository.dart';
import 'features/courses_contract/course_fixture_adapter.dart';
import 'features/home/home_page.dart';
import 'features/learner/account_support_page.dart';
import 'features/learner/enrolled_curriculum_page.dart';
import 'features/learner/learner_presentation.dart';
import 'features/notifications/notification_page.dart';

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
    this.learnerPresentation = LearnerPresentation.guest,
    this.notificationPresentation = NotificationPresentation.empty,
    this.curriculumFixtures = enrolledCurriculumFixtures,
    this.dynamicCatalogue,
    this.authFixtureScenario,
  });

  final CataloguePage Function(Key key) buildCatalogue;
  final LearnerPresentation learnerPresentation;
  final NotificationPresentation notificationPresentation;
  final Map<int, CoursesFixtureResponse> curriculumFixtures;
  final DynamicCatalogueRepository? dynamicCatalogue;
  final AuthFixtureScenario? authFixtureScenario;

  @override
  State<NavigationShell> createState() => _NavigationShellState();
}

class _NavigationShellState extends State<NavigationShell> {
  _Destination _selected = _Destination.home;
  bool _openedCourses = false;
  final _catalogueKey = GlobalKey<CataloguePageState>();
  FixtureAuthFlow? _authFixture;
  int _signOutAttempt = 0;
  String? _signOutNotice;

  @override
  void initState() {
    super.initState();
    widget.dynamicCatalogue?.restore();
    final scenario = widget.authFixtureScenario;
    if (scenario != null) _authFixture = FixtureAuthFlow(scenario);
  }

  @override
  void dispose() {
    _authFixture?.dispose();
    super.dispose();
  }

  void _select(_Destination destination) {
    if (destination == _selected) return;
    if (destination == _Destination.courses) widget.dynamicCatalogue?.start();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _selected = destination;
      if (destination == _Destination.courses) _openedCourses = true;
    });
  }

  void _openPage(Widget page) {
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => page));
  }

  void _returnFromLogin() => Navigator.of(context).pop();

  void _openLogin() {
    _signOutAttempt++;
    _signOutNotice = null;
    _openPage(LoginPage(fixture: _authFixture, onContinue: _returnFromLogin));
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

  Future<void> _signOut(bool all) async {
    final session = _authFixture?.session;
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
      _signOutNotice = remoteConfirmed
          ? all
                ? 'Signed out locally. Fixture revocation confirmed for all sessions.'
                : 'Signed out locally. Fixture revocation confirmed for this session.'
          : 'Signed out locally. Fixture revocation could not be confirmed.';
    });
  }

  void _openAccountDestination(AccountDestination destination) {
    final session = _authFixture?.session;
    if (destination.requiresLearner && session != null) {
      final scope = session.accountScope;
      if (scope == null) return;
      _openPage(
        AccountSupportPage(
          destination: destination,
          session: session,
          accountScope: scope,
          onSignOut: _signOut,
        ),
      );
      return;
    }
    if (destination.requiresLearner &&
        widget.learnerPresentation == LearnerPresentation.guest) {
      return;
    }
    _openPage(AccountSupportPage(destination: destination));
  }

  void _openCurriculumPreview(SyntheticLearnerCourse course) {
    if (widget.learnerPresentation != LearnerPresentation.enrolled) return;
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
    final session = _authFixture?.session;
    return session == null
        ? _buildShell(context, null)
        : ListenableBuilder(
            listenable: session,
            builder: (context, _) => _buildShell(context, session.presentation),
          );
  }

  Widget _buildShell(
    BuildContext context,
    FixtureSessionPresentation? session,
  ) {
    final colors = Theme.of(context).colorScheme;
    final catalogue = widget.buildCatalogue(_catalogueKey);
    final dynamicCatalogue = widget.dynamicCatalogue;
    final identity = session?.identity;
    final accountPresentation = session == null
        ? widget.learnerPresentation
        : identity == null
        ? LearnerPresentation.guest
        : LearnerPresentation.registered;
    final learningPresentation =
        widget.learnerPresentation == LearnerPresentation.enrolled
        ? LearnerPresentation.enrolled
        : accountPresentation;
    Widget home() => HomePage(
      presentation: learningPresentation,
      welcomeName: identity?.displayName,
      catalogue: dynamicCatalogue == null
          ? FixtureCourseRepository.snapshot
          : dynamicCatalogue.catalogue,
      catalogueStatus: dynamicCatalogue == null
          ? null
          : DynamicCatalogueStatus(
              repository: dynamicCatalogue,
              showRefresh: false,
            ),
      onNotifications: () => _openPage(
        NotificationPage(presentation: widget.notificationPresentation),
      ),
      onBrowse: () => _select(_Destination.courses),
      onSearch: () => _openCourses((page) => page.focusSearch()),
      onCategory: (category) =>
          _openCourses((page) => page.showCategory(category)),
      onLearning: () => _select(_Destination.myLearning),
      onTests: () => _select(_Destination.tests),
      onCourse: (course) => catalogue.openDetails(context, course),
    );
    return Scaffold(
      body: IndexedStack(
        index: _selected.index,
        children: [
          for (final destination in _Destination.values)
            ExcludeFocus(
              excluding: destination != _selected,
              child: switch (destination) {
                _Destination.home =>
                  dynamicCatalogue == null
                      ? home()
                      : ListenableBuilder(
                          listenable: dynamicCatalogue,
                          builder: (_, _) => home(),
                        ),
                _Destination.courses =>
                  _openedCourses ? catalogue : const SizedBox.shrink(),
                _Destination.tests => const _LandingPage(
                  title: 'Tests',
                  child: Text('Coming Soon'),
                ),
                _Destination.myLearning => _LandingPage(
                  title: 'My Learning',
                  child: MyLearningContent(
                    presentation: learningPresentation,
                    simulationEnabled: session != null,
                    onBrowseCourses: () => _select(_Destination.courses),
                    onSignIn: _openLogin,
                    onCurriculumPreview: _openCurriculumPreview,
                  ),
                ),
                _Destination.account => _LandingPage(
                  title: 'Account',
                  child: AccountContent(
                    presentation: accountPresentation,
                    fixtureSession: session,
                    signOutNotice: _signOutNotice,
                    onSignOut: _signOut,
                    onSignIn: _openLogin,
                    onRegister: _openRegistration,
                    onOpenDestination: _openAccountDestination,
                  ),
                ),
              },
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: colors.surface,
        indicatorColor: colors.secondaryContainer,
        selectedIndex: _selected.index,
        onDestinationSelected: (index) => _select(_Destination.values[index]),
        destinations: [
          for (final destination in _Destination.values)
            NavigationDestination(
              icon: Icon(destination.icon, color: colors.primary),
              label: destination.label,
            ),
        ],
      ),
    );
  }
}

class _LandingPage extends StatelessWidget {
  const _LandingPage({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: ListView(padding: const EdgeInsets.all(16), children: [child]),
    ),
  );
}
