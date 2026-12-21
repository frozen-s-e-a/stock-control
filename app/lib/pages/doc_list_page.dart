import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import 'doc_detail_page.dart';
import 'doc_edit_page.dart';
import 'stocktake_page.dart';

/// 开新单：盘点进入盘点页，其余进入开单页
void openNewDoc(BuildContext context, DocType type) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => type == DocType.adjust
          ? const StocktakePage()
          : DocEditPage(type: type),
    ),
  );
}

/// 选择要开的单据类型
Future<void> showNewDocSheet(BuildContext context) async {
  final type = await showModalBottomSheet<DocType>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (t, hint) in const [
            (DocType.sale, '卖给客户，库存减少'),
            (DocType.purchase, '进货入库，库存增加'),
            (DocType.saleReturn, '客户退回，库存增加'),
            (DocType.purchaseReturn, '退给供应商，库存减少'),
            (DocType.adjust, '清点实物，自动算出盘盈盘亏'),
          ])
            ListTile(
              key: ValueKey('new-${t.code}'),
              leading: DocBadge(t),
              title: Text(t == DocType.adjust ? '盘点' : t.label),
              subtitle: Text(hint),
              onTap: () => Navigator.pop(context, t),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (type != null && context.mounted) openNewDoc(context, type);
}

void openDoc(BuildContext context, String id) =>
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => DocDetailPage(docId: id)));

/// 单据列表的一行
class DocTile extends StatelessWidget {
  const DocTile({super.key, required this.summary, this.showDate = false});

  final DocSummary summary;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final d = summary.doc;
    final type = d.docType;
    final isReturn =
        type == DocType.saleReturn || type == DocType.purchaseReturn;
    final title =
        summary.partnerName ?? (type == DocType.adjust ? '库存盘点' : '散客');
    return InkWell(
      onTap: () => openDoc(context, d.id),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.line)),
        ),
        child: Row(
          children: [
            DocBadge(type),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isReturn ? '$title（${type.label}）' : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15),
                  ),
                  Text(
                    '${showDate ? '${shortDate(d.docDate)} · ' : ''}'
                    '${d.docNo} · ${summary.lineCount}种',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                      fontFeatures: tabular,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              type == DocType.adjust
                  ? (summary.totalQty >= 0
                        ? '盈 ${summary.totalQty}'
                        : '亏 ${-summary.totalQty}')
                  : '${isReturn ? '-' : ''}¥${formatYuanGrouped(d.totalAmount)}',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: docColor(type),
                fontFeatures: tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _TypeFilter {
  all('全部', null),
  sale('销售', {DocType.sale}),
  purchase('进货', {DocType.purchase}),
  returns('退货', {DocType.saleReturn, DocType.purchaseReturn}),
  adjust('盘点', {DocType.adjust});

  const _TypeFilter(this.label, this.types);

  final String label;
  final Set<DocType>? types;
}

class DocListPage extends StatefulWidget {
  const DocListPage({super.key});

  @override
  State<DocListPage> createState() => _DocListPageState();
}

class _DocListPageState extends State<DocListPage> {
  late final AppDatabase _db = DbScope.of(context);
  _TypeFilter _filter = _TypeFilter.all;
  late String _from = firstDayOfMonth(todayYmd());
  late String _to = todayYmd();
  late Stream<List<DocSummary>> _docs = _query();

  Stream<List<DocSummary>> _query() =>
      _db.watchDocs(types: _filter.types, from: _from, to: _to);

  void _update(VoidCallback change) => setState(() {
    change();
    _docs = _query();
  });

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDateRange: DateTimeRange(
        start: parseYmd(_from),
        end: parseYmd(_to),
      ),
    );
    if (r != null) {
      _update(() {
        _from = ymd(r.start);
        _to = ymd(r.end);
      });
    }
  }

  void _shiftMonth(int delta) {
    final f = parseYmd(_from);
    final start = DateTime(f.year, f.month + delta);
    final end = DateTime(start.year, start.month + 1, 0);
    final today = todayYmd();
    _update(() {
      _from = ymd(start);
      _to = ymd(end).compareTo(today) > 0 ? today : ymd(end);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('单据')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'doc-list-fab',
        onPressed: () => showNewDocSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('开单'),
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
            child: Row(
              children: [
                for (final f in _TypeFilter.values)
                  FilterPill(
                    label: f.label,
                    selected: _filter == f,
                    onTap: () => _update(() => _filter = f),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                IconButton(
                  tooltip: '上个月',
                  onPressed: () => _shiftMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: _pickRange,
                    icon: const Icon(Icons.date_range, size: 18),
                    label: Text(
                      '$_from 至 $_to',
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
            ),
          ),
          Expanded(
            child: StreamBuilder<List<DocSummary>>(
              stream: _docs,
              builder: (context, snap) {
                final docs = snap.data;
                if (docs == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (docs.isEmpty) {
                  return const EmptyHint(
                    '这段时间没有单据\n点右下角「开单」开始记账',
                    icon: Icons.description_outlined,
                  );
                }
                return _DocGroups(docs: docs);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DocGroups extends StatelessWidget {
  const _DocGroups({required this.docs});

  final List<DocSummary> docs;

  @override
  Widget build(BuildContext context) {
    int sum(Set<DocType> plus, Set<DocType> minus) => docs.fold(0, (s, d) {
      final t = d.doc.docType;
      if (plus.contains(t)) return s + d.doc.totalAmount;
      if (minus.contains(t)) return s - d.doc.totalAmount;
      return s;
    });
    final sales = sum({DocType.sale}, {DocType.saleReturn});
    final purchase = sum({DocType.purchase}, {DocType.purchaseReturn});
    final groups = <String, List<DocSummary>>{};
    for (final d in docs) {
      (groups[d.doc.docDate] ??= []).add(d);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
      children: [
        Row(
          children: [
            Expanded(
              child: StatTile(
                label: '净销售额',
                value: '¥${formatYuanGrouped(sales)}',
                color: AppColors.sale,
              ),
            ),
            Expanded(
              child: StatTile(
                label: '净进货额',
                value: '¥${formatYuanGrouped(purchase)}',
                color: AppColors.primaryInk,
              ),
            ),
            Expanded(
              child: StatTile(label: '单据数', value: '${docs.length}'),
            ),
          ],
        ),
        for (final e in groups.entries) ...[
          GroupLabel(formatMonthDay(e.key)),
          SectionCard(
            child: Column(
              children: [for (final d in e.value) DocTile(summary: d)],
            ),
          ),
        ],
      ],
    );
  }
}
