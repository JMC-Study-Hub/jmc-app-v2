// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/main.dart';

void main() {
  testWidgets(
    'Android environment label is confined to LocalWP and persists across routes',
    (tester) async {
      final home = Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => const Scaffold(body: Text('Next page')),
              ),
            ),
            child: const Text('Open page'),
          ),
        ),
      );
      await tester.pumpWidget(buildJmcApplication(home));
      expect(find.text('LOCALWP'), findsNothing);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).title,
        'JMC Study Hub',
      );
      await tester.pumpWidget(
        buildJmcApplication(home, localEnvironment: true),
      );
      expect(find.text('LOCALWP'), findsOneWidget);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).title,
        'JMC LocalWP',
      );
      await tester.tap(find.text('Open page'));
      await tester.pumpAndSettle();
      expect(find.text('Next page'), findsOneWidget);
      expect(find.text('LOCALWP'), findsOneWidget);
    },
  );
}
