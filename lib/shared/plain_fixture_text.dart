import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

/// Converts simple fixture markup to inert text, preserving paragraphs.
String? plainFixtureText(String source, {bool localReading = false}) {
  final fragment = html.parseFragment(source);
  final supported = {
    'p',
    'em',
    'strong',
    'b',
    'i',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    if (localReading) ...{
      'br',
      'u',
      's',
      'ul',
      'ol',
      'li',
      'blockquote',
      'table',
      'thead',
      'tbody',
      'tr',
      'th',
      'td',
      'code',
      'pre',
      'span',
      'div',
      'hr',
    },
  };
  if (fragment
      .querySelectorAll('*')
      .any(
        (element) =>
            !supported.contains(element.localName) ||
            element.attributes.isNotEmpty,
      )) {
    return null;
  }
  final text = fragment.nodes
      .where((node) => node is dom.Text || node is dom.Element)
      .map(
        (node) => (localReading ? _readingText(node) : node.text ?? '').trim(),
      )
      .where((part) => part.isNotEmpty)
      .join('\n\n');
  return text.isEmpty ? null : text;
}

String _readingText(dom.Node node) {
  if (node is dom.Text) return node.data;
  if (node is! dom.Element) return '';
  final text = node.nodes.map(_readingText).join();
  return switch (node.localName) {
    'br' || 'hr' => '\n',
    'li' => '• $text\n',
    'p' || 'div' || 'tr' || 'blockquote' => '$text\n',
    'td' || 'th' => '$text ',
    _ => text,
  };
}
