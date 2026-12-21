import 'package:drift/native.dart';
import 'package:excel/excel.dart' as xl;
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/data/database.dart';
import 'package:stock_control/data/docs.dart';
import 'package:stock_control/export/excel_export.dart';
import 'package:stock_control/services/product_import.dart';

import 'reports_test.dart' show Sample;

/// 用 excel 包写一个「别人做的」表格
List<int> makeXlsx(List<List<Object?>> rows) {
  final book = xl.Excel.createExcel();
  final sheet = book[book.getDefaultSheet()!];
  for (final r in rows) {
    sheet.appendRow([
      for (final c in r)
        switch (c) {
          null => null,
          int v => xl.IntCellValue(v),
          double v => xl.DoubleCellValue(v),
          _ => xl.TextCellValue('$c'),
        },
    ]);
  }
  return book.encode()!;
}

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<Product> byName(String name) =>
      (db.select(db.products)..where((p) => p.name.equals(name))).getSingle();

  test('模板：读出两行示例，价格、条形码、库存都对', () async {
    final rows = readXlsxRows(buildExcel(productTemplateTable()));
    final sheet = parseProductRows(rows);
    expect(sheet.hasStock, isTrue);
    expect(sheet.rows, hasLength(2));
    final vc = sheet.rows.first;
    expect(vc.name, '维生素C咀嚼片');
    expect(vc.barcode, '6901234567890');
    expect(vc.purchasePrice, 1850);
    expect(vc.salePrice, 2990);
    expect(vc.cartonQty, 24);
    expect(vc.weightG, 120);
    expect(vc.shelfLifeMonths, 24);
    expect(vc.errors, isEmpty);

    final plan = await db.planImport(sheet);
    expect(plan.count(ImportAction.add), 2);
    // 「2箱」按箱规 48 换算
    expect(plan.items[1].targetStock, 96);

    final r = await db.applyImport(plan);
    expect((r.added, r.updated, r.stockChanged), (2, 0, 2));
    final p = await byName('维生素C咀嚼片');
    expect(p.categoryId, isNotNull);
    expect(await db.productStock(p.id), 50);
    final adjust = await db.watchDocs(types: {DocType.adjust}).first;
    expect(adjust.single.doc.note, contains('Excel 导入'));
  });

  test('别人的表格：别名表头、数字条形码、新分类、各种错误', () async {
    final bytes = makeXlsx([
      ['我的商品清单'],
      [],
      ['商品名称', '条码', '零售价', '进货价', '类别', '数量', '保质期（月）'],
      ['洗发水', 6901111111111.0, 25, '¥15.5', '洗护', 12, 36],
      ['', '6902222', 10, 5, null, null, null],
      ['护手霜', '6.90123E+12', 10, 5, null, null, null],
      ['沐浴露', '6903333', '十元', 5, null, '3箱', null],
      ['洗发水2', 6901111111111, 25, 15, null, -1, null],
      [null, null, null, null, null, null, null],
    ]);
    final sheet = parseProductRows(readXlsxRows(bytes));
    expect(sheet.rows, hasLength(5));
    final plan = await db.planImport(sheet);
    final shampoo = plan.items[0];
    expect(shampoo.row.barcode, '6901111111111');
    expect(shampoo.row.salePrice, 2500);
    expect(shampoo.row.purchasePrice, 1550);
    expect(shampoo.row.shelfLifeMonths, 36);
    expect(shampoo.action, ImportAction.add);

    String err(int i) => plan.items[i].row.errors.join('；');
    expect(err(1), contains('没有产品名称'));
    expect(err(2), contains('科学计数法'));
    expect(err(3), contains('售价「十元」不是金额'));
    expect(err(4), contains('和第 ${shampoo.row.rowNo} 行重复'));
    expect(err(4), contains('库存「-1」'));
    expect(plan.count(ImportAction.error), 4);

    final r = await db.applyImport(plan);
    expect(r.added, 1);
    final p = await byName('洗发水');
    final cats = await db.watchCategories().first;
    expect(cats.map((c) => c.name), contains('洗护'));
    expect(cats.firstWhere((c) => c.id == p.categoryId).name, '洗护');
    expect(await db.productStock(p.id), 12);
  });

  test('导出的商品资料改完再导入：更新已有商品，空格子不改，库存按差额调整', () async {
    final s = Sample();
    await s.load(db);
    final list = await db.watchProducts().first;
    final cats = await db.watchCategories().first;
    final table = productsExportTable(list, {
      for (final c in cats) c.id: c.name,
    });
    // 原样导入：全部是「更新」，库存不变
    var plan = await db.planImport(
      parseProductRows(readXlsxRows(buildExcel(table))),
    );
    expect(plan.count(ImportAction.update), 5);
    expect(plan.count(ImportAction.error), 0);
    var r = await db.applyImport(plan);
    expect((r.added, r.updated, r.stockChanged), (0, 5, 0));

    // 只填名称和新库存、售价
    plan = await db.planImport(
      parseProductRows([
        ['产品名称', '售价', '库存', '规格'],
        ['牙膏 薄荷味', 10.5, 60, null],
        ['不锈钢保温杯', null, 3, null],
      ]),
    );
    expect(plan.items.map((i) => i.currentStock), [52, 0]);
    r = await db.applyImport(plan);
    expect(r.stockChanged, 2);
    final tp = await byName('牙膏 薄荷味');
    expect(tp.salePrice, 1050);
    expect(tp.purchasePrice, 650);
    expect(tp.cartonQty, 48);
    expect(await db.productStock(s.toothpaste), 60);
    expect(await db.productStock(s.cup), 3);

    // 跳过已有商品
    plan = await db.planImport(
      parseProductRows([
        ['产品名称', '售价'],
        ['牙膏 薄荷味', 99],
        ['新商品', 1],
      ]),
    );
    r = await db.applyImport(plan, updateExisting: false);
    expect((r.added, r.updated), (1, 0));
    expect((await byName('牙膏 薄荷味')).salePrice, 1050);
  });

  test('没有表头时提示', () {
    expect(
      () => parseProductRows([
        ['a', 'b'],
        [1, 2],
      ]),
      throwsA(isA<BusinessException>()),
    );
    expect(parseQtyText('2箱6个', 12), 30);
    expect(parseQtyText('3个', 12), 3);
    expect(parseQtyText('1.5', 12), isNull);
  });
}
