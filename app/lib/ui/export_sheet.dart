import 'package:material_ui/material_ui.dart';

import '../data/db_scope.dart';
import '../export/report_table.dart';
import '../services/export_service.dart';
import 'sheets.dart';

/// 导出 Excel：发给别人，或存到手机
Future<void> showExcelSheet(BuildContext context, ReportTable table) async {
  final v = await choose<String>(
    context,
    title: '${table.title} Excel',
    items: const [
      Choice('share', '发给别人', side: '微信、QQ、邮件'),
      Choice('save', '存到手机', side: '自己选文件夹'),
    ],
  );
  if (v == null || !context.mounted) return;
  await _run(context, table, v);
}

/// 报表的「导出」：打印，或 Excel
Future<void> showExportSheet(BuildContext context, ReportTable? table) async {
  if (table == null) {
    toast(context, '数据还没算好，等一下再点');
    return;
  }
  final v = await choose<String>(
    context,
    title: table.title,
    items: const [
      Choice('print', '打印', side: 'A4'),
      Choice('share', 'Excel，发给别人', side: '微信、QQ、邮件'),
      Choice('save', 'Excel，存到手机', side: '自己选文件夹'),
    ],
  );
  if (v == null || !context.mounted) return;
  await _run(context, table, v);
}

Future<void> _run(BuildContext context, ReportTable t, String how) async {
  try {
    switch (how) {
      case 'print':
        await printPdf(await reportPdf(DbScope.of(context), t), t.safeFileName);
      case 'share':
        await shareExcel(t);
      case 'save':
        if (await saveExcel(t) && context.mounted) toast(context, '存好了');
    }
  } catch (e) {
    if (context.mounted) toast(context, '没导出来：$e');
  }
}
