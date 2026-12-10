import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/catalogue/course_contract_presentation.dart';
import 'package:jmc_app_v2/features/catalogue/local_course_client.dart';
import 'package:jmc_app_v2/main_local_courses.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

const _detailsPath = '/wp-json/jmc-mobile/v1/courses/26539';
const _outlinePath = '$_detailsPath/public-outline';

const _detailsResponse = {
  'success': true,
  'meta': {'request_id': 'sample-details'},
  'data': {
    'id': 26539,
    'title': 'Sample local course',
    'slug': 'sample-local-course',
    'thumbnail_url': null,
    'categories': <Object>[],
    'tags': <Object>[],
    'pricing': {
      'type': 'paid',
      'currency': 'INR',
      'regular_price': '549',
      'effective_price': '549',
      'sale_price': null,
      'basis': 'native_catalogue_not_checkout',
    },
    'description_html': '<p>Local &amp; synthetic description.</p>',
    'previews': <Object>[],
  },
};

const _outlineResponse = {
  'success': true,
  'meta': {'request_id': 'sample-outline'},
  'data': {
    'course_id': 26539,
    'access_mode': 'outline_only',
    'topics': [
      {
        'id': 100,
        'title': 'Sample topic',
        'items': [
          {'id': 101, 'title': 'Sample outline lesson', 'type': 'lesson'},
        ],
      },
    ],
  },
};

void main() {
  testWidgets('trusted HTTPS gates the exact local GETs and public SCR-05', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final probe = Completer<void>();
    final urls = <Uri>[];
    final statuses = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: LocalCoursePage(
          client: LocalCourseClient(
            verifyHttps: () => probe.future,
            get: (uri, {onResponse}) async {
              urls.add(uri);
              onResponse?.call(200, Duration.zero);
              return uri.path == _detailsPath
                  ? _detailsResponse
                  : _outlineResponse;
            },
            onResponse: (_, status, _) => statuses.add(status),
          ),
        ),
      ),
    );
    expect(urls, isEmpty);
    await tester.tap(find.text('Check HTTPS and load course'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(urls, isEmpty);
    probe.complete();
    await tester.pumpAndSettle();

    expect(urls, [
      Uri.parse('https://jmc-dev.local$_detailsPath'),
      Uri.parse('https://jmc-dev.local$_outlinePath'),
    ]);
    expect(statuses, [200, 200]);
    expect(find.text('Sample local course'), findsOneWidget);
    expect(find.text('Local & synthetic description.'), findsOneWidget);
    expect(
      find.text('You can purchase this course on our website.'),
      findsOneWidget,
    );
    expect(find.textContaining('549'), findsNothing);
    expect(
      tester
          .widget<ListTile>(
            find.widgetWithText(ListTile, 'Sample outline lesson'),
          )
          .onTap,
      isNull,
    );
    expect(find.text('Check HTTPS and load course'), findsNothing);
  });

  testWidgets('DNS and TLS failures never dispatch a Courses request', (
    tester,
  ) async {
    var probes = 0;
    var gets = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LocalCoursePage(
          client: LocalCourseClient(
            verifyHttps: () async {
              if (++probes == 1) throw const SocketException('Unknown host');
              throw const HandshakeException('Untrusted certificate');
            },
            get: (_, {onResponse}) async {
              gets++;
              return null;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Check HTTPS and load course'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not resolve or connect'), findsOneWidget);
    await tester.tap(find.text('Retry HTTPS check'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Trusted HTTPS could not be established'),
      findsOneWidget,
    );
    expect(gets, 0);
  });

  test(
    'malformed, HTTP unavailable and connection errors remain separate',
    () async {
      final unavailable = await LocalCourseClient(
        verifyHttps: () async {},
        get: (uri, {onResponse}) async {
          if (uri.path == _detailsPath) {
            throw JsonHttpException(503, uri: uri);
          }
          return {
            ..._outlineResponse,
            'data': {
              ...(_outlineResponse['data']! as Map<String, Object>),
              'course_id': 99,
            },
          };
        },
      ).load();
      expect(unavailable.details.state, CourseFixtureState.unavailable);
      expect(unavailable.outline.state, CourseFixtureState.invalid);

      final partial = await LocalCourseClient(
        verifyHttps: () async {},
        get: (uri, {onResponse}) async {
          if (uri.path == _outlinePath) throw const SocketException('Offline');
          return _detailsResponse;
        },
      ).load();
      expect(partial.details.data?.title, 'Sample local course');
      expect(partial.outline.state, CourseFixtureState.connectionFailure);
    },
  );
}
