import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/drafts.dart';
import '../data/insights.dart';
import '../data/reports.dart';
import '../data/settings_store.dart';
import '../ui/care_text.dart';
import '../ui/kit.dart';
import '../ui/sheets.dart';
import '../util/format.dart';
import 'backup_page.dart';
import 'import_page.dart';
import 'order_page.dart';
import 'product_edit_page.dart';
import 'product_page.dart';
import 'product_search_page.dart';
import 'reports/sales_report.dart';
import 'stocktake_page.dart';

/// 今天：卖了多少、最近七天、要留意的
class TodayPage extends StatefulWidget {
  const TodayPage({super.key, required this.onOpenStock});

  final VoidCallback onOpenStock;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> with WidgetsBindingObserver {
  late final AppDatabase _db = DbScope.of(context);
  late String _today = todayYmd();
  late Stream<List<PeriodTotals>> _week = _db.watchWeek(_today);
  late Stream<List<StockOutlook>> _outlook = _db.watchOutlook(_today);
  late final Stream<Map<String, String>> _settings = _db.watchSettings();

  /// 看哪一天，6 是今天
  int _pick = 6;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 隔夜再打开，「今天」要换成新的一天
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final t = todayYmd();
    if (state != AppLifecycleState.resumed || t == _today) return;
    setState(() {
      _today = t;
      _pick = 6;
      _week = _db.watchWeek(t);
      _outlook = _db.watchOutlook(t);
    });
  }

  @override
  Widget build(BuildContext context) {
    final g = gutterOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(g, 10, g - 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(formatMonthDay(_today), style: AppText.note),
              ),
              IconTap(
                LineIcons.search,
                label: '搜商品',
                onTap: () => push(context, const ProductSearchPage()),
              ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<PeriodTotals>>(
            stream: _week,
            builder: (context, weekSnap) => StreamBuilder<List<StockOutlook>>(
              stream: _outlook,
              builder: (context, stockSnap) =>
                  StreamBuilder<Map<String, String>>(
                    stream: _settings,
                    builder: (context, setSnap) => _body(
                      weekSnap.data,
                      stockSnap.data,
                      setSnap.data ?? const {},
                    ),
                  ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body(
    List<PeriodTotals>? week,
    List<StockOutlook>? stock,
    Map<String, String> settings,
  ) {
    if (week == null || stock == null) return const SizedBox.shrink();
    final day = week[_pick];
    final isToday = _pick == 6;
    return ListView(
      padding: const EdgeInsets.only(top: 10, bottom: 8),
      children: [
        Tap(
          onTap: () =>
              push(context, SalesReportPage(span: DateSpan.day(day.period))),
          child: Gutter(
            top: 10,
            bottom: 10,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${isToday ? '今天' : weekdayOf(day.period)}卖了',
                  style: AppText.body,
                ),
                const SizedBox(height: 12),
                BigMoney(day.sales, key: const ValueKey('day-sales')),
                const SizedBox(height: 14),
                Text(
                  day.docCount == 0 && day.sales == 0
                      ? (isToday ? '还没开单' : '没开单')
                      : '${profitText(day.profit)}，${day.docCount} 张单',
                  style: AppText.note,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        WeekLine(
          days: week,
          picked: _pick,
          onPick: (i) => setState(() => _pick = i),
        ),
        if (stock.isEmpty) _FirstSteps() else ..._careRows(stock, settings),
      ],
    );
  }

  List<Widget> _careRows(
    List<StockOutlook> stock,
    Map<String, String> settings,
  ) {
    final care = stock.where((o) => o.needsCare).toList();
    final drafts = pendingDrafts(settings);
    final now = DateTime.now();
    // 有过进出才提醒备份，刚装上时不吵
    final backup = stock.any((o) => o.moved) && backupDue(settings, now);
    final days = daysSinceBackup(settings, now);
    if (care.isEmpty && drafts.isEmpty && !backup) return const [];
    // 一共最多 5 行，一屏放得下；放不下的收成一行「还有几种」
    final room = 5 - drafts.length - (backup ? 1 : 0);
    final shown = care.length <= room ? care.length : math.max(0, room - 1);
    return [
      const GroupTitle('要留意', top: 22),
      for (final e in drafts.entries)
        _CareRow(
          key: ValueKey('draft-${e.key.code}'),
          title: '没${e.key == DocType.adjust ? '盘完的货' : '开完的单'}',
          side: '${e.key.plain}，${e.value} 种',
          color: AppColors.blue,
          onTap: () => push(
            context,
            e.key == DocType.adjust
                ? const StocktakePage()
                : OrderPage(type: e.key),
          ),
        ),
      for (final o in care.take(shown))
        _CareRow(
          title: o.product.name,
          side: careNote(o),
          onTap: () => push(context, ProductPage(productId: o.product.id)),
        ),
      if (care.length > shown)
        _CareRow(
          title: '还有 ${care.length - shown} 种',
          side: '去库存看',
          color: AppColors.grey,
          onTap: widget.onOpenStock,
        ),
      if (backup)
        _CareRow(
          key: const ValueKey('backup-due'),
          title: '备份',
          side: days == null ? '还没备份过' : '$days 天没备份了',
          onTap: () => push(context, const BackupPage()),
        ),
    ];
  }
}

/// 「今天」底下的两个按钮。放在底部导航那一块里，提示条就不会盖住它们。
class TodayActions extends StatelessWidget {
  const TodayActions({super.key});

  @override
  Widget build(BuildContext context) => BottomPanel(
    aboveNav: true,
    child: ButtonRow([
      PaperButton(
        '卖货',
        key: const ValueKey('new-sale'),
        main: true,
        onTap: () => push(context, const OrderPage(type: DocType.sale)),
      ),
      PaperButton(
        '进货',
        key: const ValueKey('new-purchase'),
        onTap: () => push(context, const OrderPage(type: DocType.purchase)),
      ),
    ]),
  );
}

/// 「要留意」的一行
class _CareRow extends StatelessWidget {
  const _CareRow({
    super.key,
    required this.title,
    required this.side,
    required this.onTap,
    this.color = AppColors.orange,
  });

  final String title;
  final String side;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LinkRow(
    title: title,
    side: side,
    sideColor: color,
    sideSize: 17,
    height: 46,
    divider: false,
    onTap: onTap,
  );
}

/// 「赚 460.20」或「亏 12.00」
String profitText(int fen) =>
    fen < 0 ? '亏 ${formatYuanGrouped(-fen)}' : '赚 ${formatYuanGrouped(fen)}';

/// 刚装上、还没有商品时，告诉第一步做什么
class _FirstSteps extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const GroupTitle('先把商品录进来'),
      LinkRow(
        title: '一个一个录',
        titleColor: AppColors.blue,
        height: 54,
        onTap: () => push(context, const ProductEditPage()),
      ),
      LinkRow(
        title: '用 Excel 一次导入',
        titleColor: AppColors.blue,
        height: 54,
        divider: false,
        onTap: () => push(context, const ImportProductsPage()),
      ),
    ],
  );
}

/// 最近七天：一条线，选中的那天是一个蓝点
class WeekLine extends StatelessWidget {
  const WeekLine({
    super.key,
    required this.days,
    required this.picked,
    required this.onPick,
  });

  final List<PeriodTotals> days;
  final int picked;
  final ValueChanged<int> onPick;

  static const _top = 20.0;
  static const _bottom = 84.0;
  static const _height = 128.0;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final g = gutterOf(context);
        final left = g + 6.5;
        final step = (box.maxWidth - g - 13 - left) / (days.length - 1);
        final top = days.fold(0, (m, d) => math.max(m, d.sales));
        final points = [
          for (final (i, d) in days.indexed)
            Offset(
              left + step * i,
              top == 0
                  ? _bottom
                  : _bottom - math.max(0, d.sales) / top * (_bottom - _top),
            ),
        ];
        final dot = points[picked];
        return SizedBox(
          height: _height,
          child: Stack(
            children: [
              Positioned.fill(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: still ? 1 : 0, end: 1),
                  duration: Duration(milliseconds: still ? 0 : 1000),
                  curve: Curves.easeOut,
                  builder: (context, t, _) =>
                      CustomPaint(painter: _LinePainter(points, t)),
                ),
              ),
              AnimatedPositioned(
                duration: Duration(milliseconds: still ? 0 : 280),
                curve: Curves.easeOutCubic,
                left: dot.dx - 11,
                top: dot.dy - 11,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: AppColors.blue,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.paper, width: 5),
                  ),
                ),
              ),
              for (final (i, d) in days.indexed)
                Positioned(
                  left: points[i].dx - step / 2,
                  top: 0,
                  width: step,
                  height: _height,
                  child: Semantics(
                    button: true,
                    selected: i == picked,
                    label:
                        '${i == days.length - 1 ? '今天' : weekdayOf(d.period)}'
                        ' ${formatYuan(d.sales)}',
                    excludeSemantics: true,
                    child: GestureDetector(
                      key: ValueKey('week-$i'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onPick(i),
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Text(
                          i == days.length - 1
                              ? '今天'
                              : weekdayOf(d.period).substring(1),
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          style: AppText.small.copyWith(
                            color: i == picked ? AppColors.ink : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.points, this.t);

  final List<Offset> points;

  /// 画到哪了，0–1
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final path = smoothPath(points);
    final paint = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    if (t >= 1) {
      canvas.drawPath(path, paint);
      return;
    }
    for (final m in path.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * t), paint);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.t != t || old.points != points;
}

/// 平滑的线，不会冲过最高点和最低点（卖 0 元的日子就停在底线上）
Path smoothPath(List<Offset> p) {
  final path = Path()..moveTo(p.first.dx, p.first.dy);
  final n = p.length;
  if (n < 2) return path;
  final h = p[1].dx - p[0].dx;
  final slope = [for (var i = 0; i < n - 1; i++) (p[i + 1].dy - p[i].dy) / h];
  final m = List<double>.filled(n, 0);
  m[0] = slope.first;
  m[n - 1] = slope.last;
  for (var i = 1; i < n - 1; i++) {
    final a = slope[i - 1], b = slope[i];
    m[i] = a * b <= 0 ? 0 : 2 * a * b / (a + b);
  }
  for (var i = 0; i < n - 1; i++) {
    path.cubicTo(
      p[i].dx + h / 3,
      p[i].dy + m[i] * h / 3,
      p[i + 1].dx - h / 3,
      p[i + 1].dy - m[i + 1] * h / 3,
      p[i + 1].dx,
      p[i + 1].dy,
    );
  }
  return path;
}
