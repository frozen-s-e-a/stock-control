import 'package:drift/drift.dart';

import 'database.dart';
import 'docs.dart';

/// 结存报表的一行
class StockRow {
  const StockRow(this.product, this.qty);

  final Product product;
  final int qty;

  /// 库存金额（按进价，分）
  int get value => qty * product.purchasePrice;

  bool get low =>
      qty <= 0 || (product.stockWarning != null && qty < product.stockWarning!);
}

/// 销售汇总的一行（销售减去销售退货）
class SalesRow {
  const SalesRow(this.product, this.qty, this.amount, this.cost);

  final Product product;
  final int qty;
  final int amount;
  final int cost;

  int get profit => amount - cost;
}

class SalesTotals {
  const SalesTotals({
    this.amount = 0,
    this.cost = 0,
    this.qty = 0,
    this.docCount = 0,
  });

  final int amount;
  final int cost;
  final int qty;

  /// 销售单数（不含退货单）
  final int docCount;

  int get profit => amount - cost;
}

/// 进货记录的一行
class PurchaseRow {
  const PurchaseRow({
    required this.date,
    required this.docNo,
    required this.product,
    required this.qty,
    required this.unitPrice,
    required this.amount,
    this.supplierName,
    required this.isReturn,
  });

  final String date;
  final String docNo;
  final Product product;

  /// 进货为正，进货退货为负
  final int qty;
  final int unitPrice;
  final int amount;
  final String? supplierName;
  final bool isReturn;
}

class Dashboard {
  const Dashboard({
    required this.sales,
    required this.purchaseAmount,
    required this.warnings,
  });

  final SalesTotals sales;

  /// 今日进货金额（扣除进货退货）
  final int purchaseAmount;

  /// 需要补货的商品（在售、库存为 0 或低于预警）
  final List<StockRow> warnings;
}

extension ReportQueries on AppDatabase {
  Set<ResultSetImplementation<dynamic, dynamic>> get _reads => {
    products,
    docs,
    docLines,
  };

  /// 结存：截至 [date]（含）每个商品的库存。
  Stream<List<StockRow>> watchStock({String? date, String? categoryId}) {
    return customSelect(
      '''
      SELECT p.*, COALESCE((SELECT SUM(m.signed_qty) FROM v_stock_move m
        WHERE m.product_id = p.id ${date == null ? '' : 'AND m.doc_date <= ?'}), 0) AS q
      FROM product p
      WHERE p.deleted = 0 ${categoryId == null ? '' : 'AND p.category_id = ?'}
      ORDER BY p.name COLLATE NOCASE
      ''',
      variables: [
        if (date != null) Variable.withString(date),
        if (categoryId != null) Variable.withString(categoryId),
      ],
      readsFrom: _reads,
    ).watch().map((rows) {
      final list = [
        for (final r in rows) StockRow(products.map(r.data), r.read<int>('q')),
      ];
      // 在售优先，再按库存金额从高到低
      list.sort((a, b) {
        if (a.product.active != b.product.active) {
          return a.product.active ? -1 : 1;
        }
        return b.value.compareTo(a.value);
      });
      return list;
    });
  }

  /// 按商品汇总销售（减退货）。可按日期范围、客户筛选。
  Stream<List<SalesRow>> watchSalesByProduct({
    required String from,
    required String to,
    String? customerId,
  }) {
    return customSelect(
      '''
      SELECT p.*,
        SUM(CASE m.doc_type WHEN 'sale' THEN m.qty ELSE -m.qty END) AS q,
        SUM(CASE m.doc_type WHEN 'sale' THEN m.amount ELSE -m.amount END) AS amt,
        SUM(CASE m.doc_type WHEN 'sale' THEN m.qty * m.cost_price
                            ELSE -m.qty * m.cost_price END) AS cost
      FROM v_stock_move m JOIN product p ON p.id = m.product_id
      WHERE m.doc_type IN ('sale', 'sale_return')
        AND m.doc_date BETWEEN ? AND ?
        ${customerId == null ? '' : 'AND m.customer_id = ?'}
      GROUP BY p.id
      ORDER BY amt DESC, p.name COLLATE NOCASE
      ''',
      variables: [
        Variable.withString(from),
        Variable.withString(to),
        if (customerId != null) Variable.withString(customerId),
      ],
      readsFrom: _reads,
    ).watch().map(
      (rows) => [
        for (final r in rows)
          SalesRow(
            products.map(r.data),
            r.read<int>('q'),
            r.read<int>('amt'),
            r.read<int>('cost'),
          ),
      ],
    );
  }

  /// 销售合计
  Stream<SalesTotals> watchSalesTotals({
    required String from,
    required String to,
    String? customerId,
  }) {
    return customSelect(
      '''
      SELECT
        COALESCE(SUM(CASE m.doc_type WHEN 'sale' THEN m.amount ELSE -m.amount END), 0) AS amt,
        COALESCE(SUM(CASE m.doc_type WHEN 'sale' THEN m.qty * m.cost_price
                                     ELSE -m.qty * m.cost_price END), 0) AS cost,
        COALESCE(SUM(CASE m.doc_type WHEN 'sale' THEN m.qty ELSE -m.qty END), 0) AS q,
        COUNT(DISTINCT CASE m.doc_type WHEN 'sale' THEN m.doc_id END) AS n
      FROM v_stock_move m
      WHERE m.doc_type IN ('sale', 'sale_return')
        AND m.doc_date BETWEEN ? AND ?
        ${customerId == null ? '' : 'AND m.customer_id = ?'}
      ''',
      variables: [
        Variable.withString(from),
        Variable.withString(to),
        if (customerId != null) Variable.withString(customerId),
      ],
      readsFrom: _reads,
    ).watchSingle().map(
      (r) => SalesTotals(
        amount: r.read<int>('amt'),
        cost: r.read<int>('cost'),
        qty: r.read<int>('q'),
        docCount: r.read<int>('n'),
      ),
    );
  }

  /// 进货记录（含进货退货，退货数量为负）
  Stream<List<PurchaseRow>> watchPurchases({
    required String from,
    required String to,
  }) {
    return customSelect(
      '''
      SELECT p.*, d.doc_date AS d_date, d.doc_no AS d_no, d.doc_type AS d_type,
             s.name AS s_name, l.qty AS l_qty, l.unit_price AS l_price, l.amount AS l_amount
      FROM doc_line l
      JOIN doc d ON d.id = l.doc_id
      JOIN product p ON p.id = l.product_id
      LEFT JOIN supplier s ON s.id = d.supplier_id
      WHERE l.deleted = 0 AND d.deleted = 0
        AND d.doc_type IN ('purchase', 'purchase_return')
        AND d.doc_date BETWEEN ? AND ?
      ORDER BY d.doc_date DESC, d.created_at DESC, l.line_no
      ''',
      variables: [Variable.withString(from), Variable.withString(to)],
      readsFrom: {..._reads, suppliers},
    ).watch().map(
      (rows) => [
        for (final r in rows)
          () {
            final isReturn = r.read<String>('d_type') == 'purchase_return';
            final sign = isReturn ? -1 : 1;
            return PurchaseRow(
              date: r.read<String>('d_date'),
              docNo: r.read<String>('d_no'),
              product: products.map(r.data),
              qty: sign * r.read<int>('l_qty'),
              unitPrice: r.read<int>('l_price'),
              amount: sign * r.read<int>('l_amount'),
              supplierName: r.readNullable<String>('s_name'),
              isReturn: isReturn,
            );
          }(),
      ],
    );
  }

  /// 首页数据
  Stream<Dashboard> watchDashboard(String today) {
    final sales = watchSalesTotals(from: today, to: today);
    return sales.asyncMap((s) async {
      final p = await customSelect(
        '''
        SELECT COALESCE(SUM(CASE doc_type WHEN 'purchase' THEN amount ELSE -amount END), 0) AS a
        FROM v_stock_move WHERE doc_date = ?
          AND doc_type IN ('purchase', 'purchase_return')
        ''',
        variables: [Variable.withString(today)],
      ).getSingle();
      final stock = await watchStock().first;
      return Dashboard(
        sales: s,
        purchaseAmount: p.read<int>('a'),
        warnings: [
          for (final r in stock)
            if (r.product.active && r.low) r,
        ]..sort((a, b) => a.qty.compareTo(b.qty)),
      );
    });
  }

  /// 最近单据
  Stream<List<DocSummary>> watchRecentDocs({int limit = 5}) =>
      watchDocs(limit: limit);
}
