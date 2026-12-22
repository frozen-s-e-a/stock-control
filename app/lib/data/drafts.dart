import 'dart:convert';

import 'package:drift/drift.dart';

import 'database.dart';
import 'partners.dart';
import 'settings_store.dart';

/// 没开完的单里的一行
class DraftLine {
  const DraftLine({
    required this.product,
    required this.qty,
    required this.unitPrice,
    this.byCarton = false,
    this.expiryDate,
  });

  final Product product;

  /// 总数量（个）
  final int qty;
  final int unitPrice;

  /// 按箱填的
  final bool byCarton;
  final String? expiryDate;
}

/// 没开完的单：离开开单页、或手机把应用关掉时留着，下次接着开。
class OrderDraft {
  const OrderDraft({
    this.customer,
    this.supplier,
    this.note = '',
    required this.lines,
  });

  final Customer? customer;
  final Supplier? supplier;
  final String note;
  final List<DraftLine> lines;

  String? get partnerName => customer?.name ?? supplier?.name;
}

/// 没盘完的货：{商品 id: (箱, 个)}，都是输入框里的原文
typedef CountDraft = Map<String, (String, String)>;

extension DraftStore on AppDatabase {
  static String _key(DocType type) => 'draft_${type.code}';

  Future<void> saveOrderDraft(DocType type, OrderDraft draft) => setSetting(
    _key(type),
    jsonEncode({
      if (draft.customer != null) 'c': draft.customer!.id,
      if (draft.supplier != null) 's': draft.supplier!.id,
      if (draft.note.trim().isNotEmpty) 'n': draft.note.trim(),
      'l': [
        for (final l in draft.lines)
          {
            'p': l.product.id,
            'q': l.qty,
            'u': l.unitPrice,
            if (l.byCarton) 'b': 1,
            if (l.expiryDate != null) 'e': l.expiryDate,
          },
      ],
    }),
  );

  Future<void> clearDraft(DocType type) => setSetting(_key(type), null);

  Future<Map<String, dynamic>?> _read(DocType type) async {
    final raw = await getSetting(_key(type));
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Product>> _productsById(Iterable<String> ids) async => {
    for (final p in await (select(
      products,
    )..where((p) => p.id.isIn(ids) & p.deleted.equals(false))).get())
      p.id: p,
  };

  /// 读出没开完的单；没有、或里面的商品都删了时返回 null。
  Future<OrderDraft?> loadOrderDraft(DocType type) async {
    final j = await _read(type);
    if (j == null) return null;
    final rows = (j['l'] as List).cast<Map<String, dynamic>>();
    final byId = await _productsById(rows.map((r) => r['p'] as String));
    final customer = j['c'] == null ? null : await getCustomer(j['c']);
    final supplier = j['s'] == null ? null : await getSupplier(j['s']);
    final lines = [
      for (final r in rows)
        if (byId[r['p']] != null)
          DraftLine(
            product: byId[r['p']]!,
            qty: r['q'] as int,
            unitPrice: r['u'] as int,
            byCarton: r['b'] == 1,
            expiryDate: r['e'] as String?,
          ),
    ];
    if (lines.isEmpty) return null;
    return OrderDraft(
      customer: customer == null || customer.deleted ? null : customer,
      supplier: supplier == null || supplier.deleted ? null : supplier,
      note: j['n'] as String? ?? '',
      lines: lines,
    );
  }

  Future<void> saveCountDraft(CountDraft counts, String note) => setSetting(
    _key(DocType.adjust),
    counts.isEmpty
        ? null
        : jsonEncode({
            if (note.trim().isNotEmpty) 'n': note.trim(),
            'l': [
              for (final e in counts.entries)
                {'p': e.key, 'b': e.value.$1, 'q': e.value.$2},
            ],
          }),
  );

  Future<({CountDraft counts, String note, List<Product> products})?>
  loadCountDraft() async {
    final j = await _read(DocType.adjust);
    if (j == null) return null;
    final rows = (j['l'] as List).cast<Map<String, dynamic>>();
    final byId = await _productsById(rows.map((r) => r['p'] as String));
    final kept = rows.where((r) => byId[r['p']] != null).toList();
    if (kept.isEmpty) return null;
    return (
      counts: {
        for (final r in kept)
          r['p'] as String: (r['b'] as String, r['q'] as String),
      },
      note: j['n'] as String? ?? '',
      products: [for (final r in kept) byId[r['p']]!],
    );
  }
}

/// 设置表里还留着哪些没开完的单：类型 → 几种商品
Map<DocType, int> pendingDrafts(Map<String, String> settings) {
  final result = <DocType, int>{};
  for (final t in DocType.values) {
    final raw = settings['draft_${t.code}'];
    if (raw == null) continue;
    try {
      final n = ((jsonDecode(raw) as Map<String, dynamic>)['l'] as List).length;
      if (n > 0) result[t] = n;
    } catch (_) {
      // 读不懂的当没有
    }
  }
  return result;
}
