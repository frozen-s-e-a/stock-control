import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import 'doc_detail_page.dart';
import 'scan_page.dart';

/// 盘点的一行：账面数量和实盘数量
class _Entry {
  _Entry(this.product, this.system);

  final Product product;
  final int system;
  final boxes = TextEditingController();
  final pieces = TextEditingController();
  final focus = FocusNode();

  int get carton => product.cartonQty;

  /// 还没填实盘数时为 null
  int? get counted {
    if (boxes.text.trim().isEmpty && pieces.text.trim().isEmpty) return null;
    return (int.tryParse(boxes.text) ?? 0) * carton +
        (int.tryParse(pieces.text) ?? 0);
  }

  int? get diff => counted == null ? null : counted! - system;

  void dispose() {
    boxes.dispose();
    pieces.dispose();
    focus.dispose();
  }
}

/// 盘点：填实际数量，保存时按差额生成「盘点调整」单
class StocktakePage extends StatefulWidget {
  const StocktakePage({super.key});

  @override
  State<StocktakePage> createState() => _StocktakePageState();
}

class _StocktakePageState extends State<StocktakePage> {
  late final AppDatabase _db = DbScope.of(context);
  final _entries = <_Entry>[];
  final _note = TextEditingController();
  Map<String, int>? _stock;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final s = await _db.stockByProduct();
      if (mounted) setState(() => _stock = s);
    });
  }

  @override
  void dispose() {
    for (final e in _entries) {
      e.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  _Entry? _find(String productId) {
    for (final e in _entries) {
      if (e.product.id == productId) return e;
    }
    return null;
  }

  _Entry _add(Product p) {
    final existing = _find(p.id);
    if (existing != null) return existing;
    final e = _Entry(p, _stock?[p.id] ?? 0);
    setState(() => _entries.insert(0, e));
    return e;
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final p = await _db.findProductByBarcode(code);
    if (!mounted) return;
    if (p == null) {
      showMessage(context, '没有找到条形码为 $code 的商品');
      return;
    }
    final had = _find(p.id) != null;
    final e = _add(p);
    if (had) {
      // 再次扫到同一商品：实盘 +1 个
      setState(
        () => e.pieces.text = '${(int.tryParse(e.pieces.text) ?? 0) + 1}',
      );
      showMessage(context, '${p.name} 实盘 +1，共 ${e.counted} 个');
    } else {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => e.focus.requestFocus(),
      );
    }
  }

  Future<void> _pick() async {
    final p = await showModalBottomSheet<Product>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      builder: (_) => const FractionallySizedBox(
        heightFactor: 0.85,
        child: _ProductSearchSheet(),
      ),
    );
    if (p == null || !mounted) return;
    final e = _add(p);
    WidgetsBinding.instance.addPostFrameCallback((_) => e.focus.requestFocus());
  }

  Future<void> _addCategory() async {
    final cats = await _db.watchCategories().first;
    if (!mounted) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('把这个分类的在售商品全部列出来，逐个填实盘数'),
            ),
            ListTile(
              title: const Text('全部商品'),
              onTap: () => Navigator.pop(context, ''),
            ),
            for (final c in cats)
              ListTile(
                title: Text(c.name),
                onTap: () => Navigator.pop(context, c.id),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    final list = await _db
        .watchProducts(categoryId: choice.isEmpty ? null : choice)
        .first;
    if (!mounted) return;
    var added = 0;
    setState(() {
      for (final p in list) {
        if (!p.product.active || _find(p.product.id) != null) continue;
        _entries.add(_Entry(p.product, _stock?[p.product.id] ?? p.stockQty));
        added++;
      }
    });
    showMessage(context, '列出了 $added 种商品，没填实盘数的不会调整');
  }

  Future<void> _save() async {
    final changed = [
      for (final e in _entries)
        if (e.diff != null && e.diff != 0) e,
    ];
    if (changed.isEmpty) {
      showMessage(
        context,
        _entries.any((e) => e.counted != null)
            ? '实盘数和账面全部相符，不需要调整'
            : '请先填写实盘数量',
      );
      return;
    }
    final gain = changed.where((e) => e.diff! > 0).length;
    final loss = changed.length - gain;
    if (!await confirm(
      context,
      '将按差额调整 ${changed.length} 种商品的库存'
      '（盘盈 $gain 种，盘亏 $loss 种）。\n没填实盘数的商品不会调整。',
      okText: '保存盘点',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    String? id;
    final ok = await runGuarded(context, () async {
      id = await _db.createDoc(
        type: DocType.adjust,
        date: todayYmd(),
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        lines: [
          for (final e in changed)
            NewDocLine(
              productId: e.product.id,
              qty: e.diff!,
              unitPrice: e.product.purchasePrice,
            ),
        ],
      );
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok && id != null) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => DocDetailPage(docId: id!, justSaved: true),
        ),
      );
    }
  }

  Future<bool> _confirmLeave() async {
    if (!_entries.any((e) => e.counted != null)) return true;
    return confirm(context, '盘点还没保存，确定放弃吗？', okText: '放弃');
  }

  @override
  Widget build(BuildContext context) {
    final filled = _entries.where((e) => e.diff != null).toList();
    final gain = filled.where((e) => e.diff! > 0).length;
    final loss = filled.where((e) => e.diff! < 0).length;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('盘点 · ${formatMonthDay(todayYmd())}'),
          actions: [
            TextButton(onPressed: _addCategory, child: const Text('按分类列出')),
          ],
        ),
        body: _stock == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: pillButton(AppColors.primary),
                          onPressed: _scan,
                          icon: const Icon(Icons.qr_code_scanner),
                          label: const Text('扫码盘点'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: pillButton(AppColors.primary, outlined: true),
                          onPressed: _pick,
                          icon: const Icon(Icons.search),
                          label: const Text('搜索商品'),
                        ),
                      ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
                    child: Text(
                      '数一数货架上的实际数量填进去，保存时自动算出盘盈盘亏。'
                      '同一商品再扫一次实盘 +1。',
                      style: TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  ),
                  if (_entries.isEmpty)
                    const EmptyHint(
                      '还没有盘点商品\n扫码、搜索，或点右上角「按分类列出」',
                      icon: Icons.fact_check_outlined,
                    )
                  else ...[
                    GroupLabel('已列出 ${_entries.length} 种'),
                    for (final e in _entries)
                      _EntryCard(
                        entry: e,
                        onChanged: () => setState(() {}),
                        onRemove: () => setState(() {
                          _entries.remove(e);
                          e.dispose();
                        }),
                      ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _note,
                      decoration: const InputDecoration(
                        labelText: '备注（可不填）',
                        filled: true,
                        fillColor: AppColors.card,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ],
              ),
        bottomNavigationBar: BottomBar(
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '已填 ${filled.length} 种\n'),
                      TextSpan(
                        text: '盘盈 $gain',
                        style: const TextStyle(color: AppColors.primaryInk),
                      ),
                      const TextSpan(text: ' · '),
                      TextSpan(
                        text: '盘亏 $loss',
                        style: const TextStyle(color: AppColors.danger),
                      ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 14),
                ),
              ),
              SizedBox(
                width: 150,
                child: FilledButton(
                  key: const ValueKey('save-stocktake'),
                  style: pillButton(AppColors.primary),
                  onPressed: _saving ? null : _save,
                  child: const Text('保存盘点'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.onChanged,
    required this.onRemove,
  });

  final _Entry entry;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  Widget _field(TextEditingController c, String unit, {FocusNode? focus}) =>
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 60,
            child: TextField(
              controller: c,
              focusNode: focus,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textAlign: TextAlign.center,
              onChanged: (_) => onChanged(),
              style: const TextStyle(fontSize: 16, fontFeatures: tabular),
              decoration: const InputDecoration(
                isDense: true,
                hintText: '0',
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 10,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 3, right: 4),
            child: Text(unit),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final p = entry.product;
    final diff = entry.diff;
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  p.spec == null ? p.name : '${p.name}  ${p.spec}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              IconButton(
                tooltip: '移除',
                visualDensity: VisualDensity.compact,
                onPressed: onRemove,
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '账面 ${formatQty(entry.system, p.cartonQty)}',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontFeatures: tabular,
                  ),
                ),
              ),
              const Text('实盘 '),
              if (entry.carton > 1) ...[
                _field(entry.boxes, '箱', focus: entry.focus),
              ],
              _field(
                entry.pieces,
                '个',
                focus: entry.carton > 1 ? null : entry.focus,
              ),
            ],
          ),
          if (diff != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: diff == 0
                  ? const Pill('相符', color: AppColors.ok, bg: AppColors.okSoft)
                  : Pill(
                      diff > 0
                          ? '盘盈 +$diff 个 · ¥${formatYuan(diff * p.purchasePrice)}'
                          : '盘亏 $diff 个 · -¥${formatYuan(-diff * p.purchasePrice)}',
                      color: diff > 0 ? AppColors.primaryInk : AppColors.danger,
                      bg: diff > 0
                          ? AppColors.primarySoft
                          : AppColors.dangerSoft,
                    ),
            ),
        ],
      ),
    );
  }
}

/// 搜索选择一个商品
class _ProductSearchSheet extends StatefulWidget {
  const _ProductSearchSheet();

  @override
  State<_ProductSearchSheet> createState() => _ProductSearchSheetState();
}

class _ProductSearchSheetState extends State<_ProductSearchSheet> {
  late final AppDatabase _db = DbScope.of(context);
  final _q = TextEditingController();
  late Stream<List<ProductWithStock>> _list = _db.watchProducts();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: TextField(
          controller: _q,
          autofocus: true,
          onChanged: (v) => setState(() => _list = _db.watchProducts(query: v)),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: '名称 / 条形码 / 规格',
            border: OutlineInputBorder(),
          ),
        ),
      ),
      Expanded(
        child: StreamBuilder<List<ProductWithStock>>(
          stream: _list,
          builder: (context, snap) {
            final items = snap.data ?? const [];
            if (snap.hasData && items.isEmpty) {
              return const EmptyHint('没有找到商品');
            }
            return ListView(
              children: [
                for (final p in items)
                  ListTile(
                    title: Text(p.product.name),
                    subtitle: Text(
                      [
                        p.product.spec,
                        p.product.barcode,
                      ].whereType<String>().join(' · '),
                    ),
                    trailing: Text(
                      '库存 ${formatQty(p.stockQty, p.product.cartonQty)}',
                      style: const TextStyle(fontFeatures: tabular),
                    ),
                    onTap: () => Navigator.pop(context, p.product),
                  ),
              ],
            );
          },
        ),
      ),
    ],
  );
}
