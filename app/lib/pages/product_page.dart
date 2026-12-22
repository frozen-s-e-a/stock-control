import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../data/insights.dart';
import '../export/tables.dart';
import '../ui/care_text.dart';
import '../ui/export_sheet.dart';
import '../ui/kit.dart';
import '../util/format.dart';
import 'doc_page.dart';
import 'order_page.dart';
import 'product_edit_page.dart';
import 'stocktake_page.dart';

/// 一个商品：还剩多少、哪天到期、卖不卖得完、价钱、进出记录
class ProductPage extends StatefulWidget {
  const ProductPage({super.key, required this.productId});

  final String productId;

  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _outlook = _db.watchOutlook(
    todayYmd(),
    productId: widget.productId,
  );
  late final _moves = _db.watchMoves(widget.productId);
  late final _lastSale = _db.watchLastSale(widget.productId);
  late final _categories = _db.watchCategories();

  @override
  Widget build(BuildContext context) => StreamBuilder<List<StockOutlook>>(
    stream: _outlook,
    builder: (context, snap) {
      if (snap.data == null) {
        return const Paper(header: PageHeader(), child: SizedBox.shrink());
      }
      final o = snap.data!.firstOrNull;
      if (o == null) {
        return const Paper(header: PageHeader(), child: EmptyNote('这个商品已经删掉了'));
      }
      final p = o.product;
      return Paper(
        header: PageHeader(
          actions: [
            TextTap(
              '改资料',
              onTap: () => push(context, ProductEditPage(product: p)),
            ),
          ],
        ),
        bottom: BottomPanel(
          child: ButtonRow([
            PaperButton(
              '卖货',
              main: true,
              onTap: () =>
                  push(context, OrderPage(type: DocType.sale, product: p)),
            ),
            PaperButton(
              '进货',
              onTap: () =>
                  push(context, OrderPage(type: DocType.purchase, product: p)),
            ),
            PaperButton(
              '盘点',
              onTap: () => push(context, StocktakePage(product: p)),
            ),
          ]),
        ),
        child: StreamBuilder<List<StockMove>>(
          stream: _moves,
          builder: (context, m) => ListView(
            padding: const EdgeInsets.only(top: 18, bottom: 24),
            children: [
              _Head(o),
              if (o.batch != null) _ShelfLife(o),
              StockForecast(outlook: o, moves: m.data ?? const []),
              const SizedBox(height: 26),
              const Gutter(child: Hairline()),
              ..._prices(p),
              ..._moveRows(p, m.data ?? const []),
            ],
          ),
        ),
      );
    },
  );

  List<Widget> _prices(Product p) {
    final earn = p.salePrice - p.purchasePrice;
    return [
      KeyValue('卖价', formatYuan(p.salePrice)),
      KeyValue('进价', formatYuan(p.purchasePrice)),
      if (p.salePrice > 0 && p.purchasePrice > 0)
        KeyValue(
          earn < 0 ? '每${p.unitName}亏' : '每${p.unitName}赚',
          formatYuan(earn.abs()),
          color: earn < 0 ? AppColors.orange : null,
        ),
      StreamBuilder<LastSale?>(
        stream: _lastSale,
        builder: (context, snap) {
          final s = snap.data;
          if (s == null) return const SizedBox.shrink();
          return KeyValue(
            '上次卖给 ${s.customerName ?? '散客'}',
            formatYuan(s.unitPrice),
          );
        },
      ),
      if (p.barcode != null) KeyValue('条形码', p.barcode!),
      if (p.cartonBarcode != null) KeyValue('箱码', p.cartonBarcode!),
      if (p.weightG != null) KeyValue('克重', formatWeight(p.weightG!)),
      StreamBuilder<List<Category>>(
        stream: _categories,
        builder: (context, snap) {
          final c = snap.data?.where((c) => c.id == p.categoryId).firstOrNull;
          return c == null ? const SizedBox.shrink() : KeyValue('分类', c.name);
        },
      ),
      if (p.stockWarning != null)
        KeyValue('少于几${p.unitName}提醒', '${p.stockWarning}'),
      if ((p.note ?? '').isNotEmpty) KeyValue('备注', p.note!),
    ];
  }

  List<Widget> _moveRows(Product p, List<StockMove> moves) {
    if (moves.isEmpty) return const [];
    const shown = 5;
    return [
      const GroupTitle('进出记录'),
      for (final m in moves.take(shown)) MoveRow(p, m),
      if (moves.length > shown)
        LinkRow(
          title: '全部 ${moves.length} 次',
          titleColor: AppColors.blue,
          divider: false,
          height: 54,
          onTap: () => push(context, MovesPage(product: p)),
        ),
    ];
  }
}

class _Head extends StatelessWidget {
  const _Head(this.o);

  final StockOutlook o;

  @override
  Widget build(BuildContext context) {
    final p = o.product;
    final u = p.unitName;
    final boxes = o.qty.abs() ~/ p.cartonQty, rest = o.qty.abs() % p.cartonQty;
    final line = [
      if (!p.active) '不卖了',
      if (p.cartonQty > 1 && boxes > 0)
        '${o.qty < 0 ? '负 ' : ''}$boxes 箱${rest > 0 ? '零 $rest $u' : ''}',
      if ((p.spec ?? '').trim().isNotEmpty) specText(p.spec!),
      if (p.cartonQty > 1) '${p.cartonQty}$u一箱',
    ].join('，');
    final care = switch (o.care) {
      Care.empty || Care.negative => stockNote(o),
      Care.low when o.sellDays == null => stockNote(o),
      _ => null,
    };
    return Gutter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(p.name, style: AppText.name),
          const SizedBox(height: 16),
          BigCount(o.qty, u, key: const ValueKey('stock')),
          const SizedBox(height: 14),
          if (line.isNotEmpty) Text(line, style: AppText.note),
          if (care != null)
            Text(care, style: AppText.note.copyWith(color: AppColors.orange)),
        ],
      ),
    );
  }
}

/// 标题一行：左边说什么，右边多少
class _Pair extends StatelessWidget {
  const _Pair(this.left, this.right, {this.warn = false});

  final String left;
  final String right;
  final bool warn;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(left, style: AppText.body)),
      const SizedBox(width: 12),
      Text(
        right,
        style: AppText.body.copyWith(color: warn ? AppColors.orange : null),
      ),
    ],
  );
}

/// 保质期：线走到哪，就是过了多少
class _ShelfLife extends StatelessWidget {
  const _ShelfLife(this.o);

  final StockOutlook o;

  @override
  Widget build(BuildContext context) {
    final b = o.batch!;
    final p = o.product;
    final left = b.daysLeft(o.today);
    final months = p.shelfLifeMonths;
    final made = months == null ? null : addMonths(b.expiryDate, -months);
    final start = made ?? b.inDate;
    final total = math.max(1, daysBetween(start, b.expiryDate));
    final warn = left <= o.warnDays;
    return Gutter(
      top: 30,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Pair(
            left < 0 ? '保质期' : '保质期还剩',
            left < 0
                ? expiryText(left)
                : left == 0
                ? '今天到期'
                : '$left 天',
            warn: warn,
          ),
          const SizedBox(height: 14),
          LineAndDot(
            at: daysBetween(start, o.today) / total,
            color: warn ? AppColors.orange : AppColors.ink,
            radius: 6,
            ring: 4,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${dayText(start, today: o.today)} ${made == null ? '进货' : '生产'}',
                  style: AppText.small,
                ),
              ),
              Text(dayText(b.expiryDate, today: o.today), style: AppText.small),
            ],
          ),
          for (final x in o.batches.skip(1))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '另外 ${p.qty(x.qty)}，${dayText(x.expiryDate, today: o.today)} 到期',
                style: AppText.small,
              ),
            ),
        ],
      ),
    );
  }
}

/// 库存怎么走：实线是以前，虚线是照最近的卖法往后推。
///
/// 到期在前，看到期时还剩多少；卖完在前，看还够卖几天。
class StockForecast extends StatelessWidget {
  const StockForecast({super.key, required this.outlook, required this.moves});

  final StockOutlook outlook;

  /// 新的在前
  final List<StockMove> moves;

  static const _height = 92.0;

  @override
  Widget build(BuildContext context) {
    final o = outlook;
    final p = o.product;
    if (o.qty <= 0 || moves.isEmpty) return const SizedBox.shrink();
    final e = o.expiryDays, s = o.sellDays;
    final byExpiry = e != null && e > 0 && (s == null || e <= s);
    if (!byExpiry && s == null) return const SizedBox.shrink();

    final ahead = byExpiry ? e : math.min(math.max(s!, 1), 180);
    final left = byExpiry ? o.leftAtExpiry! : 0;
    final endQty = math.max(0.0, o.qty - o.perDay * ahead);

    // 往前看多久：大约是往后的一半，最多看到第一次进货
    final firstMove = moves.last.date;
    final behind = math.min(
      (ahead / 2).round().clamp(10, 60),
      math.max(0, daysBetween(firstMove, o.today)),
    );
    final from = addDays(o.today, -behind);
    final steps = <(int, int)>[]; // (第几天, 当天收市时剩多少)
    var start = 0;
    for (final m in moves.reversed) {
      final d = daysBetween(from, m.date);
      if (d <= 0) {
        start = m.balance;
      } else if (d <= behind) {
        steps.isNotEmpty && steps.last.$1 == d
            ? steps.last = (d, m.balance)
            : steps.add((d, m.balance));
      }
    }

    final title = byExpiry ? '到期时大约还剩' : '照最近的卖法';
    final value = byExpiry
        ? (left == 0 ? '能卖完' : p.qty(left))
        : (s! > 365 ? '够卖一年多' : (s == 0 ? '不够卖一天' : '够卖 $s 天'));
    final warn = byExpiry
        ? left > 0
        : o.care == Care.soon || o.care == Care.low;
    return Gutter(
      top: 30,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Pair(title, value, warn: warn),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final nowX = (w - 4) * behind / (behind + ahead);
              return Column(
                children: [
                  Semantics(
                    label: '$title $value',
                    child: CustomPaint(
                      size: Size(w, _height),
                      painter: _ForecastPainter(
                        behind: behind,
                        ahead: ahead,
                        start: start,
                        steps: steps,
                        now: o.qty,
                        endQty: endQty,
                        left: left,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: w,
                    height: 20 * MediaQuery.textScalerOf(context).scale(1),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (nowX > 86)
                          Text(
                            dayText(from, today: o.today),
                            style: AppText.small,
                          ),
                        Positioned(
                          left: (nowX - 40).clamp(-26.0, w - 54),
                          width: 80,
                          child: Text(
                            '今天',
                            textAlign: TextAlign.center,
                            style: AppText.small.copyWith(color: AppColors.ink),
                          ),
                        ),
                        if (w - nowX > 110)
                          Positioned(
                            right: 0,
                            child: Text(
                              byExpiry
                                  ? '到期'
                                  : ahead < s!
                                  ? dayText(
                                      addDays(o.today, ahead),
                                      today: o.today,
                                    )
                                  : '${dayText(addDays(o.today, s), today: o.today)} 卖完',
                              style: AppText.small,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ForecastPainter extends CustomPainter {
  const _ForecastPainter({
    required this.behind,
    required this.ahead,
    required this.start,
    required this.steps,
    required this.now,
    required this.endQty,
    required this.left,
  });

  final int behind;
  final int ahead;

  /// 图开始那天剩多少
  final int start;
  final List<(int, int)> steps;
  final int now;

  /// 图结束那天一共剩多少
  final double endQty;

  /// 到期那批剩多少
  final int left;

  @override
  void paint(Canvas canvas, Size size) {
    const floor = 85.0, top = 8.0;
    final w = size.width - 4;
    final k = w / (behind + ahead);
    var most = math.max(start, now);
    for (final (_, q) in steps) {
      most = math.max(most, q);
    }
    if (most <= 0) return;
    double y(num q) => floor - math.max(0, q) / most * (floor - top);
    final ink = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawLine(
      const Offset(0, floor),
      Offset(size.width, floor),
      Paint()
        ..color = AppColors.track
        ..strokeWidth = 1,
    );

    // 以前：一级一级的台阶
    final past = Path()..moveTo(0, y(start));
    for (final (d, q) in steps) {
      past
        ..lineTo(
          d * k,
          y(steps.takeWhile((s) => s.$1 < d).lastOrNull?.$2 ?? start),
        )
        ..lineTo(d * k, y(q));
    }
    final nowAt = Offset(behind * k, y(now));
    past.lineTo(nowAt.dx, nowAt.dy);
    canvas.drawPath(past, ink);

    // 以后：一串小点
    final end = Offset(w, y(endQty));
    final len = (end - nowAt).distance;
    final dots = Paint()..color = AppColors.ink;
    for (var t = 0.0; t <= len; t += 7) {
      canvas.drawCircle(Offset.lerp(nowAt, end, t / len)!, 0.9, dots);
    }

    // 到期时剩下的那截
    if (left > 0) {
      final o = Paint()
        ..color = AppColors.orange
        ..strokeWidth = 1.6;
      canvas
        ..drawLine(Offset(w, y(left)), Offset(w, floor), o)
        ..drawCircle(Offset(w, y(left)), 4, o);
    } else {
      canvas.drawCircle(end, 3.5, dots);
    }

    canvas
      ..drawCircle(nowAt, 11, Paint()..color = AppColors.paper)
      ..drawCircle(nowAt, 6, Paint()..color = AppColors.blue);
  }

  @override
  bool shouldRepaint(_ForecastPainter old) => true;
}

/// 进出记录的一行：「卖给 张记便利店　−24」
class MoveRow extends StatelessWidget {
  const MoveRow(this.product, this.move, {super.key});

  final Product product;
  final StockMove move;

  static String titleOf(StockMove m) {
    final who = m.partnerName;
    return switch (m.type) {
      DocType.sale => '卖给 ${who ?? '散客'}',
      DocType.purchase => who == null ? '进货' : '从 $who 进货',
      DocType.saleReturn => '${who ?? '散客'} 退回来',
      DocType.purchaseReturn => who == null ? '退给供应商' : '退给 $who',
      DocType.adjust => m.change < 0 ? '盘点，少了' : '盘点，多了',
    };
  }

  @override
  Widget build(BuildContext context) => LineItem(
    title: titleOf(move),
    strong: false,
    value: move.change > 0 ? '+${move.change}' : '−${-move.change}',
    note: dayText(move.date),
    side: '剩 ${product.qty(move.balance)}',
    onTap: () => push(context, DocPage(docId: move.docId)),
  );
}

/// 一个商品全部的进出记录
class MovesPage extends StatefulWidget {
  const MovesPage({super.key, required this.product});

  final Product product;

  @override
  State<MovesPage> createState() => _MovesPageState();
}

class _MovesPageState extends State<MovesPage> {
  late final _moves = DbScope.of(context).watchMoves(widget.product.id);
  List<StockMove>? _now;

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    return Paper(
      header: PageHeader(
        actions: [
          TextTap(
            '导出',
            onTap: () => showExportSheet(
              context,
              _now == null ? null : movesTable(p, _now!),
            ),
          ),
        ],
      ),
      child: StreamBuilder<List<StockMove>>(
        stream: _moves,
        builder: (context, snap) {
          final list = _now = snap.data;
          if (list == null) return const SizedBox.shrink();
          return ListView.builder(
            padding: EdgeInsets.only(
              top: 18,
              bottom: 24 + MediaQuery.viewPaddingOf(context).bottom,
            ),
            itemCount: list.length + 1,
            itemBuilder: (context, i) => i == 0
                ? Gutter(
                    bottom: 12,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name, style: AppText.name),
                        const SizedBox(height: 4),
                        Text('进出 ${list.length} 次', style: AppText.note),
                      ],
                    ),
                  )
                : MoveRow(p, list[i - 1]),
          );
        },
      ),
    );
  }
}
