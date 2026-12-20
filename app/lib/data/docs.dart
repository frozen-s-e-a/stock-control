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
}

extension DocQueries on AppDatabase {
  /// 单据列表：按日期、单号倒序。日期为 YYYY-MM-DD，含首尾。
  Stream<List<DocSummary>> watchDocs({
    Set<DocType>? types,
    String? from,
    String? to,
    String? customerId,
    int? limit,
  }) {
    final where = <String>['d.deleted = 0'];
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
      ORDER BY d.doc_date DESC, d.created_at DESC
      ${limit != null ? 'LIMIT ?' : ''}
      ''',
      variables: args,
      readsFrom: {docs, docLines, customers, suppliers},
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
