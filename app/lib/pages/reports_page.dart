import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../data/insights.dart';
import '../data/reports.dart';
import '../data/settings_store.dart';
import '../export/report_table.dart';
import '../export/tables.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import '../widgets/export_actions.dart';
import 'customer_pages.dart';
import 'doc_list_page.dart';

/// 当前页面显示的数据，供「导出 Excel」「打印」使用
class _TableHolder {
  ReportTable? table;
}

/// 报表栏右上角的「导出 Excel」「打印」
List<Widget> _exportActions(BuildContext context, ReportTable? Function() get) {
  void run(void Function(ReportTable t) f) {
    final t = get();
    if (t == null) {
      showMessage(context, '数据还在加载');
    } else {
      f(t);
    }
  }

  return [
    IconButton(
      tooltip: '导出 Excel',
      onPressed: () => run((t) => showExcelActions(context, t)),
      icon: const Icon(Icons.table_chart_outlined),
    ),
    IconButton(
      tooltip: '打印 A4',
      onPressed: () => run((t) => printReport(context, DbScope.of(context), t)),
      icon: const Icon(Icons.print_outlined),
    ),
  ];
}

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 6, vsync: this);
  final _holders = List.generate(6, (_) => _TableHolder());

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('报表'),
        actions: _exportActions(context, () => _holders[_tabs.index].table),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: const [
            Tab(text: '结存'),
            Tab(text: '每日销售'),
            Tab(text: '客户汇总'),
            Tab(text: '进货记录'),
            Tab(text: '排行'),
            Tab(text: '临期'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _StockView(holder: _holders[0]),
          _DailySalesView(holder: _holders[1]),
          _CustomerSummaryView(holder: _holders[2]),
          _PurchaseView(holder: _holders[3]),
          _RankingView(holder: _holders[4]),
          _ExpiryView(holder: _holders[5]),
        ],
      ),
    );
  }
}

/// 单个客户的汇总（从客户列表进入）
class CustomerReportPage extends StatefulWidget {
  const CustomerReportPage({super.key, required this.customer});

  final Customer customer;

  @override
  State<CustomerReportPage> createState() => _CustomerReportPageState();
}

class _CustomerReportPageState extends State<CustomerReportPage> {
  final _holder = _TableHolder();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.customer.name),
      actions: _exportActions(context, () => _holder.table),
    ),
    body: _CustomerSummaryView(holder: _holder, fixed: widget.customer),
  );
}

// ───────────────────────── 公用小部件 ─────────────────────────

/// 日期范围选择：‹ 2026-12-01 至 2026-12-20 ›（左右按月切换）
class _RangeBar extends StatelessWidget {
  const _RangeBar({
    required this.from,
    required this.to,
    required this.onChanged,
  });

  final String from;
  final String to;
  final void Function(String from, String to) onChanged;

  void _shiftMonth(int delta) {
    final f = parseYmd(from);
    final start = DateTime(f.year, f.month + delta);
    final end = DateTime(start.year, start.month + 1, 0);
    final today = todayYmd();
    onChanged(ymd(start), ymd(end).compareTo(today) > 0 ? today : ymd(end));
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: '上个月',
        onPressed: () => _shiftMonth(-1),
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: TextButton.icon(
          onPressed: () async {
            final r = await showDateRangePicker(
              context: context,
              firstDate: DateTime(2020),
              lastDate: DateTime(2100),
              initialDateRange: DateTimeRange(
                start: parseYmd(from),
                end: parseYmd(to),
              ),
            );
            if (r != null) onChanged(ymd(r.start), ymd(r.end));
          },
          icon: const Icon(Icons.date_range, size: 18),
          label: Text(
            '$from 至 $to',
            style: const TextStyle(fontFeatures: tabular),
          ),
        ),
      ),
      IconButton(
        tooltip: '下个月',
        onPressed: () => _shiftMonth(1),
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}

/// 报表的一行：左边名称和说明，右边两个数字
class _ReportRow extends StatelessWidget {
  const _ReportRow({
    required this.title,
    this.subtitle,
    required this.middle,
    required this.right,
    this.rightSub,
    this.color,
  });

  final String title;
  final String? subtitle;
  final String middle;
  final String right;
  final String? rightSub;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: AppColors.line)),
    ),
    child: Row(
      children: [
        Expanded(
          flex: 5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  color: color ?? AppColors.text,
                  height: 1.3,
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle!,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.muted,
                      fontFeatures: tabular,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          flex: 3,
          child: Text(
            middle,
            textAlign: TextAlign.right,
            style: numStyle(
              16,
              weight: FontWeight.w500,
              color: color ?? AppColors.text,
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(right, style: numStyle(17, color: color ?? AppColors.text)),
              if (rightSub != null)
                Text(
                  rightSub!,
                  style: numStyle(
                    13,
                    weight: FontWeight.w500,
                    color: AppColors.ok,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header(this.a, this.b, this.c);

  final String a;
  final String b;
  final String c;

  @override
  Widget build(BuildContext context) {
    const s = TextStyle(fontSize: 13, color: AppColors.muted);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Row(
        children: [
          Expanded(flex: 5, child: Text(a, style: s)),
          Expanded(
            flex: 3,
            child: Text(b, style: s, textAlign: TextAlign.right),
          ),
          Expanded(
            flex: 3,
            child: Text(c, style: s, textAlign: TextAlign.right),
          ),
        ],
      ),
    );
  }
}

Widget _stats(List<Widget> tiles) => StatRow(tiles);

// ───────────────────────── 结存 ─────────────────────────

class _StockView extends StatefulWidget {
  const _StockView({required this.holder});

  final _TableHolder holder;

  @override
  State<_StockView> createState() => _StockViewState();
}

class _StockViewState extends State<_StockView>
    with AutomaticKeepAliveClientMixin {
  late final AppDatabase _db = DbScope.of(context);
  late final _categories = _db.watchCategories();
  String _date = todayYmd();
  Category? _category;
  bool _lowOnly = false;
  late Stream<List<StockRow>> _rows = _query();

  Stream<List<StockRow>> _query() =>
      _db.watchStock(date: _date, categoryId: _category?.id);

  void _update(VoidCallback f) => setState(() {
    f();
    _rows = _query();
  });

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return StreamBuilder<List<StockRow>>(
      stream: _rows,
      builder: (context, snap) {
        final all = snap.data;
        final rows = all == null
            ? null
            : [
                for (final r in all)
                  if (!_lowOnly || (r.product.active && r.low)) r,
              ];
        if (rows != null) {
          widget.holder.table = stockTable(
            rows,
            date: _date,
            categoryName: [
              ?_category?.name,
              if (_lowOnly) '只看需补货',
            ].join('，').let((s) => s.isEmpty ? null : s),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Row(
              children: [
                const Text('截至', style: TextStyle(color: AppColors.muted)),
                TextButton(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                      initialDate: parseYmd(_date),
                    );
                    if (d != null) _update(() => _date = ymd(d));
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        formatFullDate(_date),
                        style: const TextStyle(fontFeatures: tabular),
                      ),
                      const Icon(Icons.arrow_drop_down),
                    ],
                  ),
                ),
                if (_date != todayYmd())
                  TextButton(
                    onPressed: () => _update(() => _date = todayYmd()),
                    child: const Text('回到今天'),
                  ),
              ],
            ),
            StreamBuilder<List<Category>>(
              stream: _categories,
              builder: (context, cs) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilterPill(
                      label: '全部',
                      selected: _category == null && !_lowOnly,
                      onTap: () => _update(() {
                        _category = null;
                        _lowOnly = false;
                      }),
                    ),
                    FilterPill(
                      label: '需补货',
                      color: AppColors.warn,
                      selected: _lowOnly,
                      onTap: () => _update(() => _lowOnly = !_lowOnly),
                    ),
                    for (final c in cs.data ?? const <Category>[])
                      FilterPill(
                        label: c.name,
                        selected: _category?.id == c.id,
                        onTap: () => _update(
                          () => _category = _category?.id == c.id ? null : c,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (rows == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              _stats([
                StatTile(label: '商品', value: '${rows.length} 种'),
                StatTile(
                  label: '总数量',
                  value: '${rows.fold(0, (s, r) => s + r.qty)} 个',
                ),
                StatTile(
                  label: '库存金额',
                  value:
                      '¥${formatYuanGrouped(rows.fold(0, (s, r) => s + r.value))}',
                  color: AppColors.primaryInk,
                ),
              ]),
              if (rows.isEmpty)
                const EmptyHint('没有商品')
              else
                SectionCard(
                  child: Column(
                    children: [
                      const _Header('商品', '结存', '金额'),
                      for (final r in rows)
                        _ReportRow(
                          title: r.product.name,
                          subtitle: [
                            r.product.spec,
                            '进价 ${formatYuan(r.product.purchasePrice)}',
                            if (!r.product.active) '已停售',
                          ].whereType<String>().join('，'),
                          middle: formatQty(r.qty, r.product.cartonQty),
                          right: formatYuanGrouped(r.value),
                          color: !r.product.active || !r.low
                              ? null
                              : r.qty <= 0
                              ? AppColors.danger
                              : AppColors.warn,
                        ),
                    ],
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

// ───────────────────────── 每日销售 ─────────────────────────

class _DailySalesView extends StatefulWidget {
  const _DailySalesView({required this.holder});

  final _TableHolder holder;

  @override
  State<_DailySalesView> createState() => _DailySalesViewState();
}

class _DailySalesViewState extends State<_DailySalesView>
    with AutomaticKeepAliveClientMixin {
  late final AppDatabase _db = DbScope.of(context);
  String _day = todayYmd();
  late Stream<List<SalesRow>> _rows = _db.watchSalesByProduct(
    from: _day,
    to: _day,
  );
  late Stream<SalesTotals> _totals = _db.watchSalesTotals(from: _day, to: _day);

  void _setDay(String d) => setState(() {
    _day = d;
    _rows = _db.watchSalesByProduct(from: d, to: d);
    _totals = _db.watchSalesTotals(from: d, to: d);
  });

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '前一天',
              onPressed: () => _setDay(addDays(_day, -1)),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: TextButton(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                    initialDate: parseYmd(_day),
                  );
                  if (d != null) _setDay(ymd(d));
                },
                child: Text(
                  _day == todayYmd()
                      ? '今天 ${formatMonthDay(_day)}'
                      : formatFullDate(_day),
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ),
            IconButton(
              tooltip: '后一天',
              onPressed: () => _setDay(addDays(_day, 1)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        StreamBuilder<SalesTotals>(
          stream: _totals,
          builder: (context, snap) {
            final t = snap.data ?? const SalesTotals();
            return _stats([
              StatTile(
                label: '销售额',
                value: '¥${formatYuanGrouped(t.amount)}',
                color: AppColors.sale,
              ),
              StatTile(
                label: '毛利',
                value: '¥${formatYuanGrouped(t.profit)}',
                color: AppColors.ok,
              ),
              StatTile(label: '销售单', value: '${t.docCount} 张'),
            ]);
          },
        ),
        StreamBuilder<List<SalesRow>>(
          stream: _rows,
          builder: (context, snap) {
            final rows = snap.data;
            if (rows == null) return const SizedBox(height: 80);
            widget.holder.table = salesTable(
              rows,
              title: '每日销售汇总',
              subtitle: [formatFullDate(_day)],
              fileName: '每日销售_$_day',
            );
            if (rows.isEmpty) return const EmptyHint('这一天没有销售');
            return SectionCard(
              child: Column(
                children: [
                  const _Header('商品', '数量', '金额 / 毛利'),
                  for (final r in rows)
                    _ReportRow(
                      title: r.product.name,
                      subtitle: r.product.spec,
                      middle: formatQty(r.qty, r.product.cartonQty),
                      right: formatYuanGrouped(r.amount),
                      rightSub: '利 ${formatYuanGrouped(r.profit)}',
                    ),
                ],
              ),
            );
          },
        ),
        const Padding(
          padding: EdgeInsets.all(8),
          child: Text(
            '已扣除当天的销售退货。毛利 = 销售额 − 数量 × 开单时的进价。',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── 客户汇总 ─────────────────────────

class _CustomerSummaryView extends StatefulWidget {
  const _CustomerSummaryView({required this.holder, this.fixed});

  final _TableHolder holder;

  /// 固定的客户（从客户列表进入时）；为空时可选择
  final Customer? fixed;

  @override
  State<_CustomerSummaryView> createState() => _CustomerSummaryViewState();
}

class _CustomerSummaryViewState extends State<_CustomerSummaryView>
    with AutomaticKeepAliveClientMixin {
  late final AppDatabase _db = DbScope.of(context);
  late Customer? _customer = widget.fixed;
  String _from = firstDayOfMonth(todayYmd());
  String _to = todayYmd();
  bool _byDoc = false;
  Stream<List<SalesRow>>? _rows;
  Stream<SalesTotals>? _totals;
  Stream<List<DocSummary>>? _docs;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _requery());
  }

  void _requery() {
    final c = _customer;
    if (c == null) return;
    setState(() {
      _rows = _db.watchSalesByProduct(from: _from, to: _to, customerId: c.id);
      _totals = _db.watchSalesTotals(from: _from, to: _to, customerId: c.id);
      _docs = _db.watchDocs(
        types: {DocType.sale, DocType.saleReturn},
        from: _from,
        to: _to,
        customerId: c.id,
      );
    });
  }

  Future<void> _pickCustomer() async {
    final c = await Navigator.of(context).push<Customer>(
      MaterialPageRoute(builder: (_) => const CustomerListPage(pick: true)),
    );
    if (c != null) {
      _customer = c;
      _requery();
    }
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = _customer;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (widget.fixed == null)
          SectionCard(
            child: LabeledRow(
              label: '客户',
              value: c?.name ?? '请选择',
              valueColor: c == null ? AppColors.muted : AppColors.text,
              onTap: _pickCustomer,
            ),
          ),
        _RangeBar(
          from: _from,
          to: _to,
          onChanged: (f, t) {
            _from = f;
            _to = t;
            _requery();
          },
        ),
        if (c == null)
          const EmptyHint('选择一个客户，查看他这段时间拿了哪些货')
        else ...[
          StreamBuilder<SalesTotals>(
            stream: _totals,
            builder: (context, snap) {
              final t = snap.data ?? const SalesTotals();
              return _stats([
                StatTile(
                  label: '净销售额',
                  value: '¥${formatYuanGrouped(t.amount)}',
                  color: AppColors.sale,
                ),
                StatTile(
                  label: '毛利',
                  value: '¥${formatYuanGrouped(t.profit)}',
                  color: AppColors.ok,
                ),
                StatTile(label: '销售单', value: '${t.docCount} 张'),
              ]);
            },
          ),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('按商品')),
              ButtonSegment(value: true, label: Text('按单据')),
            ],
            selected: {_byDoc},
            onSelectionChanged: (s) => setState(() => _byDoc = s.first),
          ),
          const SizedBox(height: 8),
          if (_byDoc)
            StreamBuilder<List<DocSummary>>(
              stream: _docs,
              builder: (context, snap) {
                final docs = snap.data;
                if (docs == null) return const SizedBox(height: 80);
                widget.holder.table = _customerDocsTable(c, docs);
                if (docs.isEmpty) return const EmptyHint('这段时间没有单据');
                return SectionCard(
                  child: Column(
                    children: [
                      for (final d in docs) DocTile(summary: d, showDate: true),
                    ],
                  ),
                );
              },
            )
          else
            StreamBuilder<List<SalesRow>>(
              stream: _rows,
              builder: (context, snap) {
                final rows = snap.data;
                if (rows == null) return const SizedBox(height: 80);
                widget.holder.table = salesTable(
                  rows,
                  title: '客户出货汇总',
                  subtitle: ['客户：${c.name}', '$_from 至 $_to'],
                  fileName: '客户汇总_${c.name}_${_from}_$_to',
                  withProfit: false,
                );
                if (rows.isEmpty) return const EmptyHint('这段时间没有出货');
                return SectionCard(
                  child: Column(
                    children: [
                      const _Header('商品', '数量', '金额'),
                      for (final r in rows)
                        _ReportRow(
                          title: r.product.name,
                          subtitle: r.product.spec,
                          middle: formatQty(r.qty, r.product.cartonQty),
                          right: formatYuanGrouped(r.amount),
                        ),
                    ],
                  ),
                );
              },
            ),
        ],
      ],
    );
  }

  ReportTable _customerDocsTable(Customer c, List<DocSummary> docs) {
    int signed(DocSummary d) => d.doc.docType == DocType.saleReturn
        ? -d.doc.totalAmount
        : d.doc.totalAmount;
    final ordered = docs.reversed.toList();
    return ReportTable(
      title: '客户单据汇总',
      fileName: '客户单据_${c.name}_${_from}_$_to',
      subtitle: ['客户：${c.name}', '$_from 至 $_to'],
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
            d.doc.docType == DocType.saleReturn ? -d.totalQty : d.totalQty,
            signed(d),
          ],
      ],
      footer: [
        '合计',
        '',
        '',
        '',
        ordered.fold<int>(
          0,
          (s, d) =>
              s +
              (d.doc.docType == DocType.saleReturn ? -d.totalQty : d.totalQty),
        ),
        ordered.fold<int>(0, (s, d) => s + signed(d)),
      ],
    );
  }
}

// ───────────────────────── 进货记录 ─────────────────────────

class _PurchaseView extends StatefulWidget {
  const _PurchaseView({required this.holder});

  final _TableHolder holder;

  @override
  State<_PurchaseView> createState() => _PurchaseViewState();
}

class _PurchaseViewState extends State<_PurchaseView>
    with AutomaticKeepAliveClientMixin {
  late final AppDatabase _db = DbScope.of(context);
  String _from = firstDayOfMonth(todayYmd());
  String _to = todayYmd();
  late Stream<List<PurchaseRow>> _rows = _db.watchPurchases(
    from: _from,
    to: _to,
  );

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _RangeBar(
          from: _from,
          to: _to,
          onChanged: (f, t) => setState(() {
            _from = f;
            _to = t;
            _rows = _db.watchPurchases(from: f, to: t);
          }),
        ),
        StreamBuilder<List<PurchaseRow>>(
          stream: _rows,
          builder: (context, snap) {
            final rows = snap.data;
            if (rows == null) return const SizedBox(height: 80);
            widget.holder.table = purchaseTable(rows, from: _from, to: _to);
            final amount = rows.fold(0, (s, r) => s + r.amount);
            final docs = rows.map((r) => r.docNo).toSet().length;
            return Column(
              children: [
                _stats([
                  StatTile(
                    label: '净进货额',
                    value: '¥${formatYuanGrouped(amount)}',
                    color: AppColors.primaryInk,
                  ),
                  StatTile(label: '单据', value: '$docs 张'),
                  StatTile(label: '明细', value: '${rows.length} 行'),
                ]),
                if (rows.isEmpty)
                  const EmptyHint('这段时间没有进货')
                else
                  SectionCard(
                    child: Column(
                      children: [
                        const _Header('商品', '数量', '金额'),
                        for (final r in rows)
                          _ReportRow(
                            title: r.product.name,
                            subtitle: [
                              shortDate(r.date),
                              r.supplierName,
                              if (r.isReturn) '退货',
                              '单价 ${formatYuan(r.unitPrice)}',
                            ].whereType<String>().join('，'),
                            middle: formatQty(r.qty, r.product.cartonQty),
                            right: formatYuanGrouped(r.amount),
                            color: r.isReturn ? AppColors.sale : null,
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// 临期商品（从首页提醒进入）
class ExpiryReportPage extends StatefulWidget {
  const ExpiryReportPage({super.key});

  @override
  State<ExpiryReportPage> createState() => _ExpiryReportPageState();
}

class _ExpiryReportPageState extends State<ExpiryReportPage> {
  final _holder = _TableHolder();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('临期商品'),
      actions: _exportActions(context, () => _holder.table),
    ),
    body: _ExpiryView(holder: _holder),
  );
}

// ───────────────────────── 排行 / 滞销 ─────────────────────────

class _RankingView extends StatefulWidget {
  const _RankingView({required this.holder});

  final _TableHolder holder;

  @override
  State<_RankingView> createState() => _RankingViewState();
}

class _RankingViewState extends State<_RankingView>
    with AutomaticKeepAliveClientMixin {
  late final AppDatabase _db = DbScope.of(context);
  bool _slow = false;
  String _from = firstDayOfMonth(todayYmd());
  String _to = todayYmd();
  RankBy _by = RankBy.amount;
  int _days = 60;
  late Stream<List<SalesRow>> _sales = _db.watchSalesByProduct(
    from: _from,
    to: _to,
  );
  late Stream<List<SlowRow>> _slowRows = _db.watchSlowMoving(
    today: todayYmd(),
    days: _days,
  );

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('畅销排行')),
            ButtonSegment(value: true, label: Text('滞销商品')),
          ],
          selected: {_slow},
          onSelectionChanged: (v) => setState(() => _slow = v.first),
        ),
        const SizedBox(height: 4),
        if (_slow) ..._slowPart() else ..._rankPart(),
      ],
    );
  }

  List<Widget> _rankPart() => [
    _RangeBar(
      from: _from,
      to: _to,
      onChanged: (f, t) => setState(() {
        _from = f;
        _to = t;
        _sales = _db.watchSalesByProduct(from: f, to: t);
      }),
    ),
    Row(
      children: [
        const Text('按', style: TextStyle(color: AppColors.muted)),
        const SizedBox(width: 8),
        for (final b in RankBy.values)
          FilterPill(
            label: b.label,
            selected: _by == b,
            onTap: () => setState(() => _by = b),
          ),
      ],
    ),
    const SizedBox(height: 8),
    StreamBuilder<List<SalesRow>>(
      stream: _sales,
      builder: (context, snap) {
        final data = snap.data;
        if (data == null) return const SizedBox(height: 80);
        final rows = [...data]..sort((a, b) => _by.of(b).compareTo(_by.of(a)));
        widget.holder.table = rankingTable(rows, by: _by, from: _from, to: _to);
        if (rows.isEmpty) return const EmptyHint('这段时间没有销售');
        final total = rows.fold<int>(0, (s, r) => s + _by.of(r));
        return SectionCard(
          child: Column(
            children: [
              _Header('商品', '数量', _by == RankBy.qty ? '占比' : _by.label),
              for (var i = 0; i < rows.length; i++)
                _ReportRow(
                  title: '${i + 1}. ${rows[i].product.name}',
                  subtitle: _by == RankBy.amount
                      ? '毛利 ${formatYuanGrouped(rows[i].profit)}'
                      : '金额 ${formatYuanGrouped(rows[i].amount)}',
                  middle: formatQty(rows[i].qty, rows[i].product.cartonQty),
                  right: _by == RankBy.qty
                      ? (total == 0
                            ? ''
                            : '${(rows[i].qty * 100 / total).toStringAsFixed(1)}%')
                      : formatYuanGrouped(_by.of(rows[i])),
                  rightSub: _by == RankBy.qty || total == 0
                      ? null
                      : '占 ${(_by.of(rows[i]) * 100 / total).toStringAsFixed(1)}%',
                ),
            ],
          ),
        );
      },
    ),
  ];

  List<Widget> _slowPart() {
    final today = todayYmd();
    return [
      const SizedBox(height: 8),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final d in const [30, 60, 90, 180])
              FilterPill(
                label: '$d天没卖',
                selected: _days == d,
                onTap: () => setState(() {
                  _days = d;
                  _slowRows = _db.watchSlowMoving(today: today, days: d);
                }),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      StreamBuilder<List<SlowRow>>(
        stream: _slowRows,
        builder: (context, snap) {
          final rows = snap.data;
          if (rows == null) return const SizedBox(height: 80);
          widget.holder.table = slowTable(rows, days: _days, today: today);
          if (rows.isEmpty) {
            return EmptyHint('没有超过 $_days 天没卖的商品');
          }
          final value = rows.fold<int>(0, (s, r) => s + r.value);
          return Column(
            children: [
              _stats([
                StatTile(label: '滞销商品', value: '${rows.length} 种'),
                StatTile(
                  label: '压货金额（进价）',
                  value: '¥${formatYuanGrouped(value)}',
                  color: AppColors.warn,
                ),
              ]),
              SectionCard(
                child: Column(
                  children: [
                    const _Header('商品', '库存', '压货金额'),
                    for (final r in rows)
                      _ReportRow(
                        title: r.product.name,
                        subtitle: r.lastSale == null
                            ? '从未卖出，入库 ${r.idleDays(today)} 天'
                            : '最后卖出 ${shortDate(r.lastSale!)}，'
                                  '${r.idleDays(today)} 天没卖',
                        middle: formatQty(r.qty, r.product.cartonQty),
                        right: formatYuanGrouped(r.value),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ];
  }
}

// ───────────────────────── 临期 ─────────────────────────

class _ExpiryView extends StatefulWidget {
  const _ExpiryView({required this.holder});

  final _TableHolder holder;

  @override
  State<_ExpiryView> createState() => _ExpiryViewState();
}

class _ExpiryViewState extends State<_ExpiryView>
    with AutomaticKeepAliveClientMixin {
  late final AppDatabase _db = DbScope.of(context);
  late final _settings = _db.watchSettings();
  late final _batches = _db.watchExpiryBatches();
  bool _alertOnly = true;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final today = todayYmd();
    return StreamBuilder<Map<String, String>>(
      stream: _settings,
      builder: (context, ss) {
        final warn = expiryWarnDays(ss.data ?? const {});
        return StreamBuilder<List<ExpiryBatch>>(
          stream: _batches,
          builder: (context, snap) {
            final all = snap.data;
            final rows = all == null
                ? null
                : [
                    for (final b in all)
                      if (!_alertOnly || b.daysLeft(today) <= warn) b,
                  ];
            if (rows != null) {
              widget.holder.table = expiryTable(
                rows,
                today: today,
                warnDays: warn,
                alertOnly: _alertOnly,
              );
            }
            final expired =
                all?.where((b) => b.daysLeft(today) < 0).length ?? 0;
            final near =
                all
                    ?.where(
                      (b) =>
                          b.daysLeft(today) >= 0 && b.daysLeft(today) <= warn,
                    )
                    .length ??
                0;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Row(
                  children: [
                    FilterPill(
                      label: '临期和过期',
                      selected: _alertOnly,
                      onTap: () => setState(() => _alertOnly = true),
                    ),
                    FilterPill(
                      label: '全部批次',
                      selected: !_alertOnly,
                      onTap: () => setState(() => _alertOnly = false),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _stats([
                  StatTile(
                    label: '已过期',
                    value: '$expired 批',
                    color: AppColors.danger,
                  ),
                  StatTile(
                    label: '$warn 天内到期',
                    value: '$near 批',
                    color: AppColors.warn,
                  ),
                ]),
                if (rows == null)
                  const SizedBox(height: 80)
                else if (rows.isEmpty)
                  EmptyHint(
                    all!.isEmpty
                        ? '还没有填过到期日的库存\n进货时在数量下面填「到期日」，这里就会显示'
                        : '没有 $warn 天内到期的商品',
                    icon: Icons.event_available_outlined,
                  )
                else
                  SectionCard(
                    child: Column(
                      children: [
                        const _Header('商品', '剩余', '到期'),
                        for (final b in rows)
                          _ReportRow(
                            title: b.product.name,
                            subtitle:
                                '到期 ${b.expiryDate}，入库 ${shortDate(b.inDate)}',
                            middle: formatQty(b.qty, b.product.cartonQty),
                            right: b.daysLeft(today) < 0
                                ? '过期${-b.daysLeft(today)}天'
                                : '剩${b.daysLeft(today)}天',
                            color: b.daysLeft(today) < 0
                                ? AppColors.danger
                                : (b.daysLeft(today) <= warn
                                      ? AppColors.warn
                                      : null),
                          ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    '提前 $warn 天提醒，可在「设置」里修改。'
                    '每批剩余数量按先进先出估算（先卖早进的货）。',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
