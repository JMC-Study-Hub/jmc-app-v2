// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

/// Displays the sanitized WordPress fragment with Flutter text spans.
class PublicCourseHtml extends StatelessWidget {
  const PublicCourseHtml({super.key, required this.markup});

  final String markup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Text.rich(
      TextSpan(
        children: [
          for (final node in html.parseFragment(markup).nodes)
            _span(node, theme),
        ],
      ),
    );
  }
}

TextSpan _span(dom.Node node, TextTheme theme, {int listDepth = 0}) {
  if (node is dom.Text) {
    return TextSpan(text: node.data.replaceAll(RegExp(r'\s+'), ' '));
  }
  if (node is! dom.Element) return const TextSpan();
  final tag = node.localName;
  if (tag == 'br') return const TextSpan(text: '\n');
  if (tag == 'ul' || tag == 'ol') {
    final items = node.children.where((element) => element.localName == 'li');
    return TextSpan(
      children: [
        if (listDepth > 0) const TextSpan(text: '\n'),
        for (final (index, item) in items.indexed) ...[
          TextSpan(
            text: '${'  ' * listDepth}${tag == 'ol' ? '${index + 1}.' : '•'} ',
          ),
          for (final child in item.nodes)
            _span(child, theme, listDepth: listDepth + 1),
          const TextSpan(text: '\n'),
        ],
        if (listDepth == 0) const TextSpan(text: '\n'),
      ],
    );
  }
  final heading = switch (tag) {
    'h1' || 'h2' => theme.titleLarge,
    'h3' || 'h4' => theme.titleMedium,
    'h5' || 'h6' => theme.titleSmall,
    _ => null,
  };
  return TextSpan(
    style:
        heading ??
        switch (tag) {
          'b' || 'strong' => const TextStyle(fontWeight: FontWeight.bold),
          'i' || 'em' => const TextStyle(fontStyle: FontStyle.italic),
          _ => null,
        },
    children: [
      for (final child in node.nodes) _span(child, theme, listDepth: listDepth),
      if (tag == 'p' || tag == 'div' || heading != null)
        const TextSpan(text: '\n\n'),
    ],
  );
}
