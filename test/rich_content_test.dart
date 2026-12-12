import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/shared/rich_content.dart';

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQAB'
  'DQottAAAAABJRU5ErkJggg==',
);

const _table = '''
<table><caption>मीडिया के स्रोत</caption><thead><tr>
<th>स्रोत</th><th>Type</th><th>Example</th>
</tr></thead><tbody><tr><td>समाचार</td><td>Print</td><td>Newspaper</td></tr>
</tbody></table>
''';

void main() {
  test('validates HTTPS destinations and strips unsafe metadata markup', () {
    const unsafe = [
      'javascript:alert(1)',
      'data:text/html,no',
      'file:///tmp/content',
      '//jmcstudyhub.com/path',
      'https://user@jmcstudyhub.com/',
      'https://127.0.0.1/',
      'https://route.internal/',
      'https://jmcstudyhub.com:123/',
      'https://jmcstudyhub.com\\@other.example/',
    ];
    for (final target in unsafe) {
      expect(safeRichContentLink(target), isNull, reason: target);
    }
    expect(
      safeRichContentLink(
        '/लेख',
        base: Uri.https('jmcstudyhub.com', '/article'),
      ),
      Uri.https('jmcstudyhub.com', '/लेख'),
    );
    expect(
      richContentPlainText(
        '<p>हिन्दी &amp; English</p><script>omit</script><form>omit</form><p>पढ़ें</p>',
      ),
      'हिन्दी & English पढ़ें',
    );
  });

  testWidgets(
    'renders Hindi, emphasis, ordered and nested lists, and scrollable table',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 750));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RichContent(
                markup:
                    '''
        <h2>पत्रकारिता</h2>
        <p>यह <strong>महत्वपूर्ण</strong> है। <em>English emphasis</em></p>
        <ol start="3"><li>प्रथम बिंदु<ul><li>उप बिंदु</li></ul></li></ol>
        $_table
      ''',
              ),
            ),
          ),
        ),
      );
      expect(find.text('पत्रकारिता'), findsOneWidget);
      expect(find.textContaining('महत्वपूर्ण'), findsOneWidget);
      final paragraph = tester.widget<Text>(find.textContaining('महत्वपूर्ण'));
      final nodes = (paragraph.textSpan! as TextSpan).children!
          .whereType<TextSpan>();
      expect(
        nodes.any((span) => span.style?.fontWeight == FontWeight.bold),
        isTrue,
      );
      expect(
        nodes.any((span) => span.style?.fontStyle == FontStyle.italic),
        isTrue,
      );
      expect(find.text('3.'), findsOneWidget);
      expect(find.text('•'), findsOneWidget);
      expect(find.text('उप बिंदु'), findsOneWidget);
      expect(find.text('समाचार'), findsOneWidget);
      final horizontal = find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal,
      );
      expect(horizontal, findsOneWidget);
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: horizontal, matching: find.byType(Scrollable)),
      );
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      await tester.drag(horizontal, const Offset(-220, 0));
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, greaterThan(0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'blocked markup loads no resources and only a user tap opens a validated link',
    (tester) async {
      final links = <Uri>[];
      final images = <Uri>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RichContent(
              base: Uri.https('jmcstudyhub.com', '/article/'),
              markup: '''
          <script>secret script</script><style>secret style</style>
          <iframe src="https://example.com/embed">secret frame</iframe>
          <form><p>secret form</p><input type="password"></form>
          <svg><script>secret svg</script></svg>
          <object><p>secret object</p></object>
          <p><a href="javascript:alert(1)">Unsafe link</a></p>
          <p><a href="/public" onclick="alert(1)">Safe link</a></p>
          <img src="https://outside.example/track.png" alt="External image">
          <img src="data:image/png;base64,AAAA" alt="Embedded image">
        ''',
              imageUrl: (url) => url.host == 'jmcstudyhub.com' ? url : null,
              loadImage: (url) async {
                images.add(url);
                return _pixel;
              },
              openLink: (url) async => links.add(url),
            ),
          ),
        ),
      );
      expect(find.textContaining('secret'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(images, isEmpty);
      await tester.tapAt(
        tester.getTopLeft(find.text('Unsafe link')) + const Offset(12, 10),
      );
      await tester.pump();
      expect(links, isEmpty);
      await tester.tapAt(
        tester.getTopLeft(find.text('Safe link')) + const Offset(12, 10),
      );
      await tester.pump();
      expect(links, [Uri.https('jmcstudyhub.com', '/public')]);
    },
  );

  testWidgets(
    'fixture with 15 tables and 12 images supports loading, zoom and return',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final requests = <Uri>[];
      final markup = List.generate(
        15,
        (index) =>
            '''
      $_table
      ${index >= 12 ? '' : '''
        <figure><img src="/wp-content/uploads/image-$index.png"
          width="640" height="400" alt="चित्र $index" />
          <figcaption>चित्र का विवरण $index</figcaption></figure>
      '''}
    ''',
      ).join();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RichContent(
                markup: markup,
                base: Uri.https('jmcstudyhub.com', '/article/'),
                imageUrl: (url) => url,
                loadImage: (url) async {
                  requests.add(url);
                  return _pixel;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Table), findsNWidgets(15));
      expect(find.byType(RichContentImage), findsNWidgets(12));
      expect(requests.toSet(), hasLength(12));
      await tester.tap(find.byType(RichContentImage).first);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(requests, hasLength(12));
      expect(tester.takeException(), isNull);
    },
  );
}
