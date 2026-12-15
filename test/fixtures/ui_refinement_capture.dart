import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/shared/jmc_theme.dart';

const captureUiRefinements = bool.fromEnvironment('JMC_CAPTURE_UI');
const _boundary = ValueKey('ui-refinement-capture');
Future<void>? _fontLoad;

Future<ThemeData> refinementTheme(WidgetTester tester) async {
  final theme = jmcTheme(reduceMotion: true);
  if (!captureUiRefinements) return theme;
  await tester.runAsync(() => _fontLoad ??= _loadFonts());
  return theme.copyWith(
    textTheme: theme.textTheme.apply(
      fontFamily: 'Roboto',
      fontFamilyFallback: const ['Noto Sans Devanagari'],
    ),
  );
}

Future<void> _loadFonts() async {
  for (final (family, file) in [
    ('Roboto', 'Roboto-Regular.ttf'),
    ('Noto Sans Devanagari', 'NotoSansDevanagari-VF.ttf'),
    ('MaterialIcons', 'MaterialIcons-Regular.otf'),
  ]) {
    final bytes = File('build/task94-final/fonts/$file').readAsBytesSync();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

Widget refinementCapture(Widget child) =>
    RepaintBoundary(key: _boundary, child: child);

Future<void> captureRefinement(WidgetTester tester, String filename) async {
  if (!captureUiRefinements) return;
  await tester.runAsync(() async {
    final surface = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_boundary),
    );
    final image = await surface.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File(
      'build/ui-refinement/$filename.png',
    ).writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}
