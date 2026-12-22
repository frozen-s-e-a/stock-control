import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../ui/kit.dart';
import '../ui/sheets.dart';
import '../util/format.dart';
import 'category_page.dart';
import 'scan_page.dart';

/// 新建商品，或改商品资料。保存后返回商品。
class ProductEditPage extends StatefulWidget {
  const ProductEditPage({
    super.key,
    this.product,
    this.initialName,
    this.initialBarcode,
    this.initialCategoryId,
  });

  final Product? product;
  final String? initialName;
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
  late final _name = TextEditingController(
    text: _p?.name ?? widget.initialName,
  );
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
  late final _cartonCode = TextEditingController(text: _p?.cartonBarcode);
  late final _buy = TextEditingController(
    text: yuanForInput(_p?.purchasePrice ?? 0),
  );
  late final _sell = TextEditingController(
    text: yuanForInput(_p?.salePrice ?? 0),
  );
  late final _warning = TextEditingController(
    text: _p?.stockWarning?.toString() ?? '',
  );
  late final _shelfLife = TextEditingController(
    text: _p?.shelfLifeMonths?.toString() ?? '',
  );
  late final _note = TextEditingController(text: _p?.note);

  /// 新建时顺手填现在有多少
  final _stock = TextEditingController();
  late String? _categoryId = _p?.categoryId ?? widget.initialCategoryId;
  late String? _unit = _p?.unit;
  late bool _active = _p?.active ?? true;
  bool _saving = false;
  bool _closing = false;

  /// 打开时的样子，离开时看有没有动过
  String _original = '';

  bool get _isNew => _p == null;

  List<TextEditingController> get _all => [
    _name, _barcode, _spec, _weight, _carton, _cartonCode, //
    _buy, _sell, _warning, _shelfLife, _note, _stock,
  ];

  /// 单位：选过用选的，没选从规格里猜
  String get _unitName => _unit ?? unitFromSpec(_spec.text) ?? '个';

  String _fingerprint() => [
    for (final c in _all) c.text.trim(),
    _categoryId,
    _unit,
    _active,
  ].join('|');

  @override
  void initState() {
    super.initState();
    _original = _fingerprint();
  }

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  int? _int(TextEditingController c) => int.tryParse(c.text.trim());

  Future<void> _scanInto(TextEditingController c) async {
    final code = await scanOnce(context);
    if (code != null && mounted) setState(() => c.text = code);
  }

  Future<void> _pickUnit() async {
    const common = ['个', '瓶', '盒', '袋', '包', '支', '罐', '桶', '条', '提', '件'];
    final v = await choose<String>(
      context,
      title: '按什么算',
      selected: _unitName,
      items: [for (final u in common) Choice(u, u), const Choice('', '别的')],
    );
    if (v == null || !mounted) return;
    if (v.isNotEmpty) {
      setState(() => _unit = v);
      return;
    }
    final typed = await promptText(context, title: '单位', initial: _unit ?? '');
    if (typed != null) setState(() => _unit = typed);
  }

  Future<void> _pickCategory(List<Category> cats) async {
    const none = '-', add = '+';
    final v = await choose<String>(
      context,
      title: '分类',
      selected: _categoryId ?? none,
      items: [
        for (final c in cats) Choice(c.id, c.name),
        const Choice(none, '不分类'),
        const Choice(add, '新建分类'),
      ],
    );
    if (v == null || !mounted) return;
    if (v != add) {
      setState(() => _categoryId = v == none ? null : v);
      return;
    }
    final id = await addCategory(context);
    if (id != null) setState(() => _categoryId = id);
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) {
      toast(context, '有几项填得不对，看橙色的字');
      return;
    }
    setState(() => _saving = true);
    final weight = _text(_weight);
    final data = ProductsCompanion(
      name: Value(_name.text.trim()),
      categoryId: Value(_categoryId),
      barcode: Value(_text(_barcode)),
      spec: Value(_text(_spec)),
      unit: Value(_unit),
      weightG: Value(weight == null ? null : double.parse(weight)),
      cartonQty: Value(_int(_carton) ?? 1),
      cartonBarcode: Value(
        (_int(_carton) ?? 1) > 1 ? _text(_cartonCode) : null,
      ),
      purchasePrice: Value(parseYuan(_buy.text)!),
      salePrice: Value(parseYuan(_sell.text)!),
      stockWarning: Value(_int(_warning)),
      shelfLifeMonths: Value(_int(_shelfLife)),
      active: Value(_active),
      note: Value(_text(_note)),
    );
    Product? saved;
    final ok = await runGuarded(context, () async {
      final id = await _db.saveProduct(data, id: _p?.id);
      final stock = _isNew ? (_int(_stock) ?? 0) : 0;
      if (stock > 0) {
        await _db.createDoc(
          type: DocType.adjust,
          date: todayYmd(),
          note: '新商品，原来就有的库存',
          lines: [
            NewDocLine(
              productId: id,
              qty: stock,
              unitPrice: data.purchasePrice.value,
            ),
          ],
        );
      }
      saved = await (_db.select(
        _db.products,
      )..where((p) => p.id.equals(id))).getSingle();
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    toast(context, _isNew ? '${saved!.name} 加好了' : '改好了');
    _closing = true;
    Navigator.of(context).pop(saved);
  }

  Future<void> _delete() async {
    final p = _p!;
    if (!await ask(context, '删掉「${p.name}」？', ok: '删掉') || !mounted) return;
    if (await runGuarded(context, () => _db.deleteProduct(p.id)) && mounted) {
      toast(context, '删掉了 ${p.name}');
      _closing = true;
      // 连同它的商品页一起关掉
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  Future<void> _leave() async {
    if (_closing) return;
    if (_fingerprint() != _original &&
        !await ask(context, '填的还没保存，不要了吗？', ok: '不要了', cancel: '接着填')) {
      return;
    }
    if (!mounted) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  static String? _money(String? v) =>
      parseYuan(v ?? '') == null ? '填数字，最多两位小数' : null;

  static FormFieldValidator<String> _whole({int min = 0}) => (v) {
    final s = v?.trim() ?? '';
    if (s.isEmpty) return null;
    final n = int.tryParse(s);
    return n == null || n < min ? '填不小于 $min 的整数' : null;
  };

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final decimal = [
      FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
    ];
    const money = TextInputType.numberWithOptions(decimal: true);
    const number = TextInputType.number;
    final carton = _int(_carton) ?? 1;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Paper(
        header: PageHeader(label: _isNew ? '新商品' : '改资料'),
        bottom: BottomPanel(
          child: PaperButton(
            '保存',
            key: const ValueKey('save-product'),
            main: true,
            onTap: _saving ? null : _save,
          ),
        ),
        child: Form(
          key: _form,
          // 所有输入框常驻，滚出屏幕的也会参与检查
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 6, bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FieldRow(
                  label: '名称',
                  controller: _name,
                  hint: '必填',
                  autofocus: _isNew && widget.initialName == null,
                  validator: (v) => (v ?? '').trim().isEmpty ? '名称要填' : null,
                ),
                StreamBuilder<List<Category>>(
                  stream: _categories,
                  builder: (context, snap) {
                    final cats = snap.data ?? const <Category>[];
                    final name = cats
                        .where((c) => c.id == _categoryId)
                        .map((c) => c.name)
                        .firstOrNull;
                    return _PickRow(
                      label: '分类',
                      value: name ?? '不分类',
                      onTap: () => _pickCategory(cats),
                    );
                  },
                ),
                FieldRow(
                  label: '条形码',
                  controller: _barcode,
                  keyboardType: number,
                  hint: '可以扫',
                  trailing: IconTap(
                    LineIcons.scan,
                    label: '扫条形码',
                    color: AppColors.blue,
                    onTap: () => _scanInto(_barcode),
                  ),
                ),
                FieldRow(
                  label: '规格',
                  controller: _spec,
                  hint: '如 60粒/瓶',
                  onChanged: (_) => setState(() {}),
                ),
                _PickRow(label: '单位', value: _unitName, onTap: _pickUnit),
                FieldRow(
                  label: '克重',
                  controller: _weight,
                  suffix: '克',
                  keyboardType: money,
                  inputFormatters: decimal,
                ),
                FieldRow(
                  label: '箱规',
                  controller: _carton,
                  hint: '一箱装几$_unitName',
                  suffix: '$_unitName一箱',
                  keyboardType: number,
                  inputFormatters: digits,
                  validator: _whole(min: 1),
                  onChanged: (_) => setState(() {}),
                ),
                if (carton > 1)
                  FieldRow(
                    label: '箱码',
                    controller: _cartonCode,
                    keyboardType: number,
                    hint: '箱子上的条码，没有就空着',
                    trailing: IconTap(
                      LineIcons.scan,
                      label: '扫箱码',
                      color: AppColors.blue,
                      onTap: () => _scanInto(_cartonCode),
                    ),
                  ),
                FieldRow(
                  label: '进价',
                  controller: _buy,
                  suffix: '元一$_unitName',
                  keyboardType: money,
                  inputFormatters: decimal,
                  validator: _money,
                  onChanged: (_) => setState(() {}),
                ),
                FieldRow(
                  label: '卖价',
                  controller: _sell,
                  suffix: '元一$_unitName',
                  keyboardType: money,
                  inputFormatters: decimal,
                  validator: _money,
                  onChanged: (_) => setState(() {}),
                ),
                _profit(),
                if (_isNew)
                  FieldRow(
                    label: '现在有',
                    controller: _stock,
                    hint: '没有就空着',
                    suffix: _unitName,
                    keyboardType: number,
                    inputFormatters: digits,
                    validator: _whole(),
                  ),
                FieldRow(
                  label: '少于',
                  controller: _warning,
                  hint: '不填就不提醒',
                  suffix: '$_unitName时提醒',
                  keyboardType: number,
                  inputFormatters: digits,
                  validator: _whole(),
                ),
                FieldRow(
                  label: '保质期',
                  controller: _shelfLife,
                  hint: '用来算到期日',
                  suffix: '个月',
                  keyboardType: number,
                  inputFormatters: digits,
                  validator: _whole(min: 1),
                ),
                FieldRow(label: '备注', controller: _note, maxLines: 3),
                if (!_isNew) ...[
                  LinkRow(
                    title: '还在卖',
                    side: _active ? null : '开单时不再出现，以前的记录还在',
                    sideSize: 13,
                    trailing: Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Switch(
                        value: _active,
                        onChanged: (v) => setState(() => _active = v),
                      ),
                    ),
                    onTap: () => setState(() => _active = !_active),
                  ),
                  LinkRow(
                    title: '删掉这个商品',
                    titleColor: AppColors.orange,
                    divider: false,
                    onTap: _delete,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 每个赚多少，边填边算
  Widget _profit() {
    final buy = parseYuan(_buy.text), sell = parseYuan(_sell.text);
    if (buy == null || sell == null || sell == 0 || buy == 0) {
      return const SizedBox.shrink();
    }
    final p = sell - buy;
    return Gutter(
      top: 10,
      bottom: 10,
      child: Text(
        p < 0
            ? '每$_unitName亏 ${formatYuan(-p)}'
            : '每$_unitName赚 ${formatYuan(p)}，毛利 ${(p * 100 / sell).toStringAsFixed(1)}%',
        key: const ValueKey('profit'),
        style: AppText.note.copyWith(color: p < 0 ? AppColors.orange : null),
      ),
    );
  }
}

/// 和 [FieldRow] 对齐的一行，点了去选
class _PickRow extends StatelessWidget {
  const _PickRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Tap(
        onTap: onTap,
        child: Gutter(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Row(
              children: [
                SizedBox(
                  width: FieldRow.labelWidth,
                  child: Text(label, style: AppText.note),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(value, style: AppText.body)),
                const LineIcon(LineIcons.down, size: 16, color: AppColors.grey),
              ],
            ),
          ),
        ),
      ),
      const Gutter(child: Hairline()),
    ],
  );
}
