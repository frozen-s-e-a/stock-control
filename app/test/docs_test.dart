import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:stock_control/data/database.dart';
import 'package:stock_control/data/docs.dart';
import 'package:stock_control/data/drafts.dart';
import 'package:stock_control/data/partners.dart';
import 'package:stock_control/data/reports.dart';
import 'package:stock_control/data/settings_store.dart';
import 'package:stock_control/services/product_import.dart';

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

  NewDocLine l(String id, int q, int price) =>
      NewDocLine(productId: id, qty: q, unitPrice: price);

  Future<Product> get(String id) =>
      (db.select(db.products)..where((p) => p.id.equals(id))).getSingle();

  group('改单', () {
    test('单号不变，库存、金额、报表都跟着变；原有商品的成本不变', () async {
      final before = (await db.getDocDetail(s.saleBig))!;
      // 进价后来涨了，不影响这张旧单
      await db.saveProduct(
        const ProductsCompanion(
          name: Value('维生素C咀嚼片'),
          purchasePrice: Value(2500),
        ),
        id: s.vc,
      );
      await db.updateDoc(
        s.saleBig,
        date: '2026-12-19',
        customerId: s.li,
        note: '改过',
        lines: [l(s.vc, 24, 3000), l(s.fishOil, 1, 6800)],
      );
      final d = (await db.getDocDetail(s.saleBig))!;
      expect(d.doc.docNo, before.doc.docNo);
      expect(d.doc.docDate, '2026-12-19');
      expect(d.customer!.name, '李姐超市');
      expect(d.doc.note, '改过');
      expect(d.doc.totalAmount, 24 * 3000 + 6800);
      expect(d.lines.map((x) => (x.product.name, x.line.costPrice)), [
        ('维生素C咀嚼片', 1850),
        ('深海鱼油软胶囊', 4500),
      ]);
      expect(d.profit, 24 * (3000 - 1850) + (6800 - 4500));
      expect(await db.productStock(s.vc), 2 + 48 - 24);
      expect(await db.productStock(s.toothpaste), 52 + 48);
      expect(await db.productStock(s.fishOil), 25 - 1);
      final t = await db
          .watchSalesTotals(from: '2026-12-19', to: '2026-12-19')
          .first;
      expect(t.amount, 24 * 3000 + 6800);
    });

    test('空单、作废的单不能改', () async {
      await expectLater(
        () => db.updateDoc(s.saleBig, date: '2026-12-20', lines: const []),
        throwsA(isA<BusinessException>()),
      );
      await db.voidDoc(s.saleBig);
      await expectLater(
        db.updateDoc(s.saleBig, date: '2026-12-20', lines: [l(s.vc, 1, 100)]),
        throwsA(isA<BusinessException>()),
      );
    });
  });

  test('作废后能在「作废」里找到，恢复后重新计入', () async {
    await db.voidDoc(s.saleBig);
    expect(await db.productStock(s.vc), 50);
    final voided = await db.watchDocs(voided: true).first;
    expect(voided.single.doc.id, s.saleBig);
    await db.restoreDoc(s.saleBig);
    expect(await db.productStock(s.vc), 2);
    expect(await db.watchDocs(voided: true).first, isEmpty);
  });

  test('搜单据：客户、单号、商品名、备注', () async {
    Future<int> n(String q, {Set<DocType>? types}) async =>
        (await db.watchDocs(query: q, types: types).first).length;
    expect(await n('张记'), 3);
    expect(await n('XS20261220'), 2);
    expect(await n('保温杯'), 2);
    expect(await n('保温杯', types: {DocType.sale}), 1);
    expect(await n('%'), 0);
    await db.createDoc(
      type: DocType.sale,
      date: '2026-12-20',
      note: '下午送',
      lines: [l(s.vc, 1, 100)],
    );
    expect(await n('下午'), 1);
  });

  test('每天、每月、最近七天的账', () async {
    final days = await db
        .watchDayTotals(from: '2026-12-01', to: '2026-12-31')
        .first;
    expect(days.map((d) => d.period), [
      '2026-12-01',
      '2026-12-08',
      '2026-12-15',
      '2026-12-20',
    ]);
    final last = days.last;
    expect(
      (last.sales, last.profit, last.docCount, last.purchases),
      (217380, 80380, 2, 62400),
    );
    final week = await db.watchWeek('2026-12-21').first;
    expect(week.length, 7);
    expect(week.first.period, '2026-12-15');
    expect(week.map((d) => d.sales), [71760, 0, 0, 0, 0, 217380, 0]);
    await db.createDoc(
      type: DocType.saleReturn,
      date: '2026-11-30',
      customerId: s.zhang,
      lines: [l(s.vc, 1, 2990)],
    );
    final months = await db.watchMonthTotals().first;
    expect(months.map((m) => (m.period, m.sales)), [
      ('2026-12', days.fold<int>(0, (a, d) => a + d.sales)),
      ('2026-11', -2990),
    ]);
  });

  test('每个客户拿了什么货，一次列全；散客单独一组', () async {
    await db.createDoc(
      type: DocType.sale,
      date: '2026-12-20',
      lines: [l(s.fishOil, 1, 7000)],
    );
    final totals = await db
        .watchCustomerTotals(from: '2026-12-01', to: '2026-12-31')
        .first;
    expect(totals.map((t) => (t.customer?.name, t.amount, t.docCount)), [
      ('张记便利店', 330840, 3),
      ('李姐超市', 19500, 1),
      (null, 7000, 1),
    ]);
    final rows = await db.customerProducts(
      from: '2026-12-01',
      to: '2026-12-31',
    );
    expect(rows.map((r) => (r.customerName, r.product.name, r.qty)), [
      ('张记便利店', '维生素C咀嚼片', 72),
      ('张记便利店', '牙膏 薄荷味', 96),
      ('张记便利店', '洗衣粉', 9),
      ('李姐超市', '深海鱼油软胶囊', 2),
      ('李姐超市', '不锈钢保温杯', 1),
      (null, '深海鱼油软胶囊', 1),
    ]);
  });

  test('供应商：本月进货、只看他家的进货记录', () async {
    final sup = await db.saveSupplier(name: '华东批发', phone: '138');
    await db.createDoc(
      type: DocType.purchase,
      date: '2026-12-18',
      supplierId: sup,
      lines: [l(s.vc, 24, 1900)],
    );
    final list = await db.watchSuppliersWithStats(month: '2026-12').first;
    expect(
      (list.single.monthAmount, list.single.monthDocs, list.single.lastDate),
      (24 * 1900, 1, '2026-12-18'),
    );
    final rows = await db
        .watchPurchases(from: '2026-12-01', to: '2026-12-31', supplierId: sup)
        .first;
    expect(rows.single.supplierName, '华东批发');
    expect(await db.watchDocs(supplierId: sup).first, hasLength(1));
  });

  group('没开完的单', () {
    test('存下来再读出来，一样不少；删掉的商品自动去掉', () async {
      final zhang = await db.getCustomer(s.zhang);
      final gone = await db.saveProduct(ProductsCompanion.insert(name: '临时的'));
      await db.saveOrderDraft(
        DocType.sale,
        OrderDraft(
          customer: zhang,
          note: ' 送上楼 ',
          lines: [
            DraftLine(
              product: await get(s.vc),
              qty: 48,
              unitPrice: 2900,
              byCarton: true,
            ),
            DraftLine(product: await get(gone), qty: 1, unitPrice: 1),
          ],
        ),
      );
      final settings = await db.watchSettings().first;
      expect(pendingDrafts(settings), {DocType.sale: 2});
      await db.deleteProduct(gone);
      final d = (await db.loadOrderDraft(DocType.sale))!;
      expect((d.partnerName, d.note), ('张记便利店', '送上楼'));
      expect(d.lines.single.qty, 48);
      expect(d.lines.single.byCarton, isTrue);
      expect(await db.loadOrderDraft(DocType.purchase), isNull);
      await db.clearDraft(DocType.sale);
      expect(await db.loadOrderDraft(DocType.sale), isNull);
    });

    test('盘点填了一半也留着', () async {
      await db.saveCountDraft({s.vc: ('1', '2'), s.cup: ('', '3')}, '下午盘');
      final d = (await db.loadCountDraft())!;
      expect(d.counts[s.vc], ('1', '2'));
      expect(d.products.map((p) => p.name), ['维生素C咀嚼片', '不锈钢保温杯']);
      expect(d.note, '下午盘');
      await db.saveCountDraft(const {}, '');
      expect(await db.loadCountDraft(), isNull);
    });
  });

  group('箱码、条形码', () {
    test('扫单个的码是一个，扫整箱的码是一箱；两种码都不能和别的商品重', () async {
      final id = await db.saveProduct(
        ProductsCompanion.insert(
          name: '洗发水',
          barcode: const Value('6901'),
          cartonBarcode: const Value(' 16901 '),
          cartonQty: const Value(12),
        ),
      );
      expect((await db.findByCode('6901'))!.carton, isFalse);
      final box = (await db.findByCode('16901'))!;
      expect((box.product.id, box.carton), (id, true));
      expect(await db.findByCode('999'), isNull);
      expect((await db.watchProducts(query: '16901').first).length, 1);

      Future<void> add(String? code, String? cartonCode) => db.saveProduct(
        ProductsCompanion.insert(
          name: '别的',
          barcode: Value(code),
          cartonBarcode: Value(cartonCode),
        ),
      );
      await expectLater(add('16901', null), throwsA(isA<BusinessException>()));
      await expectLater(add(null, '6901'), throwsA(isA<BusinessException>()));
      await expectLater(add('7', '7'), throwsA(isA<BusinessException>()));
      await add('7', '17');
    });

    test('表格里没有条形码那一列，导入后原来的条形码还在', () async {
      await db.saveProduct(
        ProductsCompanion.insert(
          name: '洗发水',
          barcode: const Value('6901'),
          cartonBarcode: const Value('16901'),
        ),
      );
      final plan = await db.planImport(
        parseProductRows([
          ['产品名称', '售价'],
          ['洗发水', 12],
        ]),
      );
      await db.applyImport(plan);
      final p = (await db.findByCode('6901'))!.product;
      expect((p.salePrice, p.cartonBarcode), (1200, '16901'));
    });
  });

  test('从第 3 版（0.3、0.4）升级：数据都在，多出单位和箱码', () async {
    final raw = sql.sqlite3.openInMemory();
    final old = AppDatabase(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
    );
    final pid = await old.saveProduct(
      ProductsCompanion.insert(name: '鱼油', barcode: const Value('690')),
    );
    await old.createDoc(
      type: DocType.purchase,
      date: '2026-12-01',
      lines: [NewDocLine(productId: pid, qty: 5, unitPrice: 4500)],
    );
    await old.close();
    raw.execute('DROP INDEX ux_product_carton_barcode');
    raw.execute('ALTER TABLE product DROP COLUMN carton_barcode');
    raw.execute('ALTER TABLE product DROP COLUMN unit');
    raw.execute('PRAGMA user_version = 3');

    final v4 = AppDatabase(NativeDatabase.opened(raw));
    expect(await v4.productStock(pid), 5);
    await v4.saveProduct(
      const ProductsCompanion(
        name: Value('鱼油'),
        unit: Value('瓶'),
        cartonBarcode: Value('1690'),
      ),
      id: pid,
    );
    final p = (await v4.findByCode('1690'))!.product;
    expect((p.unit, p.barcode), ('瓶', '690'));
    await v4.close();
  });
}
