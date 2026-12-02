import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

/// Converts simple fixture markup to inert text, preserving paragraphs.
String? plainFixtureText(String source) {
  final fragment = html.parseFragment(source);
  const supported = {'p', 'em', 'strong', 'b', 'i'};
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
      .map((node) => node.text?.trim() ?? '')
      .where((part) => part.isNotEmpty)
      .join('\n\n');
  return text.isEmpty ? null : text;
}
