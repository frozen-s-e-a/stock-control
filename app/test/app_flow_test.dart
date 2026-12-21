import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stock_control/data/database.dart';
import 'package:stock_control/data/docs.dart';
import 'package:stock_control/main.dart';
import 'package:stock_control/pages/import_page.dart';
import 'package:stock_control/services/product_import.dart';
import 'package:stock_control/util/format.dart';
import 'package:stock_control/widgets/common.dart';
import 'package:stock_control/widgets/qty_editor.dart';

import 'reports_test.dart' show Sample;

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
  });

  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    // drift 查询在真实异步里执行，交替推进几次
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(StockControlApp(openDb: () => db));
    await settle(tester);
  }

  Future<void> openTab(WidgetTester tester, IconData icon) async {
    await tester.tap(find.byIcon(icon));
    await settle(tester);
  }

  Future<void> enter(WidgetTester tester, String label, String text) async {
    await tester.enterText(find.widgetWithText(TextFormField, label), text);
  }

  Future<void> tapSave(WidgetTester tester) =>
      tester.tap(find.byKey(const ValueKey('save-top')));

  Future<int> stockOf(WidgetTester tester, String id) async =>
      (await tester.runAsync(() => db.productStock(id)))!;

  testWidgets('新增商品后出现在列表里，并显示库存', (tester) async {
    await start(tester);
    await openTab(tester, Icons.inventory_2_outlined);
    expect(find.textContaining('还没有商品'), findsOneWidget);

    await tester.tap(find.text('新增商品'));
    await settle(tester);

    await enter(tester, '产品名称 *', '维生素C');
    await enter(tester, '条形码', '6901234567890');
    await enter(tester, '规格', '60粒/瓶');
    await enter(tester, '克重', '120');
    await enter(tester, '箱规', '24');
    await enter(tester, '进价', '18.5');
    await enter(tester, '售价', '29.9');
    await tester.pump();
    expect(find.text('每个毛利 ¥11.40（毛利率 38.1%）'), findsOneWidget);

    await tapSave(tester);
    await settle(tester);

    expect(find.text('维生素C'), findsOneWidget);
    expect(find.text('60粒/瓶，120g，24个/箱'), findsOneWidget);
    expect(find.text('¥29.90'), findsOneWidget);
    expect(find.text('缺货'), findsOneWidget);

    final saved = await tester.runAsync(
      () => db.findProductByBarcode('6901234567890'),
    );
    expect(saved!.purchasePrice, 1850);
    expect(saved.salePrice, 2990);
    expect(saved.cartonQty, 24);

    // 进货 50 个后，列表库存显示为 2箱2个
    await tester.runAsync(
      () => db.createDoc(
        type: DocType.purchase,
        date: '2026-12-20',
        lines: [NewDocLine(productId: saved.id, qty: 50, unitPrice: 1850)],
      ),
    );
    await settle(tester);
    expect(find.text('库存 2箱2个'), findsOneWidget);
  });

  testWidgets('名称为空、条形码重复时不能保存', (tester) async {
    await tester.runAsync(
      () => db.saveProduct(
        ProductsCompanion.insert(name: '牙膏', barcode: const Value('111')),
      ),
    );
    await start(tester);
    await openTab(tester, Icons.inventory_2_outlined);
    await tester.tap(find.text('新增商品'));
    await settle(tester);

    await tapSave(tester);
    await settle(tester);
    expect(find.text('请输入产品名称'), findsOneWidget);

    await enter(tester, '产品名称 *', '牙刷');
    await enter(tester, '条形码', '111');
    await tapSave(tester);
    await settle(tester);
    expect(find.text('条形码 111 已被产品「牙膏」使用'), findsOneWidget);
    expect(find.text('编辑商品'), findsNothing);
    expect(find.text('新增商品'), findsWidgets);
  });

  testWidgets('开销售单：选客户、选商品按箱填数量，保存后扣库存', (tester) async {
    final s = Sample();
    await tester.runAsync(() => s.load(db));
    await start(tester);
    expect(await stockOf(tester, s.toothpaste), 52);

    await tester.tap(find.byKey(const ValueKey('new-sale')));
    await settle(tester);
    expect(find.text('销售单'), findsOneWidget);

    // 没选客户不能保存
    await tester.tap(find.byKey(const ValueKey('save-doc')));
    await settle(tester);
    expect(find.text('请先添加商品'), findsOneWidget);

    await tester.tap(find.text('客户 *'));
    await settle(tester);
    await tester.tap(find.text('张记便利店'));
    await settle(tester);
    expect(find.text('张记便利店'), findsOneWidget);

    await tester.tap(find.text('选商品'));
    await settle(tester);
    await tester.tap(find.text('牙膏 薄荷味'));
    await settle(tester);
    // 1 箱（48）+ 1 个 = 49 个，单价默认售价 9.90
    final fields = find.descendant(
      of: find.byType(QtyEditor),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '1');
    await tester.pump();
    expect(find.text('¥485.10'), findsOneWidget);
    await tester.tap(find.text('加入单据'));
    await settle(tester);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await settle(tester);

    expect(find.text('1 种，49 个'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('save-doc')));
    await settle(tester);

    expect(find.text('已入账'), findsOneWidget);
    expect(find.text('¥485.10'), findsOneWidget);
    expect(await stockOf(tester, s.toothpaste), 3);
    final docs = await tester.runAsync(
      () => db.watchDocs(types: {DocType.sale}).first,
    );
    expect(docs!.first.partnerName, '张记便利店');
    expect(docs.first.doc.totalAmount, 48510);
  });

  testWidgets('盘点：按分类列出，填实盘数，保存后按差额调整库存', (tester) async {
    final s = Sample();
    await tester.runAsync(() => s.load(db));
    await start(tester);
    expect(await stockOf(tester, s.powder), 0);

    await tester.tap(find.text('盘点'));
    await settle(tester);
    await tester.tap(find.text('按分类列出'));
    await settle(tester);
    await tester.tap(find.text('全部商品'));
    await settle(tester);

    final card = find.ancestor(
      of: find.text('洗衣粉'),
      matching: find.byType(GroupItem),
    );
    final fields = find.descendant(of: card, matching: find.byType(TextField));
    await tester.enterText(fields.at(1), '2');
    await tester.pump();
    expect(find.textContaining('盘盈 +2 个'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('save-stocktake')));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, '保存盘点').last);
    await settle(tester);

    expect(find.text('已入账'), findsOneWidget);
    expect(await stockOf(tester, s.powder), 2);
  });

  testWidgets('各页面都能打开', (tester) async {
    final s = Sample();
    await tester.runAsync(() => s.load(db));
    await start(tester);

    await openTab(tester, Icons.description_outlined);
    expect(find.text('单据'), findsWidgets);

    await openTab(tester, Icons.bar_chart_outlined);
    expect(find.text('库存结存'), findsNothing);
    expect(find.text('维生素C咀嚼片'), findsOneWidget);
    for (final tab in ['每日销售', '客户汇总', '进货记录', '排行', '临期']) {
      await tester.ensureVisible(find.text(tab));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tab));
      await settle(tester);
    }
    expect(find.textContaining('还没有填过到期日的库存'), findsOneWidget);
    await tester.tap(find.text('排行'));
    await settle(tester);
    await tester.tap(find.text('滞销商品'));
    await settle(tester);

    await openTab(tester, Icons.home_outlined);
    await tester.tap(find.byKey(const ValueKey('open-settings')));
    await settle(tester);
    expect(find.text('立即备份'), findsOneWidget);
    await tester.ensureVisible(find.text('客户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('客户'));
    await settle(tester);
    expect(find.text('张记便利店'), findsOneWidget);
    await tester.tap(find.text('张记便利店'));
    await settle(tester);
    expect(find.text('按商品'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首页临期提醒；开销售单带出客户上次价格', (tester) async {
    final s = Sample();
    await tester.runAsync(() async {
      await s.load(db);
      await db.createDoc(
        type: DocType.purchase,
        date: todayYmd(),
        lines: [
          NewDocLine(
            productId: s.fishOil,
            qty: 10,
            unitPrice: 4500,
            expiryDate: addDays(todayYmd(), 10),
          ),
        ],
      );
    });
    await start(tester);
    expect(find.text('1 批 90 天内到期'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('expiry-banner')));
    await settle(tester);
    expect(find.text('临期商品'), findsOneWidget);
    expect(find.text('深海鱼油软胶囊'), findsOneWidget);
    expect(find.text('剩10天'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('new-sale')));
    await settle(tester);
    await tester.tap(find.text('客户 *'));
    await settle(tester);
    await tester.tap(find.text('张记便利店'));
    await settle(tester);
    await tester.tap(find.text('选商品'));
    await settle(tester);
    await tester.tap(find.text('深海鱼油软胶囊'));
    await settle(tester);
    // 张记没买过鱼油：用售价；出库时提示最早到期
    expect(find.textContaining('上次卖给'), findsNothing);
    expect(find.textContaining('到期，先发这批'), findsOneWidget);
    await tester.tap(find.text('牙膏 薄荷味'));
    await settle(tester);
    expect(find.text('上次卖给张记便利店 ¥9.90（12-20）'), findsOneWidget);
  });

  testWidgets('Excel 导入预览后导入', (tester) async {
    await start(tester);
    final plan = (await tester.runAsync(
      () => db.planImport(
        parseProductRows([
          ['产品名称', '条形码', '售价', '库存'],
          ['洗发水', '6901111111111', 25, 12],
          ['', '', 1, null],
        ]),
      ),
    ))!;
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(
          MaterialPageRoute(
            builder: (_) =>
                ImportProductsPage(initialPlan: plan, fileName: '商品.xlsx'),
          ),
        );
    await settle(tester);
    expect(find.text('没有产品名称'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('do-import')));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, '导入'));
    await settle(tester);
    final p = await tester.runAsync(
      () => db.findProductByBarcode('6901111111111'),
    );
    expect(p!.salePrice, 2500);
    expect(await stockOf(tester, p.id), 12);
  });
}
