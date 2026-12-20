import 'package:excel/excel.dart';

import 'report_table.dart';

/// 把表格生成 .xlsx 文件内容。金额列写成数字（元，两位小数），方便在 Excel 里继续计算。
List<int> buildExcel(ReportTable t) {
  final excel = Excel.createExcel();
  final defaultName = excel.getDefaultSheet() ?? 'Sheet1';
  const sheetName = '数据';
  excel.rename(defaultName, sheetName);
  final sheet = excel[sheetName];

  final bold = CellStyle(bold: true);
  final moneyStyle = CellStyle(
    numberFormat: const CustomNumericNumFormat(formatCode: '#,##0.00'),
  );
  final boldMoney = CellStyle(
    bold: true,
    numberFormat: const CustomNumericNumFormat(formatCode: '#,##0.00'),
  );

  var r = 0;
  void put(int c, CellValue? v, [CellStyle? style]) {
    final cell = sheet.cell(
      CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r),
    );
    cell.value = v;
    if (style != null) cell.cellStyle = style;
  }

  put(0, TextCellValue(t.title), CellStyle(bold: true, fontSize: 14));
  r++;
  for (final line in t.subtitle) {
    put(0, TextCellValue(line));
    r++;
  }
  r++;

  for (var c = 0; c < t.columns.length; c++) {
    put(c, TextCellValue(t.columns[c].title), bold);
  }
  r++;

  void writeRow(ReportRow row, {bool isFooter = false}) {
    for (var c = 0; c < t.columns.length; c++) {
      final v = c < row.length ? row[c] : null;
      final kind = t.columns[c].kind;
      if (v == null) continue;
      if (v is int && kind == CellKind.money) {
        put(c, DoubleCellValue(v / 100), isFooter ? boldMoney : moneyStyle);
      } else if (v is int) {
        put(c, IntCellValue(v), isFooter ? bold : null);
      } else {
        put(c, TextCellValue(v.toString()), isFooter ? bold : null);
      }
    }
    r++;
  }

  for (final row in t.rows) {
    writeRow(row);
  }
  if (t.footer != null) writeRow(t.footer!, isFooter: true);

  for (var c = 0; c < t.columns.length; c++) {
    sheet.setColumnWidth(c, t.columns[c].kind == CellKind.text ? 20 : 14);
  }
  return excel.encode()!;
}
