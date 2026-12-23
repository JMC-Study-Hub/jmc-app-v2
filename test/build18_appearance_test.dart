// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/main.dart' show buildJmcApplication;
import 'package:jmc_app_v2/shared/appearance.dart';
import 'package:jmc_app_v2/features/mock_tests/mock_test_pages.dart';

import 'mock_test_pro_test.dart' show MockServer;

void main() {
  const channel = MethodChannel('jmc/secure_session');

  testWidgets(
    'appearance persists and switching preserves a running examination',
    (tester) async {
      String? mode;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'appearanceRead') return mode;
        if (call.method == 'appearanceWrite') {
          mode = (call.arguments as Map)['mode'] as String;
          return null;
        }
        throw MissingPluginException();
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final server = MockServer();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      await flow.open(resume: false);
      final calls = server.calls.length;
      final exam = MockExamPage(
        flow: flow,
        key: const ValueKey('running exam'),
      );
      final home = Scaffold(
        body: Column(
          children: [
            const AppearanceSettings(),
            Expanded(child: exam),
          ],
        ),
      );
      await tester.pumpWidget(buildJmcApplication(home));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byWidget(exam))).brightness,
        Brightness.light,
      );
      final examState = tester.state(find.byWidget(exam));
      final attempt = flow.state;
      await tester.tap(find.byType(DropdownButton<ThemeMode>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark').last);
      await tester.pumpAndSettle();
      expect(mode, 'dark');
      expect(
        Theme.of(tester.element(find.byWidget(exam))).brightness,
        Brightness.dark,
      );
      expect(tester.state(find.byWidget(exam)), same(examState));
      expect(flow.state, same(attempt));
      expect(server.calls.length, calls);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      flow.dispose();
      await tester.pumpWidget(
        buildJmcApplication(const Scaffold(body: AppearanceSettings())),
      );
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(AppearanceSettings))).brightness,
        Brightness.dark,
      );
    },
  );
}
