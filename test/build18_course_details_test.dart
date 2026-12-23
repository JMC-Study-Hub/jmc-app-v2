import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_metadata.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_page.dart';
import 'package:jmc_app_v2/features/catalogue/public_course_details_repository.dart';
import 'package:jmc_app_v2/features/catalogue/wordpress_course_description.dart';
import 'package:jmc_app_v2/shared/recovery_status.dart';

void main() {
  testWidgets(
    'course actions wait for the first details snapshot and retry preserves them',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final course = Course.fromJson({
        'ID': 8,
        'post_title': 'Fixture course',
        'post_name': 'fixture',
      });
      final native = Completer<CourseDetailsMetadata?>();
      final wordpress = Completer<WordPressCourseDescription?>();
      final retry = Completer<CourseDetailsMetadata?>();
      var attempts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: CourseDetailsPage(
            course: course,
            guestDemo: true,
            nativeMetadata: native.future,
            wordpressDescription: wordpress.future,
            fixtureAccess: FilledButton(
              onPressed: () {},
              child: const Text('Open Curriculum'),
            ),
            reloadDetails: () {
              attempts++;
              return (native: retry.future, description: Future.value(null));
            },
          ),
        ),
      );
      expect(find.byType(LoadingPulse), findsWidgets);
      expect(find.text('Open Curriculum'), findsNothing);
      wordpress.complete(null);
      await tester.pump();
      expect(find.text('Open Curriculum'), findsNothing);
      native.completeError(const PublicCourseDetailsUnavailable());
      await tester.pumpAndSettle();
      expect(find.text('Open Curriculum'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(attempts, 1);
      expect(find.text('Open Curriculum'), findsOneWidget);
      retry.complete(
        CourseDetailsMetadata(duration: '30 min', level: 'Beginner'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Open Curriculum'), findsOneWidget);
      expect(find.byType(LoadingPulse), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
