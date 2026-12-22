import 'package:drift/drift.dart';

import 'database.dart';

/// 单据列表的一行
class DocSummary {
  const DocSummary({
    required this.doc,
    this.partnerName,
    required this.lineCount,
    required this.totalQty,
  });

  final Doc doc;

  /// 客户或供应商名称
  final String? partnerName;
  final int lineCount;

  /// 合计数量（个）
  final int totalQty;
}

class DocLineDetail {
  const DocLineDetail(this.line, this.product);

  final DocLine line;
  final Product product;
}

class DocDetail {
  const DocDetail({
    required this.doc,
    this.customer,
    this.supplier,
    required this.lines,
  });

  final Doc doc;
  final Customer? customer;
  final Supplier? supplier;
  final List<DocLineDetail> lines;

  int get totalQty => lines.fold(0, (s, l) => s + l.line.qty);

  /// 这张单赚了多少（分）；只有卖货单有意义
  int get profit => lines.fold(
    0,
    (s, l) => s + l.line.amount - l.line.qty * l.line.costPrice,
  );
}

/// 某个商品的一次进出
class StockMove {
  const StockMove({
    required this.docId,
    required this.docNo,
    required this.date,
    required this.type,
    this.partnerName,
    required this.change,
    required this.balance,
    required this.unitPrice,
  });

  final String docId;
  final String docNo;
  final String date;
  final DocType type;
  final String? partnerName;

  /// 库存变化：进为正，出为负
  final int change;

  /// 这次之后还剩多少
  final int balance;
  final int unitPrice;
}

extension DocQueries on AppDatabase {
  /// 单据列表：按日期、单号倒序。日期为 YYYY-MM-DD，含首尾。
  ///
  /// [query] 匹配客户、供应商、单号、备注、商品名和条形码；
  /// [voided] 为 true 时只看作废的。
  Stream<List<DocSummary>> watchDocs({
    Set<DocType>? types,
    String? from,
    String? to,
    String? customerId,
    String? supplierId,
    String query = '',
    bool voided = false,
    int? limit,
  }) {
    final where = <String>['d.deleted = ${voided ? 1 : 0}'];
    final args = <Variable<Object>>[];
    if (types != null && types.isNotEmpty) {
      where.add('d.doc_type IN (${List.filled(types.length, '?').join(',')})');
      args.addAll(types.map((t) => Variable.withString(t.code)));
    }
    if (from != null) {
      where.add('d.doc_date >= ?');
      args.add(Variable.withString(from));
    }
    if (to != null) {
      where.add('d.doc_date <= ?');
      args.add(Variable.withString(to));
    }
    if (customerId != null) {
      where.add('d.customer_id = ?');
      args.add(Variable.withString(customerId));
    }
    if (supplierId != null) {
      where.add('d.supplier_id = ?');
      args.add(Variable.withString(supplierId));
    }
    if (query.trim().isNotEmpty) {
      where.add(
        r'''(c.name LIKE ? ESCAPE '\' OR s.name LIKE ? ESCAPE '\'
        OR d.doc_no LIKE ? ESCAPE '\' OR d.note LIKE ? ESCAPE '\'
        OR EXISTS (SELECT 1 FROM doc_line l JOIN product p ON p.id = l.product_id
                   WHERE l.doc_id = d.id AND l.deleted = 0
                     AND (p.name LIKE ? ESCAPE '\' OR p.barcode LIKE ? ESCAPE '\')))''',
      );
      args.addAll(List.filled(6, Variable.withString(likeAny(query))));
    }
    if (limit != null) args.add(Variable.withInt(limit));
    return customSelect(
      '''
      SELECT d.*, COALESCE(c.name, s.name) AS partner_name,
        (SELECT COUNT(*) FROM doc_line l WHERE l.doc_id = d.id AND l.deleted = 0) AS line_count,
        (SELECT COALESCE(SUM(l.qty), 0) FROM doc_line l WHERE l.doc_id = d.id AND l.deleted = 0) AS total_qty
      FROM doc d
      LEFT JOIN customer c ON c.id = d.customer_id
      LEFT JOIN supplier s ON s.id = d.supplier_id
      WHERE ${where.join(' AND ')}
      ORDER BY d.doc_date DESC, d.created_at DESC, d.rowid DESC
      ${limit != null ? 'LIMIT ?' : ''}
      ''',
      variables: args,
      readsFrom: {docs, docLines, customers, suppliers, products},
    ).watch().map(
      (rows) => [
        for (final r in rows)
          DocSummary(
            doc: docs.map(r.data),
            partnerName: r.readNullable<String>('partner_name'),
            lineCount: r.read<int>('line_count'),
            totalQty: r.read<int>('total_qty'),
          ),
      ],
    );
  }

  Stream<DocDetail?> watchDocDetail(String id) {
    final docQuery = select(docs)..where((d) => d.id.equals(id));
    return docQuery.watchSingleOrNull().asyncMap((doc) async {
      if (doc == null) return null;
      return _detailOf(doc);
    });
  }

  Future<DocDetail?> getDocDetail(String id) async {
    final doc = await (select(
      docs,
    )..where((d) => d.id.equals(id))).getSingleOrNull();
    return doc == null ? null : _detailOf(doc);
  }

  Future<DocDetail> _detailOf(Doc doc) async {
    final lineRows =
        await (select(docLines).join([
                innerJoin(products, products.id.equalsExp(docLines.productId)),
              ])
              ..where(
                docLines.docId.equals(doc.id) & docLines.deleted.equals(false),
              )
              ..orderBy([OrderingTerm.asc(docLines.lineNo)]))
            .get();
    return DocDetail(
      doc: doc,
      customer: doc.customerId == null
          ? null
          : await (select(
              customers,
            )..where((c) => c.id.equals(doc.customerId!))).getSingleOrNull(),
      supplier: doc.supplierId == null
          ? null
          : await (select(
              suppliers,
            )..where((s) => s.id.equals(doc.supplierId!))).getSingleOrNull(),
      lines: [
        for (final r in lineRows)
          DocLineDetail(r.readTable(docLines), r.readTable(products)),
      ],
    );
  }

  /// 作废单据：单据保留但不再计入库存和报表。
  Future<void> voidDoc(String id) =>
      (update(docs)..where((d) => d.id.equals(id))).write(
        DocsCompanion(
          deleted: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );

  /// 恢复作废的单据，重新计入库存和报表。
  Future<void> restoreDoc(String id) =>
      (update(docs)..where((d) => d.id.equals(id))).write(
        DocsCompanion(
          deleted: const Value(false),
          updatedAt: Value(DateTime.now()),
        ),
      );

  /// 某个商品的进出记录，新的在前；每行带上当时剩多少。
  Stream<List<StockMove>> watchMoves(String productId) {
    return customSelect(
      '''
      SELECT d.id, d.doc_no, d.doc_date, d.doc_type, l.qty, l.unit_price,
             COALESCE(c.name, s.name) AS partner_name
      FROM doc_line l
      JOIN doc d ON d.id = l.doc_id
      LEFT JOIN customer c ON c.id = d.customer_id
      LEFT JOIN supplier s ON s.id = d.supplier_id
      WHERE l.product_id = ? AND l.deleted = 0 AND d.deleted = 0
      ORDER BY d.doc_date, d.created_at, d.rowid, l.line_no
      ''',
      variables: [Variable.withString(productId)],
      readsFrom: {docs, docLines, customers, suppliers},
    ).watch().map((rows) {
      var balance = 0;
      final moves = <StockMove>[];
      for (final r in rows) {
        final type = DocType.fromCode(r.read<String>('doc_type'));
        final change = type.direction * r.read<int>('qty');
        balance += change;
        moves.add(
          StockMove(
            docId: r.read<String>('id'),
            docNo: r.read<String>('doc_no'),
            date: r.read<String>('doc_date'),
            type: type,
            partnerName: r.readNullable<String>('partner_name'),
            change: change,
            balance: balance,
            unitPrice: r.read<int>('unit_price'),
          ),
        );
      }
      return moves.reversed.toList();
    });
  }

  /// 每个产品当前库存 {productId: qty}
  Future<Map<String, int>> stockByProduct({String? date}) async {
    final rows = await customSelect(
      'SELECT product_id, SUM(signed_qty) AS q FROM v_stock_move'
      '${date == null ? '' : ' WHERE doc_date <= ?'} GROUP BY product_id',
      variables: [if (date != null) Variable.withString(date)],
      readsFrom: {docs, docLines},
    ).get();
    return {
      for (final r in rows) r.read<String>('product_id'): r.read<int>('q'),
    };
  }
}
