import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stock_control/data/database.dart';
import 'package:stock_control/data/docs.dart';
import 'package:stock_control/data/reports.dart';
import 'package:stock_control/data/settings_store.dart';
import 'package:stock_control/main.dart';
import 'package:stock_control/pages/doc_page.dart';
import 'package:stock_control/pages/import_page.dart';
import 'package:stock_control/pages/order_page.dart';
import 'package:stock_control/pages/product_page.dart';
import 'package:stock_control/services/product_import.dart';
import 'package:stock_control/ui/kit.dart';
import 'package:stock_control/util/format.dart';

import 'reports_test.dart' show Sample;

late AppDatabase db;

Future<void> settle(WidgetTester tester) async {
  // drift 查询在真实异步里执行，交替推进几次
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> start(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(StockControlApp(openDb: () => db));
  await settle(tester);
}

Future<void> tap(WidgetTester tester, Finder f) async {
  await tester.tap(f);
  await settle(tester);
}

Future<void> tapText(WidgetTester tester, String text) =>
    tap(tester, find.text(text));

Future<void> openTab(WidgetTester tester, String name) =>
    tap(tester, find.byKey(ValueKey('tab-$name')));

NavigatorState nav(WidgetTester tester) =>
    tester.state<NavigatorState>(find.byType(Navigator).first);

/// 按手机的返回键
Future<void> back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settle(tester);
}

Future<void> open(WidgetTester tester, Widget page) async {
  nav(tester).push(MaterialPageRoute(builder: (_) => page));
  await settle(tester);
}

Finder field(String label) => find.descendant(
  of: find.widgetWithText(FieldRow, label),
  matching: find.byType(TextField),
);

Finder inside(Key key, Finder f) =>
    find.descendant(of: find.byKey(key), matching: f);

Future<T> real<T>(WidgetTester tester, Future<T> Function() f) async =>
    (await tester.runAsync(f)) as T;

Future<int> stockOf(WidgetTester tester, String id) =>
    real(tester, () => db.productStock(id));

void main() {
  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
  });
  tearDown(() => db.close());

  testWidgets('新商品：从库存页加，顺手填现有库存，列表里就能看到', (tester) async {
    await start(tester);
    expect(find.text('先把商品录进来'), findsOneWidget);
    await openTab(tester, '库存');
    expect(find.text('还没有商品。'), findsOneWidget);
    await tap(tester, find.byTooltip('新商品'));

    await tester.enterText(field('名称'), '维生素C');
    await tester.enterText(field('条形码'), '6901234567890');
    await tester.enterText(field('规格'), '60粒/瓶');
    await tester.enterText(field('克重'), '120');
    await tester.enterText(field('箱规'), '24');
    await settle(tester);
    await tester.enterText(field('箱码'), '16901234567897');
    await tester.enterText(field('进价'), '18.5');
    await tester.enterText(field('卖价'), '29.9');
    await tester.enterText(field('现在有'), '50');
    await settle(tester);
    // 单位从规格里猜出来是瓶
    expect(find.text('每瓶赚 11.40，毛利 38.1%'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('save-product')));

    expect(find.text('维生素C'), findsOneWidget);
    expect(find.text('2 箱 2 瓶'), findsOneWidget);
    expect(find.text('60粒一瓶'), findsOneWidget);
    final hit = (await real(tester, () => db.findByCode('16901234567897')))!;
    expect(hit.carton, isTrue);
    final p = hit.product;
    expect((p.purchasePrice, p.salePrice, p.weightG), (1850, 2990, 120));
    expect(await stockOf(tester, p.id), 50);

    // 点开看：条形码、箱码、克重都在
    await tapText(tester, '维生素C');
    expect(find.text('6901234567890'), findsOneWidget);
    expect(find.text('16901234567897'), findsOneWidget);
    expect(find.text('120g'), findsOneWidget);
    expect(find.text('盘点，多了'), findsOneWidget);
  });

  testWidgets('名称没填、条形码重了都存不了；填了一半返回会问一句', (tester) async {
    await real(
      tester,
      () => db.saveProduct(
        ProductsCompanion.insert(name: '牙膏', barcode: const Value('111')),
      ),
    );
    await start(tester);
    await openTab(tester, '库存');
    await tap(tester, find.byTooltip('新商品'));
    await tap(tester, find.byKey(const ValueKey('save-product')));
    expect(find.text('名称要填'), findsOneWidget);

    await tester.enterText(field('名称'), '牙刷');
    await tester.enterText(field('条形码'), '111');
    await tap(tester, find.byKey(const ValueKey('save-product')));
    expect(find.text('条形码 111 已经是「牙膏」的了'), findsOneWidget);

    await back(tester);
    expect(find.text('填的还没保存，不要了吗？'), findsOneWidget);
    await tapText(tester, '不要了');
    expect(find.text('按进价值 0', findRichText: true), findsNothing);
    expect(find.byKey(const ValueKey('stock-sum')), findsOneWidget);
  });

  testWidgets('卖货：选客户、点一下加一箱、加零头、改单价，存下来扣库存', (tester) async {
    final s = Sample();
    await real(tester, () => s.load(db));
    await start(tester);
    expect(await stockOf(tester, s.toothpaste), 52);
    await tap(tester, find.byKey(const ValueKey('new-sale')));

    await tap(tester, find.byKey(const ValueKey('save-doc')));
    expect(find.text('先加商品，再保存'), findsOneWidget);

    await tapText(tester, '选客户');
    await tapText(tester, '张记便利店');
    await tapText(tester, '加商品');
    // 张记上次买牙膏是 9.90
    expect(find.text('上次 9.90，还有 1 箱 4 个'), findsOneWidget);
    await tapText(tester, '牙膏 薄荷味');
    expect(find.text('加上这 1 种'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('add-done')));

    expect(find.text('475.20'), findsNWidgets(2)); // 这一行和合计
    await tapText(tester, '删掉');
    expect(find.text('一共 0 种 0 个'), findsOneWidget);
    await tapText(tester, '撤销');
    expect(find.text('475.20'), findsNWidgets(2));
    await tapText(tester, '牙膏 薄荷味');
    await tapText(tester, '加零头');
    await tester.enterText(find.byKey(const ValueKey('loose')), '1');
    await settle(tester);
    expect(find.text('1 箱 1 个，每个 9.90'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('price')), '9.5');
    await settle(tester);
    expect(find.text('一共 1 种 49 个'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('save-doc')));

    expect(find.byType(DocPage), findsOneWidget);
    expect(find.text('存好了'), findsOneWidget);
    expect(find.text('已经从库存扣掉'), findsOneWidget);
    expect(find.text('1 箱 1 个共 49 个，每个 9.50'), findsOneWidget);
    expect(await stockOf(tester, s.toothpaste), 3);
    final d = await real(
      tester,
      () => db.watchDocs(types: {DocType.sale}).first,
    );
    expect((d.first.partnerName, d.first.doc.totalAmount), ('张记便利店', 46550));
  });

  testWidgets('不够卖时会提醒，散客也能开单', (tester) async {
    final s = Sample();
    await real(tester, () => s.load(db));
    await start(tester);
    await tap(tester, find.byKey(const ValueKey('new-sale')));
    await tapText(tester, '加商品');
    await tapText(tester, '维生素C咀嚼片');
    await tap(tester, find.byKey(const ValueKey('add-done')));
    // 只剩 2 个，不够一箱，点一下加的是一个
    expect(find.text('1 个，每个 29.90'), findsOneWidget);
    await tap(tester, find.bySemanticsLabel('加一'));
    await tap(tester, find.bySemanticsLabel('加一'));
    expect(find.text('只有 2 个了'), findsOneWidget);

    await tap(tester, find.byKey(const ValueKey('save-doc')));
    expect(find.text('还没选客户'), findsOneWidget);
    await tapText(tester, '按散客存');
    expect(find.text('维生素C咀嚼片 的库存不够'), findsOneWidget);
    await tapText(tester, '再改改');
    await tap(tester, find.bySemanticsLabel('减一'));
    expect(find.text('只有 2 个了'), findsNothing);
    await tap(tester, find.byKey(const ValueKey('save-doc')));
    expect(find.byType(DocPage), findsOneWidget);
    expect(find.text('散客'), findsOneWidget);
    expect(await stockOf(tester, s.vc), 0);

    // 改散客的单，不再问选不选客户
    await tapText(tester, '更多');
    await tapText(tester, '改这张单');
    await tapText(tester, '维生素C咀嚼片');
    await tap(tester, find.bySemanticsLabel('减一'));
    await tap(tester, find.byKey(const ValueKey('save-doc')));
    expect(find.text('改好了'), findsOneWidget);
    expect(await stockOf(tester, s.vc), 1);
  });

  testWidgets('单开到一半退出来：留着，首页提醒，点进去接着开', (tester) async {
    final s = Sample();
    await real(tester, () => s.load(db));
    await start(tester);
    await tap(tester, find.byKey(const ValueKey('new-sale')));
    await tapText(tester, '选客户');
    await tapText(tester, '张记便利店');
    await tapText(tester, '加商品');
    await tapText(tester, '牙膏 薄荷味');
    await tapText(tester, '深海鱼油软胶囊');
    await tap(tester, find.byKey(const ValueKey('add-done')));
    await back(tester);
    expect(find.text('没开完的单留着了，下次点「卖货」接着开'), findsOneWidget);
    expect(find.text('没开完的单'), findsOneWidget);
    expect(find.text('卖货，2 种'), findsOneWidget);

    await tapText(tester, '没开完的单');
    expect(find.text('接着上次没开完的'), findsOneWidget);
    expect(find.text('张记便利店'), findsOneWidget);
    expect(find.text('一共 2 种 68 个'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('save-doc')));
    expect(find.byType(DocPage), findsOneWidget);
    await back(tester);
    expect(find.text('没开完的单'), findsNothing);

    // 从商品页点「卖货」，会加到没开完的单里；「重新开」清空
    await tap(tester, find.byKey(const ValueKey('new-sale')));
    await tapText(tester, '加商品');
    await tapText(tester, '深海鱼油软胶囊');
    // 点过以后按手机的返回键，也算加上了
    await back(tester);
    expect(find.text('一共 1 种 1 个'), findsOneWidget);
    await back(tester);
    await open(tester, ProductPage(productId: s.toothpaste));
    await tapText(tester, '卖货');
    // 两种都不够一箱了，各加一个
    expect(find.text('一共 2 种 2 个'), findsOneWidget);
    await tapText(tester, '重新开');
    expect(find.text('一共 0 种 0 个'), findsOneWidget);
    await back(tester);
    await back(tester);
    expect(find.text('没开完的单'), findsNothing);
  });

  testWidgets('改已经存好的单：数量改了，库存、金额跟着变，单号不变', (tester) async {
    final s = Sample();
    await real(tester, () => s.load(db));
    await start(tester);
    await open(tester, DocPage(docId: s.saleBig));
    final no = (await real(
      tester,
      () => db.getDocDetail(s.saleBig),
    ))!.doc.docNo;
    await tapText(tester, '更多');
    expect(find.text(no), findsOneWidget);
    await tapText(tester, '改这张单');
    expect(find.text('改单'), findsOneWidget);
    // 原来卖了 48 个维生素C（库存剩 2），改单时能用的是 50 个
    await tapText(tester, '维生素C咀嚼片');
    await tap(tester, find.bySemanticsLabel('减一'));
    expect(find.text('1 箱，每个 29.90'), findsOneWidget);

    // 没保存就返回，会问一句
    await back(tester);
    expect(find.text('改的还没保存，不要了吗？'), findsOneWidget);
    await tapText(tester, '接着改');
    await tap(tester, find.byKey(const ValueKey('save-doc')));
    expect(find.text('改好了'), findsOneWidget);
    expect(find.text('1,261.20'), findsOneWidget);
    expect(await stockOf(tester, s.vc), 26);
    final d = (await real(tester, () => db.getDocDetail(s.saleBig)))!;
    expect((d.doc.docNo, d.doc.totalAmount), (no, 197880 - 24 * 2990));
  });

  testWidgets('作废：能撤销，也能在搜索里找回来', (tester) async {
    final s = Sample();
    await real(tester, () => s.load(db));
    await start(tester);
    await openTab(tester, '单据');
    Future<void> voidBig() async {
      await open(tester, DocPage(docId: s.saleBig));
      await tapText(tester, '更多');
      await tapText(tester, '作废');
      await tapText(tester, '作废');
      expect(await stockOf(tester, s.vc), 50);
    }

    await voidBig();
    await tapText(tester, '撤销');
    expect(await stockOf(tester, s.vc), 2);

    await voidBig();
    await tap(tester, find.byTooltip('搜单据'));
    await tapText(tester, '作废');
    expect(find.text('1 张'), findsOneWidget);
    await tapText(tester, '张记便利店');
    expect(find.text('已作废，不算库存'), findsOneWidget);
    await tapText(tester, '恢复这张单');
    expect(await stockOf(tester, s.vc), 2);
    expect(find.text('已经从库存扣掉'), findsOneWidget);
  });

  testWidgets('进货价变了，问要不要改商品资料里的进价', (tester) async {
    final s = Sample();
    await real(tester, () => s.load(db));
    await start(tester);
    await tap(tester, find.byKey(const ValueKey('new-purchase')));
    await tapText(tester, '加商品');
    await tapText(tester, '洗衣粉');
    await tap(tester, find.byKey(const ValueKey('add-done')));
    expect(find.text('到期日'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('price')), '16');
    await settle(tester);
    expect(find.text('进价 15.00'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('save-doc')));
    expect(find.text('进价变了'), findsOneWidget);
    expect(find.text('15.00 → 16.00'), findsOneWidget);
    await tapText(tester, '改成新的');
    // 再改月初那张旧进货单（当时 15 元）的数量，不会问要不要改回旧价
    final oldDoc = (await real(
      tester,
      () => db.watchDocs(types: {DocType.purchase}).first,
    )).last.doc;
    await open(tester, DocPage(docId: oldDoc.id));
    await tapText(tester, '更多');
    await tapText(tester, '改这张单');
    await tapText(tester, '维生素C咀嚼片');
    await tap(tester, find.bySemanticsLabel('加一'));
    await tap(tester, find.byKey(const ValueKey('save-doc')));
    expect(find.text('改好了'), findsOneWidget);
    expect(find.text('进价变了'), findsNothing);
    final p = await real(
      tester,
      () => (db.select(
        db.products,
      )..where((p) => p.id.equals(s.powder))).getSingle(),
    );
    expect(p.purchasePrice, 1600);
    expect(await stockOf(tester, s.powder), 6);
  });

  testWidgets('盘点：按分类列出，填了的才改；填一半退出也留着', (tester) async {
    final s = Sample();
    await real(tester, () => s.load(db));
    await start(tester);
    expect(await stockOf(tester, s.powder), 0);
    await openTab(tester, '更多');
    await tapText(tester, '盘点');
    await tapText(tester, '按分类列出');
    await tapText(tester, '日用品');
    final row = ValueKey('count-${s.powder}');
    await tester.enterText(inside(row, find.byType(TextField)).at(1), '2');
    await settle(tester);
    expect(find.text('多 2 个'), findsOneWidget);
    expect(find.textContaining('填了 1 种，1 种对不上'), findsOneWidget);

    await back(tester);
    expect(find.text('没盘完的留着了，下次接着盘'), findsOneWidget);
    await tapText(tester, '盘点');
    expect(find.text('接着上次没盘完的'), findsOneWidget);
    expect(find.text('多 2 个'), findsOneWidget);

    await tap(tester, find.byKey(const ValueKey('save-stocktake')));
    expect(find.text('把 1 种的库存改成实际的数？'), findsOneWidget);
    await tester.tap(find.text('保存').last);
    await settle(tester);
    expect(find.byType(DocPage), findsOneWidget);
    expect(find.text('库存改成了实际的数'), findsOneWidget);
    expect(await stockOf(tester, s.powder), 2);

    // 从商品页盘这一个
    await open(tester, ProductPage(productId: s.fishOil));
    await tap(tester, find.text('盘点').last);
    final fish = ValueKey('count-${s.fishOil}');
    await tester.enterText(inside(fish, find.byType(TextField)).at(0), '1');
    await settle(tester);
    expect(find.text('少 5 个'), findsOneWidget);
    await back(tester);
    await tapText(tester, '接着填');
    await tap(tester, find.byKey(const ValueKey('save-stocktake')));
    expect(await stockOf(tester, s.fishOil), 20);
    expect(find.byType(ProductPage), findsOneWidget);
  });

  testWidgets('首页：点哪天看哪天；快到期的点进去看保质期', (tester) async {
    final s = Sample();
    final today = todayYmd();
    await real(tester, () async {
      await s.load(db);
      await db.createDoc(
        type: DocType.purchase,
        date: today,
        lines: [
          NewDocLine(
            productId: s.fishOil,
            qty: 40,
            unitPrice: 4500,
            expiryDate: addDays(today, 10),
          ),
        ],
      );
      await db.createDoc(
        type: DocType.sale,
        date: addDays(today, -2),
        customerId: s.li,
        lines: [NewDocLine(productId: s.cup, qty: 1, unitPrice: 12345)],
      );
      await db.setSetting(
        SettingKeys.lastBackupAt,
        DateTime.now().toIso8601String(),
      );
    });
    await start(tester);
    expect(find.text('今天卖了'), findsOneWidget);
    expect(find.text('备份'), findsNothing);
    await tap(tester, find.byKey(const ValueKey('week-4')));
    final day = addDays(today, -2);
    final sold = await real(tester, () => db.watchWeek(today).first);
    expect(find.text('${weekdayOf(day)}卖了'), findsOneWidget);
    expect(sold[4].sales, greaterThanOrEqualTo(12345));
    expect(
      inside(
        const ValueKey('day-sales'),
        find.text(formatYuanGrouped(sold[4].sales)),
      ),
      findsOneWidget,
    );
    expect(find.text('10 天到期'), findsOneWidget);
    await tapText(tester, '10 天到期');
    expect(find.byType(ProductPage), findsOneWidget);
    expect(find.text('保质期还剩'), findsOneWidget);
    expect(find.text('10 天'), findsOneWidget);
    // 卖货时提醒先发快到期的
    await tapText(tester, '卖货');
    expect(find.textContaining('到期，先发这批'), findsOneWidget);
  });

  testWidgets('没备份过，首页会提醒', (tester) async {
    await real(tester, () => Sample().load(db));
    await start(tester);
    expect(find.text('还没备份过'), findsWidgets);
    await tap(tester, find.byKey(const ValueKey('backup-due')));
    expect(find.text('现在备份'), findsOneWidget);
  });

  testWidgets('五种单都留着没开完、又该备份时，首页照样放得下', (tester) async {
    final s = Sample();
    await real(tester, () async {
      await s.load(db);
      for (final t in DocType.values) {
        await db.setSetting(
          'draft_${t.code}',
          '{"l":[{"p":"${s.vc}","q":1,"u":1,"b":"","x":1}]}',
        );
      }
    });
    await start(tester);
    expect(find.text('没开完的单'), findsNWidgets(4));
    expect(find.text('没盘完的货'), findsOneWidget);
    expect(find.text('去库存看'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('每一页都打得开', (tester) async {
    final s = Sample();
    await real(tester, () => s.load(db));
    await start(tester);
    await openTab(tester, '单据');
    await openTab(tester, '更多');
    await tapText(tester, '报表');
    for (final (name, must) in [
      ('卖了多少', '导出'),
      ('每个客户拿了多少货', '导出'),
      ('进了多少货', '每次进货'),
      ('库存还有多少', '要补货'),
      ('卖不动的', '半年'),
      ('快到期的', '还没有填过到期日的货。\n进货时点开商品那一行，填上到期日，这里就会有。'),
    ]) {
      await tapText(tester, name);
      expect(find.text(must), findsOneWidget, reason: name);
      await back(tester);
    }
    await back(tester);
    for (final (name, must) in [
      ('客户和供应商', '加客户'),
      ('商品分类', '加分类'),
      ('用 Excel 导入、导出', '拿空模板'),
      ('备份', '现在备份'),
      ('设置', '快到期时提醒'),
    ]) {
      await tapText(tester, name);
      expect(find.text(must), findsOneWidget, reason: name);
      await back(tester);
    }
    await tapText(tester, '退货');
    await tapText(tester, '客户退回来');
    expect(find.byType(OrderPage), findsOneWidget);
    await back(tester);
    await tapText(tester, '客户和供应商');
    await tapText(tester, '张记便利店');
    await tapText(tester, '单据');
    await back(tester);
    await tapText(tester, '供应商');
    await tapText(tester, '加供应商');
    await tester.enterText(field('名字'), '鑫源批发部');
    await tapText(tester, '保存');
    await tapText(tester, '鑫源批发部');
    expect(find.text('0 张进货单'), findsOneWidget);
    await back(tester);
    await back(tester);
    // 在别的标签页按返回，先回到今天
    await back(tester);
    expect(find.text('要留意'), findsOneWidget);
    await tap(tester, find.byTooltip('搜商品').first);
    await tester.enterText(find.byType(TextField), '鱼油');
    await settle(tester);
    await tapText(tester, '深海鱼油软胶囊');
    expect(find.text('进出记录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Excel 导入：先看一遍，再导入', (tester) async {
    await start(tester);
    final plan = await real(
      tester,
      () => db.planImport(
        parseProductRows([
          ['产品名称', '条形码', '售价', '库存'],
          ['洗发水', '6901111111111', 25, 12],
          ['', '', 1, null],
        ]),
      ),
    );
    await open(
      tester,
      ImportProductsPage(initialPlan: plan, fileName: '商品.xlsx'),
    );
    expect(find.text('没有产品名称'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('do-import')));
    await tapText(tester, '导入');
    final p = (await real(
      tester,
      () => db.findByCode('6901111111111'),
    ))!.product;
    expect(p.salePrice, 2500);
    expect(await stockOf(tester, p.id), 12);
  });
}
