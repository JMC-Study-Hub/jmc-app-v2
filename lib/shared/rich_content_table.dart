part of 'rich_content.dart';

typedef _TablePosition = ({int row, int column, int rowSpan, int columnSpan});

List<List<dom.Element>> _tableRowGroups(dom.Element table) {
  final groups = <List<dom.Element>>[];
  final looseRows = <dom.Element>[];
  for (final node in table.children) {
    if (node.localName == 'tr') {
      looseRows.add(node);
    } else if (const {'thead', 'tbody', 'tfoot'}.contains(node.localName)) {
      if (looseRows.isNotEmpty) {
        groups.add(List.of(looseRows));
        looseRows.clear();
      }
      groups.add(node.children.where((row) => row.localName == 'tr').toList());
    }
  }
  if (looseRows.isNotEmpty) groups.add(looseRows);
  return groups;
}

typedef _PlacedCell = ({dom.Element element, _TablePosition position});

({int rows, int columns, List<_PlacedCell> cells}) _placeTableCells(
  List<List<dom.Element>> groups,
) {
  final placed = <_PlacedCell>[];
  final totalRows = groups.fold(0, (count, group) => count + group.length);
  final occupied = List.generate(totalRows, (_) => <int>{});
  var rowIndex = 0;
  var columns = 0;
  for (final group in groups) {
    final groupEnd = rowIndex + group.length;
    for (final row in group) {
      var column = 0;
      for (final cell in row.children.where(
        (cell) => cell.localName == 'td' || cell.localName == 'th',
      )) {
        final rowsLeft = groupEnd - rowIndex;
        final requestedRows =
            int.tryParse(cell.attributes['rowspan'] ?? '') ?? 1;
        final rowSpan = requestedRows == 0
            ? rowsLeft
            : requestedRows.clamp(1, rowsLeft);
        final columnSpan = (int.tryParse(cell.attributes['colspan'] ?? '') ?? 1)
            .clamp(1, 64);
        // Previous row spans occupy these slots. Find the next contiguous run.
        while (List.generate(
          columnSpan,
          (offset) => column + offset,
        ).any(occupied[rowIndex].contains)) {
          column++;
        }
        for (var r = rowIndex; r < rowIndex + rowSpan; r++) {
          for (var c = column; c < column + columnSpan; c++) {
            occupied[r].add(c);
          }
        }
        placed.add((
          element: cell,
          position: (
            row: rowIndex,
            column: column,
            rowSpan: rowSpan,
            columnSpan: columnSpan,
          ),
        ));
        column += columnSpan;
        if (column > columns) columns = column;
      }
      rowIndex++;
    }
  }
  return (rows: totalRows, columns: columns, cells: placed);
}

class _MergedCellParentData extends ContainerBoxParentData<RenderBox> {
  late _TablePosition position;
}

class _MergedCellPosition extends ParentDataWidget<_MergedCellParentData> {
  const _MergedCellPosition({required this.position, required super.child});

  final _TablePosition position;

  @override
  Type get debugTypicalAncestorWidgetClass => _MergedContentTable;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as _MergedCellParentData;
    data.position = position;
    renderObject.parent?.markNeedsLayout();
  }
}

class _MergedContentTable extends MultiChildRenderObjectWidget {
  const _MergedContentTable({
    required this.columnWidth,
    required this.columns,
    required this.rows,
    required super.children,
  });

  final double columnWidth;
  final int columns;
  final int rows;

  @override
  _MergedTableLayout createRenderObject(BuildContext context) =>
      _MergedTableLayout(columnWidth, columns, rows);

  @override
  void updateRenderObject(
    BuildContext context,
    _MergedTableLayout renderObject,
  ) => renderObject.update(columnWidth, columns, rows);
}

class _MergedTableLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _MergedCellParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _MergedCellParentData> {
  _MergedTableLayout(this._columnWidth, this._columns, this._rows);

  double _columnWidth;
  int _columns;
  int _rows;

  void update(double width, int columns, int rows) {
    if (width == _columnWidth && columns == _columns && rows == _rows) return;
    _columnWidth = width;
    _columns = columns;
    _rows = rows;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _MergedCellParentData) {
      child.parentData = _MergedCellParentData();
    }
  }

  Iterable<RenderBox> get _cells sync* {
    var child = firstChild;
    while (child != null) {
      yield child;
      child = childAfter(child);
    }
  }

  @override
  void performLayout() {
    final heights = List.filled(_rows, 28.0);
    final spanning = <RenderBox>[];
    for (final child in _cells) {
      final pos = (child.parentData! as _MergedCellParentData).position;
      child.layout(
        BoxConstraints.tightFor(width: pos.columnSpan * _columnWidth),
        parentUsesSize: true,
      );
      if (pos.rowSpan == 1) {
        if (child.size.height > heights[pos.row])
          heights[pos.row] = child.size.height;
      } else {
        spanning.add(child);
      }
    }
    for (final child in spanning) {
      final pos = (child.parentData! as _MergedCellParentData).position;
      final end = pos.row + pos.rowSpan;
      final available = heights
          .getRange(pos.row, end)
          .fold(0.0, (a, b) => a + b);
      final extra = (child.size.height - available) / pos.rowSpan;
      if (extra > 0) {
        for (var row = pos.row; row < end; row++) {
          heights[row] += extra;
        }
      }
    }
    final rowOffsets = <double>[0];
    for (final height in heights) {
      rowOffsets.add(rowOffsets.last + height);
    }
    for (final child in _cells) {
      final data = child.parentData! as _MergedCellParentData;
      final pos = data.position;
      data.offset = Offset(pos.column * _columnWidth, rowOffsets[pos.row]);
      child.layout(
        BoxConstraints.tightFor(
          width: pos.columnSpan * _columnWidth,
          height: rowOffsets[pos.row + pos.rowSpan] - rowOffsets[pos.row],
        ),
      );
    }
    size = constraints.constrain(
      Size(_columns * _columnWidth, rowOffsets.last),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final offset = (child.parentData! as _MergedCellParentData).offset;
    transform.translateByDouble(offset.dx, offset.dy, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
