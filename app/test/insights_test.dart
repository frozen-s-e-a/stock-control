import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/data/database.dart';
import 'package:stock_control/data/insights.dart';
import 'package:stock_control/data/partners.dart';
import 'package:stock_control/pages/order_lines.dart';
import 'package:stock_control/util/format.dart';

import 'reports_test.dart' show Sample;

void main() {
  late AppDatabase db;
  late Sample s;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    s = Sample();
    await s.load(db);
  });

  tearDown(() => db.close());

  NewDocLine l(String id, int q, int price, [String? exp]) =>
      NewDocLine(productId: id, qty: q, unitPrice: price, expiryDate: exp);

  group('上次价格', () {
    test('按客户取最近一次的销售单价', () async {
      await db.createDoc(
        type: DocType.sale,
        date: '2026-12-21',
        customerId: s.zhang,
        lines: [l(s.toothpaste, 2, 950)],
      );
      final zhang = await db.lastPrices(customerId: s.zhang);
      expect(zhang[s.toothpaste]!.unitPrice, 950);
      expect(zhang[s.toothpaste]!.date, '2026-12-21');
      expect(zhang[s.vc]!.unitPrice, 2990);
      expect(zhang.containsKey(s.fishOil), isFalse);

      final li = await db.lastPrices(customerId: s.li);
      expect(li.keys.toSet(), {s.fishOil, s.cup});
      expect(await db.lastPrices(), isEmpty);
    });

    test('按供应商取最近一次进价；作废的单据不算', () async {
      final sup = await db.saveSupplier(name: '华东批发');
      await db.createDoc(
        type: DocType.purchase,
        date: '2026-12-10',
        supplierId: sup,
        lines: [l(s.vc, 24, 1800)],
      );
      final voided = await db.createDoc(
        type: DocType.purchase,
        date: '2026-12-21',
        supplierId: sup,
        lines: [l(s.vc, 24, 1700)],
      );
      await (db.update(db.docs)..where((d) => d.id.equals(voided))).write(
        const DocsCompanion(deleted: Value(true)),
      );
      final m = await db.lastPrices(supplierId: sup);
      expect(m[s.vc]!.unitPrice, 1800);
    });

    test('开单默认价：有上次价格用上次的，并给出提示', () async {
      final vc = await (db.select(
        db.products,
      )..where((p) => p.id.equals(s.vc))).getSingle();
      const none = PriceBook(type: DocType.sale);
      expect(none.defaultPrice(vc), 2990);
      expect(none.priceNote(vc, 2990), isNull);
      expect(none.priceNote(vc, 2500), '卖价 29.90');
      expect(const PriceBook(type: DocType.purchase).defaultPrice(vc), 1850);

      final year = DateTime.now().year;
      final book = PriceBook(
        type: DocType.sale,
        partnerName: '张记便利店',
        lastPrices: {s.vc: LastPrice(2800, '$year-12-15')},
        stock: {s.vc: 2},
        earliestExpiry: {s.vc: '$year-12-31'},
      );
      expect(book.defaultPrice(vc), 2800);
      expect(book.priceNote(vc, 2800), '上次 28.00，12月15日，卖价 29.90');
      expect(book.priceNote(vc, 2990), '上次 28.00，12月15日');
      expect(book.shortNote(vc, 2), isNull);
      expect(book.shortNote(vc, 3), '只有 2 个了');
      expect(book.expiryNote(vc), '有一批 12月31日 到期，先发这批');
    });
  });

  group('保质期', () {
    late String fish;

    setUp(() async {
      fish = await db.saveProduct(
        ProductsCompanion.insert(
          name: '钙片',
          purchasePrice: const Value(3000),
          shelfLifeMonths: const Value(24),
        ),
      );
    });

    test('按先进先出估算每批剩余：卖掉的先算早进的', () async {
      await db.createDoc(
        type: DocType.purchase,
        date: '2026-12-01',
        lines: [l(fish, 10, 3000, '2027-01-10')],
      );
      await db.createDoc(
        type: DocType.purchase,
        date: '2026-12-10',
        lines: [l(fish, 5, 3000, '2027-06-01')],
      );
      await db.createDoc(
        type: DocType.sale,
        date: '2026-12-15',
        lines: [l(fish, 8, 4800)],
      );
      final batches = (await db.watchExpiryBatches().first)
          .where((b) => b.product.id == fish)
          .toList();
      expect(batches.map((b) => (b.expiryDate, b.qty)).toList(), [
        ('2027-01-10', 2),
        ('2027-06-01', 5),
      ]);
      expect(batches.first.daysLeft('2026-12-21'), 20);
      expect((await db.watchEarliestExpiry().first)[fish], '2027-01-10');
    });

    test('没填到期日的入库也占库存；卖完了就不再显示', () async {
      await db.createDoc(
        type: DocType.purchase,
        date: '2026-12-01',
        lines: [l(fish, 10, 3000, '2027-01-10')],
      );
      // 后来盘盈 3 个（没有到期日）
      await db.createDoc(
        type: DocType.adjust,
        date: '2026-12-05',
        lines: [l(fish, 3, 3000)],
      );
      await db.createDoc(
        type: DocType.sale,
        date: '2026-12-06',
        lines: [l(fish, 5, 4800)],
      );
      var b = await db.watchExpiryBatches().first;
      expect(b.single.qty, 5);

      await db.createDoc(
        type: DocType.sale,
        date: '2026-12-07',
        lines: [l(fish, 8, 4800)],
      );
      b = await db.watchExpiryBatches().first;
      expect(b, isEmpty);
    });

    test('按生产日期推算到期日', () {
      expect(addMonths('2026-06-15', 24), '2028-06-15');
      expect(addMonths('2026-01-31', 1), '2026-02-28');
      expect(addMonths('2026-11-30', 3), '2027-02-28');
    });
  });

  group('滞销', () {
    test('有库存、很久没卖；从未卖出的按第一次入库算', () async {
      final soap = await db.saveProduct(
        ProductsCompanion.insert(name: '香皂', purchasePrice: const Value(300)),
      );
      await db.createDoc(
        type: DocType.purchase,
        date: '2026-11-01',
        lines: [l(soap, 10, 300)],
      );
      var rows = await db.watchSlowMoving(today: '2026-12-21', days: 30).first;
      expect(rows.map((r) => r.product.name), ['香皂']);
      expect(rows.single.lastSale, isNull);
      expect(rows.single.idleDays('2026-12-21'), 50);
      expect(rows.single.value, 3000);

      rows = await db.watchSlowMoving(today: '2027-03-01', days: 60).first;
      // 按压货金额排序；库存为 0 的保温杯、洗衣粉不算
      expect(rows.map((r) => r.product.name), [
        '深海鱼油软胶囊',
        '牙膏 薄荷味',
        '维生素C咀嚼片',
        '香皂',
      ]);
      expect(rows.first.lastSale, '2026-12-20');
    });
  });
}
