import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../data/reports.dart';
import '../ui/kit.dart';
import '../ui/sheets.dart';
import '../util/format.dart';
import 'doc_page.dart';

/// 单据列表里的一行
class DocRow extends StatelessWidget {
  const DocRow(this.summary, {super.key, this.showDate = false});

  final DocSummary summary;

  /// 不按天分组的列表里，把日期写在名字下面
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final d = summary.doc;
    final type = d.docType;
    final who =
        summary.partnerName ??
        switch (type) {
          DocType.sale || DocType.saleReturn => '散客',
          DocType.adjust => '盘点',
          _ => '没写供应商',
        };
    final kind = switch (type) {
      DocType.sale => null,
      DocType.purchase => '进货',
      DocType.adjust => '${summary.lineCount} 种',
      _ => '退货',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tap(
          onTap: () => push(context, DocPage(docId: d.id)),
          child: Gutter(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: showDate ? 66 : 54),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          who,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body,
                        ),
                        if (showDate)
                          Text(
                            '${dayText(d.docDate)}，${summary.lineCount} 种',
                            style: AppText.small,
                          ),
                      ],
                    ),
                  ),
                  if (kind != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Text(kind, style: AppText.note),
                    ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 88),
                    child: Text(
                      formatYuanGrouped(d.totalAmount).replaceFirst('-', '−'),
                      textAlign: TextAlign.right,
                      style: AppText.amount,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const Gutter(child: Hairline()),
      ],
    );
  }
}

/// 按天分组：每天开头是一个大的日子，下面一条黑线
class DocDays extends StatelessWidget {
  const DocDays({
    super.key,
    required this.docs,
    this.months = const {},
    this.head,
    this.foot,
    this.controller,
  });

  final List<DocSummary> docs;

  /// 每个月的合计，{2026-12: …}
  final Map<String, PeriodTotals> months;
  final Widget? head;
  final Widget? foot;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final today = todayYmd();
    // 摊平成一行一行，几千张单也滑得动
    final items = <Widget Function()>[if (head != null) () => head!];
    String? month, day;
    for (final (i, s) in docs.indexed) {
      final date = s.doc.docDate;
      if (monthOf(date) != month) {
        final first = month == null;
        month = monthOf(date);
        final m = month;
        items.add(() => _MonthLine(m, months[m], today: today, first: first));
      }
      if (date != day) {
        final first = day == null;
        day = date;
        final sameDay = <DocSummary>[];
        for (var j = i; j < docs.length && docs[j].doc.docDate == date; j++) {
          sameDay.add(docs[j]);
        }
        items.add(() => _DayHead(date, sameDay, today: today, first: first));
      }
      items.add(() => DocRow(s));
    }
    if (foot != null) items.add(() => foot!);
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: items.length,
      itemBuilder: (context, i) => items[i](),
    );
  }
}

/// 「12月，卖 28,460，进 12,300」
class _MonthLine extends StatelessWidget {
  const _MonthLine(
    this.month,
    this.totals, {
    required this.today,
    required this.first,
  });

  final String month;
  final PeriodTotals? totals;
  final String today;
  final bool first;

  @override
  Widget build(BuildContext context) {
    // 搜索结果里没有合计，只写是几月
    final t = totals;
    return Gutter(
      top: first ? 0 : 34,
      child: Text(
        [
          monthText(month, today: today),
          if (t != null) '卖 ${formatWholeYuan(t.sales)}',
          if (t != null && t.purchases != 0)
            '进 ${formatWholeYuan(t.purchases)}',
        ].join('，'),
        style: AppText.note.copyWith(fontFeatures: tabular),
      ),
    );
  }
}

class _DayHead extends StatelessWidget {
  const _DayHead(
    this.date,
    this.docs, {
    required this.today,
    required this.first,
  });

  final String date;
  final List<DocSummary> docs;
  final String today;
  final bool first;

  @override
  Widget build(BuildContext context) {
    int sum(DocType plus, DocType minus) => docs.fold(
      0,
      (s, d) => d.doc.docType == plus
          ? s + d.doc.totalAmount
          : d.doc.docType == minus
          ? s - d.doc.totalAmount
          : s,
    );
    final sales = sum(DocType.sale, DocType.saleReturn);
    final buys = sum(DocType.purchase, DocType.purchaseReturn);
    return Gutter(
      top: first ? 18 : 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${parseYmd(date).day}',
                style: AppText.big(40),
                textScaler: TextScaler.noScaling,
              ),
              const SizedBox(width: 10),
              Text(date == today ? '今天' : weekdayOf(date), style: AppText.note),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  [
                    if (sales != 0) '卖 ${formatYuanGrouped(sales)}',
                    if (buys != 0) '进 ${formatYuanGrouped(buys)}',
                  ].join('，'),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.1),
                  style: AppText.note.copyWith(fontFeatures: tabular),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Hairline.ink(),
        ],
      ),
    );
  }
}

/// 单据：所有的单，新的在前
class DocsPage extends StatefulWidget {
  const DocsPage({super.key});

  @override
  State<DocsPage> createState() => _DocsPageState();
}

class _DocsPageState extends State<DocsPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _months = _db.watchMonthTotals();
  final _scroll = ScrollController();
  static const _step = 200;
  int _limit = _step;
  int _shown = 0;
  late Stream<List<DocSummary>> _docs = _db.watchDocs(limit: _limit);

  @override
  void initState() {
    super.initState();
    // 快滑到底时再多读一些
    _scroll.addListener(() {
      if (_shown < _limit || _scroll.position.extentAfter > 800) return;
      setState(() {
        _limit += _step;
        _docs = _db.watchDocs(limit: _limit);
      });
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TabHeader(
        '单据',
        actions: [
          IconTap(
            LineIcons.search,
            label: '搜单据',
            onTap: () => push(context, const DocSearchPage()),
          ),
        ],
      ),
      Expanded(
        child: StreamBuilder<List<PeriodTotals>>(
          stream: _months,
          builder: (context, m) => StreamBuilder<List<DocSummary>>(
            stream: _docs,
            builder: (context, snap) {
              final docs = snap.data;
              if (docs == null) return const SizedBox.shrink();
              _shown = docs.length;
              if (docs.isEmpty) {
                return ListView(
                  children: const [EmptyNote('还没有单据。\n在「今天」点卖货或进货，存下来就在这里。')],
                );
              }
              return DocDays(
                docs: docs,
                controller: _scroll,
                months: {
                  for (final t in m.data ?? const <PeriodTotals>[]) t.period: t,
                },
              );
            },
          ),
        ),
      ),
    ],
  );
}

enum _Kind {
  all('全部'),
  sale('卖货', {DocType.sale}),
  purchase('进货', {DocType.purchase}),
  back('退货', {DocType.saleReturn, DocType.purchaseReturn}),
  adjust('盘点', {DocType.adjust}),
  voided('作废');

  const _Kind(this.name, [this.types]);

  final String name;
  final Set<DocType>? types;
}

/// 搜单据：客户、商品、单号、备注，再按种类和日期筛
class DocSearchPage extends StatefulWidget {
  const DocSearchPage({super.key});

  @override
  State<DocSearchPage> createState() => _DocSearchPageState();
}

class _DocSearchPageState extends State<DocSearchPage> {
  late final AppDatabase _db = DbScope.of(context);
  final _search = TextEditingController();
  _Kind _kind = _Kind.all;

  /// 不选就是所有日子
  DateSpan? _span;
  late Stream<List<DocSummary>> _docs = _query();

  Stream<List<DocSummary>> _query() => _db.watchDocs(
    query: _search.text,
    types: _kind.types,
    voided: _kind == _Kind.voided,
    from: _span?.from,
    to: _span?.to,
    limit: 1000,
  );

  void _update(VoidCallback f) => setState(() {
    f();
    _docs = _query();
  });

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Paper(
    header: const PageHeader(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SearchLine(
          controller: _search,
          hint: '客户、商品、单号',
          onChanged: (_) => _update(() {}),
        ),
        const SizedBox(height: 4),
        TextTabs<_Kind>(
          items: [for (final k in _Kind.values) (k, k.name)],
          value: _kind,
          onChanged: (k) => _update(() => _kind = k),
        ),
        _span == null
            ? Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.only(left: gutterOf(context) - 12),
                  child: TextTap(
                    '所有日子',
                    color: AppColors.grey,
                    trailing: const LineIcon(
                      LineIcons.down,
                      size: 15,
                      color: AppColors.grey,
                    ),
                    onTap: () async {
                      final s = await pickSpan(
                        context,
                        DateSpan.month(todayYmd()),
                      );
                      if (s != null) _update(() => _span = s);
                    },
                  ),
                ),
              )
            : Row(
                children: [
                  Expanded(
                    child: SpanBar(
                      span: _span!,
                      onChanged: (s) => _update(() => _span = s),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(right: gutterOf(context) - 12),
                    child: IconTap(
                      LineIcons.close,
                      label: '看所有日子',
                      color: AppColors.grey,
                      onTap: () => _update(() => _span = null),
                    ),
                  ),
                ],
              ),
        Expanded(
          child: StreamBuilder<List<DocSummary>>(
            stream: _docs,
            builder: (context, snap) {
              final docs = snap.data;
              if (docs == null) return const SizedBox.shrink();
              if (docs.isEmpty) {
                return ListView(
                  children: [
                    EmptyNote(_kind == _Kind.voided ? '没有作废的单' : '没有找到'),
                  ],
                );
              }
              return DocDays(
                docs: docs,
                head: Gutter(
                  top: 4,
                  bottom: 14,
                  child: Text('${docs.length} 张', style: AppText.note),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
