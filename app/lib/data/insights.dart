import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../util/format.dart';
import 'database.dart';
import 'docs.dart';
import 'settings_store.dart';

/// 某客户（或供应商）上次的成交价
class LastPrice {
  const LastPrice(this.unitPrice, this.date);

  final int unitPrice;
  final String date;
}

/// 最近一次卖出：卖给谁、什么价
class LastSale {
  const LastSale({
    required this.unitPrice,
    required this.date,
    this.customerName,
  });

  final int unitPrice;
  final String date;
  final String? customerName;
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

  int daysLeft(String today) => daysBetween(today, expiryDate);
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
    return ref == null ? 0 : daysBetween(ref, today);
  }
}

/// 一个商品要不要留意、为什么
enum Care {
  /// 不用管
  none,

  /// 账上是负数，该盘点了
  negative,

  /// 没货了
  empty,

  /// 有一批已经过期
  expired,

  /// 有一批快到期
  expiring,

  /// 低于自己设的提醒数
  low,

  /// 照现在的卖法，一周内卖完
  soon,
}

/// 一个商品现在的情况：剩多少、还够卖几天、最早哪天到期
class StockOutlook {
  const StockOutlook({
    required this.product,
    required this.qty,
    required this.perDay,
    required this.moved,
    required this.today,
    required this.warnDays,
    this.batches = const [],
  });

  final Product product;
  final int qty;

  /// 最近平均一天卖几个；最近没卖为 0
  final double perDay;

  /// 有没有进出过；刚建好还没进过货的为 false
  final bool moved;
  final String today;

  /// 提前多少天提醒到期
  final int warnDays;

  /// 填过到期日、还在库里的各批，早到期的在前
  final List<ExpiryBatch> batches;

  /// 一周内要卖完就提醒
  static const soonDays = 7;

  ExpiryBatch? get batch => batches.isEmpty ? null : batches.first;

  /// 库存金额（按进价，分）
  int get value => qty * product.purchasePrice;

  /// 照最近的卖法还够卖几天；没货或最近没卖为 null
  int? get sellDays => perDay <= 0 || qty <= 0 ? null : (qty / perDay).floor();

  /// 最早那批还有几天到期（已过期为负数）
  int? get expiryDays => batch?.daysLeft(today);

  /// 最早那批到期时，大约还剩多少（先卖早到期的）
  int? get leftAtExpiry {
    final b = batch;
    if (b == null) return null;
    final days = math.max(0, b.daysLeft(today));
    return math.max(0, (b.qty - perDay * days).round());
  }

  bool get _low => product.stockWarning != null && qty < product.stockWarning!;

  Care get care {
    if (!product.active) return Care.none;
    if (qty < 0) return Care.negative;
    if (qty == 0) return moved ? Care.empty : Care.none;
    final e = expiryDays;
    if (e != null && e < 0) return Care.expired;
    final s = sellDays;
    final expiring = e != null && e <= warnDays;
    // 卖完和到期哪个先来，就提醒哪个
    if (expiring && (s == null || e <= s)) return Care.expiring;
    if (_low) return Care.low;
    if (s != null && s <= soonDays) return Care.soon;
    return expiring ? Care.expiring : Care.none;
  }

  bool get needsCare => care != Care.none;

  /// 要不要补货：没货、低于提醒数、一周内卖完
  bool get needsRestock => switch (care) {
    Care.negative || Care.empty || Care.low || Care.soon => true,
    Care.none => false,
    // 快到期但也不多了，一样要补
    _ => _low || (sellDays != null && sellDays! <= soonDays),
  };

  /// 那条线画多长：还能放（卖）多少天；说不准时为 null
  int? get lineDays => switch (care) {
    Care.negative || Care.empty || Care.expired => 0,
    Care.expiring => expiryDays,
    _ => qty <= 0 ? 0 : sellDays,
  };

  /// 排序用：越急越小
  double get urgency {
    if (!product.active) return 3e6;
    if (!moved) return 2e6;
    switch (care) {
      case Care.negative:
        return -3;
      case Care.empty:
        return -2;
      case Care.expired:
        return -1;
      case Care.low:
        // 自己设过提醒数的，至少和一周内卖完的排一起
        return math.min(sellDays ?? soonDays, soonDays).toDouble();
      default:
        return (lineDays ?? 1000000).toDouble();
    }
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
      ORDER BY d.doc_date DESC, d.created_at DESC, d.rowid DESC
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

  /// 某个商品最近一次卖给了谁、什么价
  Stream<LastSale?> watchLastSale(String productId) =>
      customSelect(
        '''
    SELECT l.unit_price, d.doc_date, c.name
    FROM doc_line l JOIN doc d ON d.id = l.doc_id
    LEFT JOIN customer c ON c.id = d.customer_id
    WHERE l.product_id = ? AND l.deleted = 0 AND d.deleted = 0
      AND d.doc_type = 'sale' AND l.qty > 0
    ORDER BY d.doc_date DESC, d.created_at DESC, d.rowid DESC LIMIT 1
    ''',
        variables: [Variable.withString(productId)],
        readsFrom: {docs, docLines, customers},
      ).watchSingleOrNull().map(
        (r) => r == null
            ? null
            : LastSale(
                unitPrice: r.read<int>('unit_price'),
                date: r.read<String>('doc_date'),
                customerName: r.readNullable<String>('name'),
              ),
      );

  /// 常买（常进）的商品，次数多的在前。
  ///
  /// 有客户 / 供应商时只看他的单，否则看最近 90 天所有的单。
  Future<List<String>> frequentProducts({
    required bool sale,
    String? customerId,
    String? supplierId,
    required String today,
  }) async {
    final partner = sale ? customerId : supplierId;
    final rows = await customSelect(
      '''
      SELECT l.product_id, COUNT(DISTINCT d.id) AS n, MAX(d.doc_date) AS last
      FROM doc_line l JOIN doc d ON d.id = l.doc_id
      WHERE l.deleted = 0 AND d.deleted = 0 AND d.doc_type = ?
        AND ${partner == null ? 'd.doc_date >= ?' : 'd.${sale ? 'customer_id' : 'supplier_id'} = ?'}
      GROUP BY l.product_id
      ORDER BY n DESC, last DESC
      ''',
      variables: [
        Variable.withString((sale ? DocType.sale : DocType.purchase).code),
        Variable.withString(partner ?? addDays(today, -90)),
      ],
      readsFrom: {docs, docLines},
    ).get();
    return [for (final r in rows) r.read<String>('product_id')];
  }

  static const _expirySql = '''
    SELECT p.*, d.doc_date AS d_date, l.qty AS l_qty, l.expiry_date AS l_exp
    FROM doc_line l
    JOIN doc d ON d.id = l.doc_id
    JOIN product p ON p.id = l.product_id
    WHERE l.deleted = 0 AND d.deleted = 0 AND p.deleted = 0 AND l.qty > 0
      AND d.doc_type IN ('purchase', 'sale_return', 'adjust')
      AND l.product_id IN (SELECT product_id FROM doc_line
                           WHERE expiry_date IS NOT NULL AND deleted = 0)
    ORDER BY l.product_id, d.doc_date DESC, d.created_at DESC, d.rowid DESC,
             l.line_no DESC
    ''';

  Selectable<QueryRow> _expiryRows() =>
      customSelect(_expirySql, readsFrom: {docs, docLines, products});

  Future<List<ExpiryBatch>> _toBatches(List<QueryRow> rows) async {
    final stock = await stockByProduct();
    final remaining = <String, int>{};
    final batches = <ExpiryBatch>[];
    for (final r in rows) {
      final p = products.map(r.data);
      final left = remaining[p.id] ?? (stock[p.id] ?? 0);
      if (left <= 0) continue;
      final take = math.min(left, r.read<int>('l_qty'));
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
  }

  /// 还在库里、填过到期日的各批货，按到期日排序。
  ///
  /// 没有按批次出库，这里按「先进先出」估算：现有库存算作最近几次入库的货。
  Stream<List<ExpiryBatch>> watchExpiryBatches() =>
      _expiryRows().watch().asyncMap(_toBatches);

  /// 每个商品最早到期的日期（按现有库存估算）
  Stream<Map<String, String>> watchEarliestExpiry() =>
      watchExpiryBatches().map((list) {
        final m = <String, String>{};
        for (final b in list) {
          m.putIfAbsent(b.product.id, () => b.expiryDate);
        }
        return m;
      });

  /// 每个商品的情况，急的在前：没货、快卖完、快到期……不卖了的在最后。
  ///
  /// 一天卖几个：看最近 30 天；30 天里不到两张单的，看最近 90 天。
  /// 进货不满这么久的，从第一次进货那天算起（至少按 7 天算，免得刚卖几个就估得太快）。
  Stream<List<StockOutlook>> watchOutlook(String today, {String? productId}) {
    return customSelect(
      '''
      SELECT p.*, COALESCE(m.q, 0) AS o_qty, m.first_in AS o_first,
             m.product_id IS NOT NULL AS o_moved,
             COALESCE(s.q30, 0) AS o_q30, COALESCE(s.n30, 0) AS o_n30,
             COALESCE(s.q90, 0) AS o_q90
      FROM product p
      LEFT JOIN (
        SELECT product_id, SUM(signed_qty) AS q,
               MIN(CASE WHEN signed_qty > 0 THEN doc_date END) AS first_in
        FROM v_stock_move GROUP BY product_id
      ) m ON m.product_id = p.id
      LEFT JOIN (
        SELECT product_id,
               SUM(CASE WHEN doc_date > ?1 THEN -signed_qty ELSE 0 END) AS q30,
               COUNT(DISTINCT CASE WHEN doc_date > ?1 AND doc_type = 'sale'
                                   THEN doc_id END) AS n30,
               SUM(-signed_qty) AS q90
        FROM v_stock_move
        WHERE doc_type IN ('sale', 'sale_return')
          AND doc_date > ?2 AND doc_date <= ?3
        GROUP BY product_id
      ) s ON s.product_id = p.id
      WHERE p.deleted = 0 ${productId == null ? '' : 'AND p.id = ?4'}
      ORDER BY p.name COLLATE NOCASE
      ''',
      variables: [
        Variable.withString(addDays(today, -30)),
        Variable.withString(addDays(today, -90)),
        Variable.withString(today),
        if (productId != null) Variable.withString(productId),
      ],
      readsFrom: {products, docs, docLines, settings},
    ).watch().asyncMap((rows) async {
      final batches = <String, List<ExpiryBatch>>{};
      for (final b in await _toBatches(await _expiryRows().get())) {
        (batches[b.product.id] ??= []).add(b);
      }
      final warn =
          int.tryParse(await getSetting(SettingKeys.expiryWarnDays) ?? '') ??
          defaultExpiryWarnDays;
      final list = [
        for (final r in rows)
          StockOutlook(
            product: products.map(r.data),
            qty: r.read<int>('o_qty'),
            perDay: _perDay(r, today),
            moved: r.read<bool>('o_moved'),
            today: today,
            warnDays: warn,
            batches: batches[r.read<String>('id')] ?? const [],
          ),
      ];
      // 排序要稳定：同样急的保持按名称
      final order = {for (var i = 0; i < list.length; i++) list[i]: i};
      list.sort((a, b) {
        final c = a.urgency.compareTo(b.urgency);
        return c != 0 ? c : order[a]!.compareTo(order[b]!);
      });
      return list;
    });
  }

  static double _perDay(QueryRow r, String today) {
    final recent = r.read<int>('o_n30') >= 2;
    final sold = r.read<int>(recent ? 'o_q30' : 'o_q90');
    if (sold <= 0) return 0;
    var days = recent ? 30 : 90;
    final first = r.readNullable<String>('o_first');
    if (first != null) {
      days = math.min(days, math.max(7, daysBetween(first, today) + 1));
    }
    return sold / days;
  }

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
