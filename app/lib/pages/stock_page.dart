import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/insights.dart';
import '../ui/care_text.dart';
import '../ui/kit.dart';
import '../util/format.dart';
import 'product_edit_page.dart';
import 'product_page.dart';
import 'product_search_page.dart';

/// 库存：急的在前。每行下面的线越短，货越快没有。
class StockPage extends StatefulWidget {
  const StockPage({super.key});

  @override
  State<StockPage> createState() => _StockPageState();
}

class _StockPageState extends State<StockPage> {
  static const _restock = '!';

  late final AppDatabase _db = DbScope.of(context);
  late final _categories = _db.watchCategories();
  String _today = todayYmd();
  late Stream<List<StockOutlook>> _list = _db.watchOutlook(_today);

  /// null 全部，'!' 要补货，其余是分类 id
  String? _tab;

  @override
  Widget build(BuildContext context) {
    // 隔夜回来，天数要按新的一天算
    final t = todayYmd();
    if (t != _today) {
      _today = t;
      _list = _db.watchOutlook(t);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TabHeader(
          '库存',
          actions: [
            IconTap(
              LineIcons.plus,
              label: '新商品',
              onTap: () => push(
                context,
                ProductEditPage(
                  initialCategoryId: _tab == _restock ? null : _tab,
                ),
              ),
            ),
            IconTap(
              LineIcons.scan,
              label: '扫码查货',
              onTap: () => scanLookup(context),
            ),
            IconTap(
              LineIcons.search,
              label: '搜商品',
              onTap: () => push(context, const ProductSearchPage()),
            ),
          ],
        ),
        Expanded(
          child: StreamBuilder<List<Category>>(
            stream: _categories,
            builder: (context, cs) => StreamBuilder<List<StockOutlook>>(
              stream: _list,
              builder: (context, snap) => snap.data == null
                  ? const SizedBox.shrink()
                  : _body(cs.data ?? const [], snap.data!),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body(List<Category> cats, List<StockOutlook> all) {
    if (all.isEmpty) {
      return ListView(
        children: [
          EmptyNote(
            '还没有商品。',
            action: '录第一个',
            onAction: () => push(context, const ProductEditPage()),
          ),
        ],
      );
    }
    final used = {for (final o in all) o.product.categoryId};
    final restock = all.where((o) => o.needsRestock).length;
    final tabs = <(String?, String)>[
      (null, '全部'),
      if (restock > 0 || _tab == _restock) (_restock, '要补货 $restock'),
      for (final c in cats)
        if (used.contains(c.id)) (c.id, c.name),
    ];
    // 分类被删掉了，回到全部
    final tab = tabs.any((t) => t.$1 == _tab) ? _tab : null;
    final list = [
      for (final o in all)
        if (tab == null ||
            (tab == _restock ? o.needsRestock : o.product.categoryId == tab))
          o,
    ];
    final value = list.fold(0, (s, o) => s + o.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Gutter(
          child: Text(
            '${list.length} 种，按进价值 ${formatWholeYuan(value)}',
            key: const ValueKey('stock-sum'),
            style: AppText.note,
          ),
        ),
        const SizedBox(height: 8),
        TextTabs<String?>(
          items: tabs,
          value: tab,
          onChanged: (v) => setState(() => _tab = v),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 12),
            itemCount: list.length,
            itemBuilder: (context, i) => _StockRow(list[i]),
          ),
        ),
      ],
    );
  }
}

class _StockRow extends StatelessWidget {
  const _StockRow(this.o);

  final StockOutlook o;

  /// 线画满是 60 天
  static const _full = 60;

  @override
  Widget build(BuildContext context) {
    final p = o.product;
    final quiet = !p.active || !o.moved;
    final days = o.lineDays;
    return Tap(
      onTap: () => push(context, ProductPage(productId: p.id)),
      child: Gutter(
        top: 12,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.strong.copyWith(
                      color: quiet ? AppColors.grey : null,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Text(
                  o.qty == 0 ? '0' : p.qty(o.qty),
                  style: AppText.amount.copyWith(
                    color: quiet ? AppColors.grey : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 1),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    p.specLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.note,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  stockNote(o),
                  style: AppText.note.copyWith(
                    color: o.needsCare ? AppColors.orange : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            // 不卖了、没进过货的，只画一条灰线
            if (quiet)
              const SizedBox(
                height: 7,
                child: Center(child: Hairline(color: AppColors.track)),
              )
            else
              LineAndDot(
                at: days == null ? 1 : days / _full,
                color: o.needsCare ? AppColors.orange : AppColors.ink,
              ),
          ],
        ),
      ),
    );
  }
}
