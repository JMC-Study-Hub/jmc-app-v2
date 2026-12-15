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
import 'features/courses_repository/local_quiz_repository.dart';
import 'features/courses_repository/local_progress_readiness.dart';
import 'main.dart' show buildJmcApplication;
import 'main_authenticated.dart' show buildAuthenticatedApplication;
import 'shared/debug_local_https_transport.dart';
import 'shared/recovery_status.dart';

// Controlled LocalWP handoffs. Runtime bootstrap still controls access.
const _acceptedLifecycle = {
  AccountLifecycle.registration,
  AccountLifecycle.passwordRecovery,
  AccountLifecycle.profile,
  AccountLifecycle.passwordChange,
};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode) {
    runApp(
      buildJmcApplication(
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
    final authorizedPaths = switch (check) {
      'accounts' => LocalAccountsClient.authorizedPaths,
      'courses' => LocalCourseClient.authorizedPaths,
      'integration' => LocalCourseClient.authorizedPaths,
      'unified' => const <String>{},
      _ => throw ArgumentError('Unknown controlled local check.'),
    };
    final asset = await rootBundle.load('jmc-dev-local-public.der');
    final transport = DebugLocalHttpsTransport(
      certificate: asset.buffer.asUint8List(
        asset.offsetInBytes,
        asset.lengthInBytes,
      ),
      authorizedPaths: authorizedPaths,
      richReadingEnabled: check == 'unified' && richReading,
      authorizedRoutes: check == 'integration' || check == 'unified'
          ? {
              ...ControlledAccountsRepository.routesFor(
                check == 'unified' ? _acceptedLifecycle : const {},
              ),
              LocalPublicCataloguePage.route,
              LocalCourseEntitlement.route,
              if (check == 'unified') LocalQuizRepository.overviewRoute,
              ...localProtectedLearningRoutes(
                completion: completionEnabled,
                video: check == 'unified' && videoEnabled,
                progressAcceptance: check == 'unified',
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
        transport.requestResponse,
        acceptedLifecycle: _acceptedLifecycle,
      );
      final origin = Uri.https(localCoursesHost);
      final session = FixtureSessionController(
        repository: accounts,
        clock: DateTime.now,
        persistence: (
          storage: const AndroidSecureSessionStorage(
            SecureSessionEnvironment.controlledLocal,
          ),
          origin: origin,
        ),
      );
      final courses = controlledLocalCourses(
        session: session,
        request: transport.requestResponse,
      );
      if (const bool.fromEnvironment('JMC_LOCAL_PROGRESS_READINESS')) {
        registerLocalProgressReadiness(
          courses,
          richReading ? transport.getProtectedReading : null,
        );
      }
      runApp(
        buildAuthenticatedApplication(
          ConnectedLearner(
            accounts: accounts,
            session: session,
            courses: courses,
            localQuiz: LocalQuizRepository(
              session: session,
              request: transport.requestResponse,
            ),
            localLearning: LocalLearningRepository(
              courses,
              completionEnabled: completionEnabled,
              videoEnabled: videoEnabled,
              richReading: richReading ? transport.getProtectedReading : null,
            ),
            additionalLocalLearning: [
              LocalLearningRepository.progressAcceptance(
                courses,
                completionEnabled: completionEnabled,
                richReading: richReading ? transport.getProtectedReading : null,
              ),
            ],
            bootstrap: () async {
              await transport.verifyHttps();
              final response = await accounts.send(
                AccountsEndpoints.bootstrap,
                const NoAccountsBody(),
              );
              return response is AccountsSuccess<BootstrapResponse>
                  ? response.data
                  : null;
            },
            validateIdentifier: accounts.validateIdentifier,
            acceptedLifecycle: _acceptedLifecycle,
            accountMutationStudent: approvedLocalAccountMutationStudent,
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
        buildJmcApplication(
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
        buildJmcApplication(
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
    runApp(buildJmcApplication(coursePage()));
  } on Object {
    runApp(
      buildJmcApplication(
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
