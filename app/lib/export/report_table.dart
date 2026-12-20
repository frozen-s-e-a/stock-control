/// 导出和打印共用的表格数据：单据明细、各类报表都转成它，
/// 再分别生成 Excel 和 PDF。
library;

enum CellKind { text, integer, money }

class ReportColumn {
  const ReportColumn(this.title, {this.kind = CellKind.text, this.flex = 2});

  final String title;
  final CellKind kind;

  /// PDF 中的相对列宽
  final int flex;

  bool get alignRight => kind != CellKind.text;
}

/// 单元格：文本用 String；整数用 int；金额用 int（分）。
/// 想在数字列显示文字（如「2箱（48）」）时直接给 String。
typedef ReportRow = List<Object?>;

class ReportTable {
  const ReportTable({
    required this.title,
    this.subtitle = const [],
    required this.columns,
    required this.rows,
    this.footer,
    this.fileName,
  });

  /// 标题，如「销售单」「库存结存」
  final String title;

  /// 标题下的说明行，如「截至 2026-12-20」「客户：张记便利店」
  final List<String> subtitle;
  final List<ReportColumn> columns;
  final List<ReportRow> rows;

  /// 合计行（可空）
  final ReportRow? footer;

  /// 导出文件名（不含扩展名）
  final String? fileName;

  String get safeFileName =>
      (fileName ?? title).replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
}
