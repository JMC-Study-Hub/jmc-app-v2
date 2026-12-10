import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

typedef WordPressCourseText = ({bool protected, String? html});

class WordPressCourseDescription {
  const WordPressCourseDescription._({
    required this.id,
    required this.slug,
    required this.link,
    required this.title,
    required this.content,
    required this.excerpt,
    required this.featuredMedia,
  });

  final int id;
  final String slug;
  final Uri link;
  final String title;
  final WordPressCourseText content;
  final WordPressCourseText excerpt;
  final int featuredMedia;

  String? get publicHtml => content.html ?? excerpt.html;

  static WordPressCourseDescription? fromJson(Object? value, int expectedId) {
    if (value is! Map<String, Object?> ||
        value['id'] != expectedId ||
        value['id'] is! int ||
        value['slug'] is! String ||
        value['link'] is! String ||
        value['featured_media'] is! int ||
        value['title'] is! Map<String, Object?>) {
      return null;
    }
    final link = Uri.tryParse(value['link']! as String);
    final title = (value['title']! as Map<String, Object?>)['rendered'];
    final content = _readText(value['content']);
    final excerpt = _readText(value['excerpt']);
    if (link == null ||
        link.scheme != 'https' ||
        link.host != 'jmcstudyhub.com' ||
        link.authority.contains('@') ||
        title is! String ||
        content == null ||
        excerpt == null) {
      return null;
    }
    return WordPressCourseDescription._(
      id: expectedId,
      slug: value['slug']! as String,
      link: link,
      title: html.parseFragment(_publicDescriptionHtml(title) ?? '').text ?? '',
      content: content,
      excerpt: excerpt,
      featuredMedia: value['featured_media']! as int,
    );
  }

  static WordPressCourseText? _readText(Object? field) {
    if (field is! Map<String, Object?> ||
        field['protected'] is! bool ||
        field['rendered'] is! String) {
      return null;
    }
    final protected = field['protected']! as bool;
    return (
      protected: protected,
      html: protected
          ? null
          : _publicDescriptionHtml(field['rendered']! as String),
    );
  }

  Map<String, Object?> toCacheJson() => {
    'id': id,
    'slug': slug,
    'link': link.toString(),
    'title': {'rendered': const HtmlEscape().convert(title)},
    'content': {'protected': content.protected, 'rendered': content.html ?? ''},
    'excerpt': {'protected': excerpt.protected, 'rendered': excerpt.html ?? ''},
    'featured_media': featuredMedia,
  };
}

const _allowedTags = {
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'p',
  'div',
  'br',
  'ul',
  'ol',
  'li',
  'b',
  'strong',
  'i',
  'em',
};
const _discardTags = {
  'script',
  'style',
  'template',
  'noscript',
  'iframe',
  'object',
  'embed',
  'form',
  'button',
  'input',
  'textarea',
  'select',
  'img',
  'picture',
  'source',
  'video',
  'audio',
  'svg',
  'math',
  'canvas',
};
final _pairedShortcode = RegExp(
  r'\[([a-zA-Z][\w-]*)(?:\s+[^\]]*)?\][\s\S]*?\[/\1\s*\]',
  caseSensitive: false,
);
final _shortcode = RegExp(r'\[/?[a-zA-Z][\w-]*(?:\s+[^\]\r\n]*)?\s*/?\]');

/// Serializes only inert markup. Attributes, URL targets and embedded
/// subtrees are discarded before writing the public response to disk.
String? _publicDescriptionHtml(String source) {
  final document = html.parseFragment(
    source.replaceAll(_pairedShortcode, '').replaceAll(_shortcode, ''),
  );
  final safe = document.nodes.map(_inertMarkup).join();
  return (html.parseFragment(safe).text ?? '').trim().isEmpty ? null : safe;
}

String _inertMarkup(dom.Node node) {
  if (node is dom.Text) {
    return const HtmlEscape().convert(
      node.data.replaceAll(_pairedShortcode, '').replaceAll(_shortcode, ''),
    );
  }
  if (node is! dom.Element || _discardTags.contains(node.localName)) return '';
  final tag = node.localName;
  if (tag == 'br') return '<br>';
  final children = node.nodes.map(_inertMarkup).join();
  return _allowedTags.contains(tag) ? '<$tag>$children</$tag>' : children;
}
