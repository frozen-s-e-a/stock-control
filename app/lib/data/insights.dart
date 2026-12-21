import 'package:drift/drift.dart';

import '../util/format.dart';
import 'database.dart';
import 'docs.dart';

/// 某客户（或供应商）上次的成交价
class LastPrice {
  const LastPrice(this.unitPrice, this.date);

  final int unitPrice;
  final String date;
}

/// 一批还在库里的货（按先进先出估算）
class ExpiryBatch {
  const ExpiryBatch({
    required this.product,
    required this.expiryDate,
    required this.qty,
    required this.inDate,
  });

  final Product product;
  final String expiryDate;

  /// 这一批估计还剩多少个
  final int qty;

  /// 入库日期
  final String inDate;

  int daysLeft(String today) =>
      parseYmd(expiryDate).difference(parseYmd(today)).inDays;
}

/// 滞销商品：有库存，但很久没卖
class SlowRow {
  const SlowRow({
    required this.product,
    required this.qty,
    this.lastSale,
    this.firstIn,
  });

  final Product product;
  final int qty;

  /// 最后一次卖出日期；从未卖出为 null
  final String? lastSale;

  /// 第一次入库日期
  final String? firstIn;

  /// 压货金额（按进价，分）
  int get value => qty * product.purchasePrice;

  /// 多少天没卖（从未卖出时按第一次入库算）
  int idleDays(String today) {
    final ref = lastSale ?? firstIn;
    if (ref == null) return 0;
    return parseYmd(today).difference(parseYmd(ref)).inDays;
  }
}

extension InsightQueries on AppDatabase {
  /// 客户上次的销售单价（[customerId]），或供应商上次的进货单价（[supplierId]）。
  Future<Map<String, LastPrice>> lastPrices({
    String? customerId,
    String? supplierId,
  }) async {
    if (customerId == null && supplierId == null) return const {};
    final rows = await customSelect(
      '''
      SELECT l.product_id, l.unit_price, d.doc_date
      FROM doc_line l JOIN doc d ON d.id = l.doc_id
      WHERE l.deleted = 0 AND d.deleted = 0 AND l.qty > 0
        AND ${customerId != null ? "d.doc_type = 'sale' AND d.customer_id = ?" : "d.doc_type = 'purchase' AND d.supplier_id = ?"}
      ORDER BY d.doc_date DESC, d.created_at DESC
      ''',
      variables: [Variable.withString(customerId ?? supplierId!)],
      readsFrom: {docs, docLines},
    ).get();
    final result = <String, LastPrice>{};
    for (final r in rows) {
      result.putIfAbsent(
        r.read<String>('product_id'),
        () => LastPrice(r.read<int>('unit_price'), r.read<String>('doc_date')),
      );
    }
    return result;
  }

  /// 还在库里、填过到期日的各批货，按到期日排序。
  ///
  /// 没有按批次出库，这里按「先进先出」估算：现有库存算作最近几次入库的货。
  Stream<List<ExpiryBatch>> watchExpiryBatches() {
    return customSelect(
      '''
      SELECT p.*, d.doc_date AS d_date, l.qty AS l_qty, l.expiry_date AS l_exp
      FROM doc_line l
      JOIN doc d ON d.id = l.doc_id
      JOIN product p ON p.id = l.product_id
      WHERE l.deleted = 0 AND d.deleted = 0 AND p.deleted = 0 AND l.qty > 0
        AND d.doc_type IN ('purchase', 'sale_return', 'adjust')
        AND l.product_id IN (SELECT product_id FROM doc_line
                             WHERE expiry_date IS NOT NULL AND deleted = 0)
      ORDER BY l.product_id, d.doc_date DESC, d.created_at DESC, l.line_no DESC
      ''',
      readsFrom: {docs, docLines, products},
    ).watch().asyncMap((rows) async {
      final stock = await stockByProduct();
      final remaining = <String, int>{};
      final batches = <ExpiryBatch>[];
      for (final r in rows) {
        final p = products.map(r.data);
        final left = remaining[p.id] ?? (stock[p.id] ?? 0);
        if (left <= 0) continue;
        final take = left < r.read<int>('l_qty') ? left : r.read<int>('l_qty');
        remaining[p.id] = left - take;
        final exp = r.readNullable<String>('l_exp');
        if (exp != null) {
          batches.add(
            ExpiryBatch(
              product: p,
              expiryDate: exp,
              qty: take,
              inDate: r.read<String>('d_date'),
            ),
          );
        }
      }
      batches.sort((a, b) => a.expiryDate.compareTo(b.expiryDate));
      return batches;
    });
  }

  /// 每个商品最早到期的日期（按现有库存估算）
  Stream<Map<String, String>> watchEarliestExpiry() =>
      watchExpiryBatches().map((list) {
        final m = <String, String>{};
        for (final b in list) {
          m.putIfAbsent(b.product.id, () => b.expiryDate);
        }
        return m;
      });

  /// 滞销：在售、有库存，且 [days] 天以上没卖过（从未卖出的按第一次入库算）。
  Stream<List<SlowRow>> watchSlowMoving({
    required String today,
    required int days,
  }) {
    return customSelect(
      '''
      SELECT p.*,
        COALESCE((SELECT SUM(m.signed_qty) FROM v_stock_move m
                  WHERE m.product_id = p.id), 0) AS q,
        (SELECT MAX(m.doc_date) FROM v_stock_move m
          WHERE m.product_id = p.id AND m.doc_type = 'sale') AS last_sale,
        (SELECT MIN(m.doc_date) FROM v_stock_move m
          WHERE m.product_id = p.id AND m.signed_qty > 0) AS first_in
      FROM product p
      WHERE p.deleted = 0 AND p.active = 1
      ''',
      readsFrom: {products, docs, docLines},
    ).watch().map((rows) {
      final list = [
        for (final r in rows)
          SlowRow(
            product: products.map(r.data),
            qty: r.read<int>('q'),
            lastSale: r.readNullable<String>('last_sale'),
            firstIn: r.readNullable<String>('first_in'),
          ),
      ].where((s) => s.qty > 0 && s.idleDays(today) >= days).toList();
      list.sort((a, b) {
        final c = b.value.compareTo(a.value);
        return c != 0 ? c : b.idleDays(today).compareTo(a.idleDays(today));
      });
      return list;
    });
  }
}
