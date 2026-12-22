import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/db_scope.dart';
import '../../data/insights.dart';
import '../../data/partners.dart';
import '../../data/reports.dart';
import '../../data/settings_store.dart';
import '../../export/tables.dart';
import '../../ui/care_text.dart';
import '../../ui/kit.dart';
import '../../ui/sheets.dart';
import '../../util/format.dart';
import '../doc_page.dart';
import '../partner_pages.dart';
import '../product_page.dart';
import 'report_frame.dart';

/// 进了多少货：一笔一笔看，或按供应商看
class PurchaseReportPage extends StatefulWidget {
  const PurchaseReportPage({super.key});

  @override
  State<PurchaseReportPage> createState() => _PurchaseReportPageState();
}

class _PurchaseReportPageState extends State<PurchaseReportPage> {
  late final AppDatabase _db = DbScope.of(context);
  DateSpan _span = DateSpan.month(todayYmd());
  bool _bySupplier = false;
  late Stream<List<PurchaseRow>> _rows = _query();

  Stream<List<PurchaseRow>> _query() =>
      _db.watchPurchases(from: _span.from, to: _span.to);

  Future<void> _openSupplier(String id) async {
    final s = await _db.getSupplier(id);
    if (s != null && mounted) {
      await push(context, PartnerPage(supplier: s, span: _span));
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<PurchaseRow>>(
    stream: _rows,
    builder: (context, snap) {
      final rows = snap.data ?? const <PurchaseRow>[];
      final docs = rows.where((r) => !r.isReturn).map((r) => r.docId).toSet();
      final suppliers = <String?, (String, int, Set<String>)>{};
      for (final r in rows) {
        final now =
            suppliers[r.supplierId] ?? (r.supplierName ?? '没写供应商', 0, {});
        suppliers[r.supplierId] = (
          now.$1,
          now.$2 + r.amount,
          now.$3..add(r.docId),
        );
      }
      final bySupplier = suppliers.entries.toList()
        ..sort((a, b) => b.value.$2.compareTo(a.value.$2));
      return ReportFrame(
        title: '${_span.label(todayYmd())}进了',
        number: BigMoney(rows.fold(0, (s, r) => s + r.amount)),
        sub: '${docs.length} 张进货单',
        table: snap.data == null
            ? null
            : purchaseTable(rows, from: _span.from, to: _span.to),
        controls: [
          SpanBar(
            span: _span,
            onChanged: (s) => setState(() {
              _span = s;
              _rows = _query();
            }),
          ),
          TextTabs<bool>(
            items: const [(false, '每次进货'), (true, '供应商')],
            value: _bySupplier,
            onChanged: (v) => setState(() => _bySupplier = v),
          ),
        ],
        rows: [
          if (snap.data != null && rows.isEmpty) const EmptyNote('这段时间没有进货'),
          if (_bySupplier)
            for (final e in bySupplier)
              LineItem(
                title: e.value.$1,
                value: formatYuanGrouped(e.value.$2),
                note: '${e.value.$3.length} 张单',
                onTap: e.key == null ? null : () => _openSupplier(e.key!),
              )
          else
            for (final r in rows)
              LineItem(
                title: r.product.name,
                value: formatYuanGrouped(r.amount).replaceFirst('-', '−'),
                note: [
                  dayText(r.date),
                  if (r.isReturn) '退货',
                  ?r.supplierName,
                ].join('，'),
                side:
                    '${r.product.qty(r.qty.abs())}，每${r.product.unitName} ${formatYuan(r.unitPrice)}',
                onTap: () => push(context, DocPage(docId: r.docId)),
              ),
        ],
      );
    },
  );
}

/// 库存结存：可以看以前某一天剩多少
class StockReportPage extends StatefulWidget {
  const StockReportPage({super.key});

  @override
  State<StockReportPage> createState() => _StockReportPageState();
}

class _StockReportPageState extends State<StockReportPage> {
  static const _restock = '!';

  late final AppDatabase _db = DbScope.of(context);
  late final _categories = _db.watchCategories();
  late final _outlook = _db.watchOutlook(todayYmd());
  String _date = todayYmd();

  /// null 全部，'!' 要补货，其余是分类 id
  String? _tab;
  late Stream<List<StockRow>> _rows = _query();

  String? get _categoryId => _tab == _restock ? null : _tab;

  Stream<List<StockRow>> _query() =>
      _db.watchStock(date: _date, categoryId: _categoryId);

  void _update(VoidCallback f) => setState(() {
    f();
    _rows = _query();
  });

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Category>>(
    stream: _categories,
    builder: (context, cs) {
      final cats = cs.data ?? const <Category>[];
      final today = todayYmd();
      return StreamBuilder<List<StockOutlook>>(
        stream: _outlook,
        builder: (context, os) => StreamBuilder<List<StockRow>>(
          stream: _rows,
          builder: (context, snap) {
            // 要补货的，和「库存」页里的是同一批
            final restock = {
              for (final o in os.data ?? const <StockOutlook>[])
                if (o.needsRestock) o.product.id,
            };
            final rows = [
              for (final r in snap.data ?? const <StockRow>[])
                if (_tab != _restock || restock.contains(r.product.id)) r,
            ];
            final name = _tab == _restock
                ? '要补货的'
                : cats
                      .where((c) => c.id == _tab)
                      .map((c) => c.name)
                      .firstOrNull;
            return ReportFrame(
              title: '库存按进价值',
              number: BigMoney(rows.fold(0, (s, r) => s + r.value)),
              sub: '${rows.length} 种，一共 ${rows.fold(0, (s, r) => s + r.qty)} 个',
              table: snap.data == null
                  ? null
                  : stockTable(rows, date: _date, categoryName: name),
              controls: [
                Padding(
                  padding: EdgeInsets.only(left: gutterOf(context) - 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextTap(
                      _date == today ? '到今天为止' : '到 ${dayText(_date)} 为止',
                      size: 17,
                      color: AppColors.ink,
                      trailing: const LineIcon(
                        LineIcons.down,
                        size: 16,
                        color: AppColors.grey,
                      ),
                      onTap: () async {
                        final d = await pickDay(context, initial: _date);
                        if (d != null) _update(() => _date = d);
                      },
                    ),
                  ),
                ),
                TextTabs<String?>(
                  items: [
                    (null, '全部'),
                    (_restock, '要补货'),
                    for (final c in cats) (c.id, c.name),
                  ],
                  value: _tab,
                  onChanged: (v) => _update(() => _tab = v),
                ),
              ],
              rows: [
                if (snap.data != null && rows.isEmpty) const EmptyNote('没有商品'),
                for (final r in rows)
                  LineItem(
                    title: r.product.name,
                    value: formatYuanGrouped(r.value),
                    note:
                        '${r.product.qty(r.qty)}，进价 ${formatYuan(r.product.purchasePrice)}',
                    noteColor: r.product.active && r.low
                        ? AppColors.orange
                        : null,
                    side: r.product.active ? null : '不卖了',
                    onTap: () =>
                        push(context, ProductPage(productId: r.product.id)),
                  ),
              ],
            );
          },
        ),
      );
    },
  );
}

/// 卖不动的：有库存，很久没卖
class SlowReportPage extends StatefulWidget {
  const SlowReportPage({super.key});

  @override
  State<SlowReportPage> createState() => _SlowReportPageState();
}

class _SlowReportPageState extends State<SlowReportPage> {
  late final AppDatabase _db = DbScope.of(context);
  final _today = todayYmd();
  int _days = 60;
  late Stream<List<SlowRow>> _rows = _query();

  Stream<List<SlowRow>> _query() =>
      _db.watchSlowMoving(today: _today, days: _days);

  @override
  Widget build(BuildContext context) => StreamBuilder<List<SlowRow>>(
    stream: _rows,
    builder: (context, snap) {
      final rows = snap.data ?? const <SlowRow>[];
      return ReportFrame(
        title: '卖不动的货压了',
        number: BigMoney(rows.fold(0, (s, r) => s + r.value)),
        sub: '${rows.length} 种，$_days 天以上没卖过，按进价算',
        table: snap.data == null
            ? null
            : slowTable(rows, days: _days, today: _today),
        controls: [
          TextTabs<int>(
            items: const [
              (30, '30 天'),
              (60, '60 天'),
              (90, '90 天'),
              (180, '半年'),
            ],
            value: _days,
            onChanged: (v) => setState(() {
              _days = v;
              _rows = _query();
            }),
          ),
        ],
        rows: [
          if (snap.data != null && rows.isEmpty) EmptyNote('没有超过 $_days 天没卖的'),
          for (final r in rows)
            LineItem(
              title: r.product.name,
              value: formatYuanGrouped(r.value),
              note:
                  '${r.product.qty(r.qty)}，'
                  '${r.lastSale == null ? '进了以后没卖过' : '最后卖 ${dayText(r.lastSale!)}'}',
              side: '${r.idleDays(_today)} 天',
              onTap: () => push(context, ProductPage(productId: r.product.id)),
            ),
        ],
      );
    },
  );
}

/// 快到期的，一批一批看
class ExpiryReportPage extends StatefulWidget {
  const ExpiryReportPage({super.key});

  @override
  State<ExpiryReportPage> createState() => _ExpiryReportPageState();
}

class _ExpiryReportPageState extends State<ExpiryReportPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _settings = _db.watchSettings();
  late final _batches = _db.watchExpiryBatches();
  bool _alertOnly = true;

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, String>>(
    stream: _settings,
    builder: (context, ss) => StreamBuilder<List<ExpiryBatch>>(
      stream: _batches,
      builder: (context, snap) {
        final today = todayYmd();
        final warn = expiryWarnDays(ss.data ?? const {});
        final all = snap.data ?? const <ExpiryBatch>[];
        final rows = [
          for (final b in all)
            if (!_alertOnly || b.daysLeft(today) <= warn) b,
        ];
        final expired = all.where((b) => b.daysLeft(today) < 0).length;
        return ReportFrame(
          title: _alertOnly ? '快到期的有' : '填过到期日的有',
          number: BigCount(rows.length, '批'),
          sub: _alertOnly
              ? '$warn 天内到期${expired > 0 ? '，其中 $expired 批已经过期' : ''}'
              : '每批剩多少，按先卖早进的货估算',
          table: snap.data == null
              ? null
              : expiryTable(
                  rows,
                  today: today,
                  warnDays: warn,
                  alertOnly: _alertOnly,
                ),
          controls: [
            TextTabs<bool>(
              items: const [(true, '快到期的'), (false, '全部')],
              value: _alertOnly,
              onChanged: (v) => setState(() => _alertOnly = v),
            ),
          ],
          rows: [
            if (snap.data != null && all.isEmpty)
              const EmptyNote('还没有填过到期日的货。\n进货时点开商品那一行，填上到期日，这里就会有。')
            else if (snap.data != null && rows.isEmpty)
              EmptyNote('没有 $warn 天内到期的'),
            for (final b in rows)
              LineItem(
                title: b.product.name,
                value: b.product.qty(b.qty),
                note: '${dayText(b.expiryDate)} 到期，${dayText(b.inDate)} 进的',
                side: expiryText(b.daysLeft(today)),
                sideColor: b.daysLeft(today) <= warn ? AppColors.orange : null,
                onTap: () =>
                    push(context, ProductPage(productId: b.product.id)),
              ),
          ],
        );
      },
    ),
  );
}
