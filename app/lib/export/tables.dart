import '../data/database.dart';
import '../data/docs.dart';
import '../data/insights.dart';
import '../data/product_text.dart';
import '../data/reports.dart';
import '../util/format.dart';
import 'pdf_export.dart';
import 'report_table.dart';

/// 数量的完整写法：够一箱时写「2箱（48）」，否则「3个」
String qtyWithPieces(int qty, int carton, [String unit = '个']) {
  final f = formatQty(qty, carton, unit);
  return f.contains('箱') ? '$f（$qty）' : f;
}

String partnerLabel(DocType t) =>
    t == DocType.purchase || t == DocType.purchaseReturn ? '供应商' : '客户';

/// 单据明细表
ReportTable docTable(DocDetail d) {
  final adjust = d.doc.docType == DocType.adjust;
  final expiry = d.lines.any((l) => l.line.expiryDate != null);
  return ReportTable(
    title: d.doc.docType.label,
    fileName: '${d.doc.docType.label}_${d.doc.docNo}',
    subtitle: [
      '单号：${d.doc.docNo}',
      '日期：${d.doc.docDate}',
      if (d.customer != null) '客户：${d.customer!.name}',
      if (d.supplier != null) '供应商：${d.supplier!.name}',
      if (d.doc.note != null) '备注：${d.doc.note}',
    ],
    columns: [
      const ReportColumn('序号', kind: CellKind.integer, flex: 1),
      const ReportColumn('产品名称', flex: 4),
      const ReportColumn('条形码', flex: 3),
      const ReportColumn('规格', flex: 2),
      if (!adjust) const ReportColumn('克重', kind: CellKind.integer, flex: 2),
      if (!adjust) const ReportColumn('箱规', kind: CellKind.integer, flex: 1),
      if (expiry) const ReportColumn('到期日', flex: 2),
      ReportColumn(
        adjust ? '盘盈(+)/盘亏(-)' : '数量',
        kind: CellKind.integer,
        flex: 2,
      ),
      ReportColumn(adjust ? '进价' : '单价', kind: CellKind.money, flex: 2),
      const ReportColumn('金额', kind: CellKind.money, flex: 2),
    ],
    rows: [
      for (var i = 0; i < d.lines.length; i++)
        () {
          final l = d.lines[i].line;
          final p = d.lines[i].product;
          return <Object?>[
            i + 1,
            p.name,
            p.barcode ?? '—',
            p.spec ?? '',
            if (!adjust) p.weightG == null ? '' : formatWeight(p.weightG!),
            if (!adjust) p.cartonQty,
            if (expiry) l.expiryDate ?? '',
            adjust
                ? (l.qty > 0 ? '+${l.qty}' : '${l.qty}')
                : qtyWithPieces(l.qty, p.cartonQty, p.unitName),
            l.unitPrice,
            l.amount,
          ];
        }(),
    ],
    footer: [
      '合计',
      '',
      '',
      '',
      if (!adjust) '',
      if (!adjust) '',
      if (expiry) '',
      adjust ? '${d.totalQty}' : '${d.totalQty}个',
      '',
      d.doc.totalAmount,
    ],
  );
}

PdfDocInfo docPdfInfo(DocDetail d, String printedAt) => PdfDocInfo(
  title: d.doc.docType.label,
  docNo: d.doc.docNo,
  date: d.doc.docDate,
  partnerLabel: partnerLabel(d.doc.docType),
  partnerName: d.customer?.name ?? d.supplier?.name,
  partnerPhone: d.customer?.phone ?? d.supplier?.phone,
  partnerAddress: d.customer?.address,
  note: d.doc.note,
  totalAmount: d.doc.totalAmount,
  printedAt: printedAt,
  showSignatures: d.doc.docType != DocType.adjust,
);

/// 结存报表
ReportTable stockTable(
  List<StockRow> rows, {
  required String date,
  String? categoryName,
}) {
  final qty = rows.fold(0, (s, r) => s + r.qty);
  final value = rows.fold(0, (s, r) => s + r.value);
  return ReportTable(
    title: '库存结存',
    fileName: '库存结存_$date',
    subtitle: ['截至 $date', if (categoryName != null) '分类：$categoryName'],
    columns: const [
      ReportColumn('产品名称', flex: 4),
      ReportColumn('条形码', flex: 3),
      ReportColumn('规格', flex: 2),
      ReportColumn('结存', kind: CellKind.integer, flex: 2),
      ReportColumn('数量(个)', kind: CellKind.integer, flex: 2),
      ReportColumn('进价', kind: CellKind.money, flex: 2),
      ReportColumn('库存金额', kind: CellKind.money, flex: 2),
    ],
    rows: [
      for (final r in rows)
        [
          r.product.name,
          r.product.barcode ?? '—',
          r.product.spec ?? '',
          r.product.qtyTight(r.qty),
          r.qty,
          r.product.purchasePrice,
          r.value,
        ],
    ],
    footer: ['合计', '', '', '', qty, '', value],
  );
}

/// 销售按商品汇总（每日销售、客户汇总共用）
ReportTable salesTable(
  List<SalesRow> rows, {
  required String title,
  required List<String> subtitle,
  required String fileName,
  bool withProfit = true,
}) {
  final qty = rows.fold(0, (s, r) => s + r.qty);
  final amount = rows.fold(0, (s, r) => s + r.amount);
  final profit = rows.fold(0, (s, r) => s + r.profit);
  return ReportTable(
    title: title,
    fileName: fileName,
    subtitle: subtitle,
    columns: [
      const ReportColumn('产品名称', flex: 4),
      const ReportColumn('规格', flex: 2),
      const ReportColumn('数量', kind: CellKind.integer, flex: 2),
      const ReportColumn('数量(个)', kind: CellKind.integer, flex: 2),
      const ReportColumn('金额', kind: CellKind.money, flex: 2),
      if (withProfit) const ReportColumn('毛利', kind: CellKind.money, flex: 2),
    ],
    rows: [
      for (final r in rows)
        [
          r.product.name,
          r.product.spec ?? '',
          r.product.qtyTight(r.qty),
          r.qty,
          r.amount,
          if (withProfit) r.profit,
        ],
    ],
    footer: ['合计', '', '', qty, amount, if (withProfit) profit],
  );
}

/// 进货记录；[supplierName] 不为空时是单独一家的
ReportTable purchaseTable(
  List<PurchaseRow> rows, {
  required String from,
  required String to,
  String? supplierName,
}) {
  final qty = rows.fold(0, (s, r) => s + r.qty);
  final amount = rows.fold(0, (s, r) => s + r.amount);
  return ReportTable(
    title: '进货记录',
    fileName:
        '进货记录_${supplierName == null ? '' : '${supplierName}_'}${from}_$to',
    subtitle: [if (supplierName != null) '供应商：$supplierName', '$from 至 $to'],
    columns: const [
      ReportColumn('日期', flex: 2),
      ReportColumn('单号', flex: 3),
      ReportColumn('产品名称', flex: 4),
      ReportColumn('供应商', flex: 3),
      ReportColumn('数量(个)', kind: CellKind.integer, flex: 2),
      ReportColumn('单价', kind: CellKind.money, flex: 2),
      ReportColumn('金额', kind: CellKind.money, flex: 2),
    ],
    rows: [
      for (final r in rows)
        [
          r.date,
          r.isReturn ? '${r.docNo}（退）' : r.docNo,
          r.product.name,
          r.supplierName ?? '',
          r.qty,
          r.unitPrice,
          r.amount,
        ],
    ],
    footer: ['合计', '', '', '', qty, '', amount],
  );
}

/// 临期 / 过期商品
ReportTable expiryTable(
  List<ExpiryBatch> rows, {
  required String today,
  required int warnDays,
  required bool alertOnly,
}) => ReportTable(
  title: alertOnly ? '临期商品' : '保质期明细',
  fileName: '${alertOnly ? '临期商品' : '保质期明细'}_$today',
  subtitle: [
    '截至 $today',
    if (alertOnly) '已过期和 $warnDays 天内到期的商品',
    '按先进先出估算每批剩余数量',
  ],
  columns: const [
    ReportColumn('产品名称', flex: 4),
    ReportColumn('规格', flex: 2),
    ReportColumn('到期日', flex: 2),
    ReportColumn('剩余天数', kind: CellKind.integer, flex: 2),
    ReportColumn('估计剩余', kind: CellKind.integer, flex: 2),
    ReportColumn('入库日期', flex: 2),
  ],
  rows: [
    for (final b in rows)
      [
        b.product.name,
        b.product.spec ?? '',
        b.expiryDate,
        b.daysLeft(today) < 0 ? '已过期' : b.daysLeft(today),
        b.product.qtyTight(b.qty),
        b.inDate,
      ],
  ],
);

enum RankBy {
  amount('金额'),
  qty('数量'),
  profit('毛利');

  const RankBy(this.label);

  final String label;

  int of(SalesRow r) => switch (this) {
    RankBy.amount => r.amount,
    RankBy.qty => r.qty,
    RankBy.profit => r.profit,
  };
}

/// 销售排行
ReportTable rankingTable(
  List<SalesRow> rows, {
  required RankBy by,
  required String from,
  required String to,
}) {
  final total = rows.fold(0, (s, r) => s + by.of(r));
  return ReportTable(
    title: '销售排行（按${by.label}）',
    fileName: '销售排行_${from}_$to',
    subtitle: ['$from 至 $to', '已扣除销售退货'],
    columns: const [
      ReportColumn('排名', kind: CellKind.integer, flex: 1),
      ReportColumn('产品名称', flex: 4),
      ReportColumn('规格', flex: 2),
      ReportColumn('数量(个)', kind: CellKind.integer, flex: 2),
      ReportColumn('金额', kind: CellKind.money, flex: 2),
      ReportColumn('毛利', kind: CellKind.money, flex: 2),
      ReportColumn('占比', kind: CellKind.integer, flex: 1),
    ],
    rows: [
      for (var i = 0; i < rows.length; i++)
        [
          i + 1,
          rows[i].product.name,
          rows[i].product.spec ?? '',
          rows[i].qty,
          rows[i].amount,
          rows[i].profit,
          total == 0
              ? ''
              : '${(by.of(rows[i]) * 100 / total).toStringAsFixed(1)}%',
        ],
    ],
    footer: [
      '合计',
      '',
      '',
      rows.fold<int>(0, (s, r) => s + r.qty),
      rows.fold<int>(0, (s, r) => s + r.amount),
      rows.fold<int>(0, (s, r) => s + r.profit),
      '',
    ],
  );
}

/// 滞销商品
ReportTable slowTable(
  List<SlowRow> rows, {
  required int days,
  required String today,
}) => ReportTable(
  title: '滞销商品',
  fileName: '滞销商品_$days天_$today',
  subtitle: ['截至 $today', '有库存、$days 天以上没卖过的在售商品'],
  columns: const [
    ReportColumn('产品名称', flex: 4),
    ReportColumn('规格', flex: 2),
    ReportColumn('库存', flex: 2),
    ReportColumn('最后卖出', flex: 2),
    ReportColumn('未卖天数', kind: CellKind.integer, flex: 2),
    ReportColumn('压货金额', kind: CellKind.money, flex: 2),
  ],
  rows: [
    for (final r in rows)
      [
        r.product.name,
        r.product.spec ?? '',
        r.product.qtyTight(r.qty),
        r.lastSale ?? '从未卖出',
        r.idleDays(today),
        r.value,
      ],
  ],
  footer: ['合计', '', '', '', '', rows.fold<int>(0, (s, r) => s + r.value)],
);

/// 每天卖了多少、赚了多少、进了多少
ReportTable dailyTable(
  List<PeriodTotals> days, {
  required String from,
  required String to,
}) => ReportTable(
  title: '每天的销售',
  fileName: '每天的销售_${from}_$to',
  subtitle: ['$from 至 $to', '已扣除退货；没有单据的日子不列'],
  columns: const [
    ReportColumn('日期', flex: 3),
    ReportColumn('销售单数', kind: CellKind.integer, flex: 2),
    ReportColumn('销售额', kind: CellKind.money, flex: 2),
    ReportColumn('毛利', kind: CellKind.money, flex: 2),
    ReportColumn('进货额', kind: CellKind.money, flex: 2),
  ],
  rows: [
    for (final d in days)
      [
        '${d.period} ${weekdayOf(d.period)}',
        d.docCount,
        d.sales,
        d.profit,
        d.purchases,
      ],
  ],
  footer: [
    '合计',
    days.fold<int>(0, (s, d) => s + d.docCount),
    days.fold<int>(0, (s, d) => s + d.sales),
    days.fold<int>(0, (s, d) => s + d.profit),
    days.fold<int>(0, (s, d) => s + d.purchases),
  ],
);

/// 每个客户各拿了什么货，所有客户排在一张表里
ReportTable customerProductsTable(
  List<CustomerProductRow> rows, {
  required String from,
  required String to,
}) => ReportTable(
  title: '每个客户拿的货',
  fileName: '每个客户拿的货_${from}_$to',
  subtitle: ['$from 至 $to', '已扣除退货'],
  columns: const [
    ReportColumn('客户', flex: 3),
    ReportColumn('产品名称', flex: 4),
    ReportColumn('规格', flex: 2),
    ReportColumn('数量', flex: 2),
    ReportColumn('数量(个)', kind: CellKind.integer, flex: 2),
    ReportColumn('金额', kind: CellKind.money, flex: 2),
  ],
  rows: [
    for (final r in rows)
      [
        r.customerName ?? '散客',
        r.product.name,
        r.product.spec ?? '',
        r.product.qtyTight(r.qty),
        r.qty,
        r.amount,
      ],
  ],
  footer: [
    '合计',
    '',
    '',
    '',
    rows.fold<int>(0, (s, r) => s + r.qty),
    rows.fold<int>(0, (s, r) => s + r.amount),
  ],
);

/// 一家客户（或供应商）这段时间的单据，旧的在前
ReportTable partnerDocsTable(
  List<DocSummary> docs, {
  required String name,
  required bool isCustomer,
  required String from,
  required String to,
}) {
  final who = isCustomer ? '客户' : '供应商';
  final ordered = docs.reversed.toList();
  int sign(DocSummary d) =>
      d.doc.docType == DocType.saleReturn ||
          d.doc.docType == DocType.purchaseReturn
      ? -1
      : 1;
  return ReportTable(
    title: '$who单据汇总',
    fileName: '$who单据_${name}_${from}_$to',
    subtitle: ['$who：$name', '$from 至 $to'],
    columns: const [
      ReportColumn('日期', flex: 2),
      ReportColumn('单号', flex: 3),
      ReportColumn('类型', flex: 2),
      ReportColumn('品种', kind: CellKind.integer, flex: 1),
      ReportColumn('数量(个)', kind: CellKind.integer, flex: 2),
      ReportColumn('金额', kind: CellKind.money, flex: 2),
    ],
    rows: [
      for (final d in ordered)
        [
          d.doc.docDate,
          d.doc.docNo,
          d.doc.docType.label,
          d.lineCount,
          sign(d) * d.totalQty,
          sign(d) * d.doc.totalAmount,
        ],
    ],
    footer: [
      '合计',
      '',
      '',
      '',
      ordered.fold<int>(0, (s, d) => s + sign(d) * d.totalQty),
      ordered.fold<int>(0, (s, d) => s + sign(d) * d.doc.totalAmount),
    ],
  );
}

/// 一个商品的进出记录，旧的在前
ReportTable movesTable(Product p, List<StockMove> moves) => ReportTable(
  title: '商品进出记录',
  fileName: '进出记录_${p.name}_${todayYmd()}',
  subtitle: [
    '商品：${p.name}${p.spec == null ? '' : '　${p.spec}'}',
    '截至 ${todayYmd()}',
  ],
  columns: const [
    ReportColumn('日期', flex: 2),
    ReportColumn('单号', flex: 3),
    ReportColumn('类型', flex: 2),
    ReportColumn('客户 / 供应商', flex: 3),
    ReportColumn('进出(个)', kind: CellKind.integer, flex: 2),
    ReportColumn('单价', kind: CellKind.money, flex: 2),
    ReportColumn('剩余(个)', kind: CellKind.integer, flex: 2),
  ],
  rows: [
    for (final m in moves.reversed)
      [
        m.date,
        m.docNo,
        m.type.label,
        m.partnerName ?? '',
        m.change,
        m.unitPrice,
        m.balance,
      ],
  ],
);
