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
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _Receipt(
                detail: d,
                stamp: widget.justSaved
                    ? _SavedStamp(time: _savedAt.format(context))
                    : null,
              ),
              if (returnType != null) ...[
                const SizedBox(height: 14),
                ListGroup(
                  children: [
                    LabeledRow(
                      leading: Icons.copy_all_outlined,
                      label: '复制为新单',
                      onTap: () => _copy(d),
                    ),
                    LabeledRow(
                      leading: Icons.assignment_return_outlined,
                      label: '开${returnType.label}',
                      onTap: () => _copy(d, asType: returnType),
                    ),
                    LabeledRow(
                      leading: Icons.block,
                      label: '作废此单',
                      subtitle: '作废后不计入库存和报表',
                      onTap: () => _void(d),
                    ),
                  ],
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

/// 单据像一张送货单：抬头、虚线、明细、合计
class _Receipt extends StatelessWidget {
  const _Receipt({required this.detail, this.stamp});

  final DocDetail detail;
  final Widget? stamp;

  @override
  Widget build(BuildContext context) {
    final d = detail.doc;
    final type = d.docType;
    final partner = detail.customer?.name ?? detail.supplier?.name;
    final partnerLabel = detail.customer != null ? '客户' : '供应商';
    Widget field(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontSize: 16, fontFeatures: tabular),
          ),
        ],
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(28),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    DocBadge(type, size: 46),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            type.label,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            d.docNo,
                            style: numStyle(
                              15,
                              weight: FontWeight.w500,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    field('日期', d.docDate),
                    if (partner != null) field(partnerLabel, partner),
                  ],
                ),
                if (d.note != null) ...[
                  const SizedBox(height: 12),
                  Row(children: [field('备注', d.note!)]),
                ],
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: _DashedLine(),
                ),
                _LinesTable(detail: detail),
              ],
            ),
          ),
        ),
        if (stamp != null) Positioned(top: 8, right: 14, child: stamp!),
      ],
    );
  }
}

/// 送货单撕边一样的虚线
class _DashedLine extends StatelessWidget {
  const _DashedLine();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 1.4,
    width: double.infinity,
    child: CustomPaint(painter: _DashPainter()),
  );
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.border
      ..strokeWidth = size.height;
    for (double x = 0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, 0), Offset(x + 5, 0), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => false;
}

/// 刚保存的单据盖一个红章「已入账」
class _SavedStamp extends StatefulWidget {
  const _SavedStamp({required this.time});

  final String time;

  @override
  State<_SavedStamp> createState() => _SavedStampState();
}

class _SavedStampState extends State<_SavedStamp>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else if (!_c.isAnimating && _c.value == 0) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const red = AppColors.sale;
    final stamp = Transform.rotate(
      angle: -0.24,
      child: Container(
        width: 104,
        height: 104,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: red.withValues(alpha: 0.85), width: 3),
        ),
        child: Container(
          width: 90,
          height: 90,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: red.withValues(alpha: 0.6)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '已入账',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1,
                  color: red.withValues(alpha: 0.88),
                ),
              ),
              Text(
                widget.time,
                style: numStyle(13, color: red.withValues(alpha: 0.8)),
              ),
            ],
          ),
        ),
      ),
    );
    return Semantics(
      label: '已保存，库存已更新',
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t = Curves.easeOutBack.transform(_c.value);
          return Opacity(
            opacity: _c.value.clamp(0, 1),
            child: Transform.scale(scale: 1.8 - 0.8 * t, child: child),
          );
        },
        child: stamp,
      ),
    );
  }
}

class _LinesTable extends StatelessWidget {
  const _LinesTable({required this.detail});

  final DocDetail detail;

  @override
  Widget build(BuildContext context) {
    final adjust = detail.doc.docType == DocType.adjust;
    const head = TextStyle(fontSize: 13, color: AppColors.muted);
    const body = TextStyle(fontSize: 15, fontFeatures: tabular);
    const sub = TextStyle(fontSize: 12, color: AppColors.muted);
    final numb = numStyle(16, weight: FontWeight.w500);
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
    final table = Table(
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
                            style: numb,
                          ),
                          if (formatQty(
                            l.line.qty,
                            l.product.cartonQty,
                          ).contains('箱'))
                            Text('${l.line.qty}个', style: sub),
                        ],
                      ),
              ),
              cell(Text(formatYuan(l.line.unitPrice), style: numb)),
              cell(Text(formatYuanGrouped(l.line.amount), style: numb)),
            ],
          ),
      ],
    );
    return Column(
      children: [
        table,
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('合计', style: bold.copyWith(fontSize: 16)),
              const SizedBox(width: 10),
              Text(
                adjust ? '${detail.totalQty}' : '${detail.totalQty} 个',
                style: numStyle(
                  16,
                  weight: FontWeight.w500,
                  color: AppColors.muted,
                ),
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    '¥${formatYuanGrouped(detail.doc.totalAmount)}',
                    style: numStyle(28, color: docColor(detail.doc.docType)),
                  ),
                ),
              ),
            ],
          ),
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
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
    );
    return Material(
      color: filled ? color : AppColors.bg,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 24, color: filled ? Colors.white : color),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: filled ? Colors.white : AppColors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
