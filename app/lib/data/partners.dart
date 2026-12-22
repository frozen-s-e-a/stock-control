import 'package:drift/drift.dart';

import 'database.dart';

/// 客户 + 本月统计
class CustomerWithStats {
  const CustomerWithStats({
    required this.customer,
    required this.monthAmount,
    required this.monthDocs,
    this.lastDate,
  });

  final Customer customer;

  /// 本月销售金额（扣除退货，分）
  final int monthAmount;

  /// 本月销售单数
  final int monthDocs;

  /// 最近一次单据日期 YYYY-MM-DD
  final String? lastDate;
}

/// 供应商 + 本月进货
class SupplierWithStats {
  const SupplierWithStats({
    required this.supplier,
    required this.monthAmount,
    required this.monthDocs,
    this.lastDate,
  });

  final Supplier supplier;

  /// 本月进货金额（扣除进货退货，分）
  final int monthAmount;
  final int monthDocs;
  final String? lastDate;
}

extension PartnerQueries on AppDatabase {
  /// 客户列表，按本月金额从高到低。[month] 形如 2026-12。
  Stream<List<CustomerWithStats>> watchCustomers({
    String query = '',
    required String month,
  }) {
    final q = query.trim();
    return customSelect(
      '''
      SELECT c.*,
        COALESCE((SELECT SUM(CASE d.doc_type WHEN 'sale' THEN d.total_amount
                                             ELSE -d.total_amount END)
                  FROM doc d WHERE d.customer_id = c.id AND d.deleted = 0
                   AND d.doc_type IN ('sale', 'sale_return')
                   AND substr(d.doc_date, 1, 7) = ?), 0) AS month_amount,
        (SELECT COUNT(*) FROM doc d WHERE d.customer_id = c.id AND d.deleted = 0
           AND d.doc_type = 'sale' AND substr(d.doc_date, 1, 7) = ?) AS month_docs,
        (SELECT MAX(d.doc_date) FROM doc d
          WHERE d.customer_id = c.id AND d.deleted = 0) AS last_date
      FROM customer c
      WHERE c.deleted = 0
      ${q.isEmpty ? '' : r"AND (c.name LIKE ? ESCAPE '\' OR c.phone LIKE ? ESCAPE '\')"}
      ORDER BY month_amount DESC, c.name COLLATE NOCASE
      ''',
      variables: [
        Variable.withString(month),
        Variable.withString(month),
        if (q.isNotEmpty) ...[
          Variable.withString(likeAny(q)),
          Variable.withString(likeAny(q)),
        ],
      ],
      readsFrom: {customers, docs},
    ).watch().map(
      (rows) => [
        for (final r in rows)
          CustomerWithStats(
            customer: customers.map(r.data),
            monthAmount: r.read<int>('month_amount'),
            monthDocs: r.read<int>('month_docs'),
            lastDate: r.readNullable<String>('last_date'),
          ),
      ],
    );
  }

  Future<Customer?> getCustomer(String id) =>
      (select(customers)..where((c) => c.id.equals(id))).getSingleOrNull();

  /// 新增或修改客户，返回 id。
  Future<String> saveCustomer({
    String? id,
    required String name,
    String? phone,
    String? address,
    String? note,
  }) async {
    name = name.trim();
    if (name.isEmpty) throw const BusinessException('客户名不能空着');
    final dup =
        await (select(customers)..where(
              (c) =>
                  c.deleted.equals(false) &
                  c.name.equals(name) &
                  (id == null ? const Constant(true) : c.id.equals(id).not()),
            ))
            .get();
    if (dup.isNotEmpty) throw BusinessException('已经有「$name」这个客户了');
    String? clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    final data = CustomersCompanion(
      name: Value(name),
      phone: Value(clean(phone)),
      address: Value(clean(address)),
      note: Value(clean(note)),
    );
    if (id == null) return (await into(customers).insertReturning(data)).id;
    await (update(customers)..where((c) => c.id.equals(id))).write(
      data.copyWith(updatedAt: Value(DateTime.now())),
    );
    return id;
  }

  /// 删除客户。历史单据里仍显示客户名称。
  Future<void> deleteCustomer(String id) =>
      (update(customers)..where((c) => c.id.equals(id))).write(
        CustomersCompanion(
          deleted: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );

  Stream<List<Supplier>> watchSuppliers() =>
      (select(suppliers)
            ..where((s) => s.deleted.equals(false))
            ..orderBy([(s) => OrderingTerm.asc(s.name)]))
          .watch();

  /// 供应商列表，按本月进货金额从高到低。[month] 形如 2026-12。
  Stream<List<SupplierWithStats>> watchSuppliersWithStats({
    String query = '',
    required String month,
  }) {
    final q = query.trim();
    return customSelect(
      '''
      SELECT s.*,
        COALESCE((SELECT SUM(CASE d.doc_type WHEN 'purchase' THEN d.total_amount
                                             ELSE -d.total_amount END)
                  FROM doc d WHERE d.supplier_id = s.id AND d.deleted = 0
                   AND d.doc_type IN ('purchase', 'purchase_return')
                   AND substr(d.doc_date, 1, 7) = ?), 0) AS month_amount,
        (SELECT COUNT(*) FROM doc d WHERE d.supplier_id = s.id AND d.deleted = 0
           AND d.doc_type = 'purchase' AND substr(d.doc_date, 1, 7) = ?) AS month_docs,
        (SELECT MAX(d.doc_date) FROM doc d
          WHERE d.supplier_id = s.id AND d.deleted = 0) AS last_date
      FROM supplier s
      WHERE s.deleted = 0
      ${q.isEmpty ? '' : r"AND (s.name LIKE ? ESCAPE '\' OR s.phone LIKE ? ESCAPE '\')"}
      ORDER BY month_amount DESC, s.name COLLATE NOCASE
      ''',
      variables: [
        Variable.withString(month),
        Variable.withString(month),
        if (q.isNotEmpty) ...[
          Variable.withString(likeAny(q)),
          Variable.withString(likeAny(q)),
        ],
      ],
      readsFrom: {suppliers, docs},
    ).watch().map(
      (rows) => [
        for (final r in rows)
          SupplierWithStats(
            supplier: suppliers.map(r.data),
            monthAmount: r.read<int>('month_amount'),
            monthDocs: r.read<int>('month_docs'),
            lastDate: r.readNullable<String>('last_date'),
          ),
      ],
    );
  }

  Future<Supplier?> getSupplier(String id) =>
      (select(suppliers)..where((s) => s.id.equals(id))).getSingleOrNull();

  Future<String> saveSupplier({
    String? id,
    required String name,
    String? phone,
    String? note,
  }) async {
    name = name.trim();
    if (name.isEmpty) throw const BusinessException('供应商名不能空着');
    final dup =
        await (select(suppliers)..where(
              (s) =>
                  s.deleted.equals(false) &
                  s.name.equals(name) &
                  (id == null ? const Constant(true) : s.id.equals(id).not()),
            ))
            .get();
    if (dup.isNotEmpty) throw BusinessException('已经有「$name」这个供应商了');
    String? clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    final data = SuppliersCompanion(
      name: Value(name),
      phone: Value(clean(phone)),
      note: Value(clean(note)),
    );
    if (id == null) return (await into(suppliers).insertReturning(data)).id;
    await (update(suppliers)..where((s) => s.id.equals(id))).write(
      data.copyWith(updatedAt: Value(DateTime.now())),
    );
    return id;
  }

  Future<void> deleteSupplier(String id) =>
      (update(suppliers)..where((s) => s.id.equals(id))).write(
        SuppliersCompanion(
          deleted: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );
}
