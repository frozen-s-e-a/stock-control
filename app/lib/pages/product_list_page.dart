import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import 'import_page.dart';
import 'product_edit_page.dart';
import 'scan_page.dart';

class ProductListPage extends StatefulWidget {
  const ProductListPage({super.key});

  @override
  State<ProductListPage> createState() => _ProductListPageState();
}

class _ProductListPageState extends State<ProductListPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _categories = _db.watchCategories();
  final _search = TextEditingController();
  String? _categoryId;

  /// 只看需补货（在售且库存为 0 或低于预警线）
  bool _lowOnly = false;
  late Stream<List<ProductWithStock>> _products = _watch();

  Stream<List<ProductWithStock>> _watch() =>
      _db.watchProducts(categoryId: _categoryId, query: _search.text);

  void _refilter() => setState(() => _products = _watch());

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _openEdit({Product? product, String? barcode}) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProductEditPage(
          product: product,
          initialBarcode: barcode,
          initialCategoryId: _categoryId,
        ),
      ),
    );
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final product = await _db.findProductByBarcode(code);
    if (!mounted) return;
    if (product != null) {
      await _openEdit(product: product);
      return;
    }
    final add = await confirm(
      context,
      '没有找到条形码为 $code 的产品，要新增吗？',
      okText: '新增',
    );
    if (add && mounted) await _openEdit(barcode: code);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('商品'),
        actions: [
          IconButton(
            tooltip: '扫码查找',
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: _scan,
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            onSelected: (v) => v == 'import'
                ? Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ImportProductsPage(),
                    ),
                  )
                : exportProducts(context),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'import', child: Text('从 Excel 导入商品')),
              PopupMenuItem(value: 'export', child: Text('导出商品资料')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'product-list-fab',
        onPressed: () => _openEdit(),
        icon: const Icon(Icons.add),
        label: const Text('新增商品'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: '搜索名称 / 条形码 / 规格',
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _search.clear();
                          _refilter();
                        },
                      ),
              ),
              onChanged: (_) => _refilter(),
            ),
          ),
          StreamBuilder<List<Category>>(
            stream: _categories,
            builder: (context, snap) {
              final cats = snap.data ?? const <Category>[];
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 10),
                child: Row(
                  children: [
                    FilterPill(
                      label: '全部',
                      selected: _categoryId == null && !_lowOnly,
                      onTap: () {
                        _categoryId = null;
                        _lowOnly = false;
                        _refilter();
                      },
                    ),
                    FilterPill(
                      label: '需补货',
                      color: AppColors.warn,
                      selected: _lowOnly,
                      onTap: () => setState(() => _lowOnly = !_lowOnly),
                    ),
                    for (final c in cats)
                      FilterPill(
                        label: c.name,
                        selected: _categoryId == c.id,
                        onTap: () {
                          _categoryId = _categoryId == c.id ? null : c.id;
                          _refilter();
                        },
                      ),
                  ],
                ),
              );
            },
          ),
          Expanded(
            child: StreamBuilder<List<ProductWithStock>>(
              stream: _products,
              builder: (context, snap) {
                final all = snap.data;
                if (all == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                final list = [
                  for (final p in all)
                    if (!_lowOnly || (p.product.active && p.needsRestock)) p,
                ];
                if (list.isEmpty) {
                  return EmptyHint(
                    _search.text.isEmpty && _categoryId == null && !_lowOnly
                        ? '还没有商品，点右下角「新增商品」\n也可以先扫码，扫不到会提示新增'
                        : _lowOnly
                        ? '没有需要补货的商品'
                        : '没有符合条件的商品',
                    icon: Icons.inventory_2_outlined,
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  itemCount: list.length,
                  itemBuilder: (context, i) => GroupItem(
                    index: i,
                    count: list.length,
                    padding: EdgeInsets.zero,
                    child: _ProductTile(
                      item: list[i],
                      onTap: () => _openEdit(product: list[i].product),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({required this.item, required this.onTap});

  final ProductWithStock item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = item.product;
    final details = [
      if (p.spec != null && p.spec!.isNotEmpty) p.spec!,
      if (p.weightG != null) formatWeight(p.weightG!),
      if (p.cartonQty > 1) '${p.cartonQty}个/箱',
    ].join('，');
    final low = p.active && item.needsRestock;
    final out = p.active && item.stockQty <= 0;
    const muted = TextStyle(fontSize: 13, color: AppColors.muted, height: 1.3);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          p.name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: p.active ? AppColors.text : AppColors.muted,
                          ),
                        ),
                      ),
                      if (!p.active) ...[
                        const SizedBox(width: 6),
                        const Pill(
                          '已停售',
                          color: AppColors.muted,
                          bg: AppColors.line,
                        ),
                      ],
                    ],
                  ),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(details, style: muted),
                  ],
                  if (p.barcode != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      p.barcode!,
                      style: muted.copyWith(fontFeatures: tabular),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '¥${formatYuan(p.salePrice)}',
                  style: numStyle(18, color: AppColors.text),
                ),
                const SizedBox(height: 5),
                if (low)
                  Pill(
                    out ? '缺货' : '剩 ${formatQty(item.stockQty, p.cartonQty)}',
                    color: out ? AppColors.danger : AppColors.warn,
                    bg: out ? AppColors.dangerSoft : AppColors.warnSoft,
                  )
                else
                  Text(
                    '库存 ${formatQty(item.stockQty, p.cartonQty)}',
                    style: muted.copyWith(fontFeatures: tabular),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
