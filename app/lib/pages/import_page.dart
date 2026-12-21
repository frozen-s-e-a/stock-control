import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../services/product_import.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import '../widgets/export_actions.dart';

/// 导出现有商品资料（改完可以再导入）
Future<void> exportProducts(BuildContext context) async {
  final db = DbScope.of(context);
  final list = await db.watchProducts().first;
  final cats = await db.watchCategories().first;
  if (!context.mounted) return;
  if (list.isEmpty) {
    showMessage(context, '还没有商品');
    return;
  }
  await showExcelActions(
    context,
    productsExportTable(list, {for (final c in cats) c.id: c.name}),
  );
}

/// 从 Excel 批量导入商品
class ImportProductsPage extends StatefulWidget {
  const ImportProductsPage({super.key, this.initialPlan, this.fileName});

  /// 测试用：直接给出导入计划
  final ImportPlan? initialPlan;
  final String? fileName;

  @override
  State<ImportProductsPage> createState() => _ImportProductsPageState();
}

class _ImportProductsPageState extends State<ImportProductsPage> {
  late final AppDatabase _db = DbScope.of(context);
  late ImportPlan? _plan = widget.initialPlan;
  late String? _fileName = widget.fileName;
  bool _updateExisting = true;
  bool _busy = false;

  Future<void> _pick() async {
    final f = await FilePicker.pickFile(
      dialogTitle: '选择 Excel 文件',
      type: FileType.custom,
      allowedExtensions: const ['xlsx'],
    );
    if (f == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final rows = readXlsxRows(await f.xFile.readAsBytes());
      final plan = await _db.planImport(parseProductRows(rows));
      if (!mounted) return;
      if (plan.items.isEmpty) {
        showMessage(context, '表头下面没有数据');
      }
      setState(() {
        _plan = plan;
        _fileName = f.name;
      });
    } on BusinessException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (e) {
      if (mounted) showMessage(context, '读取失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int get _willImport {
    final p = _plan;
    if (p == null) return 0;
    return p.count(ImportAction.add) +
        (_updateExisting ? p.count(ImportAction.update) : 0);
  }

  Future<void> _import() async {
    final plan = _plan!;
    final n = _willImport;
    if (n == 0) {
      showMessage(context, '没有可以导入的商品');
      return;
    }
    final stockN = plan.items
        .where(
          (i) =>
              i.action == ImportAction.add ||
              (_updateExisting && i.action == ImportAction.update),
        )
        .where((i) => i.targetStock != null && i.targetStock != i.currentStock)
        .length;
    if (!await confirm(
      context,
      '导入 $n 种商品'
      '${stockN > 0 ? '，并把其中 $stockN 种的库存调成表格里的数（生成一张盘点调整单）' : ''}。'
      '\n确定吗？',
      okText: '导入',
    )) {
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await _db.applyImport(plan, updateExisting: _updateExisting);
      if (!mounted) return;
      showMessage(
        context,
        '新增 ${r.added} 种，更新 ${r.updated} 种'
        '${r.stockChanged > 0 ? '，调整库存 ${r.stockChanged} 种' : ''}',
      );
      Navigator.pop(context);
    } on BusinessException catch (e) {
      if (mounted) showMessage(context, '导入失败：${e.message}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    return Scaffold(
      appBar: AppBar(title: const Text('Excel 导入商品')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            if (_busy) const LinearProgressIndicator(),
            SectionCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '1. 下载模板，或导出现有商品\n'
                    '2. 在电脑 Excel 或手机 WPS 里填好，第一行是表头\n'
                    '3. 选择填好的文件，确认后导入',
                    style: TextStyle(height: 1.6),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '条形码相同（没有条形码时名称相同）的算同一个商品，会更新它的资料。'
                    '表格里空着的格子不会改动原来的内容。',
                    style: TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: pillButton(AppColors.primary, outlined: true),
                          onPressed: () =>
                              showExcelActions(context, productTemplateTable()),
                          child: const Text('下载模板'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          style: pillButton(AppColors.primary, outlined: true),
                          onPressed: () => exportProducts(context),
                          child: const Text('导出现有商品'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: pillButton(AppColors.primary),
                    onPressed: _pick,
                    icon: const Icon(Icons.upload_file),
                    label: Text(plan == null ? '选择 Excel 文件' : '重新选择文件'),
                  ),
                ],
              ),
            ),
            if (plan != null) ...[
              GroupLabel(_fileName ?? '导入预览'),
              Row(
                children: [
                  Expanded(
                    child: StatTile(
                      label: '新增',
                      value: '${plan.count(ImportAction.add)} 种',
                      color: AppColors.ok,
                    ),
                  ),
                  Expanded(
                    child: StatTile(
                      label: '已有（更新）',
                      value: '${plan.count(ImportAction.update)} 种',
                      color: AppColors.primaryInk,
                    ),
                  ),
                  Expanded(
                    child: StatTile(
                      label: '有问题',
                      value: '${plan.count(ImportAction.error)} 行',
                      color: AppColors.danger,
                    ),
                  ),
                ],
              ),
              if (plan.count(ImportAction.update) > 0)
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  title: const Text('已有的商品用表格内容更新'),
                  subtitle: Text(_updateExisting ? '会更新' : '跳过已有商品，只新增'),
                  value: _updateExisting,
                  onChanged: (v) => setState(() => _updateExisting = v),
                ),
              if (plan.hasStock)
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 4, 4, 8),
                  child: Text(
                    '表格里有「库存」列：填了库存的商品，导入后库存会调成表格里的数'
                    '（生成一张盘点调整单，可以在单据里查到）。',
                    style: TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                ),
              SectionCard(
                child: Column(
                  children: [
                    for (final item in plan.items) _ItemRow(item: item),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: plan == null
          ? null
          : BottomBar(
              child: FilledButton(
                key: const ValueKey('do-import'),
                style: pillButton(AppColors.primary),
                onPressed: _busy || _willImport == 0 ? null : _import,
                child: Text('导入 $_willImport 种商品'),
              ),
            ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item});

  final ImportItem item;

  @override
  Widget build(BuildContext context) {
    final r = item.row;
    final (label, color, bg) = switch (item.action) {
      ImportAction.add => ('新增', AppColors.ok, AppColors.okSoft),
      ImportAction.update => (
        '更新',
        AppColors.primaryInk,
        AppColors.primarySoft,
      ),
      ImportAction.error => ('有问题', AppColors.danger, AppColors.dangerSoft),
    };
    final details = [
      ?r.barcode,
      ?r.spec,
      if (r.salePrice != null) '售价 ${formatYuan(r.salePrice!)}',
      if (item.targetStock != null)
        item.existing == null
            ? '库存 ${formatQty(item.targetStock!, item.carton)}'
            : '库存 ${formatQty(item.currentStock, item.carton)} → '
                  '${formatQty(item.targetStock!, item.carton)}',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 36,
            child: Text(
              '${r.rowNo}',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.name ?? '（没有名称）', style: const TextStyle(fontSize: 15)),
                if (details.isNotEmpty)
                  Text(
                    details,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                      fontFeatures: tabular,
                    ),
                  ),
                for (final e in r.errors)
                  Text(
                    e,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.danger,
                    ),
                  ),
              ],
            ),
          ),
          Pill(label, color: color, bg: bg),
        ],
      ),
    );
  }
}
