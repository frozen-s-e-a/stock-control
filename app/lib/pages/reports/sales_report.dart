import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/db_scope.dart';
import '../../data/reports.dart';
import '../../export/report_table.dart';
import '../../export/tables.dart';
import '../../ui/kit.dart';
import '../../ui/sheets.dart';
import '../../util/format.dart';
import '../partner_pages.dart';
import '../product_page.dart';
import '../today_page.dart' show profitText;
import 'report_frame.dart';

enum SalesTab { product, day, customer }

/// 卖了多少：同一个总数，按商品、按天、按客户三种拆法
class SalesReportPage extends StatefulWidget {
  const SalesReportPage({super.key, this.span, this.tab = SalesTab.product});

  /// 不传就是这个月
  final DateSpan? span;
  final SalesTab tab;

  @override
  State<SalesReportPage> createState() => _SalesReportPageState();
}

class _SalesReportPageState extends State<SalesReportPage> {
  late final AppDatabase _db = DbScope.of(context);
  late DateSpan _span = widget.span ?? DateSpan.month(todayYmd());
  late SalesTab _tab = widget.tab;
  RankBy _by = RankBy.amount;

  late Stream<SalesTotals> _totals = _qTotals();
  late Stream<List<SalesRow>> _products = _qProducts();
  late Stream<List<PeriodTotals>> _days = _qDays();
  late Stream<List<CustomerTotals>> _customers = _qCustomers();

  Stream<SalesTotals> _qTotals() =>
      _db.watchSalesTotals(from: _span.from, to: _span.to);
  Stream<List<SalesRow>> _qProducts() =>
      _db.watchSalesByProduct(from: _span.from, to: _span.to);
  Stream<List<PeriodTotals>> _qDays() =>
      _db.watchDayTotals(from: _span.from, to: _span.to);
  Stream<List<CustomerTotals>> _qCustomers() =>
      _db.watchCustomerTotals(from: _span.from, to: _span.to);

  void _setSpan(DateSpan s) => setState(() {
    _span = s;
    if (s.isDay && _tab == SalesTab.day) _tab = SalesTab.product;
    _totals = _qTotals();
    _products = _qProducts();
    _days = _qDays();
    _customers = _qCustomers();
  });

  Future<void> _pickSort() async {
    final v = await choose<RankBy>(
      context,
      title: '怎么排',
      selected: _by,
      items: const [
        Choice(RankBy.amount, '卖得钱多的在前'),
        Choice(RankBy.qty, '卖得件数多的在前'),
        Choice(RankBy.profit, '赚得多的在前'),
      ],
    );
    if (v != null) setState(() => _by = v);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<SalesTotals>(
    stream: _totals,
    builder: (context, snap) {
      final t = snap.data ?? const SalesTotals();
      return switch (_tab) {
        SalesTab.product => StreamBuilder<List<SalesRow>>(
          stream: _products,
          builder: (context, s) => _productView(t, s.data),
        ),
        SalesTab.day => StreamBuilder<List<PeriodTotals>>(
          stream: _days,
          builder: (context, s) => _dayView(t, s.data),
        ),
        SalesTab.customer => StreamBuilder<List<CustomerTotals>>(
          stream: _customers,
          builder: (context, s) => _customerView(t, s.data),
        ),
      };
    },
  );

  Widget _frame(
    SalesTotals t, {
    required List<Widget> rows,
    ReportTable? table,
    Future<ReportTable> Function()? loadTable,
  }) => ReportFrame(
    title: '${_span.label(todayYmd())}卖了',
    number: BigMoney(t.amount, key: const ValueKey('report-total')),
    sub: '${profitText(t.profit)}，${t.docCount} 张单',
    table: table,
    loadTable: loadTable,
    controls: [
      SpanBar(span: _span, onChanged: _setSpan),
      TextTabs<SalesTab>(
        items: [
          (SalesTab.product, '商品'),
          if (!_span.isDay) (SalesTab.day, '每天'),
          (SalesTab.customer, '客户'),
        ],
        value: _tab,
        onChanged: (v) => setState(() => _tab = v),
        trailing: _tab == SalesTab.product
            ? TextTap(
                switch (_by) {
                  RankBy.amount => '按金额',
                  RankBy.qty => '按件数',
                  RankBy.profit => '按赚的',
                },
                color: AppColors.grey,
                trailing: const LineIcon(
                  LineIcons.down,
                  size: 15,
                  color: AppColors.grey,
                ),
                onTap: _pickSort,
              )
            : null,
      ),
    ],
    rows: rows,
  );

  Widget _productView(SalesTotals t, List<SalesRow>? data) {
    if (data == null) return _frame(t, rows: const []);
    final rows = [...data]..sort((a, b) => _by.of(b).compareTo(_by.of(a)));
    final total = rows.fold<int>(0, (s, r) => s + _by.of(r));
    return _frame(
      t,
      table: _span.isDay
          ? salesTable(
              rows,
              title: '每日销售汇总',
              subtitle: [formatFullDate(_span.from)],
              fileName: '每日销售_${_span.from}',
            )
          : rankingTable(rows, by: _by, from: _span.from, to: _span.to),
      rows: [
        if (rows.isEmpty) const EmptyNote('这段时间没有卖货'),
        for (final r in rows)
          () {
            final p = r.product;
            final share = total <= 0
                ? ''
                : '，占 ${(_by.of(r) * 100 / total).toStringAsFixed(0)}%';
            final (value, note, side) = switch (_by) {
              RankBy.amount => (
                formatYuanGrouped(r.amount),
                p.qty(r.qty),
                profitText(r.profit),
              ),
              RankBy.qty => (
                p.qty(r.qty),
                '卖 ${formatYuanGrouped(r.amount)}',
                profitText(r.profit),
              ),
              RankBy.profit => (
                formatYuanGrouped(r.profit),
                p.qty(r.qty),
                '卖 ${formatYuanGrouped(r.amount)}',
              ),
            };
            return LineItem(
              title: p.name,
              value: value,
              note: '$note$share',
              side: side,
              onTap: () => push(context, ProductPage(productId: p.id)),
            );
          }(),
      ],
    );
  }

  Widget _dayView(SalesTotals t, List<PeriodTotals>? data) {
    final days = data?.reversed.where((d) => d.sales != 0 || d.docCount > 0);
    return _frame(
      t,
      table: data == null
          ? null
          : dailyTable(data, from: _span.from, to: _span.to),
      rows: [
        if (days != null && days.isEmpty) const EmptyNote('这段时间没有卖货'),
        for (final d in days ?? const <PeriodTotals>[])
          LineItem(
            title: '${dayText(d.period)} ${weekdayOf(d.period)}',
            strong: false,
            value: formatYuanGrouped(d.sales),
            note: '${d.docCount} 张单',
            side: profitText(d.profit),
            onTap: () =>
                push(context, SalesReportPage(span: DateSpan.day(d.period))),
          ),
      ],
    );
  }

  Widget _customerView(SalesTotals t, List<CustomerTotals>? rows) => _frame(
    t,
    loadTable: () async => customerProductsTable(
      await _db.customerProducts(from: _span.from, to: _span.to),
      from: _span.from,
      to: _span.to,
    ),
    rows: [
      if (rows != null && rows.isEmpty) const EmptyNote('这段时间没有卖货'),
      if (rows != null && rows.isNotEmpty)
        const Gutter(
          top: 4,
          bottom: 4,
          child: Text('导出的表里有每个客户各拿了什么货、多少个', style: AppText.small),
        ),
      for (final r in rows ?? const <CustomerTotals>[])
        LineItem(
          title: r.customer?.name ?? '散客',
          value: formatYuanGrouped(r.amount),
          note: '${r.docCount} 张单',
          side: profitText(r.profit),
          onTap: r.customer == null
              ? null
              : () => push(
                  context,
                  PartnerPage(customer: r.customer, span: _span),
                ),
        ),
    ],
  );
}
