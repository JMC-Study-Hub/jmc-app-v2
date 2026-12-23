// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show rootBundle;

import 'features/accounts_local/controlled_accounts_demo_page.dart';
import 'features/accounts_local/controlled_accounts_repository.dart';
import 'features/accounts_local/local_accounts_client.dart';
import 'features/accounts_local/local_accounts_page.dart';
import 'features/accounts_contract/account_lifecycle.dart';
import 'features/accounts_contract/accounts_endpoints.dart';
import 'features/accounts_contract/accounts_requests.dart';
import 'features/accounts_contract/accounts_responses.dart'
    show BootstrapResponse;
import 'features/accounts_session/android_secure_session_storage.dart';
import 'features/accounts_session/connected_learner.dart';
import 'features/accounts_session/fixture_session_controller.dart';
import 'features/catalogue/course_contract_presentation.dart';
import 'features/catalogue/course_details_page.dart';
import 'features/catalogue/local_course_client.dart';
import 'features/catalogue/local_course_entitlement.dart';
import 'features/catalogue/local_entitlement_panel.dart';
import 'features/catalogue/local_public_catalogue_page.dart';
import 'features/student_resources/resource_page.dart';
import 'features/courses_contract/course_requests.dart';
import 'features/courses_repository/local_learning_repository.dart';
import 'features/courses_contract/academic_write_authorization.dart';
import 'features/courses_repository/local_quiz_repository.dart';
import 'features/quiz/quiz_draft.dart';
import 'features/quiz/local_quiz_readiness.dart';
import 'features/courses_repository/local_progress_readiness.dart';
import 'main.dart' show buildJmcApplication;
import 'main_authenticated.dart' show buildAuthenticatedApplication;
import 'features/auth/google_authentication.dart';
import 'shared/debug_local_https_transport.dart';
import 'shared/recovery_status.dart';
import 'features/mock_tests/mock_test_repository.dart';
import 'features/mock_tests/mock_draft_storage.dart';
import 'features/mock_tests/mock_test_readiness.dart';

// Controlled LocalWP handoffs. Runtime bootstrap still controls access.
const _acceptedLifecycle = {
  AccountLifecycle.registration,
  AccountLifecycle.passwordRecovery,
  AccountLifecycle.profile,
  AccountLifecycle.passwordChange,
  AccountLifecycle.verificationResend,
  AccountLifecycle.accountDeletion,
};

Widget _buildLocalApplication(Widget home) =>
    buildJmcApplication(home, localEnvironment: true);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode) {
    runApp(
      _buildLocalApplication(
        const ResourcePage(
          title: 'Controlled local course',
          children: [Text('The controlled local mode requires a debug build.')],
        ),
      ),
    );
    return;
  }
  try {
    const check = String.fromEnvironment(
      'JMC_LOCAL_CHECK',
      defaultValue: 'courses',
    );
    const completionEnabled = bool.fromEnvironment('JMC_LOCAL_COMPLETION');
    const richReading = bool.fromEnvironment('JMC_LOCAL_RICH_READING');
    const videoEnabled = bool.fromEnvironment('JMC_LOCAL_VIDEO');
    const quizAttempts = bool.fromEnvironment('JMC_LOCAL_QUIZ_ATTEMPTS');
    const stageA = bool.fromEnvironment('JMC_AUTH_STAGE_A_READ');
    const mockTests = bool.fromEnvironment('JMC_LOCAL_MOCK_TESTS');
    final enableMockTests =
        check == 'unified' && mockTests && !completionEnabled;
    final enableQuiz =
        check == 'unified' &&
        quizAttempts &&
        !completionEnabled &&
        !enableMockTests;
    const quizReview = bool.fromEnvironment('JMC_LOCAL_QUIZ_REVIEW');
    const fullCurriculum = bool.fromEnvironment('JMC_LOCAL_FULL_CURRICULUM');
    const catalogueFilters = bool.fromEnvironment(
      'JMC_LOCAL_CATALOGUE_FILTERS',
    );
    const mockWrites = bool.fromEnvironment('JMC_LOCAL_MOCK_TEST_WRITES');
    final enableQuizReview =
        check == 'unified' &&
        quizReview &&
        !completionEnabled &&
        !enableMockTests;
    if (mockWrites && (!enableMockTests || quizAttempts || videoEnabled)) {
      throw ArgumentError(
        'Writable mock tests require Unified MTP without other write or video options.',
      );
    }
    const mockReadiness = bool.fromEnvironment('JMC_LOCAL_MOCK_TEST_READINESS');
    if (stageA &&
        (check != 'unified' ||
            completionEnabled ||
            richReading ||
            videoEnabled ||
            quizAttempts ||
            quizReview ||
            fullCurriculum ||
            catalogueFilters ||
            mockTests ||
            mockWrites ||
            mockReadiness ||
            const bool.fromEnvironment('JMC_LOCAL_GOOGLE_AUTH') ||
            const bool.fromEnvironment('JMC_LOCAL_QUIZ_READINESS') ||
            const bool.fromEnvironment('JMC_LOCAL_PROGRESS_READINESS'))) {
      throw ArgumentError('Stage A requires Unified read-only mode.');
    }
    if (mockWrites && mockReadiness) {
      throw ArgumentError(
        'MTP readiness probes require writes to be disabled.',
      );
    }
    // Runtime-cleared only for the pinned LocalWP Unified configuration.
    const googleRequested = bool.fromEnvironment('JMC_LOCAL_GOOGLE_AUTH');
    const approvedAudience =
        '150905822943-n6erog6pcraphiklj281pq7m69hb2cit.apps.googleusercontent.com';
    final unifiedGoogle =
        googleRequested &&
        check == 'unified' &&
        !completionEnabled &&
        !quizAttempts &&
        !enableMockTests &&
        !mockReadiness &&
        !videoEnabled &&
        GoogleOAuthConfiguration.local.serverClientId == approvedAudience;
    final acceptedLifecycle = check == 'unified' && !stageA && !enableMockTests
        ? _acceptedLifecycle
        : const <AccountLifecycle>{};
    final authorizedPaths = switch (check) {
      'accounts' => LocalAccountsClient.authorizedPaths,
      'courses' => LocalCourseClient.authorizedPaths,
      'integration' => LocalCourseClient.authorizedPaths,
      'unified' => const <String>{},
      _ => throw ArgumentError('Unknown controlled local check.'),
    };
    final asset = await rootBundle.load('jmc-dev-local-public.der');
    final academicEnabled =
        check == 'unified' && fullCurriculum && enableQuizReview;
    FixtureSessionController? academicSession;
    bool academicRoute(DebugLocalRoute route) {
      if (!academicEnabled ||
          academicSession?.presentation.identity?.id !=
              academicPhysicalActorId ||
          academicSession?.authorizationContext == null ||
          !route.bearer ||
          route.query != null)
        return false;
      if (route == academicWriteAuthorizationRoute) return true;
      const prefix = '/wp-json/jmc-mobile/v1';
      const id = r'[1-9][0-9]{0,9}';
      if (route.method == 'GET' && !route.body) {
        return RegExp(
          '^$prefix/(courses/$id/(entitlement|curriculum/full)|'
          'lessons/$id|quizzes/$id(/attempts(/history|/$id(/review|/result)?)?)?)\$',
        ).hasMatch(route.path);
      }
      if (!enableQuiz || route.method != 'POST') return false;
      return route.body
          ? RegExp(
              '^$prefix/quizzes/$id/attempts(/$id/(submit|expire))?\$',
            ).hasMatch(route.path)
          : RegExp('^$prefix/lessons/$id/complete\$').hasMatch(route.path);
    }

    final transport = DebugLocalHttpsTransport(
      certificate: asset.buffer.asUint8List(
        asset.offsetInBytes,
        asset.lengthInBytes,
      ),
      authorizedPaths: authorizedPaths,
      richReadingEnabled: check == 'unified' && richReading,
      dynamicRoute: (route) =>
          (stageA
              ? academicSession?.authorizationContext != null &&
                    allowsStageALocalRead(
                      route,
                      academicSession?.presentation.identity?.id,
                    )
              : academicRoute(route)) ||
          (enableQuiz &&
              academicSession?.presentation.identity?.id !=
                  academicPhysicalActorId &&
              LocalQuizRepository.allowsAttemptRoute(route)) ||
          (enableQuizReview && LocalQuizRepository.allowsReviewRoute(route)) ||
          (!stageA &&
              catalogueFilters &&
              check == 'unified' &&
              LocalPublicCataloguePage.allowsFilteredRoute(route)) ||
          (enableMockTests &&
              mockTestReadRoute(route, anonymousCatalogue: true)) ||
          (mockWrites &&
              academicSession?.authorizationContext != null &&
              mockTestWriteRoute(route, dynamicLocalDemo: true)),
      authorizedRoutes: check == 'integration' || check == 'unified'
          ? stageA
                ? ControlledAccountsRepository.routesFor(const {})
                : {
                    ...ControlledAccountsRepository.routesFor(
                      acceptedLifecycle,
                      unifiedGoogle: unifiedGoogle,
                    ),
                    for (var page = 1; page <= 500; page++)
                      LocalPublicCataloguePage.routeFor(page),
                    LocalCourseEntitlement.route,
                    if (check == 'unified') LocalQuizRepository.overviewRoute,
                    if (enableQuiz) LocalQuizRepository.curriculumRoute,
                    if (check == 'unified' && fullCurriculum)
                      LocalQuizRepository.fullCurriculumRoute,
                    ...localProtectedLearningRoutes(
                      completion: completionEnabled,
                      video: check == 'unified' && videoEnabled,
                      progressAcceptance: check == 'unified',
                      fullCurriculum: check == 'unified' && fullCurriculum,
                    ),
                    for (var page = 1; page <= 500; page++)
                      (
                        path: CoursesRequests.learning().route,
                        method: 'GET',
                        query: 'page=$page&per_page=20',
                        bearer: true,
                        body: false,
                      ),
                  }
          : const {},
    );
    if (check == 'unified') {
      final accounts = ControlledAccountsRepository(
        (method, uri, {body, bearer, onResponse}) => transport.requestResponse(
          method,
          uri,
          body: body,
          bearer: bearer,
          onResponse: onResponse,
          localMtpAuth:
              enableMockTests &&
              isLocalMtpAuthRoute((
                method: method,
                path: uri.path,
                query: uri.hasQuery ? uri.query : null,
                bearer: bearer != null,
                body: body != null,
              )),
        ),
        account1: !stageA && !enableMockTests,
        account3: !stageA && !enableMockTests,
        stageARead: stageA,
        localMtp: enableMockTests,
        googleVerificationEmail: unifiedGoogle
            ? const String.fromEnvironment(
                'JMC_LOCAL_GOOGLE_VERIFICATION_EMAIL',
              )
            : '',
        acceptedLifecycle: acceptedLifecycle,
        unifiedGoogle: unifiedGoogle,
        onStatus: unifiedGoogle
            ? (path, status) =>
                  debugPrint('JMC_LOCAL_ACCOUNTS path=$path HTTP=$status')
            : null,
      );
      final google = unifiedGoogle ? GoogleAccountsAdapter(accounts) : null;
      final origin = Uri.https(localCoursesHost);
      final session = FixtureSessionController(
        repository: accounts,
        clock: DateTime.now,
        coordinateProductionSession: enableMockTests,
        persistence: (
          storage: AndroidSecureSessionStorage(
            enableMockTests
                ? SecureSessionEnvironment.localMtp
                : SecureSessionEnvironment.controlledLocal,
          ),
          origin: origin,
        ),
      );
      academicSession = session;
      ({int scope, int revision})? observedAcademicSession;
      if (academicEnabled) {
        session.addListener(() {
          final scope = session.authorizationContext;
          if (scope == observedAcademicSession) return;
          observedAcademicSession = scope;
          if (scope == null ||
              session.presentation.identity?.id != academicPhysicalActorId)
            return;
          session
              .readWithSession((bearer) async {
                final response = await transport.requestResponse(
                  'GET',
                  Uri.https(
                    localCoursesHost,
                    academicWriteAuthorizationRoute.path,
                  ),
                  bearer: bearer,
                );
                return parseAccountsEnvelope(
                  response.status,
                  response.payload,
                  AcademicWriteAuthorization.parse,
                );
              }, reportDependencyFailure: false)
              .then(
                (result) {
                  if (session.authorizationContext != scope) return;
                  if (result is AccountsSuccess<AcademicWriteAuthorization>) {
                    final data = result.data;
                    debugPrint(
                      'JMC_ACADEMIC actor=$academicPhysicalActorId '
                      'window_open=${data.expiresAt != null} '
                      'quiz_scopes=${data.quizIds.length} lesson_scopes=${data.lessonIds.length} '
                      'expires_at=${data.expiresAt} course_completion=false',
                    );
                  } else {
                    debugPrint('JMC_ACADEMIC authorization unavailable');
                  }
                },
                onError: (Object _) {
                  debugPrint('JMC_ACADEMIC authorization unavailable');
                },
              );
        });
      }
      final courses = controlledLocalCourses(
        stageA: stageA,
        session: session,
        request: transport.requestResponse,
      );
      final academicCourses = <int, LocalLearningRepository>{};
      final quiz = LocalQuizRepository(
        session: session,
        request: transport.requestResponse,
        attemptRoutesEnabled: enableQuiz,
        reviewRoutesEnabled: enableQuizReview,
        fullCurriculum: fullCurriculum,
        clearDraft: const AndroidQuizDraftStore().clear,
        invalidateLearning: courses.invalidateLearning,
      );
      if (enableQuiz &&
          const bool.fromEnvironment('JMC_LOCAL_QUIZ_READINESS')) {
        registerLocalQuizReadiness(quiz);
      }
      if (const bool.fromEnvironment('JMC_LOCAL_PROGRESS_READINESS')) {
        registerLocalProgressReadiness(
          courses,
          richReading ? transport.getProtectedReading : null,
        );
      }
      final mockRepository = enableMockTests
          ? MockTestRepository(
              session,
              (method, uri, bearer, body) async {
                final response = switch ((method, body)) {
                  ('GET', null) => await transport.requestResponse(
                    method,
                    uri,
                    bearer: bearer,
                  ),
                  ('POST', final String bytes) when mockWrites =>
                    await transport.postExactJsonResponse(
                      uri,
                      exactBody: bytes,
                      bearer: bearer,
                    ),
                  _ => throw const MockFailure(403, 'ACCESS_DENIED'),
                };
                debugPrint(
                  'JMC_LOCAL_MTP $method ${uri.path} HTTP=${response.status}',
                );
                return response;
              },
              mutationsEnabled: mockWrites,
              dynamicLocalDemo: true,
              clearTestDraft: (student, test) =>
                  AndroidMockDraftStorage(student, test).clear(),
            )
          : null;
      if (mockRepository != null && mockReadiness) {
        registerMockTestReadiness(mockRepository);
      }
      runApp(
        buildAuthenticatedApplication(
          localEnvironment: true,
          ConnectedLearner(
            accounts: accounts,
            googleAuthentication: GoogleOAuthConfiguration.local.bind(
              challenge: google?.challenge,
              exchange: google?.exchange,
            ),
            session: session,
            courses: enableMockTests ? null : courses,
            localQuiz: stageA || enableMockTests ? null : quiz,
            localStageACourses: stageA ? stageALocalCourses : const {},
            academicLearning: stageA
                ? (courseId) => stageALocalCourses.containsKey(courseId)
                      ? academicCourses.putIfAbsent(
                          courseId,
                          () =>
                              LocalLearningRepository.stageA(courses, courseId),
                        )
                      : null
                : academicEnabled
                ? (courseId) {
                    if (session.presentation.identity?.id !=
                            academicPhysicalActorId ||
                        !courses.hasRetainedEnrollment(courseId))
                      return null;
                    return academicCourses.putIfAbsent(
                      courseId,
                      () => LocalLearningRepository.academic(
                        courses,
                        courseId: courseId,
                        writesEnabled: enableQuiz,
                        quizFor: (quizId) => LocalQuizRepository(
                          session: session,
                          request: transport.requestResponse,
                          academic: true,
                          courseId: courseId,
                          quizId: quizId,
                          attemptRoutesEnabled: enableQuiz,
                          reviewRoutesEnabled: enableQuizReview,
                          fullCurriculum: true,
                          expiryDevelopmentEnabled: enableQuiz,
                          invalidateLearning: () {
                            courses.invalidateLearning();
                            courses.learning(force: true).ignore();
                          },
                        ),
                      ),
                    );
                  }
                : null,
            localServerCatalogue: catalogueFilters ? transport.get : null,
            mockTests: mockRepository,
            localLearning: stageA || enableMockTests
                ? null
                : LocalLearningRepository(
                    courses,
                    completionEnabled: completionEnabled,
                    videoEnabled: videoEnabled,
                    richReading: richReading
                        ? transport.getProtectedReading
                        : null,
                    fullCurriculum: fullCurriculum,
                  ),
            additionalLocalLearning: stageA || enableMockTests
                ? const []
                : [
                    LocalLearningRepository.progressAcceptance(
                      courses,
                      completionEnabled: completionEnabled,
                      richReading: richReading
                          ? transport.getProtectedReading
                          : null,
                      fullCurriculum: fullCurriculum,
                    ),
                  ],
            bootstrap: () async {
              try {
                await transport.verifyHttps();
              } on Exception catch (error) {
                if (enableMockTests) {
                  debugPrint(
                    'JMC_LOCAL_MTP HTTPS check failed: ${error.runtimeType}',
                  );
                }
                rethrow;
              }
              if (enableMockTests) {
                final probe = await transport.requestResponse(
                  'GET',
                  origin.replace(path: '/wp-json/jmc-mobile/v1/mock-tests'),
                  onResponse: (status, _) => debugPrint(
                    'JMC_LOCAL_MTP anonymous catalogue HTTP=$status',
                  ),
                );
                final result = parseAccountsEnvelope(
                  probe.status,
                  probe.payload,
                  (_) => null,
                );
                if (result is! AccountsApiFailure<Null> ||
                    result.status != 401 ||
                    result.wireCode != 'AUTH_REQUIRED') {
                  throw const FormatException(
                    'LocalWP MTP discovery did not return AUTH_REQUIRED.',
                  );
                }
              }
              final response = await accounts.send(
                AccountsEndpoints.bootstrap,
                const NoAccountsBody(),
              );
              return response is AccountsSuccess<BootstrapResponse>
                  ? response.data
                  : null;
            },
            validateIdentifier: accounts.validateIdentifier,
            acceptedLifecycle: acceptedLifecycle,
            accountMutationStudent: approvedLocalAccountMutationStudent,
            account1: !stageA && !enableMockTests,
            isDisposableAccount: accounts.isDisposableAccount,
            isProfileOnlyAccount: accounts.isGoogleProfileStudent,
          ),
        ),
      );
      return;
    }
    LocalCoursePage coursePage([
      FixtureSessionController? session,
    ]) => LocalCoursePage(
      entitlement: session == null
          ? null
          : (contract) => LocalEntitlementPanel(
              session: session,
              read: LocalCourseEntitlement(transport.requestResponse).read,
              paid: contract.details.data?.paid == true,
            ),
      client: LocalCourseClient(
        verifyHttps: transport.verifyHttps,
        get: transport.get,
        onResponse: (path, status, elapsed) => debugPrint(
          'JMC_LOCAL_COURSE path=$path HTTP=$status elapsed_ms=${elapsed.inMilliseconds}',
        ),
      ),
    );
    if (check == 'integration') {
      runApp(
        _buildLocalApplication(
          ControlledAccountsDemoPage(
            repository: ControlledAccountsRepository(
              transport.requestResponse,
              onStatus: (path, status) =>
                  debugPrint('JMC_LOCAL_ACCOUNTS path=$path HTTP=$status'),
            ),
            verifyHttps: transport.verifyHttps,
            openEntitlementCourse: coursePage,
            learningRepository: (session) => controlledLocalCourses(
              session: session,
              request: transport.requestResponse,
            ),
            protectedLearning: (repository) => LocalLearningRepository(
              repository,
              completionEnabled: completionEnabled,
            ),
            openCatalogue: (context, session) => LocalPublicCataloguePage(
              get: (uri, {onResponse}) => transport.get(
                uri,
                onResponse: (status, elapsed) =>
                    debugPrint('JMC_LOCAL_CATALOGUE HTTP=$status'),
              ),
              onSyntheticCourse: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(builder: (_) => coursePage(session)),
              ),
            ),
          ),
        ),
      );
      return;
    }
    if (check == 'accounts') {
      runApp(
        _buildLocalApplication(
          LocalAccountsPage(
            client: LocalAccountsClient(
              verifyHttps: () async {
                await transport.verifyHttps();
                debugPrint(
                  'JMC_LOCAL_ACCOUNTS HTTPS verified for $localCoursesHost via USB',
                );
              },
              get: transport.getResponse,
              onResponse: (path, status, elapsed) => debugPrint(
                'JMC_LOCAL_ACCOUNTS path=$path HTTP=$status elapsed_ms=${elapsed.inMilliseconds}',
              ),
            ),
          ),
        ),
      );
      return;
    }
    runApp(_buildLocalApplication(coursePage()));
  } on Object {
    runApp(
      _buildLocalApplication(
        const ResourcePage(
          title: 'Controlled local course',
          children: [
            Text(
              'The LocalWP public certificate could not be loaded. Launch with the local USB script.',
            ),
          ],
        ),
      ),
    );
  }
}

class LocalCoursePage extends StatefulWidget {
  const LocalCoursePage({super.key, required this.client, this.entitlement});

  final LocalCourseClient client;
  final Widget Function(CourseContractPresentation)? entitlement;

  @override
  State<LocalCoursePage> createState() => _LocalCoursePageState();
}

class _LocalCoursePageState extends State<LocalCoursePage> {
  Future<CourseContractPresentation>? _request;

  void _load() => setState(() {
    _request = widget.client.load()..ignore();
  });

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<CourseContractPresentation>(
    future: _request,
    builder: (context, snapshot) {
      if (snapshot.data case final contract?) {
        return CourseDetailsPage.local(
          contract: contract,
          fixtureAccess: widget.entitlement?.call(contract),
        );
      }
      return ResourcePage(
        title: 'Controlled local course',
        children: [
          const Text('Local synthetic course $localSyntheticCourseId'),
          if (_request == null)
            FilledButton(
              onPressed: _load,
              child: const Text('Check HTTPS and load course'),
            )
          else if (snapshot.connectionState != ConnectionState.done)
            const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Checking HTTPS and loading the local course',
              ),
            )
          else if (snapshot.error case LocalHttpsUnavailable(:final message))
            RecoveryStatus(
              message: message,
              retryLabel: 'Retry HTTPS check',
              onRetry: _load,
            )
          else
            const Text('The local course could not be loaded.'),
        ],
      );
    },
  );
}
