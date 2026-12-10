import 'package:flutter/foundation.dart' show kDebugMode;

enum CatalogueSource { cached, fixture, controlledLive, controlledDynamic }

class AppConfig {
  const AppConfig(this.catalogueSource);

  factory AppConfig.fromEnvironment() {
    if (!kDebugMode) return const AppConfig(CatalogueSource.cached);
    const source = String.fromEnvironment(
      'CATALOGUE_SOURCE',
      defaultValue: 'cached',
    );
    return switch (source) {
      'cached' => const AppConfig(CatalogueSource.cached),
      'fixture' => const AppConfig(CatalogueSource.fixture),
      'controlled_live' => const AppConfig(CatalogueSource.controlledLive),
      'controlled_dynamic' => const AppConfig(
        CatalogueSource.controlledDynamic,
      ),
      _ => throw ArgumentError.value(source, 'CATALOGUE_SOURCE'),
    };
  }

  static final productionCatalogueUri = Uri.https(
    'jmcstudyhub.com',
    '/wp-json/tutor/v1/courses',
    {'paged': '1'},
  );

  final CatalogueSource catalogueSource;
}
