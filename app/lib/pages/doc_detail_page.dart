import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../export/pdf_export.dart';
import '../export/tables.dart';
import '../services/export_service.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import '../widgets/export_actions.dart';
import 'doc_edit_page.dart';

class DocDetailPage extends StatefulWidget {
  const DocDetailPage({
    super.key,
    required this.docId,
    this.justSaved = false,
    this.autoPrint = false,
  });

  final String docId;
  final bool justSaved;

  /// 打开后立即打印（「保存并打印」）
  final bool autoPrint;

  @override
  State<DocDetailPage> createState() => _DocDetailPageState();
}

class _DocDetailPageState extends State<DocDetailPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _detail = _db.watchDocDetail(widget.docId);
  late final _savedAt = TimeOfDay.now();
  bool _printed = false;

  Future<Uint8List> _pdf(DocDetail d) async => buildDocPdf(
    fonts: await loadPdfFonts(),
    shop: await loadPdfShop(_db),
    info: docPdfInfo(d, nowText()),
    lines: docTable(d),
  );

  Future<void> _print(DocDetail d) async {
    final bytes = await _pdf(d);
    await printPdf(bytes, '${d.doc.docType.label}_${d.doc.docNo}');
  }

  Future<void> _sharePdf(DocDetail d) async {
    final bytes = await _pdf(d);
    await sharePdf(bytes, '${d.doc.docType.label}_${d.doc.docNo}.pdf');
  }

  Future<void> _void(DocDetail d) async {
    if (!await confirm(
      context,
      '作废单据 ${d.doc.docNo}？\n作废后不再计入库存和报表，此操作不能撤销。',
      okText: '作废',
    )) {
      return;
    }
    await _db.voidDoc(d.doc.id);
    if (mounted) {
      showMessage(context, '已作废 ${d.doc.docNo}');
      Navigator.pop(context);
    }
  }

  void _copy(DocDetail d, {DocType? asType}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DocEditPage(
          type: asType ?? d.doc.docType,
          lines: draftFrom(d),
          customer: d.customer,
          supplier: d.supplier,
          note: asType == null ? d.doc.note : '原单 ${d.doc.docNo}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocDetail?>(
      stream: _detail,
      builder: (context, snap) {
        final d = snap.data;
        if (d == null) {
          return Scaffold(
            appBar: AppBar(),
            body: snap.connectionState == ConnectionState.waiting
                ? const Center(child: CircularProgressIndicator())
                : const EmptyHint('单据不存在或已作废'),
          );
        }
        if (widget.autoPrint && !_printed) {
          _printed = true;
          WidgetsBinding.instance.addPostFrameCallback((_) => _print(d));
        }
        final type = d.doc.docType;
        final returnType = switch (type) {
          DocType.sale => DocType.saleReturn,
          DocType.purchase => DocType.purchaseReturn,
          _ => null,
        };
        return Scaffold(
          appBar: AppBar(
            backgroundColor: AppColors.card,
            title: Text('${type.label}详情'),
            actions: [
              PopupMenuButton<String>(
                tooltip: '更多操作',
                onSelected: (v) => switch (v) {
                  'copy' => _copy(d),
                  'return' => _copy(d, asType: returnType),
                  'void' => _void(d),
                  _ => null,
                },
                itemBuilder: (_) => [
                  if (type != DocType.adjust)
                    const PopupMenuItem(value: 'copy', child: Text('复制为新单')),
                  if (returnType != null)
                    PopupMenuItem(
                      value: 'return',
                      child: Text('开${returnType.label}'),
                    ),
                  const PopupMenuItem(
                    value: 'void',
                    child: Text(
                      '作废此单',
                      style: TextStyle(color: AppColors.danger),
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              if (widget.justSaved)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.okSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.check, color: AppColors.ok, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        '已保存，库存已更新 · ${_savedAt.format(context)}',
                        style: const TextStyle(color: AppColors.ok),
                      ),
                    ],
                  ),
                ),
              SectionCard(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  runSpacing: 12,
                  children: [
                    _Field('单号', d.doc.docNo),
                    _Field('日期', d.doc.docDate),
                    if (d.customer != null) _Field('客户', d.customer!.name),
                    if (d.supplier != null) _Field('供应商', d.supplier!.name),
                    _Field('备注', d.doc.note ?? '—'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SectionCard(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                child: _LinesTable(detail: d),
              ),
              if (returnType != null) ...[
                const SizedBox(height: 12),
                SectionCard(
                  child: Column(
                    children: [
                      LabeledRow(label: '复制为新单', onTap: () => _copy(d)),
                      LabeledRow(
                        label: '开${returnType.label}',
                        onTap: () => _copy(d, asType: returnType),
                      ),
                      LabeledRow(
                        label: '作废此单（库存恢复）',
                        showDivider: false,
                        onTap: () => _void(d),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          bottomNavigationBar: BottomBar(
            child: Row(
              children: [
                Expanded(
                  child: _ActionButton(
                    icon: Icons.table_chart_outlined,
                    label: '导出 Excel',
                    color: AppColors.ok,
                    onTap: () => showExcelActions(context, docTable(d)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ActionButton(
                    icon: Icons.share_outlined,
                    label: '发微信',
                    color: AppColors.primaryInk,
                    onTap: () => _sharePdf(d),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ActionButton(
                    icon: Icons.print_outlined,
                    label: '打印 A4',
                    filled: true,
                    color: AppColors.primary,
                    onTap: () => _print(d),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: 0.5,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
        Text(
          value,
          style: const TextStyle(fontSize: 15, fontFeatures: tabular),
        ),
      ],
    ),
  );
}

class _LinesTable extends StatelessWidget {
  const _LinesTable({required this.detail});

  final DocDetail detail;

  @override
  Widget build(BuildContext context) {
    final adjust = detail.doc.docType == DocType.adjust;
    const head = TextStyle(fontSize: 12, color: AppColors.muted);
    const body = TextStyle(fontSize: 14, fontFeatures: tabular);
    const sub = TextStyle(fontSize: 12, color: AppColors.muted);
    const bold = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w700,
      fontFeatures: tabular,
    );
    Widget cell(Widget child, {bool right = true}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
      child: Align(
        alignment: right ? Alignment.centerRight : Alignment.centerLeft,
        child: child,
      ),
    );
    const line = BoxDecoration(
      border: Border(bottom: BorderSide(color: AppColors.line)),
    );
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(40),
        1: FlexColumnWidth(20),
        2: FlexColumnWidth(17),
        3: FlexColumnWidth(23),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: line,
          children: [
            cell(const Text('商品', style: head), right: false),
            cell(Text(adjust ? '盈亏' : '数量', style: head)),
            cell(Text(adjust ? '进价' : '单价', style: head)),
            cell(const Text('金额', style: head)),
          ],
        ),
        for (final l in detail.lines)
          TableRow(
            decoration: line,
            children: [
              cell(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.product.name, style: body),
                    if (l.product.spec != null)
                      Text(l.product.spec!, style: sub),
                    if (l.line.expiryDate != null)
                      Text('到期 ${l.line.expiryDate}', style: sub),
                  ],
                ),
                right: false,
              ),
              cell(
                adjust
                    ? Text(
                        l.line.qty > 0 ? '盈 ${l.line.qty}' : '亏 ${-l.line.qty}',
                        style: body.copyWith(
                          color: l.line.qty > 0
                              ? AppColors.primaryInk
                              : AppColors.danger,
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            formatQty(l.line.qty, l.product.cartonQty),
                            style: body,
                          ),
                          if (formatQty(
                            l.line.qty,
                            l.product.cartonQty,
                          ).contains('箱'))
                            Text('${l.line.qty}个', style: sub),
                        ],
                      ),
              ),
              cell(Text(formatYuan(l.line.unitPrice), style: body)),
              cell(Text(formatYuanGrouped(l.line.amount), style: body)),
            ],
          ),
        TableRow(
          children: [
            cell(const Text('合计', style: bold), right: false),
            cell(
              Text(
                adjust ? '${detail.totalQty}' : '${detail.totalQty}个',
                style: bold,
              ),
            ),
            const SizedBox.shrink(),
            cell(
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '¥${formatYuanGrouped(detail.doc.totalAmount)}',
                  style: bold.copyWith(
                    fontSize: 16,
                    color: docColor(detail.doc.docType),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) => Material(
    color: filled ? color : AppColors.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: filled
          ? BorderSide.none
          : const BorderSide(color: AppColors.border),
    ),
    child: InkWell(
      customBorder: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: filled ? Colors.white : color),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: filled ? Colors.white : AppColors.text,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
