enum CatalogueSource { fixture, controlledLive }

class AppConfig {
  const AppConfig(this.catalogueSource);

  factory AppConfig.fromEnvironment() {
    const source = String.fromEnvironment(
      'CATALOGUE_SOURCE',
      defaultValue: 'fixture',
    );
    return switch (source) {
      'fixture' => const AppConfig(CatalogueSource.fixture),
      'controlled_live' => const AppConfig(CatalogueSource.controlledLive),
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
