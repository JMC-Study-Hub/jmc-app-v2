import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'features/accounts_session/android_secure_session_storage.dart';
import 'features/accounts_session/connected_learner.dart';
import 'features/catalogue/cached_catalogue_repository.dart';
import 'features/catalogue/catalogue_storage.dart';
import 'features/catalogue/connected_guest_catalogue_repository.dart';
import 'features/catalogue/course_thumbnail.dart';
import 'features/catalogue/guest_thumbnail_cache.dart';
import 'features/catalogue/public_course_details_repository.dart';
import 'features/remote_demo/remote_demo_backend.dart';
import 'features/student_resources/article_repository.dart';
import 'main.dart' show JmcApp;

void main() {
  const designatedPreview = bool.fromEnvironment('JMC_AUTH_DESIGNATED_PREVIEW');
  final backend = RemoteDemoBackend(
    suppliedBase: const String.fromEnvironment('JMC_AUTH_API_BASE'),
    approvedBase: const String.fromEnvironment('JMC_APPROVED_AUTH_API_BASE'),
    designatedPreview: designatedPreview,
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
  runApp(
    buildAuthenticatedApplication(
      ConnectedLearner(
        accounts: backend,
        validateIdentifier: designatedPreview
            ? backend.validatePreviewIdentifier
            : null,
        openPreviewTerms: designatedPreview ? _openPreviewTerms : null,
        session: backend.session,
        courses: backend.courses,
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

Widget buildAuthenticatedApplication(ConnectedLearner learner) {
  final catalogue = ConnectedGuestCatalogueRepository(
    storage: FileCatalogueStorage.guestDemo(),
    offlineCatalogue: CachedCatalogueRepository.bundled(),
  );
  return CourseThumbnailScope(
    cache: GuestThumbnailCache(directory: FileCatalogueStorage.guestDirectory),
    child: JmcApp.guestDemo(
      repository: catalogue,
      articles: ArticleRepository.production(),
      publicCourseDetails: PublicCourseDetailsRepository(
        catalogue: catalogue,
        directory: FileCatalogueStorage.guestDirectory,
      ),
      connectedLearner: learner,
    ),
  );
}
