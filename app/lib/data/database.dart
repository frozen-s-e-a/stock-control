import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:uuid/uuid.dart';

part 'database.g.dart';

const _uuid = Uuid();

/// 新记录的主键：UUID，方便以后多设备同步时不撞号。
String newId() => _uuid.v4();

/// 所有表共有的字段：UUID 主键、创建/修改时间、软删除标记。
mixin BaseColumns on Table {
  TextColumn get id => text().clientDefault(newId)();
  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();
  DateTimeColumn get updatedAt => dateTime().clientDefault(DateTime.now)();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 分类
@DataClassName('Category')
class Categories extends Table with BaseColumns {
  @override
  String get tableName => 'category';

  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

const _cartonBarcodeIndexSql =
    'CREATE UNIQUE INDEX IF NOT EXISTS ux_product_carton_barcode '
    'ON product (carton_barcode) '
    "WHERE carton_barcode IS NOT NULL AND carton_barcode <> '' AND deleted = 0";

/// 产品。价格单位为「分」，数量单位为「个」。
@DataClassName('Product')
@TableIndex.sql(
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_product_barcode ON product (barcode) "
  "WHERE barcode IS NOT NULL AND barcode <> '' AND deleted = 0",
)
@TableIndex.sql(_cartonBarcodeIndexSql)
class Products extends Table with BaseColumns {
  @override
  String get tableName => 'product';

  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get name => text()();
  TextColumn get barcode => text().nullable()();
  TextColumn get spec => text().nullable()();

  /// 克重（克）
  RealColumn get weightG => real().nullable()();

  /// 箱规：每箱几个
  IntColumn get cartonQty => integer()
      .withDefault(const Constant(1))
      // drift 约定：check 约束里引用列自身
      // ignore: recursive_getters
      .check(cartonQty.isBiggerOrEqualValue(1))();

  /// 默认进价（分）
  IntColumn get purchasePrice => integer().withDefault(const Constant(0))();

  /// 默认售价（分）
  IntColumn get salePrice => integer().withDefault(const Constant(0))();

  /// 库存预警数（个），低于此数提醒
  IntColumn get stockWarning => integer().nullable()();

  BoolColumn get active => boolean().withDefault(const Constant(true))();
  TextColumn get note => text().nullable()();

  /// 保质期（月），用生产日期推算到期日
  IntColumn get shelfLifeMonths => integer().nullable()();

  /// 单位：瓶、袋、盒…；空着时从规格里猜，猜不出就是「个」
  TextColumn get unit => text().nullable()();

  /// 整箱上印的条形码（和单个的不一样时才填），扫到算一箱
  TextColumn get cartonBarcode => text().nullable()();
}

/// 客户
@DataClassName('Customer')
class Customers extends Table with BaseColumns {
  @override
  String get tableName => 'customer';

  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get note => text().nullable()();
}

/// 供应商
@DataClassName('Supplier')
class Suppliers extends Table with BaseColumns {
  @override
  String get tableName => 'supplier';

  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get note => text().nullable()();
}

/// 单据类型，[code] 为数据库中存的值。
enum DocType {
  purchase('purchase', '进货单', 'JH', 1),
  purchaseReturn('purchase_return', '进货退货', 'JT', -1),
  sale('sale', '销售单', 'XS', -1),
  saleReturn('sale_return', '销售退货', 'XT', 1),
  adjust('adjust', '盘点调整', 'PD', 1);

  const DocType(this.code, this.label, this.prefix, this.direction);

  final String code;
  final String label;

  /// 单号前缀
  final String prefix;

  /// 对库存的方向：+1 入库，-1 出库。盘点单按明细数量正负。
  final int direction;

  static DocType fromCode(String code) =>
      values.firstWhere((t) => t.code == code);
}

class DocTypeConverter extends TypeConverter<DocType, String> {
  const DocTypeConverter();

  @override
  DocType fromSql(String fromDb) => DocType.fromCode(fromDb);

  @override
  String toSql(DocType value) => value.code;
}

/// 单据：进货、销售、退货、盘点都是一张单据。
@DataClassName('Doc')
@TableIndex(name: 'ix_doc_date', columns: {#docDate})
@TableIndex(name: 'ix_doc_customer', columns: {#customerId})
class Docs extends Table with BaseColumns {
  @override
  String get tableName => 'doc';

  TextColumn get docNo => text().unique()();
  TextColumn get docType => text().map(const DocTypeConverter())();

  /// 业务日期 YYYY-MM-DD
  TextColumn get docDate => text()();
  TextColumn get customerId => text().nullable().references(Customers, #id)();
  TextColumn get supplierId => text().nullable().references(Suppliers, #id)();

  /// 合计金额（分）
  IntColumn get totalAmount => integer().withDefault(const Constant(0))();
  TextColumn get note => text().nullable()();
}

/// 单据明细
@DataClassName('DocLine')
@TableIndex(name: 'ix_line_doc', columns: {#docId})
@TableIndex(name: 'ix_line_product', columns: {#productId})
class DocLines extends Table with BaseColumns {
  @override
  String get tableName => 'doc_line';

  TextColumn get docId => text().references(Docs, #id)();
  IntColumn get lineNo => integer()();
  TextColumn get productId => text().references(Products, #id)();

  /// 数量（个）；盘点单可为负数
  IntColumn get qty => integer()();

  /// 单价（分）
  IntColumn get unitPrice => integer().withDefault(const Constant(0))();

  /// 金额（分）
  IntColumn get amount => integer().withDefault(const Constant(0))();

  /// 成本单价（分）：开单时记下的进价，用于计算毛利
  IntColumn get costPrice => integer().withDefault(const Constant(0))();

  /// 到期日 YYYY-MM-DD（进货时填，可空）
  TextColumn get expiryDate => text().nullable()();
}

/// 键值设置：店铺信息、上次备份时间等
@DataClassName('Setting')
class Settings extends Table {
  @override
  String get tableName => 'setting';

  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().clientDefault(DateTime.now)();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// 带库存方向的明细视图：signed_qty 为对库存的影响。
const _stockMoveViewSql = '''
CREATE VIEW IF NOT EXISTS v_stock_move AS
SELECT d.id AS doc_id, d.doc_date, d.doc_type, d.customer_id, d.supplier_id,
       l.product_id, l.qty, l.unit_price, l.amount, l.cost_price,
       CASE d.doc_type
         WHEN 'purchase'        THEN  l.qty
         WHEN 'sale_return'     THEN  l.qty
         WHEN 'purchase_return' THEN -l.qty
         WHEN 'sale'            THEN -l.qty
         WHEN 'adjust'          THEN  l.qty
       END AS signed_qty
FROM doc_line l
JOIN doc d ON d.id = l.doc_id
WHERE l.deleted = 0 AND d.deleted = 0
''';

/// 首次安装时预置的分类
const defaultCategories = ['保健营养品', '日用品', '百货产品'];

/// 产品加上当前库存
class ProductWithStock {
  const ProductWithStock(this.product, this.stockQty);

  final Product product;

  /// 当前库存（个）
  final int stockQty;

  bool get belowWarning =>
      product.stockWarning != null && stockQty < product.stockWarning!;

  /// 需补货：库存为 0（或负数），或低于预警线
  bool get needsRestock => stockQty <= 0 || belowWarning;
}

/// 扫码找到的商品；[carton] 为 true 表示扫的是整箱的箱码
class ScannedProduct {
  const ScannedProduct(this.product, {required this.carton});

  final Product product;
  final bool carton;
}

/// LIKE 用的「包含」写法，% 和 _ 按普通字符匹配（SQL 里要写 ESCAPE '\\'）
String likeAny(String s) =>
    '%${s.trim().replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_')}%';

/// 新单据的一行明细
class NewDocLine {
  const NewDocLine({
    required this.productId,
    required this.qty,
    required this.unitPrice,
    this.costPrice,
    this.expiryDate,
  });

  final String productId;
  final int qty;
  final int unitPrice;

  /// 到期日 YYYY-MM-DD
  final String? expiryDate;

  /// 成本单价；不传时销售/盘点取产品当前进价，进货取本次单价
  final int? costPrice;

  int get amount => qty * unitPrice;
}

/// 业务规则不允许的操作，[message] 可直接展示给用户。
class BusinessException implements Exception {
  const BusinessException(this.message);

  final String message;

  @override
  String toString() => message;
}

@DriftDatabase(
  tables: [
    Categories,
    Products,
    Customers,
    Suppliers,
    Docs,
    DocLines,
    Settings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'stock_control'));

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(_stockMoveViewSql);
      await batch((b) {
        b.insertAll(categories, [
          for (var i = 0; i < defaultCategories.length; i++)
            CategoriesCompanion.insert(
              name: defaultCategories[i],
              sortOrder: Value(i),
            ),
        ]);
      });
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // v2：设置表、明细成本价（按当时产品进价补齐）
        await m.createTable(settings);
        await m.addColumn(docLines, docLines.costPrice);
        await customStatement(
          'UPDATE doc_line SET cost_price = COALESCE((SELECT purchase_price '
          'FROM product WHERE product.id = doc_line.product_id), 0)',
        );
        await customStatement('DROP VIEW IF EXISTS v_stock_move');
        await customStatement(_stockMoveViewSql);
      }
      if (from < 3) {
        // v3：保质期、到期日
        await m.addColumn(products, products.shelfLifeMonths);
        await m.addColumn(docLines, docLines.expiryDate);
      }
      if (from < 4) {
        // v4：单位、箱码
        await m.addColumn(products, products.unit);
        await m.addColumn(products, products.cartonBarcode);
        await customStatement(_cartonBarcodeIndexSql);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  // ───────────────────────── 分类 ─────────────────────────

  Stream<List<Category>> watchCategories() {
    return (select(categories)
          ..where((c) => c.deleted.equals(false))
          ..orderBy([
            (c) => OrderingTerm.asc(c.sortOrder),
            (c) => OrderingTerm.asc(c.name),
          ]))
        .watch();
  }

  /// 每个分类下的产品数（不含已删除）
  Stream<Map<String, int>> watchCategoryProductCounts() {
    final count = products.id.count();
    final query = selectOnly(products)
      ..addColumns([products.categoryId, count])
      ..where(products.deleted.equals(false))
      ..groupBy([products.categoryId]);
    return query.watch().map(
      (rows) => {
        for (final r in rows)
          if (r.read(products.categoryId) != null)
            r.read(products.categoryId)!: r.read(count) ?? 0,
      },
    );
  }

  Future<void> addCategory(String name) async {
    name = name.trim();
    await _checkCategoryName(name);
    final maxOrder = categories.sortOrder.max();
    final row = await (selectOnly(
      categories,
    )..addColumns([maxOrder])).getSingle();
    await into(categories).insert(
      CategoriesCompanion.insert(
        name: name,
        sortOrder: Value((row.read(maxOrder) ?? -1) + 1),
      ),
    );
  }

  Future<void> renameCategory(String id, String name) async {
    name = name.trim();
    await _checkCategoryName(name, excludeId: id);
    await (update(categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(name: Value(name), updatedAt: Value(DateTime.now())),
    );
  }

  Future<void> deleteCategory(String id) async {
    final count = products.id.count();
    final row =
        await (selectOnly(products)
              ..addColumns([count])
              ..where(
                products.categoryId.equals(id) & products.deleted.equals(false),
              ))
            .getSingle();
    final n = row.read(count) ?? 0;
    if (n > 0) {
      throw BusinessException('这个分类里还有 $n 种商品，先把它们移到别的分类');
    }
    await (update(categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> _checkCategoryName(String name, {String? excludeId}) async {
    if (name.isEmpty) throw const BusinessException('分类名称不能空着');
    final q = select(categories)
      ..where((c) => c.deleted.equals(false) & c.name.equals(name));
    if (excludeId != null) q.where((c) => c.id.equals(excludeId).not());
    if ((await q.get()).isNotEmpty) {
      throw BusinessException('已经有「$name」这个分类了');
    }
  }

  // ───────────────────────── 产品 ─────────────────────────

  /// 产品列表（含库存）。[query] 匹配名称、条形码、规格。
  Stream<List<ProductWithStock>> watchProducts({
    String? categoryId,
    String query = '',
  }) {
    final where = <String>['p.deleted = 0'];
    final args = <Variable<Object>>[];
    if (categoryId != null) {
      where.add('p.category_id = ?');
      args.add(Variable.withString(categoryId));
    }
    final q = query.trim();
    if (q.isNotEmpty) {
      where.add(
        "(p.name LIKE ? ESCAPE '\\' OR p.barcode LIKE ? ESCAPE '\\' "
        "OR p.carton_barcode LIKE ? ESCAPE '\\' "
        "OR p.spec LIKE ? ESCAPE '\\')",
      );
      args.addAll(List.filled(4, Variable.withString(likeAny(q))));
    }
    return customSelect(
      'SELECT p.*, COALESCE((SELECT SUM(m.signed_qty) FROM v_stock_move m '
      'WHERE m.product_id = p.id), 0) AS stock_qty '
      'FROM product p WHERE ${where.join(' AND ')} '
      'ORDER BY p.active DESC, p.name COLLATE NOCASE',
      variables: args,
      readsFrom: {products, docs, docLines},
    ).watch().map(
      (rows) => [
        for (final r in rows)
          ProductWithStock(products.map(r.data), r.read<int>('stock_qty')),
      ],
    );
  }

  Future<Product?> findProductByBarcode(String barcode) {
    return (select(products)
          ..where((p) => p.deleted.equals(false) & p.barcode.equals(barcode)))
        .getSingleOrNull();
  }

  /// 扫到一个码：先当单个的条形码找，再当整箱的箱码找。
  Future<ScannedProduct?> findByCode(String code) async {
    final c = code.trim();
    if (c.isEmpty) return null;
    final single = await findProductByBarcode(c);
    if (single != null) return ScannedProduct(single, carton: false);
    final box =
        await (select(products)..where(
              (p) => p.deleted.equals(false) & p.cartonBarcode.equals(c),
            ))
            .getSingleOrNull();
    return box == null ? null : ScannedProduct(box, carton: true);
  }

  /// 新增或修改产品。[id] 为空时新增，返回产品 id。没传的字段不改。
  Future<String> saveProduct(ProductsCompanion data, {String? id}) async {
    final name = data.name.present ? data.name.value.trim() : '';
    if (name.isEmpty) throw const BusinessException('商品名称不能空着');
    final barcode = _cleanCode(data.barcode);
    final cartonBarcode = _cleanCode(data.cartonBarcode);
    for (final (code, label) in [(barcode, '条形码'), (cartonBarcode, '箱码')]) {
      final c = code.present ? code.value : null;
      if (c == null) continue;
      final other = await findByCode(c);
      if (other != null && other.product.id != id) {
        throw BusinessException('$label $c 已经是「${other.product.name}」的了');
      }
    }
    if (barcode.present &&
        cartonBarcode.present &&
        barcode.value != null &&
        barcode.value == cartonBarcode.value) {
      throw const BusinessException('箱码和条形码一样的话，箱码不用填');
    }
    data = data.copyWith(
      name: Value(name),
      barcode: barcode,
      cartonBarcode: cartonBarcode,
    );
    if (id == null) {
      final newRow = await into(products).insertReturning(data);
      return newRow.id;
    }
    await (update(products)..where((p) => p.id.equals(id))).write(
      data.copyWith(updatedAt: Value(DateTime.now())),
    );
    return id;
  }

  /// 去掉首尾空格，空的存成 null；没传就保持没传（不改原来的）。
  static Value<String?> _cleanCode(Value<String?> v) {
    if (!v.present) return const Value.absent();
    final s = v.value?.trim() ?? '';
    return Value(s.isEmpty ? null : s);
  }

  /// 删除产品。已经开过单据的产品不能删除，只能停用。
  Future<void> deleteProduct(String id) async {
    final count = docLines.id.count();
    final row =
        await (selectOnly(docLines)
              ..addColumns([count])
              ..where(
                docLines.productId.equals(id) & docLines.deleted.equals(false),
              ))
            .getSingle();
    if ((row.read(count) ?? 0) > 0) {
      throw const BusinessException('这个商品开过单，不能删，可以改成「不卖了」');
    }
    await (update(products)..where((p) => p.id.equals(id))).write(
      ProductsCompanion(
        deleted: const Value(true),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// 某产品截至 [date]（含，YYYY-MM-DD）的库存；不传日期为当前库存。
  Future<int> productStock(String productId, {String? date}) async {
    final row = await customSelect(
      'SELECT COALESCE(SUM(signed_qty), 0) AS q FROM v_stock_move '
      'WHERE product_id = ?${date == null ? '' : ' AND doc_date <= ?'}',
      variables: [
        Variable.withString(productId),
        if (date != null) Variable.withString(date),
      ],
      readsFrom: {docs, docLines},
    ).getSingle();
    return row.read<int>('q');
  }

  // ───────────────────────── 单据 ─────────────────────────

  /// 生成单号：前缀 + 日期 + 3 位流水，如 XS20261220-001。
  Future<String> nextDocNo(DocType type, String date) async {
    final prefix = '${type.prefix}${date.replaceAll('-', '')}-';
    final row = await customSelect(
      'SELECT MAX(doc_no) AS m FROM doc WHERE doc_no LIKE ?',
      variables: [Variable.withString('$prefix%')],
    ).getSingle();
    final last = row.readNullable<String>('m');
    final seq = last == null ? 1 : int.parse(last.substring(prefix.length)) + 1;
    return '$prefix${seq.toString().padLeft(3, '0')}';
  }

  /// 新建单据（含明细），返回单据 id。
  Future<String> createDoc({
    required DocType type,
    required String date,
    required List<NewDocLine> lines,
    String? customerId,
    String? supplierId,
    String? note,
  }) {
    if (lines.isEmpty) throw const BusinessException('先加商品，再保存');
    return transaction(() async {
      final doc = await into(docs).insertReturning(
        DocsCompanion.insert(
          docNo: await nextDocNo(type, date),
          docType: type,
          docDate: date,
          customerId: Value(customerId),
          supplierId: Value(supplierId),
          note: Value(note),
          totalAmount: Value(lines.fold(0, (s, l) => s + l.amount)),
        ),
      );
      await _insertLines(doc.id, type, lines);
      return doc.id;
    });
  }

  /// 改已经保存的单据：单号不变，明细整个换成新的，库存和报表跟着变。
  ///
  /// 原来就有的商品沿用当时的成本价，改单不会让以前的毛利变样；
  /// 新加的商品用现在的进价。
  Future<void> updateDoc(
    String id, {
    required String date,
    required List<NewDocLine> lines,
    String? customerId,
    String? supplierId,
    String? note,
  }) {
    if (lines.isEmpty) throw const BusinessException('单子里没有商品了，不要这张单可以作废');
    return transaction(() async {
      final doc = await (select(
        docs,
      )..where((d) => d.id.equals(id))).getSingleOrNull();
      if (doc == null || doc.deleted) {
        throw const BusinessException('这张单已经作废，不能改');
      }
      final old = await (select(
        docLines,
      )..where((l) => l.docId.equals(id) & l.deleted.equals(false))).get();
      final oldCost = {for (final l in old) l.productId: l.costPrice};
      final now = DateTime.now();
      await (update(
        docLines,
      )..where((l) => l.docId.equals(id) & l.deleted.equals(false))).write(
        DocLinesCompanion(deleted: const Value(true), updatedAt: Value(now)),
      );
      await _insertLines(id, doc.docType, lines, keepCost: oldCost);
      await (update(docs)..where((d) => d.id.equals(id))).write(
        DocsCompanion(
          docDate: Value(date),
          customerId: Value(customerId),
          supplierId: Value(supplierId),
          note: Value(note),
          totalAmount: Value(lines.fold(0, (s, l) => s + l.amount)),
          updatedAt: Value(now),
        ),
      );
    });
  }

  Future<void> _insertLines(
    String docId,
    DocType type,
    List<NewDocLine> lines, {
    Map<String, int> keepCost = const {},
  }) async {
    final ids = lines.map((l) => l.productId).toSet();
    final costs = {
      for (final p in await (select(
        products,
      )..where((p) => p.id.isIn(ids))).get())
        p.id: p.purchasePrice,
    };
    await batch((b) {
      b.insertAll(docLines, [
        for (var i = 0; i < lines.length; i++)
          DocLinesCompanion.insert(
            docId: docId,
            lineNo: i + 1,
            productId: lines[i].productId,
            qty: lines[i].qty,
            unitPrice: Value(lines[i].unitPrice),
            amount: Value(lines[i].amount),
            expiryDate: Value(lines[i].expiryDate),
            costPrice: Value(
              lines[i].costPrice ??
                  (type == DocType.purchase
                      ? lines[i].unitPrice
                      : keepCost[lines[i].productId] ??
                            costs[lines[i].productId] ??
                            0),
            ),
          ),
      ]);
    });
  }
}
