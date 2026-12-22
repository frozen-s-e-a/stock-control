import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../ui/kit.dart';
import '../ui/sheets.dart';
import '../util/format.dart';
import 'product_edit_page.dart';
import 'product_page.dart';
import 'scan_page.dart';

/// 扫码查货：找到就打开商品，没有就问要不要新建
Future<void> scanLookup(BuildContext context) async {
  final db = DbScope.of(context);
  final code = await scanOnce(context);
  if (code == null || !context.mounted) return;
  final hit = await db.findByCode(code);
  if (!context.mounted) return;
  if (hit != null) {
    await push(context, ProductPage(productId: hit.product.id));
    return;
  }
  if (await ask(context, '没有这个条码的商品', detail: code, ok: '新建一个', cancel: '算了') &&
      context.mounted) {
    final p = await push<Product>(
      context,
      ProductEditPage(initialBarcode: code),
    );
    if (p != null && context.mounted) {
      await push(context, ProductPage(productId: p.id));
    }
  }
}

/// 搜商品：看库存、看价钱
class ProductSearchPage extends StatefulWidget {
  const ProductSearchPage({super.key});

  @override
  State<ProductSearchPage> createState() => _ProductSearchPageState();
}

class _ProductSearchPageState extends State<ProductSearchPage> {
  late final AppDatabase _db = DbScope.of(context);
  final _search = TextEditingController();
  late Stream<List<ProductWithStock>> _list = _db.watchProducts();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim();
    return Paper(
      header: const PageHeader(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SearchLine(
            controller: _search,
            autofocus: true,
            hint: '名字、规格、条码',
            onChanged: (v) =>
                setState(() => _list = _db.watchProducts(query: v)),
            onScan: () => scanLookup(context),
          ),
          Expanded(
            child: StreamBuilder<List<ProductWithStock>>(
              stream: _list,
              builder: (context, snap) {
                final list = snap.data;
                if (list == null) return const SizedBox.shrink();
                if (list.isEmpty) {
                  return ListView(
                    children: [
                      EmptyNote(
                        q.isEmpty ? '还没有商品' : '没有「$q」',
                        action: '新建一个',
                        onAction: () => push(
                          context,
                          ProductEditPage(
                            initialName: RegExp(r'^\d{6,}$').hasMatch(q)
                                ? null
                                : q,
                            initialBarcode: RegExp(r'^\d{6,}$').hasMatch(q)
                                ? q
                                : null,
                          ),
                        ),
                      ),
                    ],
                  );
                }
                return ListView.builder(
                  padding: EdgeInsets.only(
                    bottom: 24 + MediaQuery.viewPaddingOf(context).bottom,
                  ),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final p = list[i].product;
                    return LineItem(
                      title: p.name,
                      value: p.qty(list[i].stockQty),
                      note: p.active ? p.specLine : '不卖了',
                      side: '卖 ${formatYuan(p.salePrice)}',
                      onTap: () => push(context, ProductPage(productId: p.id)),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
