// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'features/catalogue/cached_catalogue_repository.dart';
import 'features/catalogue/catalogue_storage.dart';
import 'features/catalogue/connected_guest_catalogue_repository.dart';
import 'features/catalogue/course_thumbnail.dart';
import 'features/catalogue/guest_thumbnail_cache.dart';
import 'features/catalogue/public_course_details_repository.dart';
import 'features/student_resources/article_repository.dart';
import 'main.dart' show ApplicationStartup, JmcApp;

void main() => runApp(
  CourseThumbnailScope(
    cache: GuestThumbnailCache(directory: FileCatalogueStorage.guestDirectory),
    child: ApplicationStartup(
      guestDemo: true,
      initialize: () async {
        final catalogue = ConnectedGuestCatalogueRepository(
          storage: FileCatalogueStorage.guestDemo(),
          offlineCatalogue: CachedCatalogueRepository.bundled(),
        );
        await catalogue.start();
        return JmcApp.guestDemo(
          repository: catalogue,
          articles: ArticleRepository.production(),
          publicCourseDetails: PublicCourseDetailsRepository(
            catalogue: catalogue,
            directory: FileCatalogueStorage.guestDirectory,
          ),
        );
      },
    ),
  ),
);
