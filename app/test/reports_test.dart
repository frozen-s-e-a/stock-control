import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:stock_control/data/database.dart';
import 'package:stock_control/data/docs.dart';
import 'package:stock_control/data/partners.dart';
import 'package:stock_control/data/reports.dart';
import 'package:stock_control/data/settings_store.dart';

/// 示例数据，与设计稿一致
class Sample {
  late String vc, fishOil, toothpaste, powder, cup;
  late String zhang, li;
  late String saleBig;

  Future<void> load(AppDatabase db) async {
    final cats = await db.watchCategories().first;
    Future<String> p(
      String name,
      int cat,
      int carton,
      int buy,
      int sell, {
      int? warn,
    }) => db.saveProduct(
      ProductsCompanion.insert(
        name: name,
        categoryId: Value(cats[cat].id),
        cartonQty: Value(carton),
        purchasePrice: Value(buy),
        salePrice: Value(sell),
        stockWarning: Value(warn),
      ),
    );
    vc = await p('维生素C咀嚼片', 0, 24, 1850, 2990, warn: 10);
    fishOil = await p('深海鱼油软胶囊', 0, 20, 4500, 6800, warn: 30);
    toothpaste = await p('牙膏 薄荷味', 1, 48, 650, 990);
    powder = await p('洗衣粉', 1, 6, 1500, 2280);
    cup = await p('不锈钢保温杯', 2, 1, 3500, 5900);
    zhang = await db.saveCustomer(name: '张记便利店');
    li = await db.saveCustomer(name: '李姐超市');

    NewDocLine l(String id, int q, int price) =>
        NewDocLine(productId: id, qty: q, unitPrice: price);

    // 月初进货
    await db.createDoc(
      type: DocType.purchase,
      date: '2026-12-01',
      lines: [
        l(vc, 74, 1850),
        l(fishOil, 27, 4500),
        l(toothpaste, 52, 650),
        l(powder, 9, 1500),
        l(cup, 1, 3500),
      ],
    );
    await db.createDoc(
      type: DocType.sale,
      date: '2026-12-08',
      customerId: zhang,
      lines: [l(toothpaste, 48, 990), l(powder, 6, 2280)],
    );
    await db.createDoc(
      type: DocType.sale,
      date: '2026-12-15',
      customerId: zhang,
      lines: [l(vc, 24, 2990)],
    );
    await db.createDoc(
      type: DocType.purchase,
      date: '2026-12-20',
      lines: [l(toothpaste, 96, 650)],
    );
    await db.createDoc(
      type: DocType.sale,
      date: '2026-12-20',
      customerId: li,
      lines: [l(fishOil, 2, 6800), l(cup, 1, 5900)],
    );
    saleBig = await db.createDoc(
      type: DocType.sale,
      date: '2026-12-20',
      customerId: zhang,
      lines: [l(vc, 48, 2990), l(toothpaste, 48, 990), l(powder, 3, 2280)],
    );
  }
}

void main() {
  late AppDatabase db;
  late Sample s;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    s = Sample();
    await s.load(db);
  });

  tearDown(() => db.close());

  test('每日销售汇总：金额、毛利、单数与设计稿一致', () async {
    final rows = await db
        .watchSalesByProduct(from: '2026-12-20', to: '2026-12-20')
        .first;
    expect(rows.map((r) => r.product.name).toList(), [
      '维生素C咀嚼片',
      '牙膏 薄荷味',
      '深海鱼油软胶囊',
      '洗衣粉',
      '不锈钢保温杯',
    ]);
    expect(rows.map((r) => r.amount).toList(), [
      143520,
      47520,
      13600,
      6840,
      5900,
    ]);
    expect(rows.map((r) => r.profit).toList(), [
      54720,
      16320,
      4600,
      2340,
      2400,
    ]);
    final t = await db
        .watchSalesTotals(from: '2026-12-20', to: '2026-12-20')
        .first;
    expect(t.amount, 217380);
    expect(t.profit, 80380);
    expect(t.docCount, 2);
    expect(t.qty, 102);
  });

  test('客户汇总：张记便利店本月按商品', () async {
    final rows = await db
        .watchSalesByProduct(
          from: '2026-12-01',
          to: '2026-12-20',
          customerId: s.zhang,
        )
        .first;
    expect(
      {for (final r in rows) r.product.name: r.qty},
      {'维生素C咀嚼片': 72, '牙膏 薄荷味': 96, '洗衣粉': 9},
    );
    final t = await db
        .watchSalesTotals(
          from: '2026-12-01',
          to: '2026-12-20',
          customerId: s.zhang,
        )
        .first;
    expect(t.amount, 330840);
    expect(t.docCount, 3);
  });

  test('结存：当前与历史日期', () async {
    final now = await db.watchStock().first;
    final byName = {for (final r in now) r.product.name: r.qty};
    expect(byName, {
      '维生素C咀嚼片': 2,
      '深海鱼油软胶囊': 25,
      '牙膏 薄荷味': 52,
      '洗衣粉': 0,
      '不锈钢保温杯': 0,
    });
    final early = await db.watchStock(date: '2026-12-08').first;
    expect({for (final r in early) r.product.name: r.qty}['牙膏 薄荷味'], 52 - 48);
    final cats = await db.watchCategories().first;
    final health = await db.watchStock(categoryId: cats[0].id).first;
    expect(health.length, 2);
  });

  test('退货冲减销售和毛利，作废后不再计入', () async {
    final ret = await db.createDoc(
      type: DocType.saleReturn,
      date: '2026-12-20',
      customerId: s.zhang,
      lines: [NewDocLine(productId: s.vc, qty: 4, unitPrice: 2990)],
    );
    var t = await db
        .watchSalesTotals(from: '2026-12-20', to: '2026-12-20')
        .first;
    expect(t.amount, 217380 - 4 * 2990);
    expect(t.profit, 80380 - 4 * (2990 - 1850));
    expect(t.docCount, 2, reason: '退货单不算销售单数');
    expect(await db.productStock(s.vc), 6);

    await db.voidDoc(ret);
    await db.voidDoc(s.saleBig);
    t = await db.watchSalesTotals(from: '2026-12-20', to: '2026-12-20').first;
    expect(t.amount, 19500);
    expect(await db.productStock(s.vc), 50);
    final list = await db.watchDocs(from: '2026-12-20', to: '2026-12-20').first;
    expect(list.length, 2, reason: '作废的单据不在列表中');
  });

  test('毛利按开单时的进价计算，之后改进价不影响历史', () async {
    await db.saveProduct(
      const ProductsCompanion(
        name: Value('维生素C咀嚼片'),
        purchasePrice: Value(2000),
      ),
      id: s.vc,
    );
    final rows = await db
        .watchSalesByProduct(from: '2026-12-20', to: '2026-12-20')
        .first;
    expect(rows.first.profit, 54720);
  });

  test('单据列表与详情', () async {
    final all = await db.watchDocs().first;
    expect(all.first.doc.docNo, 'XS20261220-002');
    expect(all.first.partnerName, '张记便利店');
    expect(all.first.lineCount, 3);
    expect(all.first.totalQty, 99);
    final sales = await db.watchDocs(types: {DocType.sale}).first;
    expect(sales.length, 4);
    final detail = await db.getDocDetail(s.saleBig);
    expect(detail!.customer!.name, '张记便利店');
    expect(detail.lines.map((l) => l.product.name).toList(), [
      '维生素C咀嚼片',
      '牙膏 薄荷味',
      '洗衣粉',
    ]);
    expect(detail.doc.totalAmount, 197880);
    expect(detail.totalQty, 99);
  });

  test('进货记录', () async {
    final rows = await db
        .watchPurchases(from: '2026-12-20', to: '2026-12-20')
        .first;
    expect(rows.single.product.name, '牙膏 薄荷味');
    expect(rows.single.amount, 62400);
  });

  test('首页：今日数据与库存预警', () async {
    final d = await db.watchDashboard('2026-12-20').first;
    expect(d.sales.amount, 217380);
    expect(d.purchaseAmount, 62400);
    expect(d.warnings.map((w) => w.product.name).toSet(), {
      '维生素C咀嚼片',
      '深海鱼油软胶囊',
      '洗衣粉',
      '不锈钢保温杯',
    });
  });

  test('客户列表：本月金额、单数、最近日期', () async {
    final list = await db.watchCustomers(month: '2026-12').first;
    expect(list.first.customer.name, '张记便利店');
    expect(list.first.monthAmount, 330840);
    expect(list.first.monthDocs, 3);
    expect(list.first.lastDate, '2026-12-20');
    final found = await db.watchCustomers(month: '2026-12', query: '李').first;
    expect(found.single.monthAmount, 19500);
    await expectLater(
      db.saveCustomer(name: '李姐超市'),
      throwsA(isA<BusinessException>()),
    );
  });

  test('供应商增删', () async {
    final id = await db.saveSupplier(name: '某某批发');
    expect((await db.watchSuppliers().first).single.name, '某某批发');
    await db.deleteSupplier(id);
    expect(await db.watchSuppliers().first, isEmpty);
  });

  test('设置读写与备份提醒', () async {
    await db.setSetting(SettingKeys.shopName, ' 小店 ');
    expect((await db.getShopInfo()).name, '小店');
    await db.setSetting(SettingKeys.shopName, '');
    expect((await db.getShopInfo()).name, isNull);

    final now = DateTime(2026, 12, 20);
    expect(backupDue({}, now), isTrue);
    expect(
      backupDue({SettingKeys.lastBackupAt: '2026-12-18T10:00:00'}, now),
      isFalse,
    );
    expect(
      backupDue({SettingKeys.lastBackupAt: '2026-12-10T10:00:00'}, now),
      isTrue,
    );
    expect(backupDue({SettingKeys.backupRemindDays: '0'}, now), isFalse);
  });

  test('从第 1 版数据库升级：补齐成本价，库存不变', () async {
    final raw = sql.sqlite3.openInMemory();
    final v1 = AppDatabase(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
    );
    final pid = await v1.saveProduct(
      ProductsCompanion.insert(name: '牙膏', purchasePrice: const Value(650)),
    );
    await v1.createDoc(
      type: DocType.sale,
      date: '2026-12-20',
      lines: [NewDocLine(productId: pid, qty: 2, unitPrice: 990)],
    );
    await v1.close();
    // 还原成第 1 版结构
    raw.execute('DROP VIEW v_stock_move');
    raw.execute('DROP TABLE setting');
    raw.execute('ALTER TABLE doc_line DROP COLUMN expiry_date');
    raw.execute('ALTER TABLE product DROP COLUMN shelf_life_months');
    raw.execute('ALTER TABLE doc_line DROP COLUMN cost_price');
    raw.execute('''
      CREATE VIEW v_stock_move AS
      SELECT d.doc_date, d.doc_type, d.customer_id, d.supplier_id,
             l.product_id, l.qty, l.unit_price, l.amount,
             CASE d.doc_type WHEN 'sale' THEN -l.qty ELSE l.qty END AS signed_qty
      FROM doc_line l JOIN doc d ON d.id = l.doc_id
      WHERE l.deleted = 0 AND d.deleted = 0''');
    raw.execute('PRAGMA user_version = 1');

    final v2 = AppDatabase(NativeDatabase.opened(raw));
    expect(await v2.productStock(pid), -2);
    final t = await v2
        .watchSalesTotals(from: '2026-12-20', to: '2026-12-20')
        .first;
    expect(t.cost, 2 * 650);
    await v2.setSetting(SettingKeys.shopName, '小店');
    expect(await v2.getSetting(SettingKeys.shopName), '小店');
    await v2.close();
  });

  test('从第 2 版数据库升级：加上保质期、到期日', () async {
    final raw = sql.sqlite3.openInMemory();
    final old = AppDatabase(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
    );
    final pid = await old.saveProduct(
      ProductsCompanion.insert(name: '鱼油', purchasePrice: const Value(4500)),
    );
    await old.createDoc(
      type: DocType.purchase,
      date: '2026-12-01',
      lines: [NewDocLine(productId: pid, qty: 5, unitPrice: 4500)],
    );
    await old.close();
    raw.execute('ALTER TABLE doc_line DROP COLUMN expiry_date');
    raw.execute('ALTER TABLE product DROP COLUMN shelf_life_months');
    raw.execute('PRAGMA user_version = 2');

    final v3 = AppDatabase(NativeDatabase.opened(raw));
    expect(await v3.productStock(pid), 5);
    await v3.saveProduct(
      ProductsCompanion(
        name: const Value('鱼油'),
        shelfLifeMonths: const Value(24),
      ),
      id: pid,
    );
    await v3.createDoc(
      type: DocType.purchase,
      date: '2026-12-10',
      lines: [
        NewDocLine(
          productId: pid,
          qty: 3,
          unitPrice: 4500,
          expiryDate: '2028-12-01',
        ),
      ],
    );
    final p = await (v3.select(
      v3.products,
    )..where((p) => p.id.equals(pid))).getSingle();
    expect(p.shelfLifeMonths, 24);
    expect(await v3.productStock(pid), 8);
    await v3.close();
  });
}
