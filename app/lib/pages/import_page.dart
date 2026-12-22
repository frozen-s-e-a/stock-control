import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../services/product_import.dart';
import '../ui/export_sheet.dart';
import '../ui/kit.dart';
import '../ui/sheets.dart';
import '../util/format.dart';

/// 导出现有的商品资料，改完可以再导入
Future<void> exportProducts(BuildContext context) async {
  final db = DbScope.of(context);
  final list = await db.watchProducts().first;
  final cats = await db.watchCategories().first;
  if (!context.mounted) return;
  if (list.isEmpty) {
    toast(context, '还没有商品');
    return;
  }
  await showExcelSheet(
    context,
    productsExportTable(list, {for (final c in cats) c.id: c.name}),
  );
}

/// 用 Excel 批量导入商品、导出商品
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
      dialogTitle: '选 Excel 文件',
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
        toast(context, '表头下面没有内容');
        return;
      }
      setState(() {
        _plan = plan;
        _fileName = f.name;
      });
    } on BusinessException catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      if (mounted) toast(context, '读不了这个文件：$e');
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
    final stockN = plan.items
        .where(
          (i) =>
              i.action == ImportAction.add ||
              (_updateExisting && i.action == ImportAction.update),
        )
        .where((i) => i.targetStock != null && i.targetStock != i.currentStock)
        .length;
    if (!await ask(
      context,
      '导入 $n 种商品？',
      detail: stockN > 0 ? '其中 $stockN 种的库存会改成表格里的数，单据里会多一张盘点单。' : null,
      ok: '导入',
      cancel: '再看看',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final r = await _db.applyImport(plan, updateExisting: _updateExisting);
      if (!mounted) return;
      toast(
        context,
        [
          if (r.added > 0) '新加 ${r.added} 种',
          if (r.updated > 0) '更新 ${r.updated} 种',
          if (r.stockChanged > 0) '改了 ${r.stockChanged} 种的库存',
        ].join('，'),
      );
      Navigator.pop(context);
    } on BusinessException catch (e) {
      if (mounted) toast(context, '没导入：${e.message}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    return AbsorbPointer(
      absorbing: _busy,
      child: Paper(
        header: PageHeader(
          actions: [if (plan != null) TextTap('换个文件', onTap: _pick)],
        ),
        bottom: BottomPanel(
          child: plan == null
              ? PaperButton(
                  _busy ? '正在读…' : '选 Excel 文件',
                  main: true,
                  onTap: _busy ? null : _pick,
                )
              : PaperButton(
                  _willImport == 0 ? '没有能导入的' : '导入 $_willImport 种',
                  key: const ValueKey('do-import'),
                  main: true,
                  onTap: _busy || _willImport == 0 ? null : _import,
                ),
        ),
        child: plan == null ? _intro() : _preview(plan),
      ),
    );
  }

  Widget _intro() => ListView(
    padding: const EdgeInsets.only(top: 8, bottom: 24),
    children: [
      const Gutter(
        bottom: 14,
        child: Text('用 Excel 录商品', style: AppText.title),
      ),
      Gutter(
        bottom: 18,
        child: Text(
          '先拿到模板，在电脑 Excel 或手机 WPS 里填好，再点下面选文件。\n'
          '条形码一样的算同一个商品，会更新它；没有条形码的看名称。空着的格子不会改动原来的。',
          style: AppText.note.copyWith(height: 1.6),
        ),
      ),
      const Gutter(child: Hairline()),
      LinkRow(
        title: '拿空模板',
        side: '新录商品用',
        onTap: () => showExcelSheet(context, productTemplateTable()),
      ),
      LinkRow(
        title: '导出现有商品',
        side: '改价、改资料用',
        divider: false,
        onTap: () => exportProducts(context),
      ),
    ],
  );

  Widget _preview(ImportPlan plan) {
    final add = plan.count(ImportAction.add);
    final update = plan.count(ImportAction.update);
    final bad = plan.count(ImportAction.error);
    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      children: [
        Gutter(child: Text(_fileName ?? '表格', style: AppText.name)),
        Gutter(
          top: 4,
          bottom: 14,
          child: Text.rich(
            TextSpan(
              text: [
                if (add > 0) '新的 $add 种',
                if (update > 0) '已经有的 $update 种',
              ].join('，'),
              children: [
                if (bad > 0)
                  TextSpan(
                    text: '${add + update > 0 ? '，' : ''}$bad 行有问题，不会导入',
                    style: const TextStyle(color: AppColors.orange),
                  ),
              ],
            ),
            style: AppText.note,
          ),
        ),
        const Gutter(child: Hairline.ink()),
        if (update > 0)
          LinkRow(
            title: '已经有的也按表格更新',
            trailing: Switch(
              value: _updateExisting,
              onChanged: (v) => setState(() => _updateExisting = v),
            ),
            onTap: () => setState(() => _updateExisting = !_updateExisting),
          ),
        for (final i in plan.items) _row(i),
      ],
    );
  }

  Widget _row(ImportItem item) {
    final r = item.row;
    final bad = item.action == ImportAction.error;
    final unit =
        r.unit ?? item.existing?.unitName ?? unitFromSpec(r.spec) ?? '个';
    final skip = item.action == ImportAction.update && !_updateExisting;
    return LineItem(
      title: r.name ?? '（没有名称）',
      value: r.salePrice == null ? null : formatYuan(r.salePrice!),
      note: bad
          ? r.errors.join('；')
          : [
              ?r.spec,
              if (item.targetStock != null)
                item.existing == null || item.targetStock == item.currentStock
                    ? '库存 ${qtyText(item.targetStock!, item.carton, unit)}'
                    : '库存 ${qtyText(item.currentStock, item.carton, unit)} → ${qtyText(item.targetStock!, item.carton, unit)}',
              ?r.barcode,
            ].join('，'),
      noteColor: bad ? AppColors.orange : null,
      noteLines: bad ? 6 : 2,
      side: bad
          ? '第 ${r.rowNo} 行'
          : skip
          ? '跳过'
          : item.action == ImportAction.add
          ? '新的'
          : '更新',
      sideColor: bad ? AppColors.orange : null,
    );
  }
}
