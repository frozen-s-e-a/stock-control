import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/data/database.dart';
import 'package:stock_control/data/docs.dart';
import 'package:stock_control/data/reports.dart';
import 'package:stock_control/export/excel_export.dart';
import 'package:stock_control/export/pdf_export.dart';
import 'package:stock_control/export/tables.dart';

import 'reports_test.dart' show Sample;

ByteData _font(String name) =>
    ByteData.sublistView(File('assets/fonts/$name').readAsBytesSync());

void main() {
  late AppDatabase db;
  late Sample s;
  final fonts = PdfFonts(
    regular: _font('Roboto-Regular.ttf'),
    bold: _font('Roboto-Bold.ttf'),
    cjk: _font('DroidSansFallbackFull.ttf'),
  );

  /// 设置 EXPORT_DIR 时把生成的文件留下来，方便人工查看
  final outDir = Platform.environment['EXPORT_DIR'];

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    s = Sample();
    await s.load(db);
  });

  tearDown(() => db.close());

  test('单据明细表与 PDF、Excel', () async {
    final d = (await db.getDocDetail(s.saleBig))!;
    final t = docTable(d);
    expect(t.rows.first, [
      1,
      '维生素C咀嚼片',
      '—',
      '',
      '',
      24,
      '2箱（48）',
      2990,
      143520,
    ]);
    expect(t.footer!.last, 197880);

    final pdf = await buildDocPdf(
      fonts: fonts,
      shop: const PdfShop(name: '示例小店', phone: '0000-0000000'),
      info: docPdfInfo(d, '2026-12-20 10:43'),
      lines: t,
    );
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');

    final xlsx = buildExcel(t);
    final book = Excel.decodeBytes(xlsx);
    final sheet = book['数据'];
    expect(sheet.cell(CellIndex.indexByString('A1')).value.toString(), '销售单');
    // 表头所在行：标题 1 行 + 说明 3 行 + 空行
    final headRow = 1 + t.subtitle.length + 1;
    expect(
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: headRow))
          .value
          .toString(),
      '产品名称',
    );
    final amountCell = sheet.cell(
      CellIndex.indexByColumnRow(columnIndex: 8, rowIndex: headRow + 1),
    );
    expect((amountCell.value as DoubleCellValue).value, 1435.2);

    // 发图片用的：内容一样，纸只有内容那么高
    final slip = await buildDocSlip(
      fonts: fonts,
      shop: const PdfShop(name: '示例小店', phone: '0000-0000000'),
      info: docPdfInfo(d, '2026-12-20 10:43'),
      lines: t,
    );
    final box = RegExp(r'/MediaBox\s*\[\s*0 0 ([\d.]+) ([\d.]+)')
        .firstMatch(String.fromCharCodes(slip))!;
    expect(double.parse(box[1]!), closeTo(595.28, 0.1));
    expect(double.parse(box[2]!), inInclusiveRange(200, 600));

    if (outDir != null) {
      File('$outDir/sale.pdf').writeAsBytesSync(pdf);
      File('$outDir/slip.pdf').writeAsBytesSync(slip);
      File('$outDir/sale.xlsx').writeAsBytesSync(xlsx);
    }
  });

  test('每天的销售、每个客户拿的货、一家的单据、商品进出记录', () async {
    const from = '2026-12-01', to = '2026-12-31';
    final daily = dailyTable(
      await db.watchDayTotals(from: from, to: to).first,
      from: from,
      to: to,
    );
    expect(daily.rows.last, ['2026-12-20 周日', 2, 217380, 80380, 62400]);
    expect(daily.footer!.first, '合计');

    final matrix = customerProductsTable(
      await db.customerProducts(from: from, to: to),
      from: from,
      to: to,
    );
    expect(matrix.rows.first, ['张记便利店', '维生素C咀嚼片', '', '3箱', 72, 215280]);
    expect(matrix.footer!.last, 330840 + 19500);

    final docs = partnerDocsTable(
      await db.watchDocs(customerId: s.zhang).first,
      name: '张记便利店',
      isCustomer: true,
      from: from,
      to: to,
    );
    expect(docs.rows, hasLength(3));
    expect(docs.rows.first.first, '2026-12-08');
    expect(docs.footer!.last, 330840);

    final p = (await db.watchProducts(query: '牙膏').first).single.product;
    final moves = movesTable(p, await db.watchMoves(p.id).first);
    expect(moves.rows.map((r) => (r[4], r[6])), [
      (52, 52),
      (-48, 4),
      (96, 100),
      (-48, 52),
    ]);
    for (final t in [daily, matrix, docs, moves]) {
      expect(buildExcel(t), isNotEmpty);
      final pdf = await buildTablePdf(
        fonts: fonts,
        shop: const PdfShop(),
        table: t,
        printedAt: '2026-12-20 10:43',
      );
      expect(pdf.length, greaterThan(1000));
      if (outDir != null) {
        File('$outDir/${t.title}.pdf').writeAsBytesSync(pdf);
      }
    }
  });

  test('报表 PDF：结存、每日销售、进货记录', () async {
    final stock = stockTable(await db.watchStock().first, date: '2026-12-20');
    expect(stock.footer![4], 79);
    expect(stock.footer![6], 150000);

    final sales = salesTable(
      await db.watchSalesByProduct(from: '2026-12-20', to: '2026-12-20').first,
      title: '每日销售汇总',
      subtitle: ['2026-12-20'],
      fileName: '每日销售_2026-12-20',
    );
    expect(sales.footer, ['合计', '', '', 102, 217380, 80380]);

    final purchases = purchaseTable(
      await db.watchPurchases(from: '2026-12-01', to: '2026-12-20').first,
      from: '2026-12-01',
      to: '2026-12-20',
    );
    expect(purchases.rows.length, 6);

    for (final (name, table) in [
      ('stock', stock),
      ('sales', sales),
      ('purchases', purchases),
    ]) {
      final pdf = await buildTablePdf(
        fonts: fonts,
        shop: const PdfShop(),
        table: table,
        printedAt: '2026-12-20 10:43',
      );
      expect(pdf.length, greaterThan(1000));
      if (outDir != null) File('$outDir/$name.pdf').writeAsBytesSync(pdf);
    }
  });
}
