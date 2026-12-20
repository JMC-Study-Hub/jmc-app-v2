import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../../shared/protected_reading_format.dart'
    show protectedReadingLocalHost;

typedef LegalRun = ({String text, Uri? destination});

final class InvalidLegalNotice implements Exception {
  const InvalidLegalNotice();
}

/// Accept the native snapshot as labelled text only. No HTML view, fetches,
/// scriptable attributes, form controls or navigation to an arbitrary origin.
List<LegalRun> googleLegalNotice(String source, {bool production = false}) {
  const invalid = InvalidLegalNotice();
  final parser = html.HtmlParser(source);
  final fragment = parser.parseFragment();
  if (parser.errors.isNotEmpty) throw invalid;
  final runs = <LegalRun>[];
  void visit(dom.Node node, int depth, [Uri? link]) {
    if (depth > 16) throw invalid;
    if (node is dom.Text) {
      final value = node.data.replaceAll(RegExp(r'\s+'), ' ');
      runs.add((text: value, destination: link));
      return;
    }
    if (node is! dom.Element) throw invalid;
    final tag = node.localName;
    if (tag == 'a') {
      if (link != null ||
          node.attributes.keys.any(
            (k) => !const {'href', 'target', 'rel', 'title'}.contains(k),
          ))
        throw invalid;
      final raw = node.attributes['href'] ?? '';
      final uri = Uri.tryParse(raw);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host !=
              (production ? 'jmcstudyhub.com' : protectedReadingLocalHost) ||
          uri.port != 443 ||
          uri.userInfo.isNotEmpty ||
          raw.contains('@') ||
          RegExp(r'[{}]|%7b|%7d', caseSensitive: false).hasMatch(raw) ||
          RegExp(r'[\s\\\x00-\x1f]').hasMatch(raw) ||
          uri.path.isEmpty ||
          uri.path == '/' ||
          !RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(node.text))
        throw invalid;
      link = uri;
    } else if (!const {
          'strong',
          'em',
          'b',
          'i',
          'span',
          'p',
          'br',
        }.contains(tag) ||
        node.attributes.isNotEmpty) {
      throw invalid;
    }
    for (final child in node.nodes) {
      visit(child, depth + 1, link);
    }
    if (tag == 'br' || tag == 'p') runs.add((text: '\n', destination: null));
  }

  for (final child in fragment.nodes) {
    visit(child, 0);
  }
  final label = runs.map((r) => r.text).join();
  if (!RegExp(r'\p{L}', unicode: true).hasMatch(label) ||
      RegExp(
        r'[{}<>]|https?://|www\.|[\u202a-\u202e\u2066-\u2069]',
        caseSensitive: false,
      ).hasMatch(label)) {
    throw invalid;
  }
  return List.unmodifiable(runs);
}
