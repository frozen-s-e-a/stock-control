import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../data/database.dart';
import '../data/settings_store.dart';
import '../export/excel_export.dart';
import '../export/pdf_export.dart';
import '../export/report_table.dart';

PdfFonts? _fonts;

Future<PdfFonts> loadPdfFonts() async {
  return _fonts ??= PdfFonts(
    regular: await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
    bold: await rootBundle.load('assets/fonts/Roboto-Bold.ttf'),
    cjk: await rootBundle.load('assets/fonts/DroidSansFallbackFull.ttf'),
  );
}

Future<PdfShop> loadPdfShop(AppDatabase db) async {
  final s = await db.getShopInfo();
  return PdfShop(name: s.name, phone: s.phone, address: s.address);
}

String nowText() {
  final n = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${n.year}-${two(n.month)}-${two(n.day)} ${two(n.hour)}:${two(n.minute)}';
}

/// 写到临时目录，返回文件
Future<File> writeTemp(String fileName, List<int> bytes) async {
  final dir = await getTemporaryDirectory();
  final f = File(p.join(dir.path, fileName));
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

/// 通过系统分享发送文件（微信、QQ、邮件等）。用户没选发给谁就关掉时返回 false。
Future<bool> shareFile(File file, {String? text}) async {
  final r = await SharePlus.instance.share(
    ShareParams(files: [XFile(file.path)], text: text),
  );
  return r.status != ShareResultStatus.dismissed;
}

/// 把 PDF 的每一页转成图片，一起分享出去
Future<void> shareAsImages(Uint8List pdf, String name) async {
  final files = <XFile>[];
  await for (final page in Printing.raster(pdf, dpi: 200)) {
    final n = files.isEmpty ? '' : '_${files.length + 1}';
    final f = await writeTemp('$name$n.png', await page.toPng());
    files.add(XFile(f.path, mimeType: 'image/png'));
  }
  await SharePlus.instance.share(ShareParams(files: files));
}

/// 让用户选择保存位置，返回是否保存成功
Future<bool> saveToDevice(String fileName, Uint8List bytes) async {
  final uri = await FilePicker.saveFile(fileName: fileName, bytes: bytes);
  return uri != null;
}

Future<void> shareExcel(ReportTable t) async {
  final f = await writeTemp('${t.safeFileName}.xlsx', buildExcel(t));
  await shareFile(f);
}

Future<bool> saveExcel(ReportTable t) =>
    saveToDevice('${t.safeFileName}.xlsx', Uint8List.fromList(buildExcel(t)));

/// 打开安卓系统打印（选择打印机，或另存为 PDF）
Future<void> printPdf(Uint8List bytes, String name) =>
    Printing.layoutPdf(onLayout: (_) async => bytes, name: name);

Future<void> sharePdf(Uint8List bytes, String fileName) =>
    Printing.sharePdf(bytes: bytes, filename: fileName);

Future<Uint8List> reportPdf(AppDatabase db, ReportTable t) async =>
    buildTablePdf(
      fonts: await loadPdfFonts(),
      shop: await loadPdfShop(db),
      table: t,
      printedAt: nowText(),
    );
