import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import 'scan_page.dart';

/// 新增或修改产品。[product] 为空时为新增。
class ProductEditPage extends StatefulWidget {
  const ProductEditPage({
    super.key,
    this.product,
    this.initialBarcode,
    this.initialCategoryId,
  });

  final Product? product;
  final String? initialBarcode;
  final String? initialCategoryId;

  @override
  State<ProductEditPage> createState() => _ProductEditPageState();
}

class _ProductEditPageState extends State<ProductEditPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _categories = _db.watchCategories();
  final _form = GlobalKey<FormState>();

  late final Product? _p = widget.product;
  late final _name = TextEditingController(text: _p?.name);
  late final _barcode = TextEditingController(
    text: _p?.barcode ?? widget.initialBarcode,
  );
  late final _spec = TextEditingController(text: _p?.spec);
  late final _weight = TextEditingController(
    text: _p?.weightG == null
        ? ''
        : formatWeight(_p!.weightG!).replaceAll('g', ''),
  );
  late final _carton = TextEditingController(
    text: (_p?.cartonQty ?? 1) > 1 ? '${_p!.cartonQty}' : '',
  );
  late final _purchasePrice = TextEditingController(
    text: yuanForInput(_p?.purchasePrice ?? 0),
  );
  late final _salePrice = TextEditingController(
    text: yuanForInput(_p?.salePrice ?? 0),
  );
  late final _warning = TextEditingController(
    text: _p?.stockWarning?.toString() ?? '',
  );
  late final _note = TextEditingController(text: _p?.note);
  late final _shelfLife = TextEditingController(
    text: _p?.shelfLifeMonths?.toString() ?? '',
  );
  late String? _categoryId = _p?.categoryId ?? widget.initialCategoryId;
  late bool _active = _p?.active ?? true;
  bool _saving = false;

  bool get _isNew => _p == null;

  @override
  void dispose() {
    for (final c in [
      _name, _barcode, _spec, _weight, _carton, //
      _purchasePrice, _salePrice, _warning, _note, _shelfLife,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code != null) _barcode.text = code;
  }

  String? _text(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) {
      showMessage(context, '请检查标红的项目');
      return;
    }
    setState(() => _saving = true);
    final weight = _text(_weight);
    final warning = _text(_warning);
    final shelfLife = _text(_shelfLife);
    final data = ProductsCompanion(
      name: Value(_name.text.trim()),
      categoryId: Value(_categoryId),
      barcode: Value(_text(_barcode)),
      spec: Value(_text(_spec)),
      weightG: Value(weight == null ? null : double.parse(weight)),
      cartonQty: Value(int.tryParse(_carton.text.trim()) ?? 1),
      purchasePrice: Value(parseYuan(_purchasePrice.text)!),
      salePrice: Value(parseYuan(_salePrice.text)!),
      stockWarning: Value(warning == null ? null : int.parse(warning)),
      shelfLifeMonths: Value(shelfLife == null ? null : int.parse(shelfLife)),
      active: Value(_active),
      note: Value(_text(_note)),
    );
    final ok = await runGuarded(
      context,
      () => _db.saveProduct(data, id: _p?.id),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      showMessage(context, _isNew ? '已新增「${_name.text.trim()}」' : '已保存');
      Navigator.of(context).pop();
    }
  }

  Future<void> _delete() async {
    final ok = await confirm(context, '删除产品「${_p!.name}」？');
    if (!ok || !mounted) return;
    if (await runGuarded(context, () => _db.deleteProduct(_p.id)) && mounted) {
      showMessage(context, '已删除「${_p.name}」');
      Navigator.of(context).pop();
    }
  }

  static String? _validateYuan(String? v) =>
      parseYuan(v ?? '') == null ? '请输入金额，最多两位小数' : null;

  static String? _validateInt(String? v, {int min = 0}) {
    final s = v?.trim() ?? '';
    if (s.isEmpty) return null;
    final n = int.tryParse(s);
    return n == null || n < min ? '请输入不小于 $min 的整数' : null;
  }

  static String? _validateWeight(String? v) {
    final s = v?.trim() ?? '';
    if (s.isEmpty) return null;
    final n = double.tryParse(s);
    return n == null || n < 0 ? '请输入数字' : null;
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 14);
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final decimal = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    const money = TextInputType.numberWithOptions(decimal: true);
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? '新增商品' : '编辑商品'),
        actions: [
          TextButton(
            key: const ValueKey('save-top'),
            onPressed: _saving ? null : _save,
            child: const Text('保存'),
          ),
          if (!_isNew)
            IconButton(
              tooltip: '删除',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
        ],
      ),
      body: Form(
        key: _form,
        // 用 SingleChildScrollView 而不是 ListView：所有输入框常驻，
        // 滚出屏幕的输入框也会参与校验。
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_isNew) ...[_StockInfo(product: _p!), gap],
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: '产品名称 *'),
                textInputAction: TextInputAction.next,
                validator: (v) => (v ?? '').trim().isEmpty ? '请输入产品名称' : null,
              ),
              gap,
              StreamBuilder<List<Category>>(
                stream: _categories,
                builder: (context, snap) {
                  final cats = snap.data ?? const <Category>[];
                  final value = cats.any((c) => c.id == _categoryId)
                      ? _categoryId
                      : null;
                  return DropdownButtonFormField<String?>(
                    key: ValueKey('category-$value-${cats.length}'),
                    initialValue: value,
                    decoration: const InputDecoration(labelText: '分类'),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('未分类')),
                      for (final c in cats)
                        DropdownMenuItem(value: c.id, child: Text(c.name)),
                    ],
                    onChanged: (v) => _categoryId = v,
                  );
                },
              ),
              gap,
              TextFormField(
                controller: _barcode,
                decoration: InputDecoration(
                  labelText: '条形码',
                  suffixIcon: IconButton(
                    tooltip: '扫码',
                    icon: const Icon(Icons.qr_code_scanner),
                    onPressed: _scan,
                  ),
                ),
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
              ),
              gap,
              TextFormField(
                controller: _spec,
                decoration: const InputDecoration(
                  labelText: '规格',
                  hintText: '如：60粒/瓶',
                ),
                textInputAction: TextInputAction.next,
              ),
              gap,
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _weight,
                      decoration: const InputDecoration(
                        labelText: '克重',
                        suffixText: 'g',
                      ),
                      keyboardType: money,
                      inputFormatters: decimal,
                      validator: _validateWeight,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _carton,
                      decoration: const InputDecoration(
                        labelText: '箱规',
                        suffixText: '个/箱',
                        hintText: '1',
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: digits,
                      validator: (v) => _validateInt(v, min: 1),
                    ),
                  ),
                ],
              ),
              gap,
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _purchasePrice,
                      decoration: const InputDecoration(
                        labelText: '进价',
                        prefixText: '¥ ',
                      ),
                      keyboardType: money,
                      inputFormatters: decimal,
                      validator: _validateYuan,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _salePrice,
                      decoration: const InputDecoration(
                        labelText: '售价',
                        prefixText: '¥ ',
                      ),
                      keyboardType: money,
                      inputFormatters: decimal,
                      validator: _validateYuan,
                    ),
                  ),
                ],
              ),
              ListenableBuilder(
                listenable: Listenable.merge([_purchasePrice, _salePrice]),
                builder: (context, _) {
                  final buy = parseYuan(_purchasePrice.text);
                  final sell = parseYuan(_salePrice.text);
                  if (buy == null || sell == null || sell == 0) {
                    return const SizedBox.shrink();
                  }
                  final profit = sell - buy;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text(
                      '每个毛利 ¥${formatYuan(profit)}'
                      '（毛利率 ${(profit * 100 / sell).toStringAsFixed(1)}%）',
                      style: TextStyle(
                        fontSize: 13,
                        color: profit < 0 ? AppColors.danger : AppColors.ok,
                      ),
                    ),
                  );
                },
              ),
              gap,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _warning,
                      decoration: const InputDecoration(
                        labelText: '库存预警',
                        suffixText: '个',
                        helperText: '低于这个数标红',
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: digits,
                      validator: _validateInt,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _shelfLife,
                      decoration: const InputDecoration(
                        labelText: '保质期',
                        suffixText: '个月',
                        helperText: '用来算到期日',
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: digits,
                      validator: (v) => _validateInt(v, min: 1),
                    ),
                  ),
                ],
              ),
              gap,
              TextFormField(
                controller: _note,
                decoration: const InputDecoration(labelText: '备注'),
                maxLines: 2,
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('在售'),
                subtitle: const Text('停用后开单时不再显示，历史记录保留'),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 当前库存（只读）：库存由单据自动计算
class _StockInfo extends StatefulWidget {
  const _StockInfo({required this.product});

  final Product product;

  @override
  State<_StockInfo> createState() => _StockInfoState();
}

class _StockInfoState extends State<_StockInfo> {
  late final Future<int> _stock = DbScope.of(context)
      .productStock(widget.product.id);

  @override
  Widget build(BuildContext context) => FutureBuilder<int>(
    future: _stock,
    builder: (context, snap) {
      final q = snap.data;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Text('当前库存 ', style: TextStyle(color: AppColors.primaryInk)),
            Text(
              q == null ? '…' : formatQty(q, widget.product.cartonQty),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.primaryInk,
                fontFeatures: tabular,
              ),
            ),
            const Spacer(),
            const Flexible(
              flex: 3,
              child: Text(
                '由单据自动计算，数量不对请盘点',
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ),
          ],
        ),
      );
    },
  );
}
