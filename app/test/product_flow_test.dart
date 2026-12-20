import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stock_control/data/database.dart';
import 'package:stock_control/main.dart';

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
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String label, String text) async {
    await tester.enterText(find.widgetWithText(TextFormField, label), text);
  }

  Future<void> tapSave(WidgetTester tester) =>
      tester.tap(find.byKey(const ValueKey('save-top')));

  testWidgets('新增产品后出现在列表里，并显示库存', (tester) async {
    await tester.pumpWidget(StockControlApp(db: db));
    await tester.tap(find.byKey(const ValueKey('home-产品管理')));
    await settle(tester);
    expect(find.text('还没有产品，点右下角「新增产品」'), findsOneWidget);

    await tester.tap(find.text('新增产品'));
    await settle(tester);

    await enter(tester, '产品名称 *', '维生素C');
    await enter(tester, '条形码', '6901234567890');
    await enter(tester, '规格', '60粒/瓶');
    await enter(tester, '克重', '120');
    await enter(tester, '箱规', '24');
    await enter(tester, '进价', '18.5');
    await enter(tester, '售价', '29.9');

    await tapSave(tester);
    await settle(tester);

    expect(find.text('维生素C'), findsOneWidget);
    expect(find.text('60粒/瓶 · 120g · 24个/箱'), findsOneWidget);
    expect(find.text('¥29.90'), findsOneWidget);
    expect(find.text('库存 0个'), findsOneWidget);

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
    await tester.pumpWidget(StockControlApp(db: db));
    await tester.tap(find.byKey(const ValueKey('home-产品管理')));
    await settle(tester);
    await tester.tap(find.text('新增产品'));
    await settle(tester);

    await tapSave(tester);
    await settle(tester);
    expect(find.text('请输入产品名称'), findsOneWidget);

    await enter(tester, '产品名称 *', '牙刷');
    await enter(tester, '条形码', '111');
    await tapSave(tester);
    await settle(tester);
    expect(find.text('条形码 111 已被产品「牙膏」使用'), findsOneWidget);
    expect(find.text('编辑产品'), findsNothing);
    expect(find.text('新增产品'), findsWidgets);
  });
}
