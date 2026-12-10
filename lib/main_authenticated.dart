// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'features/accounts_session/connected_learner.dart';
import 'features/catalogue/cached_catalogue_repository.dart';
import 'features/catalogue/catalogue_storage.dart';
import 'features/catalogue/connected_guest_catalogue_repository.dart';
import 'features/catalogue/course_thumbnail.dart';
import 'features/catalogue/guest_thumbnail_cache.dart';
import 'features/catalogue/public_course_details_repository.dart';
import 'features/remote_demo/remote_demo_backend.dart';
import 'main.dart' show JmcApp;

void main() {
  final backend = RemoteDemoBackend(
    suppliedBase: const String.fromEnvironment('JMC_AUTH_API_BASE'),
    approvedBase: const String.fromEnvironment('JMC_APPROVED_AUTH_API_BASE'),
  );
  runApp(
    buildAuthenticatedApplication(
      ConnectedLearner(
        accounts: backend,
        session: backend.session,
        courses: backend.courses,
        bootstrap: () async {
          await backend.check();
          return backend.verifiedBootstrap;
        },
      ),
    ),
  );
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
      publicCourseDetails: PublicCourseDetailsRepository(
        catalogue: catalogue,
        directory: FileCatalogueStorage.guestDirectory,
      ),
      connectedLearner: learner,
    ),
  );
}
