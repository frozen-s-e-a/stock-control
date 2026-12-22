import 'package:drift/drift.dart';
import 'package:excel/excel.dart' show DoubleCellValue, Excel, IntCellValue;

import '../data/database.dart';
import '../export/report_table.dart';
import '../util/format.dart';

/// Excel 导入 / 导出商品资料用的列（导出的文件可以改完再导入）
const productColumns = [
  '产品名称',
  '分类',
  '条形码',
  '规格',
  '单位',
  '克重(g)',
  '箱规',
  '箱码',
  '进价',
  '售价',
  '库存预警',
  '保质期(月)',
  '库存',
  '备注',
];

enum _Field {
  name,
  category,
  barcode,
  spec,
  unit,
  weight,
  carton,
  cartonCode,
  buy,
  sell,
  warn,
  shelf,
  stock,
  note,
}

/// 表头别名（去掉空格、括号统一成半角、小写后比较）
const _aliases = <_Field, List<String>>{
  _Field.name: ['产品名称', '商品名称', '名称', '品名', '产品', '商品'],
  _Field.category: ['分类', '类别', '商品分类', '产品分类'],
  _Field.barcode: ['条形码', '条码', '商品条码', '商品条形码', 'barcode'],
  _Field.spec: ['规格', '规格型号', '型号'],
  _Field.unit: ['单位', '计量单位', '基本单位'],
  _Field.cartonCode: ['箱码', '箱条码', '整箱条码', '外箱条码', '外箱条形码'],
  _Field.weight: ['克重', '克重(g)', '克重(克)', '重量', '重量(g)', '净含量'],
  _Field.carton: ['箱规', '每箱数量', '装箱数', '箱装数', '每箱个数', '箱规(个/箱)'],
  _Field.buy: ['进价', '进货价', '成本价', '采购价'],
  _Field.sell: ['售价', '销售价', '零售价', '批发价', '单价'],
  _Field.warn: ['库存预警', '预警', '预警数量', '库存下限'],
  _Field.shelf: ['保质期', '保质期(月)', '保质期(个月)'],
  _Field.stock: ['库存', '库存数量', '数量', '期初库存', '现有库存', '结存'],
  _Field.note: ['备注', '说明'],
};

String _norm(String s) => s
    .replaceAll(RegExp(r'\s'), '')
    .replaceAll('（', '(')
    .replaceAll('）', ')')
    .toLowerCase();

/// 单元格转成文本；整数形式的小数（如条形码 6901234567890.0）去掉小数点。
String? cellText(Object? v) {
  if (v == null) return null;
  if (v is double) {
    if (v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
    return v.toString();
  }
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

/// 读取 .xlsx 第一个有数据的工作表，返回每行的单元格值（String / int / double）。
List<List<Object?>> readXlsxRows(List<int> bytes) {
  final Excel book;
  try {
    book = Excel.decodeBytes(bytes);
  } catch (_) {
    throw const BusinessException(
      '读取失败：请选择 .xlsx 格式的 Excel 文件（老的 .xls 请先另存为 .xlsx）',
    );
  }
  for (final sheet in book.tables.values) {
    final rows = [
      for (final r in sheet.rows)
        [
          for (final c in r)
            switch (c?.value) {
              null => null,
              IntCellValue(:final value) => value,
              DoubleCellValue(:final value) => value,
              final other => other.toString(),
            },
        ],
    ];
    if (rows.any((r) => r.any((c) => cellText(c) != null))) return rows;
  }
  throw const BusinessException('表格是空的');
}

/// 表格里的一行
class ImportRow {
  ImportRow(this.rowNo);

  /// Excel 行号（从 1 开始）
  final int rowNo;
  String? name;
  String? category;
  String? barcode;
  String? spec;
  String? unit;
  double? weightG;
  int? cartonQty;
  String? cartonBarcode;
  int? purchasePrice;
  int? salePrice;
  int? stockWarning;
  int? shelfLifeMonths;
  int? stock;
  String? note;

  /// 库存原文（如「2箱6个」），等知道箱规后再换算
  String? stockText;
  final errors = <String>[];
}

class ParsedSheet {
  const ParsedSheet({required this.rows, required this.hasStock});

  final List<ImportRow> rows;

  /// 表格里有「库存」列
  final bool hasStock;
}

int? _int(String? s, ImportRow row, String label, {int min = 0}) {
  if (s == null) return null;
  final v = num.tryParse(s.replaceAll(',', ''));
  if (v == null || v != v.roundToDouble() || v < min) {
    row.errors.add('$label「$s」不是不小于 $min 的整数');
    return null;
  }
  return v.toInt();
}

int? _yuan(String? s, ImportRow row, String label) {
  if (s == null) return null;
  final clean = s.replaceAll(RegExp(r'[¥￥,\s元]'), '');
  final d = double.tryParse(clean);
  if (d == null || d < 0) {
    row.errors.add('$label「$s」不是金额');
    return null;
  }
  return (d * 100).round();
}

/// 「50」「2箱」「2箱6个」「3瓶」→ 个数
int? parseQtyText(String s, int carton) {
  final t = s.replaceAll(RegExp(r'\s'), '');
  final plain = num.tryParse(t);
  if (plain != null) {
    return plain == plain.roundToDouble() ? plain.toInt() : null;
  }
  final m = RegExp(r'^(\d+)箱(?:零?(\d+)[^\d箱]?)?$').firstMatch(t);
  if (m != null) {
    return int.parse(m[1]!) * carton + int.parse(m[2] ?? '0');
  }
  final p = RegExp(r'^(\d+)[^\d箱.]$').firstMatch(t);
  return p == null ? null : int.parse(p[1]!);
}

/// 找表头、按列解析每一行。
ParsedSheet parseProductRows(List<List<Object?>> rows) {
  int? headerRow;
  final cols = <_Field, int>{};
  for (var r = 0; r < rows.length && r < 15 && headerRow == null; r++) {
    final found = <_Field, int>{};
    for (var c = 0; c < rows[r].length; c++) {
      final t = cellText(rows[r][c]);
      if (t == null) continue;
      final n = _norm(t);
      for (final e in _aliases.entries) {
        if (!found.containsKey(e.key) && e.value.map(_norm).contains(n)) {
          found[e.key] = c;
        }
      }
    }
    if (found.containsKey(_Field.name) && found.length >= 2) {
      headerRow = r;
      cols.addAll(found);
    }
  }
  if (headerRow == null) {
    throw const BusinessException('没找到表头：第一行要有「产品名称」，以及「条形码」「售价」等列名。可以先下载模板对照');
  }
  final out = <ImportRow>[];
  for (var r = headerRow + 1; r < rows.length; r++) {
    String? get(_Field f) {
      final c = cols[f];
      if (c == null || c >= rows[r].length) return null;
      return cellText(rows[r][c]);
    }

    if (rows[r].every((c) => cellText(c) == null)) continue;
    final row = ImportRow(r + 1)
      ..name = get(_Field.name)
      ..category = get(_Field.category)
      ..barcode = get(_Field.barcode)
      ..spec = get(_Field.spec)
      ..unit = get(_Field.unit)
      ..cartonBarcode = get(_Field.cartonCode)
      ..note = get(_Field.note)
      ..stockText = get(_Field.stock);
    if (row.name == null) row.errors.add('没有产品名称');
    for (final (code, label) in [
      (row.barcode, '条形码'),
      (row.cartonBarcode, '箱码'),
    ]) {
      if (code != null && RegExp(r'^\d(\.\d+)?[eE]\+?\d+$').hasMatch(code)) {
        row.errors.add('$label「$code」被 Excel 显示成了科学计数法，把这一列设为文本后重新填');
      }
    }
    final w = get(_Field.weight);
    if (w != null) {
      final d = double.tryParse(w.replaceAll(RegExp(r'[gG克\s]'), ''));
      if (d == null || d < 0) {
        row.errors.add('克重「$w」不是数字');
      } else {
        row.weightG = d;
      }
    }
    row
      ..cartonQty = _int(get(_Field.carton), row, '箱规', min: 1)
      ..purchasePrice = _yuan(get(_Field.buy), row, '进价')
      ..salePrice = _yuan(get(_Field.sell), row, '售价')
      ..stockWarning = _int(get(_Field.warn), row, '库存预警')
      ..shelfLifeMonths = _int(get(_Field.shelf), row, '保质期', min: 1);
    out.add(row);
  }
  return ParsedSheet(rows: out, hasStock: cols.containsKey(_Field.stock));
}

enum ImportAction { add, update, error }

class ImportItem {
  ImportItem(this.row, this.existing, this.currentStock);

  final ImportRow row;

  /// 条形码或名称相同的已有商品
  final Product? existing;
  final int currentStock;

  ImportAction get action => row.errors.isNotEmpty
      ? ImportAction.error
      : (existing == null ? ImportAction.add : ImportAction.update);

  /// 导入后的箱规
  int get carton => row.cartonQty ?? existing?.cartonQty ?? 1;

  /// 表格里的库存（个）；没填为 null
  int? get targetStock => row.stock;
}

class ImportPlan {
  const ImportPlan({required this.items, required this.hasStock});

  final List<ImportItem> items;
  final bool hasStock;

  int count(ImportAction a) => items.where((i) => i.action == a).length;
}

class ImportResult {
  const ImportResult({
    required this.added,
    required this.updated,
    required this.stockChanged,
  });

  final int added;
  final int updated;

  /// 调整了库存的商品数
  final int stockChanged;
}

extension ProductImport on AppDatabase {
  /// 对照现有商品：条形码相同、或没有条形码但名称相同的算同一个商品。
  Future<ImportPlan> planImport(ParsedSheet sheet) async {
    final all = await (select(
      products,
    )..where((p) => p.deleted.equals(false))).get();
    final byBarcode = {
      for (final p in all)
        if (p.barcode != null) p.barcode!: p,
    };
    final byName = <String, Product>{};
    for (final p in all) {
      byName.putIfAbsent(p.name, () => p);
    }
    final stock = await customSelect(
      'SELECT product_id, SUM(signed_qty) AS q FROM v_stock_move GROUP BY product_id',
      readsFrom: {docs, docLines},
    ).get();
    final stockOf = {
      for (final r in stock) r.read<String>('product_id'): r.read<int>('q'),
    };

    final seenBarcode = <String, int>{};
    final seenProduct = <String, int>{};
    final items = <ImportItem>[];
    for (final row in sheet.rows) {
      Product? existing;
      if (row.barcode != null) {
        existing = byBarcode[row.barcode];
        final prev = seenBarcode[row.barcode!];
        if (prev != null) row.errors.add('条形码和第 $prev 行重复');
        seenBarcode[row.barcode!] = row.rowNo;
      }
      if (existing == null && row.name != null) {
        final p = byName[row.name];
        // 同名但条形码不同的，当成新商品
        if (p != null && (row.barcode == null || p.barcode == null)) {
          existing = p;
        }
      }
      if (existing != null) {
        final prev = seenProduct[existing.id];
        if (prev != null) row.errors.add('和第 $prev 行是同一个商品');
        seenProduct[existing.id] = row.rowNo;
      }
      final carton = row.cartonQty ?? existing?.cartonQty ?? 1;
      if (row.stockText != null) {
        final q = parseQtyText(row.stockText!, carton);
        if (q == null || q < 0) {
          row.errors.add('库存「${row.stockText}」看不懂，填个数或「2箱6个」');
        } else {
          row.stock = q;
        }
      }
      items.add(ImportItem(row, existing, stockOf[existing?.id] ?? 0));
    }
    return ImportPlan(items: items, hasStock: sheet.hasStock);
  }

  /// 执行导入。[updateExisting] 为 false 时跳过已有商品。
  /// 填了库存的商品，生成一张盘点调整单把库存调成表格里的数。
  Future<ImportResult> applyImport(
    ImportPlan plan, {
    bool updateExisting = true,
  }) {
    return transaction(() async {
      final cats = {
        for (final c in await (select(
          categories,
        )..where((c) => c.deleted.equals(false))).get())
          c.name: c.id,
      };
      Future<String?> catId(String? name) async {
        if (name == null) return null;
        final id = cats[name];
        if (id != null) return id;
        await addCategory(name);
        final c =
            await (select(categories)
                  ..where((c) => c.name.equals(name) & c.deleted.equals(false)))
                .getSingle();
        return cats[name] = c.id;
      }

      var added = 0, updated = 0;
      final stockLines = <NewDocLine>[];
      for (final item in plan.items) {
        final r = item.row;
        if (item.action == ImportAction.error) continue;
        if (item.action == ImportAction.update && !updateExisting) continue;
        final category = await catId(r.category);
        Value<T> v<T>(T? x) => x == null ? const Value.absent() : Value(x);
        final data = ProductsCompanion(
          name: Value(r.name!),
          categoryId: v(category),
          barcode: v(r.barcode),
          spec: v(r.spec),
          unit: v(r.unit),
          weightG: v(r.weightG),
          cartonQty: v(r.cartonQty),
          cartonBarcode: v(r.cartonBarcode),
          purchasePrice: v(r.purchasePrice),
          salePrice: v(r.salePrice),
          stockWarning: v(r.stockWarning),
          shelfLifeMonths: v(r.shelfLifeMonths),
          note: v(r.note),
        );
        final id = await saveProduct(data, id: item.existing?.id);
        item.existing == null ? added++ : updated++;
        final target = item.targetStock;
        if (target != null && target != item.currentStock) {
          stockLines.add(
            NewDocLine(
              productId: id,
              qty: target - item.currentStock,
              unitPrice: r.purchasePrice ?? item.existing?.purchasePrice ?? 0,
            ),
          );
        }
      }
      if (stockLines.isNotEmpty) {
        await createDoc(
          type: DocType.adjust,
          date: todayYmd(),
          note: 'Excel 导入商品资料，按表格调整库存',
          lines: stockLines,
        );
      }
      return ImportResult(
        added: added,
        updated: updated,
        stockChanged: stockLines.length,
      );
    });
  }
}

/// 导入模板
ReportTable productTemplateTable() => ReportTable(
  title: '商品资料导入模板',
  fileName: '商品资料导入模板',
  subtitle: const [
    '从表头下一行开始填，一行一个商品；只有名称必填，其他可空',
    '条形码和箱码两列请设为「文本」格式，否则长数字会变成科学计数法',
    '箱码是整箱上印的条码，没有就空着；价格单位是元；库存可以填个数，也可以填「2箱6个」；保质期单位是月',
  ],
  columns: [
    for (final c in productColumns)
      ReportColumn(
        c,
        kind: c == '进价' || c == '售价' ? CellKind.money : CellKind.text,
      ),
  ],
  rows: const [
    [
      '维生素C咀嚼片',
      '保健营养品',
      '6901234567890',
      '60粒/瓶',
      '瓶',
      '120',
      '24',
      '',
      1850,
      2990,
      '10',
      '24',
      '50',
      '',
    ],
    [
      '牙膏 薄荷味',
      '日用品',
      '6909876543210',
      '120g',
      '支',
      '',
      '48',
      '16909876543217',
      650,
      990,
      '',
      '',
      '2箱',
      '',
    ],
  ],
);

/// 导出现有商品（格式和导入模板一样，改完可以再导入）
ReportTable productsExportTable(
  List<ProductWithStock> list,
  Map<String, String> categoryNames,
) => ReportTable(
  title: '商品资料',
  fileName: '商品资料_${todayYmd()}',
  subtitle: ['共 ${list.length} 种，导出于 ${todayYmd()}；改完可以直接导入'],
  columns: [
    for (final c in productColumns)
      ReportColumn(
        c,
        kind: c == '进价' || c == '售价'
            ? CellKind.money
            : (c == '库存' ? CellKind.integer : CellKind.text),
      ),
  ],
  rows: [
    for (final i in list)
      [
        i.product.name,
        categoryNames[i.product.categoryId] ?? '',
        i.product.barcode ?? '',
        i.product.spec ?? '',
        i.product.unit ?? '',
        i.product.weightG == null
            ? ''
            : formatWeight(i.product.weightG!).replaceAll('g', ''),
        '${i.product.cartonQty}',
        i.product.cartonBarcode ?? '',
        i.product.purchasePrice,
        i.product.salePrice,
        i.product.stockWarning?.toString() ?? '',
        i.product.shelfLifeMonths?.toString() ?? '',
        i.stockQty,
        i.product.note ?? '',
      ],
  ],
);
