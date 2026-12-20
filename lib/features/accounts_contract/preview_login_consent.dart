import 'dart:convert';

import 'package:html/parser.dart' as html;

import 'accounts_responses.dart';

const previewTermsUrl = 'https://jmcstudyhub.com/terms-of-service/';

({String text, String linkLabel})? previewTerms(ConsentField field) {
  if (field.name != 'terms_conditions' ||
      !field.required ||
      field.textOnly ||
      field.version != 'legacy') {
    return null;
  }
  final fragment = html.parseFragment(field.html);
  for (final node in fragment.querySelectorAll(
    'script, style, template, iframe',
  )) {
    node.remove();
  }
  final links = fragment.querySelectorAll('a[href]');
  if (links.length != 1 || links.single.attributes['href'] != previewTermsUrl) {
    return null;
  }
  final label = links.single.text.trim();
  return label.isEmpty
      ? null
      : (text: fragment.text?.trim() ?? '', linkLabel: label);
}

bool isPreviewLoginSchema(LoginOptions options) =>
    options.consentVersion.trim().isNotEmpty &&
    utf8.encode(options.consentVersion).length <= 8192 &&
    options.fields.map((field) => field.name).toSet().length ==
        options.fields.length &&
    options.fields.every(
      (field) =>
          field.name.trim().isNotEmpty && utf8.encode(field.name).length <= 200,
    );
