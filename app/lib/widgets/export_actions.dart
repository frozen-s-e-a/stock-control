import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../export/report_table.dart';
import '../services/export_service.dart';
import 'dialogs.dart';

/// 导出 Excel：选择「发给别人」或「保存到手机」
Future<void> showExcelActions(BuildContext context, ReportTable table) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              '导出 Excel：${table.safeFileName}.xlsx',
              style: const TextStyle(fontSize: 14),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.share_outlined),
            title: const Text('发送到微信 / QQ / 邮件'),
            onTap: () => Navigator.pop(context, 'share'),
          ),
          ListTile(
            leading: const Icon(Icons.save_alt),
            title: const Text('保存到手机'),
            subtitle: const Text('选择保存位置，如「下载」文件夹'),
            onTap: () => Navigator.pop(context, 'save'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  try {
    if (choice == 'share') {
      await shareExcel(table);
    } else if (await saveExcel(table) && context.mounted) {
      showMessage(context, '已保存');
    }
  } catch (e) {
    if (context.mounted) showMessage(context, '导出失败：$e');
  }
}

/// 打印报表（A4）
Future<void> printReport(
  BuildContext context,
  AppDatabase db,
  ReportTable table,
) async {
  try {
    await printPdf(await reportPdf(db, table), table.safeFileName);
  } catch (e) {
    if (context.mounted) showMessage(context, '打印失败：$e');
  }
}
