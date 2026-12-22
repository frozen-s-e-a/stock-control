import 'package:drift/drift.dart';

import '../util/format.dart';
import 'database.dart';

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

/// 某一天（或某个月）的进出账
class PeriodTotals {
  const PeriodTotals(
    this.period, {
    this.sales = 0,
    this.cost = 0,
    this.docCount = 0,
    this.purchases = 0,
  });

  /// 2026-12-20 或 2026-12
  final String period;

  /// 卖了多少（扣掉退货）
  final int sales;
  final int cost;

  /// 销售单数（不含退货单）
  final int docCount;

  /// 进了多少（扣掉退给供应商的）
  final int purchases;

  int get profit => sales - cost;
}

/// 某段时间一个客户买了多少；[customer] 为空是散客
class CustomerTotals {
  const CustomerTotals({
    this.customer,
    required this.amount,
    required this.cost,
    required this.docCount,
  });

  final Customer? customer;
  final int amount;
  final int cost;
  final int docCount;

  int get profit => amount - cost;
}

/// 某个客户买某个商品的数量和金额（导出「每个客户拿了什么货」用）
class CustomerProductRow {
  const CustomerProductRow({
    this.customerName,
    required this.product,
    required this.qty,
    required this.amount,
  });

  final String? customerName;
  final Product product;
  final int qty;
  final int amount;
}

/// 进货记录的一行
class PurchaseRow {
  const PurchaseRow({
    required this.docId,
    required this.date,
    required this.docNo,
    required this.product,
    required this.qty,
    required this.unitPrice,
    required this.amount,
    this.supplierId,
    this.supplierName,
    required this.isReturn,
  });

  final String docId;
  final String date;
  final String docNo;
  final Product product;

  /// 进货为正，进货退货为负
  final int qty;
  final int unitPrice;
  final int amount;
  final String? supplierId;
  final String? supplierName;
  final bool isReturn;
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
    String? supplierId,
  }) {
    return customSelect(
      '''
      SELECT p.*, d.id AS d_id, d.doc_date AS d_date, d.doc_no AS d_no,
             d.doc_type AS d_type, d.supplier_id AS s_id, s.name AS s_name, l.qty AS l_qty, l.unit_price AS l_price, l.amount AS l_amount
      FROM doc_line l
      JOIN doc d ON d.id = l.doc_id
      JOIN product p ON p.id = l.product_id
      LEFT JOIN supplier s ON s.id = d.supplier_id
      WHERE l.deleted = 0 AND d.deleted = 0
        AND d.doc_type IN ('purchase', 'purchase_return')
        AND d.doc_date BETWEEN ? AND ?
        ${supplierId == null ? '' : 'AND d.supplier_id = ?'}
      ORDER BY d.doc_date DESC, d.created_at DESC, d.rowid DESC, l.line_no
      ''',
      variables: [
        Variable.withString(from),
        Variable.withString(to),
        if (supplierId != null) Variable.withString(supplierId),
      ],
      readsFrom: {..._reads, suppliers},
    ).watch().map(
      (rows) => [
        for (final r in rows)
          () {
            final isReturn = r.read<String>('d_type') == 'purchase_return';
            final sign = isReturn ? -1 : 1;
            return PurchaseRow(
              docId: r.read<String>('d_id'),
              date: r.read<String>('d_date'),
              docNo: r.read<String>('d_no'),
              product: products.map(r.data),
              qty: sign * r.read<int>('l_qty'),
              unitPrice: r.read<int>('l_price'),
              amount: sign * r.read<int>('l_amount'),
              supplierId: r.readNullable<String>('s_id'),
              supplierName: r.readNullable<String>('s_name'),
              isReturn: isReturn,
            );
          }(),
      ],
    );
  }

  /// 每天的进出账（没有单据的日子不返回）
  Stream<List<PeriodTotals>> watchDayTotals({
    required String from,
    required String to,
  }) => _periodTotals('doc_date', from: from, to: to);

  /// 每个月的进出账，新的在前
  Stream<List<PeriodTotals>> watchMonthTotals() =>
      _periodTotals('substr(doc_date, 1, 7)')
          .map((list) => list.reversed.toList());

  /// 从 [today] 往前数 7 天，每天一条，没单据的补 0，今天在最后
  Stream<List<PeriodTotals>> watchWeek(String today) {
    final days = [for (var i = 6; i >= 0; i--) addDays(today, -i)];
    return watchDayTotals(from: days.first, to: today).map((list) {
      final byDay = {for (final t in list) t.period: t};
      return [for (final d in days) byDay[d] ?? PeriodTotals(d)];
    });
  }

  Stream<List<PeriodTotals>> _periodTotals(
    String period, {
    String? from,
    String? to,
  }) {
    return customSelect(
      '''
      SELECT $period AS period,
        SUM(CASE doc_type WHEN 'sale' THEN amount
                          WHEN 'sale_return' THEN -amount ELSE 0 END) AS sales,
        SUM(CASE doc_type WHEN 'sale' THEN qty * cost_price
                          WHEN 'sale_return' THEN -qty * cost_price ELSE 0 END) AS cost,
        COUNT(DISTINCT CASE doc_type WHEN 'sale' THEN doc_id END) AS n,
        SUM(CASE doc_type WHEN 'purchase' THEN amount
                          WHEN 'purchase_return' THEN -amount ELSE 0 END) AS buys
      FROM v_stock_move
      ${from == null ? '' : 'WHERE doc_date BETWEEN ? AND ?'}
      GROUP BY 1 ORDER BY 1
      ''',
      variables: [
        if (from != null) ...[
          Variable.withString(from),
          Variable.withString(to!),
        ],
      ],
      readsFrom: _reads,
    ).watch().map(
      (rows) => [
        for (final r in rows)
          PeriodTotals(
            r.read<String>('period'),
            sales: r.read<int>('sales'),
            cost: r.read<int>('cost'),
            docCount: r.read<int>('n'),
            purchases: r.read<int>('buys'),
          ),
      ],
    );
  }

  /// 这段时间每个客户买了多少，买得多的在前
  Stream<List<CustomerTotals>> watchCustomerTotals({
    required String from,
    required String to,
  }) {
    return customSelect(
      '''
      SELECT c.*, m.customer_id AS cid,
        SUM(CASE m.doc_type WHEN 'sale' THEN m.amount ELSE -m.amount END) AS amt,
        SUM(CASE m.doc_type WHEN 'sale' THEN m.qty * m.cost_price
                            ELSE -m.qty * m.cost_price END) AS cost,
        COUNT(DISTINCT CASE m.doc_type WHEN 'sale' THEN m.doc_id END) AS n
      FROM v_stock_move m LEFT JOIN customer c ON c.id = m.customer_id
      WHERE m.doc_type IN ('sale', 'sale_return') AND m.doc_date BETWEEN ? AND ?
      GROUP BY m.customer_id
      ORDER BY amt DESC, c.name COLLATE NOCASE
      ''',
      variables: [Variable.withString(from), Variable.withString(to)],
      readsFrom: {..._reads, customers},
    ).watch().map(
      (rows) => [
        for (final r in rows)
          CustomerTotals(
            customer: r.readNullable<String>('cid') == null
                ? null
                : customers.map(r.data),
            amount: r.read<int>('amt'),
            cost: r.read<int>('cost'),
            docCount: r.read<int>('n'),
          ),
      ],
    );
  }

  /// 每个客户各拿了什么货（减退货），按客户、金额排
  Future<List<CustomerProductRow>> customerProducts({
    required String from,
    required String to,
  }) async {
    final rows = await customSelect(
      '''
      SELECT p.*, c.name AS c_name,
        SUM(CASE m.doc_type WHEN 'sale' THEN m.qty ELSE -m.qty END) AS q,
        SUM(CASE m.doc_type WHEN 'sale' THEN m.amount ELSE -m.amount END) AS amt
      FROM v_stock_move m
      JOIN product p ON p.id = m.product_id
      LEFT JOIN customer c ON c.id = m.customer_id
      WHERE m.doc_type IN ('sale', 'sale_return') AND m.doc_date BETWEEN ? AND ?
      GROUP BY m.customer_id, p.id
      ORDER BY c.name IS NULL, c.name COLLATE NOCASE, amt DESC
      ''',
      variables: [Variable.withString(from), Variable.withString(to)],
      readsFrom: {..._reads, customers},
    ).get();
    return [
      for (final r in rows)
        CustomerProductRow(
          customerName: r.readNullable<String>('c_name'),
          product: products.map(r.data),
          qty: r.read<int>('q'),
          amount: r.read<int>('amt'),
        ),
    ];
  }
}
