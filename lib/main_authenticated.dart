import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:convert';

import 'features/accounts_session/android_secure_session_storage.dart';
import 'features/accounts_session/connected_learner.dart';
import 'features/auth/google_authentication.dart';
import 'features/catalogue/cached_catalogue_repository.dart';
import 'features/catalogue/catalogue_storage.dart';
import 'features/catalogue/connected_guest_catalogue_repository.dart';
import 'features/catalogue/course_thumbnail.dart';
import 'features/catalogue/guest_thumbnail_cache.dart';
import 'features/catalogue/public_course_details_repository.dart';
import 'features/remote_demo/remote_demo_backend.dart';
import 'features/mock_tests/mock_test_repository.dart';
import 'features/mock_tests/mock_draft_storage.dart';
import 'features/student_resources/article_repository.dart';
import 'main.dart' show ApplicationStartup, JmcApp;
import 'shared/json_client.dart';

Future<void> main() async {
  const designatedPreview = bool.fromEnvironment('JMC_AUTH_DESIGNATED_PREVIEW');
  const stakeholderProfileRead =
      designatedPreview && bool.fromEnvironment('JMC_AUTH_PROFILE_READ');
  const videoPilotBuild =
      kDebugMode &&
      bool.fromEnvironment('JMC_AUTH_PILOT_INSTALL') &&
      bool.fromEnvironment('JMC_AUTH_VIDEO_PILOT');
  const standaloneVideo =
      kReleaseMode &&
      designatedPreview &&
      bool.fromEnvironment('JMC_AUTH_STANDALONE_VIDEO');
  final enableVideo =
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      (standaloneVideo || (videoPilotBuild && await _videoPilotArmed()));
  const googleConfigured =
      designatedPreview &&
      bool.hasEnvironment('JMC_AUTH_GOOGLE_SERVER_CLIENT_ID');
  final enableGoogle =
      googleConfigured &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      GoogleOAuthConfiguration.stakeholder.isConfigured;
  final backend = RemoteDemoBackend(
    suppliedBase: const String.fromEnvironment('JMC_AUTH_API_BASE'),
    approvedBase: const String.fromEnvironment('JMC_APPROVED_AUTH_API_BASE'),
    designatedPreview: designatedPreview,
    enableStakeholderProfileRead: stakeholderProfileRead,
    productionAccounts: designatedPreview,
    enableProductionGoogle: enableGoogle,
    enableStageARead: const bool.fromEnvironment('JMC_AUTH_STAGE_A_READ'),
    enableGeneralAcademic: const bool.fromEnvironment(
      'JMC_AUTH_GENERAL_ACADEMIC',
    ),
    enableProductionVideoPilot: enableVideo,
    enableProductionRichReading: const bool.fromEnvironment(
      'JMC_AUTH_RICH_PILOT',
    ),
    learningFlags: const RemoteLearningFlags(
      listing: String.fromEnvironment('JMC_AUTH_LEARNING_FLAG'),
      reading: String.fromEnvironment('JMC_AUTH_READING_FLAG'),
      progress: String.fromEnvironment(
        'JMC_AUTH_PROGRESS_FLAG',
        defaultValue: String.fromEnvironment('JMC_AUTH_COMPLETION_STATUS_FLAG'),
      ),
      lessonCompletion: String.fromEnvironment(
        'JMC_AUTH_LESSON_COMPLETION_FLAG',
      ),
      courseCompletion: String.fromEnvironment(
        'JMC_AUTH_COURSE_COMPLETION_FLAG',
      ),
    ),
    sessionStorage: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? const AndroidSecureSessionStorage(
            SecureSessionEnvironment.remoteAuthenticated,
          )
        : null,
  );
  final google = enableGoogle
      ? GoogleAccountsAdapter(backend, production: true)
      : null;
  const mtp = bool.fromEnvironment('JMC_AUTH_PRODUCTION_MTP');
  final mockTests =
      mtp &&
          designatedPreview &&
          backend.canCheck &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android
      ? MockTestRepository(
          backend.session,
          (method, uri, bearer, bytes) {
            const client = JsonClient();
            return bytes == null
                ? client.requestResponse(method, uri, bearer: bearer)
                : client.postExactJsonResponse(
                    uri,
                    bytes: utf8.encode(bytes),
                    bearer: bearer,
                  );
          },
          production: true,
          mutationsEnabled: true,
          clearTestDraft: (student, test) =>
              AndroidMockDraftStorage(student, test, production: true).clear(),
        )
      : null;
  runApp(
    buildAuthenticatedApplication(
      ConnectedLearner(
        accounts: backend,
        googleAuthentication: GoogleOAuthConfiguration.stakeholder.bind(
          challenge: google?.challenge,
          exchange: google?.exchange,
        ),
        readOnlyProfile: stakeholderProfileRead,
        productionAccounts: designatedPreview,
        acceptedLifecycle: designatedPreview
            ? RemoteDemoBackend.productionLifecycle
            : const {},
        openPreviewTerms: designatedPreview ? _openPreviewTerms : null,
        session: backend.session,
        courses: backend.courses,
        mockTests: mockTests,
        remoteLearning: backend.learningFor,
        remoteMyLearningAvailable: () => backend.myLearningAvailable,
        capabilityChanges: backend,
        bootstrap: () async {
          await backend.check();
          return backend.verifiedBootstrap;
        },
      ),
    ),
  );
}

Future<bool> _videoPilotArmed() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    return await const MethodChannel(
          'jmc/video_pilot',
        ).invokeMethod<bool>('isArmed') ==
        true;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

Future<bool> _openPreviewTerms() async {
  try {
    return await const MethodChannel(
          'jmc/preview_legal',
        ).invokeMethod<bool>('openTerms') ==
        true;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

Widget buildAuthenticatedApplication(
  ConnectedLearner learner, {
  bool localEnvironment = false,
}) {
  return CourseThumbnailScope(
    cache: GuestThumbnailCache(directory: FileCatalogueStorage.guestDirectory),
    child: ApplicationStartup(
      localEnvironment: localEnvironment,
      initialize: () async {
        final catalogue = ConnectedGuestCatalogueRepository(
          storage: FileCatalogueStorage.guestDemo(),
          offlineCatalogue: CachedCatalogueRepository.bundled(),
          enableProductionDiscovery: !localEnvironment,
        );
        if (localEnvironment) await catalogue.start();
        return JmcApp.guestDemo(
          repository: catalogue,
          articles: ArticleRepository.production(),
          publicCourseDetails: PublicCourseDetailsRepository(
            catalogue: catalogue,
            directory: FileCatalogueStorage.guestDirectory,
          ),
          connectedLearner: learner,
        );
      },
    ),
  );
}
