import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../export/pdf_export.dart';
import '../export/tables.dart';
import '../services/export_service.dart';
import '../ui/export_sheet.dart';
import '../ui/kit.dart';
import '../ui/sheets.dart';
import '../util/format.dart';
import 'order_lines.dart';
import 'order_page.dart';
import 'product_page.dart';
import 'today_page.dart' show profitText;

/// 进货时单价和商品资料里的进价不一样
class PriceChange {
  const PriceChange(this.product, this.price);

  final Product product;
  final int price;
}

/// 改单页保存后带回来的
class DocEdited {
  const DocEdited({required this.print, this.priceChanges = const []});

  final bool print;
  final List<PriceChange> priceChanges;
}

/// 一张单据
class DocPage extends StatefulWidget {
  const DocPage({
    super.key,
    required this.docId,
    this.justSaved = false,
    this.autoPrint = false,
    this.priceChanges = const [],
  });

  final String docId;
  final bool justSaved;

  /// 打开后马上打印（「保存并打印」）
  final bool autoPrint;
  final List<PriceChange> priceChanges;

  @override
  State<DocPage> createState() => _DocPageState();
}

class _DocPageState extends State<DocPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _detail = _db.watchDocDetail(widget.docId);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (widget.justSaved && mounted) toast(context, '存好了');
      await _afterSave(widget.autoPrint, widget.priceChanges);
    });
  }

  Future<void> _afterSave(bool print, List<PriceChange> changes) async {
    if (print) {
      final d = await _db.getDocDetail(widget.docId);
      if (d != null && mounted) await _print(d);
    }
    if (changes.isNotEmpty && mounted) await _offerPrices(changes);
  }

  /// 进价变了：原来没填的直接补上，填过的问一句
  Future<void> _offerPrices(List<PriceChange> changes) async {
    Future<void> apply(Iterable<PriceChange> list) async {
      for (final c in list) {
        await _db.saveProduct(
          ProductsCompanion(
            name: Value(c.product.name),
            purchasePrice: Value(c.price),
          ),
          id: c.product.id,
        );
      }
    }

    await apply(changes.where((c) => c.product.purchasePrice == 0));
    final asked = changes.where((c) => c.product.purchasePrice > 0).toList();
    if (asked.isEmpty || !mounted) return;
    final ok = await showPaperSheet<bool>(
      context,
      title: '进价变了',
      children: (context) => [
        Gutter(
          bottom: 4,
          child: Text(
            '以后按新的进价算赚多少？以前的单不受影响。',
            style: AppText.note.copyWith(height: 1.55),
          ),
        ),
        for (final (i, c) in asked.indexed)
          LinkRow(
            title: c.product.name,
            side:
                '${formatYuan(c.product.purchasePrice)} → ${formatYuan(c.price)}',
            divider: i < asked.length - 1,
            height: 52,
          ),
        Gutter(
          top: 18,
          child: Row(
            children: [
              Expanded(
                child: PaperButton(
                  '还用原来的',
                  onTap: () => Navigator.pop(context, false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PaperButton(
                  '改成新的',
                  main: true,
                  onTap: () => Navigator.pop(context, true),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    if (ok == true) {
      await apply(asked);
      if (mounted) toast(context, '进价改好了');
    }
  }

  // ───────────── 打印、发出去 ─────────────

  String _fileName(DocDetail d) => '${d.doc.docType.label}_${d.doc.docNo}';

  Future<Uint8List> _pdf(DocDetail d) async => buildDocPdf(
    fonts: await loadPdfFonts(),
    shop: await loadPdfShop(_db),
    info: docPdfInfo(d, nowText()),
    lines: docTable(d),
  );

  Future<void> _try(String what, Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) toast(context, '$what没成：$e');
    }
  }

  Future<void> _print(DocDetail d) =>
      _try('打印', () async => printPdf(await _pdf(d), _fileName(d)));

  Future<void> _sharePdf(DocDetail d) => _try(
    '发 PDF ',
    () async => sharePdf(await _pdf(d), '${_fileName(d)}.pdf'),
  );

  Future<void> _shareImage(DocDetail d) => _try('发图片', () async {
    final slip = await buildDocSlip(
      fonts: await loadPdfFonts(),
      shop: await loadPdfShop(_db),
      info: docPdfInfo(d, nowText()),
      lines: docTable(d),
    );
    await shareAsImages(slip, _fileName(d));
  });

  // ───────────── 更多 ─────────────

  Future<void> _more(DocDetail d) async {
    final type = d.doc.docType;
    final back = switch (type) {
      DocType.sale => DocType.saleReturn,
      DocType.purchase => DocType.purchaseReturn,
      _ => null,
    };
    final v = await choose<String>(
      context,
      title: d.doc.docNo,
      items: [
        if (type != DocType.adjust) ...const [
          Choice('edit', '改这张单'),
          Choice('copy', '照着再开一张'),
        ],
        if (back != null)
          Choice('return', back == DocType.saleReturn ? '客户退货' : '退给供应商'),
        const Choice('pdf', '发 PDF'),
        const Choice('void', '作废', side: '库存会恢复', warn: true),
      ],
    );
    if (v == null || !mounted) return;
    switch (v) {
      case 'edit':
        final r = await push<DocEdited>(context, OrderPage.edit(d));
        if (r == null || !mounted) return;
        toast(context, '改好了');
        await _afterSave(r.print, r.priceChanges);
      case 'copy':
        await push(
          context,
          OrderPage(
            type: type,
            lines: linesOf(d),
            customer: d.customer,
            supplier: d.supplier,
            note: d.doc.note,
          ),
        );
      case 'return':
        await push(
          context,
          OrderPage(
            type: back!,
            lines: linesOf(d),
            customer: d.customer,
            supplier: d.supplier,
            note: '原单 ${d.doc.docNo}',
          ),
        );
      case 'pdf':
        await _sharePdf(d);
      case 'void':
        await _void(d);
    }
  }

  Future<void> _void(DocDetail d) async {
    final ok = await ask(
      context,
      '作废这张单？',
      detail: '库存会恢复，报表里也不再算它。以后想找回来，在单据的搜索里选「作废」。',
      ok: '作废',
    );
    if (!ok || !mounted) return;
    await _db.voidDoc(d.doc.id);
    if (!mounted) return;
    final db = _db;
    toast(
      context,
      '作废了 ${d.doc.docNo}',
      action: '撤销',
      onAction: () => db.restoreDoc(d.doc.id),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<DocDetail?>(
    stream: _detail,
    builder: (context, snap) {
      final d = snap.data;
      if (d == null) {
        return Paper(
          header: const PageHeader(),
          child: snap.connectionState == ConnectionState.waiting
              ? const SizedBox.shrink()
              : const EmptyNote('找不到这张单'),
        );
      }
      final voided = d.doc.deleted;
      return Paper(
        header: PageHeader(
          actions: [if (!voided) TextTap('更多', onTap: () => _more(d))],
        ),
        bottom: BottomPanel(
          child: voided
              ? PaperButton(
                  '恢复这张单',
                  onTap: () async {
                    await _db.restoreDoc(d.doc.id);
                    if (context.mounted) toast(context, '恢复了，库存也跟着变了');
                  },
                )
              : ButtonRow([
                  PaperButton('打印', main: true, onTap: () => _print(d)),
                  PaperButton(
                    'Excel',
                    onTap: () => showExcelSheet(context, docTable(d)),
                  ),
                  PaperButton('发图片', onTap: () => _shareImage(d)),
                ]),
        ),
        child: _DocBody(d),
      );
    },
  );
}

class _DocBody extends StatelessWidget {
  const _DocBody(this.d);

  final DocDetail d;

  DocType get type => d.doc.docType;

  String get _title =>
      d.customer?.name ??
      d.supplier?.name ??
      switch (type) {
        DocType.sale || DocType.saleReturn => '散客',
        _ => type.plain,
      };

  String get _info {
    final made = d.doc.createdAt;
    String two(int n) => n.toString().padLeft(2, '0');
    // 补记以前的单，录入时间没有意义，只写日期
    final time = ymd(made) == d.doc.docDate
        ? ' ${two(made.hour)}:${two(made.minute)}'
        : '';
    return [
      '${dayText(d.doc.docDate)}$time',
      '${type.label} ${d.doc.docNo.split('-').last}',
      if (type == DocType.sale) profitText(d.profit),
      if (type == DocType.adjust) _adjustText,
    ].join('，');
  }

  String get _adjustText {
    final more = d.lines.where((l) => l.line.qty > 0).length;
    final less = d.lines.length - more;
    return [if (more > 0) '$more 种多了', if (less > 0) '$less 种少了'].join('，');
  }

  String get _effect => d.doc.deleted
      ? '已作废，不算库存'
      : switch (type) {
          DocType.sale || DocType.purchaseReturn => '已经从库存扣掉',
          DocType.purchase => '已经加进库存',
          DocType.saleReturn => '已经加回库存',
          DocType.adjust => '库存改成了实际的数',
        };

  String _lineNote(DocLineDetail l) {
    final p = l.product;
    final q = l.line.qty;
    if (type == DocType.adjust) {
      return '${q > 0 ? '多' : '少'} ${p.qty(q.abs())}，进价 ${formatYuan(l.line.unitPrice)}';
    }
    final boxed = p.cartonQty > 1 && q >= p.cartonQty;
    return '${p.qty(q)}${boxed ? '共 $q ${p.unitName}' : ''}，'
        '每${p.unitName} ${formatYuan(l.line.unitPrice)}';
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.only(top: 18, bottom: 24),
    children: [
      Gutter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_title, style: AppText.name),
            const SizedBox(height: 16),
            BigMoney(d.doc.totalAmount, key: const ValueKey('doc-total')),
            const SizedBox(height: 14),
            Text(_info, style: AppText.note),
            const SizedBox(height: 28),
            const Hairline.ink(),
          ],
        ),
      ),
      for (final l in d.lines)
        LineItem(
          title: l.product.name,
          value: formatYuanGrouped(l.line.amount).replaceFirst('-', '−'),
          note: _lineNote(l),
          noteColor: type == DocType.adjust && l.line.qty < 0
              ? AppColors.orange
              : null,
          side: l.line.expiryDate == null
              ? null
              : '${dayText(l.line.expiryDate!)} 到期',
          onTap: () => push(context, ProductPage(productId: l.product.id)),
        ),
      Gutter(
        top: 16,
        child: Row(
          children: [
            Expanded(
              child: Text(
                type == DocType.adjust
                    ? '一共 ${d.lines.length} 种'
                    : '一共 ${d.lines.length} 种 ${d.totalQty} 个',
                style: AppText.note,
              ),
            ),
            Text(
              _effect,
              style: AppText.note.copyWith(
                color: d.doc.deleted ? AppColors.orange : null,
              ),
            ),
          ],
        ),
      ),
      if ((d.doc.note ?? '').isNotEmpty)
        Gutter(top: 14, child: Text('备注：${d.doc.note}', style: AppText.note)),
    ],
  );
}
