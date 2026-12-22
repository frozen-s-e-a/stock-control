import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../ui/kit.dart';
import '../util/format.dart';
import 'order_lines.dart';
import 'product_edit_page.dart';
import 'scan_page.dart';

/// 在「加商品」里点了几箱（或几个）
class PickedProduct {
  PickedProduct(this.product, {required this.byCarton, required this.count});

  final Product product;
  final bool byCarton;
  int count;
}

/// 加商品：点一下加一箱，可以连着加好几种
class AddProductsPage extends StatefulWidget {
  const AddProductsPage({
    super.key,
    required this.book,
    this.onOrder = const {},
  });

  final PriceBook book;

  /// 单上已经有的 {商品 id: 个}
  final Map<String, int> onOrder;

  @override
  State<AddProductsPage> createState() => _AddProductsPageState();
}

class _AddProductsPageState extends State<AddProductsPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _categories = _db.watchCategories();
  final _search = TextEditingController();
  String? _categoryId;
  late Stream<List<ProductWithStock>> _products = _watch();

  /// 按点的先后排
  final _picked = <String, PickedProduct>{};

  /// 在这一页里刚新建的商品的库存
  final _freshStock = <String, int>{};
  late final Map<String, int> _rank = {
    for (final (i, id) in widget.book.frequent.indexed) id: i,
  };

  PriceBook get _book => widget.book;

  int _stockOf(Product p) => _freshStock[p.id] ?? _book.stockOf(p);

  Stream<List<ProductWithStock>> _watch() =>
      _db.watchProducts(categoryId: _categoryId, query: _search.text);

  void _refilter() => setState(() => _products = _watch());

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _add(Product p, {bool? carton, int n = 1}) {
    final now = _picked[p.id];
    if (now != null && (carton == null || carton == now.byCarton)) {
      setState(() => now.count += n);
      return;
    }
    final stock = _stockOf(p);
    final byCarton =
        carton ??
        (p.cartonQty > 1 &&
            !(_book.type.outgoing && stock > 0 && stock < p.cartonQty));
    if (now == null) {
      setState(
        () => _picked[p.id] = PickedProduct(p, byCarton: byCarton, count: n),
      );
      return;
    }
    // 先按箱点、又扫到单个的（或反过来）：统一换成个
    final pieces =
        (now.byCarton ? now.count * p.cartonQty : now.count) +
        (byCarton ? n * p.cartonQty : n);
    setState(
      () => _picked[p.id] = PickedProduct(p, byCarton: false, count: pieces),
    );
  }

  void _less(Product p) {
    final now = _picked[p.id];
    if (now == null) return;
    setState(() => now.count > 1 ? now.count-- : _picked.remove(p.id));
  }

  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    final create = await scanMany(context, (code) async {
      final hit = await _db.findByCode(code);
      if (hit == null) return ScanReply.missing(code);
      final p = hit.product;
      _add(p, carton: hit.carton && p.cartonQty > 1);
      final now = _picked[p.id]!;
      return ScanReply(
        '${p.name}，${now.count} ${now.byCarton ? '箱' : p.unitName}',
      );
    });
    if (create != null && mounted) await _create(create);
  }

  /// 没有这个商品：当场新建，建好直接加上
  Future<void> _create(String text) async {
    final isCode = RegExp(r'^\d{6,}$').hasMatch(text);
    final p = await push<Product>(
      context,
      ProductEditPage(
        initialBarcode: isCode ? text : null,
        initialName: isCode ? null : text,
        initialCategoryId: _categoryId,
      ),
    );
    if (p == null || !mounted) return;
    _freshStock[p.id] = await _db.productStock(p.id);
    if (!mounted) return;
    _search.clear();
    _add(p);
    _refilter();
  }

  void _finish() => Navigator.pop(context, _picked.values.toList());

  List<ProductWithStock> _sorted(List<ProductWithStock> list) {
    int rank(ProductWithStock p) => _rank[p.product.id] ?? 1 << 30;
    final active = [
      for (final (i, p) in list.indexed)
        if (p.product.active) (i, p),
    ];
    active.sort((a, b) {
      final c = rank(a.$2).compareTo(rank(b.$2));
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
    return [for (final (_, p) in active) p];
  }

  String get _tip {
    if (_search.text.trim().isNotEmpty) return '点一下加一箱';
    final who = _book.partnerName != null;
    if (_rank.isEmpty) return '点一下加一箱';
    return _book.type.saleSide
        ? '${who ? '这家常买的' : '常卖的'}在前面，点一下加一箱'
        : '${who ? '这家常进的' : '常进的'}在前面，点一下加一箱';
  }

  @override
  Widget build(BuildContext context) {
    final n = _picked.length;
    return PopScope(
      // 点过的都算数：按返回和按下面的按钮一样
      canPop: n == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 14),
              SearchLine(
                controller: _search,
                hint: '搜名字，或扫条码',
                onChanged: (_) => _refilter(),
                onScan: _scan,
              ),
              Expanded(
                child: StreamBuilder<List<ProductWithStock>>(
                  stream: _products,
                  builder: (context, snap) {
                    final list = snap.data == null ? null : _sorted(snap.data!);
                    if (list == null) return const SizedBox.shrink();
                    final q = _search.text.trim();
                    if (list.isEmpty) {
                      return ListView(
                        children: [
                          if (q.isEmpty) _head(),
                          EmptyNote(
                            q.isEmpty ? '这里还没有商品' : '没有「$q」',
                            action: q.isEmpty ? '新建一个' : '新建这个商品',
                            onAction: () => _create(q),
                          ),
                        ],
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: list.length + 1,
                      itemBuilder: (context, i) =>
                          i == 0 ? _head() : _row(list[i - 1].product),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: BottomPanel(
          child: PaperButton(
            n == 0 ? '返回' : '加上这 $n 种',
            key: const ValueKey('add-done'),
            main: n > 0,
            onTap: _finish,
          ),
        ),
      ),
    );
  }

  /// 提示和分类，跟着列表一起滚走
  Widget _head() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Gutter(top: 18, child: Text(_tip, style: AppText.note)),
      StreamBuilder<List<Category>>(
        stream: _categories,
        builder: (context, snap) {
          final cats = snap.data ?? const <Category>[];
          if (cats.length < 2) return const SizedBox(height: 8);
          return TextTabs<String?>(
            items: [(null, '全部'), for (final c in cats) (c.id, c.name)],
            value: _categoryId,
            onChanged: (v) {
              _categoryId = v;
              _refilter();
            },
          );
        },
      ),
    ],
  );

  Widget _row(Product p) {
    final picked = _picked[p.id];
    final stock = _stockOf(p);
    final out = stock <= 0;
    final already = widget.onOrder[p.id];
    final last = _book.lastPrices[p.id];
    final price = already != null
        ? '单上有 ${p.qty(already)}'
        : last != null
        ? '上次 ${formatYuan(last.unitPrice)}'
        : '${_book.type.saleSide ? '卖' : '进'} ${formatYuan(_book.standardPrice(p))}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tap(
          onTap: () {
            HapticFeedback.selectionClick();
            _add(p);
          },
          child: Gutter(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 73),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.strong,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '$price，${out ? '没货了' : '还有 ${p.qty(stock)}'}',
                          style: AppText.note.copyWith(
                            color: out && _book.type.outgoing
                                ? AppColors.orange
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (picked != null) ...[
                    Tooltip(
                      message: '少一${picked.byCarton ? '箱' : p.unitName}',
                      child: InkResponse(
                        radius: 22,
                        onTap: () => _less(p),
                        child: const SizedBox.square(
                          dimension: 44,
                          child: Center(child: _Minus()),
                        ),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 58),
                      child: Text(
                        '${picked.count} ${picked.byCarton ? '箱' : p.unitName}',
                        textAlign: TextAlign.right,
                        style: AppText.amount.copyWith(color: AppColors.blue),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const Gutter(child: Hairline()),
      ],
    );
  }
}

class _Minus extends StatelessWidget {
  const _Minus();

  @override
  Widget build(BuildContext context) =>
      Container(width: 12, height: 1.6, color: AppColors.grey);
}
