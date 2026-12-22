import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/data/database.dart';
import 'package:stock_control/data/docs.dart';
import 'package:stock_control/data/insights.dart';
import 'package:stock_control/data/partners.dart';
import 'package:stock_control/data/settings_store.dart';
import 'package:stock_control/util/format.dart';

void main() {
  const today = '2026-12-21';
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<String> product(String name, {int? warn, bool active = true}) =>
      db.saveProduct(
        ProductsCompanion.insert(
          name: name,
          purchasePrice: const Value(1000),
          stockWarning: Value(warn),
          active: Value(active),
        ),
      );

  Future<void> doc(
    DocType t,
    String id,
    int qty,
    int daysAgo, {
    String? expiry,
  }) => db.createDoc(
    type: t,
    date: addDays(today, -daysAgo),
    lines: [
      NewDocLine(productId: id, qty: qty, unitPrice: 1500, expiryDate: expiry),
    ],
  );

  Future<StockOutlook> of(String id) async =>
      (await db.watchOutlook(today, productId: id).first).single;

  group('够卖几天', () {
    test('最近 30 天卖得多的，按 30 天平均', () async {
      final p = await product('牙膏');
      await doc(DocType.purchase, p, 200, 80);
      await doc(DocType.sale, p, 60, 60); // 30 天以外的不算
      await doc(DocType.sale, p, 40, 20);
      await doc(DocType.sale, p, 25, 5);
      await doc(DocType.saleReturn, p, 5, 4);
      final o = await of(p);
      expect(o.qty, 80);
      expect(o.perDay, closeTo(60 / 30, 1e-9));
      expect(o.sellDays, 40);
      expect(o.care, Care.none);
      expect(o.lineDays, 40);
    });

    test('30 天里不到两张单的，按 90 天平均', () async {
      final p = await product('卷纸');
      await doc(DocType.purchase, p, 300, 120);
      await doc(DocType.sale, p, 90, 70);
      await doc(DocType.sale, p, 90, 3);
      final o = await of(p);
      expect(o.perDay, closeTo(180 / 90, 1e-9));
      expect(o.sellDays, 60);
    });

    test('刚开始卖的，从第一次进货算起，至少按 7 天', () async {
      final a = await product('新货一');
      await doc(DocType.purchase, a, 50, 9);
      await doc(DocType.sale, a, 5, 6);
      await doc(DocType.sale, a, 5, 1);
      expect((await of(a)).perDay, closeTo(10 / 10, 1e-9));

      final b = await product('新货二');
      await doc(DocType.purchase, b, 50, 1);
      await doc(DocType.sale, b, 7, 1);
      await doc(DocType.sale, b, 7, 0);
      final o = await of(b);
      expect(o.perDay, closeTo(14 / 7, 1e-9));
      expect(o.sellDays, 18);
    });

    test('最近没卖的不估；作废的单不算', () async {
      final p = await product('雨伞');
      await doc(DocType.purchase, p, 10, 200);
      await doc(DocType.sale, p, 3, 150);
      var o = await of(p);
      expect((o.perDay, o.sellDays, o.lineDays), (0, null, null));
      expect(o.care, Care.none);

      final id = await db.createDoc(
        type: DocType.sale,
        date: today,
        lines: [NewDocLine(productId: p, qty: 6, unitPrice: 100)],
      );
      expect((await of(p)).perDay, greaterThan(0));
      await db.voidDoc(id);
      o = await of(p);
      expect((o.perDay, o.qty), (0, 7));
    });
  });

  group('要留意', () {
    test('没货、账上负数、低于提醒数、一周内卖完；没进过货和不卖了的不算', () async {
      final empty = await product('没货');
      await doc(DocType.purchase, empty, 5, 40);
      await doc(DocType.sale, empty, 5, 35);
      final neg = await product('负数');
      await doc(DocType.purchase, neg, 1, 40);
      await doc(DocType.sale, neg, 3, 35);
      final low = await product('偏少', warn: 10);
      await doc(DocType.purchase, low, 8, 40);
      final soon = await product('快卖完');
      await doc(DocType.purchase, soon, 40, 40);
      await doc(DocType.sale, soon, 15, 10);
      await doc(DocType.sale, soon, 20, 2);
      final fresh = await product('刚建好');
      final off = await product('不卖了', active: false);
      await doc(DocType.purchase, off, 1, 40);
      await doc(DocType.sale, off, 1, 30);

      expect((await of(empty)).care, Care.empty);
      expect((await of(neg)).care, Care.negative);
      expect((await of(low)).care, Care.low);
      final s = await of(soon);
      expect((s.care, s.sellDays), (Care.soon, 4));
      expect((await of(fresh)).care, Care.none);
      expect((await of(fresh)).moved, isFalse);
      expect((await of(off)).care, Care.none);

      final all = await db.watchOutlook(today).first;
      expect(all.map((o) => o.product.name), [
        '负数',
        '没货',
        '快卖完',
        '偏少',
        '刚建好',
        '不卖了',
      ]);
      expect(all.where((o) => o.needsRestock).length, 4);
    });

    test('快到期：和卖完比，哪个先来提醒哪个；到期时大约还剩多少', () async {
      final fish = await product('鱼油');
      await doc(DocType.purchase, fish, 22, 20, expiry: addDays(today, 40));
      await doc(DocType.sale, fish, 2, 12);
      await doc(DocType.sale, fish, 3, 2);
      var o = await of(fish);
      // 21 天卖了 5 个，剩 17 个：够卖 71 天，40 天到期
      expect(o.qty, 17);
      expect(o.sellDays, 71);
      expect((o.care, o.expiryDays, o.lineDays), (Care.expiring, 40, 40));
      expect(o.leftAtExpiry, (17 - 5 / 21 * 40).round());
      expect(o.leftAtExpiry, 7);
      expect(o.needsRestock, isFalse);

      // 提醒天数改成 30 天，就先不提醒
      await db.setSetting(SettingKeys.expiryWarnDays, '30');
      o = await of(fish);
      expect((o.care, o.lineDays), (Care.none, 71));

      // 卖得快，到期前卖得完，提醒「快卖完」
      await db.setSetting(SettingKeys.expiryWarnDays, '90');
      await doc(DocType.sale, fish, 13, 0);
      o = await of(fish);
      expect(o.care, Care.soon);
      expect(o.leftAtExpiry, 0);
    });

    test('有一批过期了，排在最前面几个里', () async {
      final p = await product('面膜');
      await doc(DocType.purchase, p, 10, 60, expiry: addDays(today, -3));
      await doc(DocType.purchase, p, 10, 5, expiry: addDays(today, 300));
      final o = await of(p);
      expect((o.care, o.expiryDays, o.lineDays), (Care.expired, -3, 0));
      expect(o.batches.length, 2);
      expect(o.leftAtExpiry, 10);
    });
  });

  test('进出记录：新的在前，每行带当时剩多少', () async {
    final p = await product('牙膏');
    await doc(DocType.purchase, p, 50, 10);
    await doc(DocType.sale, p, 8, 5);
    await doc(DocType.adjust, p, -2, 3);
    await doc(DocType.saleReturn, p, 1, 1);
    await doc(DocType.purchaseReturn, p, 5, 1);
    final moves = await db.watchMoves(p).first;
    expect(moves.map((m) => (m.type, m.change, m.balance)), [
      (DocType.purchaseReturn, -5, 36),
      (DocType.saleReturn, 1, 41),
      (DocType.adjust, -2, 40),
      (DocType.sale, -8, 42),
      (DocType.purchase, 50, 50),
    ]);
    expect(moves.first.balance, await db.productStock(p));
  });

  test('常买的在前；最近一次卖给谁', () async {
    final a = await product('A'),
        b = await product('B'),
        c = await product('C');
    final zhang = await db.saveCustomer(name: '张记');
    Future<void> sell(List<String> ids, int ago, [String? who]) => db.createDoc(
      type: DocType.sale,
      date: addDays(today, -ago),
      customerId: who,
      lines: [
        for (final id in ids)
          NewDocLine(productId: id, qty: 1, unitPrice: 100 + ago),
      ],
    );
    await sell([a, b], 100, zhang);
    await sell([b], 10, zhang);
    await sell([c], 5);
    await sell([c], 4);
    expect(
      await db.frequentProducts(sale: true, customerId: zhang, today: today),
      [b, a],
    );
    expect(await db.frequentProducts(sale: true, today: today), [c, b]);
    expect(await db.frequentProducts(sale: false, today: today), isEmpty);
    final last = (await db.watchLastSale(b).first)!;
    expect((last.customerName, last.unitPrice), ('张记', 110));
    expect((await db.watchLastSale(c).first)!.customerName, isNull);
  });
}
