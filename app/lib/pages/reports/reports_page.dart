import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/db_scope.dart';
import '../../data/insights.dart';
import '../../data/reports.dart';
import '../../data/settings_store.dart';
import '../../ui/kit.dart';
import '../../ui/sheets.dart';
import '../../util/format.dart';
import 'other_reports.dart';
import 'sales_report.dart';

/// 报表目录：每一行右边先给出最要紧的那个数
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  late final AppDatabase _db = DbScope.of(context);
  final _today = todayYmd();
  late final _month = DateSpan.month(_today);
  late final _totals = _db.watchDayTotals(from: _month.from, to: _month.to);
  late final _customers = _db.watchCustomerTotals(
    from: _month.from,
    to: _month.to,
  );
  late final _stock = _db.watchStock();
  late final _slow = _db.watchSlowMoving(today: _today, days: 60);
  late final _batches = _db.watchExpiryBatches();
  late final _settings = _db.watchSettings();

  Widget _row<T>(
    String title,
    Stream<T> stream,
    String Function(T data) side,
    Widget page, {
    Color? Function(T data)? color,
  }) => StreamBuilder<T>(
    stream: stream,
    builder: (context, snap) => LinkRow(
      title: title,
      side: snap.data == null ? '' : side(snap.data as T),
      sideColor: snap.data == null ? null : color?.call(snap.data as T),
      onTap: () => push(context, page),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final m = monthText(monthOf(_today), today: _today);
    int near(List<ExpiryBatch> l, int warn) =>
        l.where((b) => b.daysLeft(_today) <= warn).length;
    return Paper(
      header: const PageHeader(),
      child: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          const Gutter(bottom: 14, child: Text('报表', style: AppText.title)),
          _row<List<PeriodTotals>>(
            '卖了多少',
            _totals,
            (l) => '$m ${formatWholeYuan(l.fold(0, (s, d) => s + d.sales))}',
            const SalesReportPage(),
          ),
          _row<List<CustomerTotals>>(
            '每个客户拿了多少货',
            _customers,
            (l) => '$m ${l.length} 家',
            const SalesReportPage(tab: SalesTab.customer),
          ),
          _row<List<PeriodTotals>>(
            '进了多少货',
            _totals,
            (l) =>
                '$m ${formatWholeYuan(l.fold(0, (s, d) => s + d.purchases))}',
            const PurchaseReportPage(),
          ),
          _row<List<StockRow>>(
            '库存还有多少',
            _stock,
            (l) => '值 ${formatWholeYuan(l.fold(0, (s, r) => s + r.value))}',
            const StockReportPage(),
          ),
          _row<List<SlowRow>>(
            '卖不动的',
            _slow,
            (l) => l.isEmpty ? '没有' : '${l.length} 种',
            const SlowReportPage(),
          ),
          StreamBuilder<Map<String, String>>(
            stream: _settings,
            builder: (context, s) {
              final warn = expiryWarnDays(s.data ?? const {});
              return _row<List<ExpiryBatch>>(
                '快到期的',
                _batches,
                (l) => near(l, warn) == 0 ? '没有' : '${near(l, warn)} 批',
                const ExpiryReportPage(),
                color: (l) => near(l, warn) == 0 ? null : AppColors.orange,
              );
            },
          ),
        ],
      ),
    );
  }
}
