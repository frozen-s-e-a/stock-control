import 'package:material_ui/material_ui.dart';

import '../../export/report_table.dart';
import '../../ui/export_sheet.dart';
import '../../ui/kit.dart';

/// 报表都长一个样：一句标题、一个大数字、一句说明，下面是筛选和明细。
class ReportFrame extends StatelessWidget {
  const ReportFrame({
    super.key,
    required this.title,
    required this.number,
    this.sub,
    this.controls = const [],
    required this.rows,
    required this.table,
    this.loadTable,
  });

  final String title;

  /// [BigMoney] 或 [BigCount]
  final Widget number;
  final String? sub;

  /// 时间段、标签页
  final List<Widget> controls;
  final List<Widget> rows;

  /// 点「导出」时用的表格；数据还没到时为 null
  final ReportTable? table;

  /// 要另外查一次才有的表格
  final Future<ReportTable> Function()? loadTable;

  @override
  Widget build(BuildContext context) => Paper(
    header: PageHeader(
      actions: [
        TextTap(
          '导出',
          onTap: () async {
            final t = loadTable == null ? table : await loadTable!();
            if (context.mounted) await showExportSheet(context, t);
          },
        ),
      ],
    ),
    child: ListView(
      padding: EdgeInsets.only(
        top: 18,
        bottom: 24 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      children: [
        Gutter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: AppText.body),
              const SizedBox(height: 12),
              number,
              if (sub != null) ...[
                const SizedBox(height: 14),
                Text(sub!, style: AppText.note),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        ...controls,
        ...rows,
      ],
    ),
  );
}
