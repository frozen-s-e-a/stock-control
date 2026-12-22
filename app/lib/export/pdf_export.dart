import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../util/format.dart';
import 'report_table.dart';

/// PDF 用的字体：数字和字母用 Roboto，中文用 Droid Sans Fallback。
class PdfFonts {
  PdfFonts({
    required ByteData regular,
    required ByteData bold,
    required ByteData cjk,
  }) : regular = pw.Font.ttf(regular),
       bold = pw.Font.ttf(bold),
       cjk = pw.Font.ttf(cjk);

  final pw.Font regular;
  final pw.Font bold;
  final pw.Font cjk;

  pw.ThemeData get theme =>
      pw.ThemeData.withFont(base: regular, bold: bold, fontFallback: [cjk]);
}

/// 打印抬头里的店铺信息
class PdfShop {
  const PdfShop({this.name, this.phone, this.address});

  final String? name;
  final String? phone;
  final String? address;
}

/// 单据打印需要的额外信息
class PdfDocInfo {
  const PdfDocInfo({
    required this.title,
    required this.docNo,
    required this.date,
    this.partnerLabel,
    this.partnerName,
    this.partnerPhone,
    this.partnerAddress,
    this.note,
    required this.totalAmount,
    required this.printedAt,
    this.showSignatures = true,
  });

  final String title;
  final String docNo;
  final String date;

  /// 「客户」或「供应商」
  final String? partnerLabel;
  final String? partnerName;
  final String? partnerPhone;
  final String? partnerAddress;
  final String? note;

  /// 合计金额（分），用于金额大写
  final int totalAmount;
  final String printedAt;
  final bool showSignatures;
}

const _ink = PdfColor.fromInt(0xFF17212B);
const _muted = PdfColor.fromInt(0xFF56616C);
const _headBg = PdfColor.fromInt(0xFFEEF1F3);

String _cellText(Object? v, CellKind kind) {
  if (v == null) return '';
  if (v is int && kind == CellKind.money) return formatYuanGrouped(v);
  return v.toString();
}

pw.Widget _table(ReportTable t, {double fontSize = 10}) {
  pw.Widget cell(Object? v, int c, {bool head = false, bool foot = false}) {
    final col = t.columns[c];
    final text = head ? col.title : _cellText(v, col.kind);
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      child: pw.Text(
        text,
        textAlign: col.alignRight && !head
            ? pw.TextAlign.right
            : (head && col.alignRight ? pw.TextAlign.right : pw.TextAlign.left),
        style: pw.TextStyle(
          fontSize: fontSize,
          color: _ink,
          fontWeight: head || foot ? pw.FontWeight.bold : null,
        ),
      ),
    );
  }

  return pw.Table(
    border: pw.TableBorder.all(color: _ink, width: 0.6),
    columnWidths: {
      for (var c = 0; c < t.columns.length; c++)
        c: pw.FlexColumnWidth(t.columns[c].flex.toDouble()),
    },
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: _headBg),
        children: [
          for (var c = 0; c < t.columns.length; c++) cell(null, c, head: true),
        ],
      ),
      for (final row in t.rows)
        pw.TableRow(
          children: [
            for (var c = 0; c < t.columns.length; c++)
              cell(c < row.length ? row[c] : null, c),
          ],
        ),
      if (t.footer != null)
        pw.TableRow(
          children: [
            for (var c = 0; c < t.columns.length; c++)
              cell(c < t.footer!.length ? t.footer![c] : null, c, foot: true),
          ],
        ),
    ],
  );
}

pw.Widget _shopHeader(PdfShop shop) {
  final contact = [
    if (shop.phone != null) '电话：${shop.phone}',
    if (shop.address != null) '地址：${shop.address}',
  ].join('　');
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.center,
    children: [
      pw.SizedBox(width: double.infinity),
      if (shop.name != null)
        pw.Text(
          shop.name!,
          style: const pw.TextStyle(fontSize: 16, color: _ink),
        ),
      if (contact.isNotEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 3),
          child: pw.Text(
            contact,
            style: const pw.TextStyle(fontSize: 9, color: _muted),
          ),
        ),
    ],
  );
}

pw.Widget _footer(pw.Context ctx, String printedAt) => pw.Row(
  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
  children: [
    pw.Text(
      '打印时间：$printedAt',
      style: const pw.TextStyle(fontSize: 8, color: _muted),
    ),
    pw.Text(
      '第 ${ctx.pageNumber} 页 / 共 ${ctx.pagesCount} 页',
      style: const pw.TextStyle(fontSize: 8, color: _muted),
    ),
  ],
);

/// 单据正文：店名、标题、客户、明细、合计、签字
List<pw.Widget> _docBody(PdfShop shop, PdfDocInfo info, ReportTable lines) {
  final label = info.partnerLabel ?? '客户';
  pw.Widget field(String text) =>
      pw.Text(text, style: const pw.TextStyle(fontSize: 10.5, color: _ink));
  return [
    _shopHeader(shop),
    pw.SizedBox(height: 8),
    pw.Center(
      child: pw.Text(
        info.title.split('').join(' '),
        style: pw.TextStyle(
          fontSize: 20,
          color: _ink,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
    ),
    pw.SizedBox(height: 14),
    pw.Row(
      children: [
        pw.Expanded(
          child: field(
            info.partnerName == null ? '' : '$label：${info.partnerName}',
          ),
        ),
        pw.Expanded(child: field('日期：${info.date}')),
        pw.Expanded(child: field('单号：${info.docNo}')),
      ],
    ),
    if (info.partnerPhone != null || info.partnerAddress != null)
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 5),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: field(
                info.partnerPhone == null ? '' : '电话：${info.partnerPhone}',
              ),
            ),
            pw.Expanded(
              flex: 2,
              child: field(
                info.partnerAddress == null ? '' : '地址：${info.partnerAddress}',
              ),
            ),
          ],
        ),
      ),
    pw.SizedBox(height: 10),
    _table(lines),
    pw.SizedBox(height: 10),
    pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        field('金额大写：${rmbUpper(info.totalAmount)}'),
        field('小写：¥${formatYuanGrouped(info.totalAmount)}'),
      ],
    ),
    pw.SizedBox(height: 6),
    field('备注：${info.note ?? ''}'),
    if (info.showSignatures) ...[
      pw.SizedBox(height: 36),
      pw.Row(
        children: [
          for (final s in ['制单人：', '送货人：', '收货人签字：'])
            pw.Expanded(
              child: pw.Container(
                margin: const pw.EdgeInsets.only(right: 16),
                padding: const pw.EdgeInsets.only(bottom: 4),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    bottom: pw.BorderSide(color: _ink, width: 0.6),
                  ),
                ),
                child: field(s),
              ),
            ),
        ],
      ),
    ],
  ];
}

/// 单据（销售单、进货单等）A4 打印
Future<Uint8List> buildDocPdf({
  required PdfFonts fonts,
  required PdfShop shop,
  required PdfDocInfo info,
  required ReportTable lines,
}) {
  final doc = pw.Document(theme: fonts.theme, title: info.title);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(40, 40, 40, 32),
      footer: (ctx) => _footer(ctx, info.printedAt),
      build: (ctx) => _docBody(shop, info, lines),
    ),
  );
  return doc.save();
}

/// 发图片用：和打印的一样，只是纸的高度跟着内容走，下面不留大片空白
Future<Uint8List> buildDocSlip({
  required PdfFonts fonts,
  required PdfShop shop,
  required PdfDocInfo info,
  required ReportTable lines,
}) {
  final doc = pw.Document(theme: fonts.theme, title: info.title);
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat(
        PdfPageFormat.a4.width,
        double.infinity,
        marginAll: 36,
      ),
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        mainAxisSize: pw.MainAxisSize.min,
        children: _docBody(shop, info, lines),
      ),
    ),
  );
  return doc.save();
}

/// 报表 A4 打印（自动分页，表头每页重复）
Future<Uint8List> buildTablePdf({
  required PdfFonts fonts,
  required PdfShop shop,
  required ReportTable table,
  required String printedAt,
}) {
  final doc = pw.Document(theme: fonts.theme, title: table.title);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(40, 40, 40, 32),
      footer: (ctx) => _footer(ctx, printedAt),
      build: (ctx) => [
        _shopHeader(shop),
        pw.SizedBox(height: 8),
        pw.Center(
          child: pw.Text(
            table.title,
            style: pw.TextStyle(
              fontSize: 18,
              color: _ink,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ),
        pw.SizedBox(height: 6),
        for (final line in table.subtitle)
          pw.Center(
            child: pw.Text(
              line,
              style: const pw.TextStyle(fontSize: 10, color: _muted),
            ),
          ),
        pw.SizedBox(height: 10),
        _table(table),
      ],
    ),
  );
  return doc.save();
}
