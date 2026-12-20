import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../util/format.dart';
import '../widgets/dialogs.dart';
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
        title: const Text('产品管理'),
        actions: [
          IconButton(
            tooltip: '扫码查找',
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: _scan,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEdit(),
        icon: const Icon(Icons.add),
        label: const Text('新增产品'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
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
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    for (final (id, name) in [
                      (null, '全部'),
                      for (final c in cats) (c.id, c.name),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(name),
                          selected: _categoryId == id,
                          onSelected: (_) {
                            _categoryId = id;
                            _refilter();
                          },
                        ),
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
                final list = snap.data;
                if (list == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (list.isEmpty) {
                  return Center(
                    child: Text(
                      _search.text.isEmpty && _categoryId == null
                          ? '还没有产品，点右下角「新增产品」'
                          : '没有符合条件的产品',
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) => _ProductTile(
                    item: list[i],
                    onTap: () => _openEdit(product: list[i].product),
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
    final theme = Theme.of(context);
    final details = [
      if (p.spec != null && p.spec!.isNotEmpty) p.spec!,
      if (p.weightG != null) formatWeight(p.weightG!),
      if (p.cartonQty > 1) '${p.cartonQty}个/箱',
    ].join(' · ');
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return ListTile(
      onTap: onTap,
      title: Row(
        children: [
          Flexible(child: Text(p.name, overflow: TextOverflow.ellipsis)),
          if (!p.active) ...[
            const SizedBox(width: 6),
            Text('已停用', style: muted),
          ],
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (details.isNotEmpty) Text(details),
          if (p.barcode != null) Text('条码 ${p.barcode}', style: muted),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '¥${formatYuan(p.salePrice)}',
            style: theme.textTheme.titleSmall,
          ),
          Text(
            '库存 ${formatQty(item.stockQty, p.cartonQty)}',
            style: muted?.copyWith(
              color: item.belowWarning ? theme.colorScheme.error : null,
            ),
          ),
        ],
      ),
    );
  }
}
