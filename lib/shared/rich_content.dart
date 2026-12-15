import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import 'protected_reading_format.dart';
import 'pilot_diagnostics.dart';

part 'rich_content_table.dart';

typedef RichContentImages = Future<Uint8List?> Function(Uri);
typedef RichProtectedImages = Future<Uint8List?> Function(String key);
typedef RichImageAccess = ({Listenable changes, bool Function() allowed});

final _devanagari = RegExp(r'[\u0900-\u097f]');

const _discardedTags = {
  'script',
  'style',
  'link',
  'meta',
  'base',
  'head',
  'template',
  'noscript',
  'iframe',
  'frame',
  'object',
  'embed',
  'svg',
  'math',
  'form',
  'input',
  'select',
  'textarea',
  'button',
  'video',
  'audio',
  'canvas',
  'applet',
};

String richContentPlainText(String markup) {
  final buffer = StringBuffer();
  void visit(dom.Node node) {
    if (node is dom.Text) buffer.write(node.data);
    if (node is! dom.Element || _discardedTags.contains(node.localName)) return;
    for (final child in node.nodes) {
      visit(child);
    }
    if (_blockTags.contains(node.localName) || node.localName == 'br') {
      buffer.write(' ');
    }
  }

  for (final node in html.parseFragment(markup).nodes) {
    visit(node);
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

Uri? safeRichContentLink(Object? value, {Uri? base}) {
  if (value is! String) return null;
  final input = value.trim();
  if (input.isEmpty ||
      input.startsWith('//') ||
      RegExp(r'[\x00-\x20\x7f\\]').hasMatch(input))
    return null;
  final parsed = Uri.tryParse(input);
  if (parsed == null) return null;
  final uri = parsed.hasScheme ? parsed : base?.resolveUri(parsed);
  if (uri == null ||
      uri.scheme != 'https' ||
      !uri.hasAuthority ||
      uri.authority.contains('@') ||
      uri.port != 443 ||
      !RegExp(
        r'^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$',
      ).hasMatch(uri.host) ||
      const [
        '.local',
        '.localhost',
        '.internal',
        '.test',
      ].any(uri.host.endsWith)) {
    return null;
  }
  return uri;
}

Future<void> openRichContentLink(Uri uri) async {
  final safe = safeRichContentLink(uri.toString());
  if (safe == null) return;
  final opened = await const MethodChannel(
    'jmc/public_links',
  ).invokeMethod<bool>('openHttps', safe.toString());
  if (opened != true) throw PlatformException(code: 'could_not_open_link');
}

const _headings = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};
const _blockTags = {
  ..._headings,
  'p',
  'div',
  'article',
  'section',
  'main',
  'header',
  'figure',
  'figcaption',
  'blockquote',
  'pre',
  'ul',
  'ol',
  'table',
  'hr',
};
const _inlineTags = {
  'a',
  'b',
  'strong',
  'i',
  'em',
  'u',
  's',
  'del',
  'small',
  'span',
  'mark',
  'code',
  'sub',
  'sup',
  'abbr',
  'time',
  'cite',
  'picture',
  'img',
  'br',
};

/// Renders an allowlisted subset of HTML into Flutter widgets. No browser,
/// executable markup, document networking, or credential handling is involved.
/// The caller supplies the image policy and transport, or images stay inert.
class RichContent extends StatefulWidget {
  const RichContent({
    super.key,
    required this.markup,
    this.base,
    this.imageUrl,
    this.loadImage,
    this.openLink,
    this.loadProtectedImage,
    this.protectedImageAccess,
  });

  final String markup;
  final Uri? base;
  final Uri? Function(Uri)? imageUrl;
  final RichContentImages? loadImage;
  final Future<void> Function(Uri)? openLink;
  final RichProtectedImages? loadProtectedImage;
  final RichImageAccess? protectedImageAccess;

  @override
  State<RichContent> createState() => _RichContentState();
}

class _RichContentState extends State<RichContent> {
  late dom.DocumentFragment _document;
  final _links = <Uri, TapGestureRecognizer>{};
  final _images = <Uri, Future<Uint8List?>>{};
  final _protectedImages = <String, Future<Uint8List?>>{};

  @override
  void initState() {
    super.initState();
    _document = html.parseFragment(widget.markup);
    if (richPilotDiagnostics && widget.protectedImageAccess != null) {
      final text = richContentPlainText(widget.markup);
      pilotStructure(
        tables: _document.querySelectorAll('table').length,
        merged: _document
            .querySelectorAll('td[rowspan],th[rowspan],td[colspan],th[colspan]')
            .length,
        images: _document.querySelectorAll('img[src^="jmc-image:"]').length,
        hindi: _devanagari.hasMatch(text),
        english: RegExp('[A-Za-z]').hasMatch(text),
      );
    }
  }

  @override
  void didUpdateWidget(RichContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.markup != widget.markup ||
        oldWidget.base != widget.base ||
        oldWidget.loadImage != widget.loadImage ||
        oldWidget.loadProtectedImage != widget.loadProtectedImage) {
      _clear();
      _document = html.parseFragment(widget.markup);
    }
  }

  void _clear() {
    for (final recognizer in _links.values) {
      recognizer.dispose();
    }
    _links.clear();
    _images.clear();
    _protectedImages.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  TextTheme get _theme => Theme.of(context).textTheme;
  TextStyle get _body => (_theme.bodyLarge ?? const TextStyle()).copyWith(
    height: 1.65,
    fontFamilyFallback: const ['Noto Sans Devanagari', 'Noto Sans'],
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: _blocks(_document.nodes),
  );

  List<Widget> _blocks(List<dom.Node> nodes) {
    final widgets = <Widget>[];
    final inline = <dom.Node>[];
    void flush() {
      if (inline.any(
        (node) => node is! dom.Text || node.data.trim().isNotEmpty,
      )) {
        widgets.add(_paragraph(_spans(inline)));
      }
      inline.clear();
    }

    for (final node in nodes) {
      if (node is dom.Text ||
          (node is dom.Element && _inlineTags.contains(node.localName))) {
        inline.add(node);
      } else if (node is dom.Element && _blockTags.contains(node.localName)) {
        flush();
        widgets.add(_block(node));
      }
    }
    flush();
    return widgets;
  }

  Widget _paragraph(List<InlineSpan> spans, {TextStyle? style}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text.rich(
      TextSpan(children: spans),
      style: _body
          .merge(style)
          .copyWith(fontFamilyFallback: _body.fontFamilyFallback),
    ),
  );

  Widget _block(dom.Element element) {
    final tag = element.localName;
    if (_headings.contains(tag)) {
      return Semantics(
        header: true,
        child: _paragraph(
          _spans(element.nodes),
          style: switch (tag) {
            'h1' || 'h2' => _theme.titleLarge,
            'h3' || 'h4' => _theme.titleMedium,
            _ => _theme.titleSmall,
          },
        ),
      );
    }
    return switch (tag) {
      'ul' || 'ol' => _list(element),
      'table' => _table(element),
      'hr' => const Divider(),
      'pre' => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: _paragraph(
          _spans(element.nodes, preserveSpace: true),
          style: _body.copyWith(fontFamily: 'monospace'),
        ),
      ),
      'figcaption' => _paragraph(
        _spans(element.nodes),
        style: _theme.bodySmall,
      ),
      'blockquote' => Container(
        padding: const EdgeInsetsDirectional.only(start: 12),
        decoration: BoxDecoration(
          border: BorderDirectional(
            start: BorderSide(color: Theme.of(context).colorScheme.outline),
          ),
        ),
        child: _column(_blocks(element.nodes)),
      ),
      _ => _column(_blocks(element.nodes)),
    };
  }

  Widget _column(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  );

  Widget _list(dom.Element element) {
    final ordered = element.localName == 'ol';
    var marker = int.tryParse(element.attributes['start'] ?? '') ?? 1;
    return _column([
      for (final entry in element.children.where(
        (child) => child.localName == 'li',
      ))
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Text(ordered ? '${marker++}.' : '•', style: _body),
            ),
            Expanded(child: _column(_blocks(entry.nodes))),
          ],
        ),
    ]);
  }

  Widget _table(dom.Element element) {
    final groups = _tableRowGroups(element);
    final rows = groups.expand((group) => group);
    final cells = [
      for (final row in rows)
        row.children
            .where((e) => e.localName == 'td' || e.localName == 'th')
            .toList(),
    ].where((row) => row.isNotEmpty).toList();
    if (cells.isEmpty) return const SizedBox.shrink();
    final merged = cells.any(
      (row) => row.any(
        (cell) =>
            cell.attributes.containsKey('colspan') ||
            cell.attributes.containsKey('rowspan'),
      ),
    );
    final grid = merged ? _placeTableCells(groups) : null;
    final width =
        grid?.columns ??
        cells.fold<int>(0, (max, row) => row.length > max ? row.length : max);
    final colors = Theme.of(context).colorScheme;
    final caption = element.children
        .where((e) => e.localName == 'caption')
        .firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: _column([
        if (caption != null) _paragraph(_spans(caption.nodes)),
        LayoutBuilder(
          builder: (context, constraints) {
            final cellWidth = (constraints.maxWidth / width).clamp(
              144.0,
              280.0,
            );
            final scroll = SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: grid != null
                  ? _MergedContentTable(
                      columnWidth: cellWidth,
                      columns: grid.columns,
                      rows: grid.rows,
                      children: [
                        for (final cell in grid.cells)
                          _MergedCellPosition(
                            position: cell.position,
                            child: _tableCell(
                              cell.element,
                              colors,
                              border: true,
                            ),
                          ),
                      ],
                    )
                  : Table(
                      defaultColumnWidth: FixedColumnWidth(cellWidth),
                      defaultVerticalAlignment: TableCellVerticalAlignment.top,
                      border: TableBorder.all(color: colors.outlineVariant),
                      children: [
                        for (final row in cells)
                          TableRow(
                            children: [
                              for (var index = 0; index < width; index++)
                                if (index >= row.length)
                                  const SizedBox.shrink()
                                else
                                  _tableCell(row[index], colors),
                            ],
                          ),
                      ],
                    ),
            );
            return Semantics(label: 'Table', child: scroll);
          },
        ),
      ]),
    );
  }

  Widget _tableCell(
    dom.Element cell,
    ColorScheme colors, {
    bool border = false,
  }) {
    final header = cell.localName == 'th';
    return Semantics(
      header: header,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: header ? colors.secondaryContainer : colors.surface,
          border: border
              ? Border.all(color: colors.outlineVariant, width: 0.5)
              : null,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
          child: _column(_blocks(cell.nodes)),
        ),
      ),
    );
  }

  List<InlineSpan> _spans(
    List<dom.Node> nodes, {
    bool preserveSpace = false,
    TapGestureRecognizer? link,
  }) => [
    for (final node in nodes)
      if (node is dom.Text)
        TextSpan(
          text: preserveSpace
              ? node.data
              : node.data.replaceAll(RegExp(r'\s+'), ' '),
          recognizer: link,
          locale: _devanagari.hasMatch(node.data) ? const Locale('hi') : null,
        )
      else if (node is dom.Element && _inlineTags.contains(node.localName))
        _inline(node, preserveSpace, link),
  ];

  InlineSpan _inline(
    dom.Element element,
    bool preserveSpace,
    TapGestureRecognizer? inherited,
  ) {
    final tag = element.localName;
    if (tag == 'br') return const TextSpan(text: '\n');
    if (tag == 'img') return WidgetSpan(child: _image(element));
    final url = tag == 'a' && widget.openLink != null
        ? safeRichContentLink(element.attributes['href'], base: widget.base)
        : null;
    final link = url == null
        ? inherited
        : _links.putIfAbsent(
            url,
            () => TapGestureRecognizer()..onTap = () => _open(url),
          );
    return TextSpan(
      style: switch (tag) {
        'strong' || 'b' => const TextStyle(fontWeight: FontWeight.bold),
        'em' || 'i' || 'cite' => const TextStyle(fontStyle: FontStyle.italic),
        'u' => const TextStyle(decoration: TextDecoration.underline),
        's' || 'del' => const TextStyle(decoration: TextDecoration.lineThrough),
        'small' || 'sup' || 'sub' => _theme.bodySmall,
        'code' => const TextStyle(fontFamily: 'monospace'),
        'mark' => TextStyle(
          backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
        ),
        'a' when url != null => TextStyle(
          color: Theme.of(context).colorScheme.primary,
          decoration: TextDecoration.underline,
        ),
        _ => null,
      },
      children: _spans(element.nodes, preserveSpace: preserveSpace, link: link),
    );
  }

  Future<void> _open(Uri url) async {
    try {
      await widget.openLink?.call(url);
    } on Exception {
      if (mounted)
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('This link could not be opened.')),
        );
    }
  }

  Widget _image(dom.Element element) {
    final alt = element.attributes['alt'] ?? '';
    final source = element.attributes['src'] ?? '';
    final width = double.tryParse(element.attributes['width'] ?? '') ?? 0;
    final height = double.tryParse(element.attributes['height'] ?? '') ?? 0;
    final ratio = width > 0 && height > 0
        ? (width / height).clamp(0.35, 4.0)
        : null;
    const scheme = 'jmc-image:';
    if (source.startsWith(scheme)) {
      final key = source.substring(scheme.length);
      final load = widget.loadProtectedImage;
      final access = widget.protectedImageAccess;
      if (load == null ||
          access == null ||
          !access.allowed() ||
          !isProtectedReadingImageKey(key))
        return Text(alt, style: _theme.bodySmall);
      return RichContentImage(
        bytes: _protectedImages.putIfAbsent(
          key,
          () => Future.sync(() => load(key)),
        ),
        alt: alt,
        aspectRatio: ratio,
        access: access,
      );
    }
    final candidate = safeRichContentLink(source, base: widget.base);
    final url = candidate == null ? null : widget.imageUrl?.call(candidate);
    final load = widget.loadImage;
    if (url == null || load == null) return Text(alt, style: _theme.bodySmall);
    return RichContentImage(
      bytes: _images.putIfAbsent(url, () => Future.sync(() => load(url))),
      alt: alt,
      aspectRatio: ratio,
    );
  }
}

class RichContentImage extends StatelessWidget {
  const RichContentImage({
    super.key,
    required this.bytes,
    required this.alt,
    this.aspectRatio,
    this.access,
  });

  final Future<Uint8List?> bytes;
  final String alt;
  final double? aspectRatio;
  final RichImageAccess? access;

  @override
  Widget build(BuildContext context) {
    final guard = access;
    if (guard == null) return _buildImage();
    return ListenableBuilder(
      listenable: guard.changes,
      builder: (_, _) =>
          guard.allowed() ? _buildImage() : const SizedBox.shrink(),
    );
  }

  Widget _buildImage() => FutureBuilder<Uint8List?>(
    future: bytes,
    builder: (context, snapshot) {
      if (access?.allowed() == false) return const SizedBox.shrink();
      final data = snapshot.data;
      final placeholder = Center(
        child: Text(alt.isEmpty ? 'Image unavailable' : alt),
      );
      if (snapshot.connectionState != ConnectionState.done) {
        return AspectRatio(
          aspectRatio: aspectRatio ?? 1.6,
          child: const Center(child: Icon(Icons.image_outlined)),
        );
      }
      if (data == null || data.isEmpty) return placeholder;
      final description = alt.isEmpty ? 'Image' : alt;
      final image = Image(
        image: _provider(data, 1600),
        fit: BoxFit.contain,
        semanticLabel: description,
        errorBuilder: (context, error, stack) => placeholder,
      );
      return Semantics(
        button: true,
        label: 'Zoom image',
        child: InkWell(
          onTap: () {
            if (access?.allowed() == false) return;
            Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => _ImageZoom(
                  access: access,
                  image: _provider(data, 2400),
                  description: description,
                  placeholder: placeholder,
                ),
              ),
            );
          },
          child: aspectRatio == null
              ? image
              : AspectRatio(aspectRatio: aspectRatio!, child: image),
        ),
      );
    },
  );

  ImageProvider<Object> _provider(Uint8List data, int maxWidth) =>
      access == null
      ? ResizeImage(MemoryImage(data), width: maxWidth, allowUpscaling: false)
      : _UncachedReadingImage(data, maxWidth == 1600 ? 960 : 2048);
}

class _ImageZoom extends StatelessWidget {
  const _ImageZoom({
    required this.access,
    required this.image,
    required this.description,
    required this.placeholder,
  });

  final RichImageAccess? access;
  final ImageProvider<Object> image;
  final String description;
  final Widget placeholder;

  @override
  Widget build(BuildContext context) {
    final guard = access;
    if (guard == null) return _viewer();
    return ListenableBuilder(
      listenable: guard.changes,
      builder: (context, _) {
        if (guard.allowed()) return _viewer();
        final route = ModalRoute.of(context);
        if (route != null)
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (route.isActive) route.navigator?.removeRoute(route);
          });
        return const Scaffold(body: SizedBox.shrink());
      },
    );
  }

  Widget _viewer() => Scaffold(
    appBar: AppBar(title: const Text('Image')),
    body: SizedBox.expand(
      child: InteractiveViewer(
        minScale: 1,
        maxScale: 5,
        child: SizedBox.expand(
          child: Image(
            image: image,
            fit: BoxFit.contain,
            semanticLabel: description,
            errorBuilder: (context, error, stack) => placeholder,
          ),
        ),
      ),
    ),
  );
}

/// Skip Flutter's process-wide image cache for authenticated images.
class _UncachedReadingImage extends MemoryImage {
  const _UncachedReadingImage(super.bytes, this.maximum);

  final int maximum;

  @override
  void resolveStreamForKey(
    ImageConfiguration configuration,
    ImageStream stream,
    MemoryImage key,
    ImageErrorListener handleError,
  ) {
    if (stream.completer != null) return;
    stream.setCompleter(
      loadImage(key, (buffer, {getTargetSize}) {
        return PaintingBinding.instance.instantiateImageCodecWithSize(
          buffer,
          getTargetSize: (width, height) {
            final largest = width > height ? width : height;
            if (largest <= maximum) return const ui.TargetImageSize();
            final scale = maximum / largest;
            return ui.TargetImageSize(
              width: (width * scale).round().clamp(1, maximum),
              height: (height * scale).round().clamp(1, maximum),
            );
          },
        );
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      super == other &&
      other is _UncachedReadingImage &&
      maximum == other.maximum;

  @override
  int get hashCode => Object.hash(super.hashCode, maximum);
}
