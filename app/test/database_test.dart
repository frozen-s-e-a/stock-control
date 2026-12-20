import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/data/database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  Future<String> addProduct(
    String name, {
    String? barcode,
    String? categoryId,
    int cartonQty = 1,
  }) {
    return db.saveProduct(
      ProductsCompanion.insert(
        name: name,
        barcode: Value(barcode),
        categoryId: Value(categoryId),
        cartonQty: Value(cartonQty),
      ),
    );
  }

  group('分类', () {
    test('首次打开预置三个分类', () async {
      final list = await db.watchCategories().first;
      expect(list.map((c) => c.name), defaultCategories);
    });

    test('新增、改名，名称不能重复', () async {
      await db.addCategory(' 食品 ');
      var list = await db.watchCategories().first;
      expect(list.last.name, '食品');

      await expectLater(
        db.addCategory('日用品'),
        throwsA(isA<BusinessException>()),
      );

      await db.renameCategory(list.last.id, '零食');
      list = await db.watchCategories().first;
      expect(list.last.name, '零食');
    });

    test('有产品的分类不能删除', () async {
      final cat = (await db.watchCategories().first).first;
      final pid = await addProduct('维生素C', categoryId: cat.id);
      await expectLater(
        db.deleteCategory(cat.id),
        throwsA(isA<BusinessException>()),
      );

      await db.deleteProduct(pid);
      await db.deleteCategory(cat.id);
      final list = await db.watchCategories().first;
      expect(list.any((c) => c.id == cat.id), isFalse);
    });
  });

  group('产品', () {
    test('名称必填', () async {
      await expectLater(addProduct('  '), throwsA(isA<BusinessException>()));
    });

    test('条形码不能重复，空条形码可以有多个', () async {
      await addProduct('牙膏', barcode: '6901234567890');
      await expectLater(
        addProduct('牙刷', barcode: '6901234567890'),
        throwsA(isA<BusinessException>()),
      );
      await addProduct('毛巾', barcode: '');
      await addProduct('拖鞋', barcode: '');
      final list = await db.watchProducts().first;
      expect(list.map((p) => p.product.name), ['拖鞋', '毛巾', '牙膏']);
      expect(list.where((p) => p.product.barcode == null).length, 2);
    });

    test('删除后条形码可以再次使用', () async {
      final id = await addProduct('牙膏', barcode: '123');
      await db.deleteProduct(id);
      await addProduct('新牙膏', barcode: '123');
      final found = await db.findProductByBarcode('123');
      expect(found?.name, '新牙膏');
    });

    test('修改自己时不算条形码重复', () async {
      final id = await addProduct('牙膏', barcode: '123');
      await db.saveProduct(
        ProductsCompanion(
          name: const Value('牙膏 120g'),
          barcode: const Value('123'),
        ),
        id: id,
      );
      expect((await db.findProductByBarcode('123'))?.name, '牙膏 120g');
    });

    test('按名称、条形码、分类筛选', () async {
      final cats = await db.watchCategories().first;
      await addProduct('鱼油', barcode: '111', categoryId: cats[0].id);
      await addProduct('洗衣粉', barcode: '222', categoryId: cats[1].id);
      await addProduct('100%纯棉毛巾', categoryId: cats[1].id);

      Future<List<String>> names({
        String? categoryId,
        String query = '',
      }) async =>
          (await db.watchProducts(categoryId: categoryId, query: query).first)
              .map((p) => p.product.name)
              .toList();

      expect(await names(query: '鱼'), ['鱼油']);
      expect(await names(query: '222'), ['洗衣粉']);
      expect(await names(categoryId: cats[1].id), ['100%纯棉毛巾', '洗衣粉']);
      // % 和 _ 按普通字符匹配
      expect(await names(query: '%'), ['100%纯棉毛巾']);
      expect(await names(query: '_'), isEmpty);
    });

    test('有单据的产品不能删除', () async {
      final id = await addProduct('牙膏');
      await db.createDoc(
        type: DocType.purchase,
        date: '2026-12-20',
        lines: [NewDocLine(productId: id, qty: 10, unitPrice: 500)],
      );
      await expectLater(
        db.deleteProduct(id),
        throwsA(isA<BusinessException>()),
      );
    });
  });

  group('单据与库存', () {
    test('库存 = 进货 − 销售 + 退货 ± 盘点', () async {
      final id = await addProduct('牙膏', cartonQty: 12);
      Future<void> doc(DocType t, String date, int qty) => db.createDoc(
        type: t,
        date: date,
        lines: [NewDocLine(productId: id, qty: qty, unitPrice: 1000)],
      );
      await doc(DocType.purchase, '2026-12-01', 24);
      await doc(DocType.sale, '2026-12-02', 5);
      await doc(DocType.saleReturn, '2026-12-03', 1);
      await doc(DocType.purchaseReturn, '2026-12-04', 2);
      await doc(DocType.adjust, '2026-12-05', -3);

      expect(await db.productStock(id), 24 - 5 + 1 - 2 - 3);
      expect(await db.productStock(id, date: '2026-12-02'), 19);

      final list = await db.watchProducts().first;
      expect(list.single.stockQty, 15);
    });

    test('单号按类型和日期流水', () async {
      final id = await addProduct('牙膏');
      final line = [NewDocLine(productId: id, qty: 1, unitPrice: 100)];
      await db.createDoc(type: DocType.sale, date: '2026-12-20', lines: line);
      await db.createDoc(type: DocType.sale, date: '2026-12-20', lines: line);
      await db.createDoc(
        type: DocType.purchase,
        date: '2026-12-20',
        lines: line,
      );
      expect(await db.nextDocNo(DocType.sale, '2026-12-20'), 'XS20261220-003');
      expect(
        await db.nextDocNo(DocType.purchase, '2026-12-20'),
        'JH20261220-002',
      );
      expect(await db.nextDocNo(DocType.sale, '2026-12-21'), 'XS20261221-001');
    });

    test('单据合计金额 = 明细金额之和', () async {
      final a = await addProduct('A');
      final b = await addProduct('B');
      final docId = await db.createDoc(
        type: DocType.sale,
        date: '2026-12-20',
        lines: [
          NewDocLine(productId: a, qty: 3, unitPrice: 250),
          NewDocLine(productId: b, qty: 2, unitPrice: 1999),
        ],
      );
      final doc = await (db.select(
        db.docs,
      )..where((d) => d.id.equals(docId))).getSingle();
      expect(doc.totalAmount, 3 * 250 + 2 * 1999);
      expect(doc.docType, DocType.sale);
    });
  });
}
