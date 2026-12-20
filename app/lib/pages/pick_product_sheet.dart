import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/qty_editor.dart';
import 'scan_page.dart';

/// 单据里的一行草稿
class DraftLine {
  DraftLine({
    required this.product,
    required this.qty,
    required this.unitPrice,
  });

  final Product product;
  int qty;
  int unitPrice;

  int get amount => qty * unitPrice;
}

/// 开单时选商品、填数量用到的设置
class PickConfig {
  const PickConfig({required this.type, required this.stock});

  final DocType type;

  /// 当前库存 {productId: qty}
  final Map<String, int> stock;

  bool get outgoing => type == DocType.sale || type == DocType.purchaseReturn;

  /// 默认单价：销售类取售价，进货类取进价
  int defaultPrice(Product p) =>
      type == DocType.sale || type == DocType.saleReturn
      ? p.salePrice
      : p.purchasePrice;

  String get priceLabel => type == DocType.sale || type == DocType.saleReturn
      ? '单价（默认售价）'
      : '单价（默认进价）';

  Color get color => docColor(type);
}

/// 单个商品的数量编辑底部弹窗。返回 null 表示取消；qty 为 0 表示删除。
Future<DraftLine?> showLineEditor(
  BuildContext context, {
  required PickConfig config,
  required Product product,
  DraftLine? existing,
}) {
  return showModalBottomSheet<DraftLine>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.card,
    builder: (context) => Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        child: QtyEditor(
          product: product,
          initialQty: existing?.qty ?? 1,
          initialPrice: existing?.unitPrice ?? config.defaultPrice(product),
          priceLabel: config.priceLabel,
          color: config.color,
          stock: config.stock[product.id] ?? 0,
          outgoing: config.outgoing,
          confirmLabel: existing == null ? '加入单据' : '确定',
          onDelete: existing == null
              ? null
              : () => Navigator.pop(
                  context,
                  DraftLine(product: product, qty: 0, unitPrice: 0),
                ),
          onConfirm: (qty, price) => Navigator.pop(
            context,
            DraftLine(product: product, qty: qty, unitPrice: price),
          ),
        ),
      ),
    ),
  );
}

/// 选商品底部弹窗：可连续加入多个商品。[onAdd] 每加入一个调用一次。
Future<void> showPickProductSheet(
  BuildContext context, {
  required PickConfig config,
  required List<DraftLine> lines,
  required void Function(DraftLine line) onAdd,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.92,
      child: _PickProductSheet(config: config, lines: lines, onAdd: onAdd),
    ),
  );
}

class _PickProductSheet extends StatefulWidget {
  const _PickProductSheet({
    required this.config,
    required this.lines,
    required this.onAdd,
  });

  final PickConfig config;
  final List<DraftLine> lines;
  final void Function(DraftLine line) onAdd;

  @override
  State<_PickProductSheet> createState() => _PickProductSheetState();
}

class _PickProductSheetState extends State<_PickProductSheet> {
  late final AppDatabase _db = DbScope.of(context);
  late final _categories = _db.watchCategories();
  final _search = TextEditingController();
  String? _categoryId;
  String? _expandedId;
  late Stream<List<ProductWithStock>> _products = _watch();

  Stream<List<ProductWithStock>> _watch() =>
      _db.watchProducts(categoryId: _categoryId, query: _search.text);

  void _refilter() => setState(() => _products = _watch());

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  DraftLine? _lineOf(String productId) {
    for (final l in widget.lines) {
      if (l.product.id == productId) return l;
    }
    return null;
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final p = await _db.findProductByBarcode(code);
    if (!mounted) return;
    if (p == null) {
      showMessageIn(context, '没有找到条形码为 $code 的商品');
      return;
    }
    _search.text = code;
    setState(() {
      _products = _watch();
      _expandedId = p.id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.config;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '选择商品',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('完成', style: TextStyle(fontSize: 16)),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (_) => _refilter(),
                  decoration: InputDecoration(
                    hintText: '名称 / 条形码 / 规格',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: const Color(0xFFF1F4F6),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: '扫码',
                onPressed: _scan,
                icon: const Icon(Icons.qr_code_scanner),
              ),
            ],
          ),
        ),
        StreamBuilder<List<Category>>(
          stream: _categories,
          builder: (context, snap) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final (id, name) in [
                  (null, '全部'),
                  for (final c in snap.data ?? const <Category>[])
                    (c.id, c.name),
                ])
                  FilterPill(
                    label: name,
                    selected: _categoryId == id,
                    onTap: () {
                      _categoryId = id;
                      _refilter();
                    },
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: StreamBuilder<List<ProductWithStock>>(
            stream: _products,
            builder: (context, snap) {
              final list = (snap.data ?? const <ProductWithStock>[])
                  .where((p) => p.product.active)
                  .toList();
              if (snap.data == null) {
                return const Center(child: CircularProgressIndicator());
              }
              if (list.isEmpty) {
                return const EmptyHint('没有符合条件的在售商品');
              }
              return ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final p = list[i].product;
                  final stock = cfg.stock[p.id] ?? 0;
                  final existing = _lineOf(p.id);
                  if (_expandedId == p.id) {
                    return Container(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cfg.color.withValues(alpha: 0.05),
                        border: Border.all(color: cfg.color, width: 1.5),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: QtyEditor(
                        key: ValueKey(p.id),
                        product: p,
                        initialQty: existing?.qty ?? 1,
                        initialPrice:
                            existing?.unitPrice ?? cfg.defaultPrice(p),
                        priceLabel: cfg.priceLabel,
                        color: cfg.color,
                        stock: stock,
                        outgoing: cfg.outgoing,
                        confirmLabel: existing == null ? '加入单据' : '更新数量',
                        onConfirm: (qty, price) {
                          widget.onAdd(
                            DraftLine(product: p, qty: qty, unitPrice: price),
                          );
                          setState(() => _expandedId = null);
                        },
                      ),
                    );
                  }
                  return InkWell(
                    onTap: () => setState(() => _expandedId = p.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: AppColors.line),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.name,
                                  style: const TextStyle(fontSize: 16),
                                ),
                                Text(
                                  [
                                    if (p.spec != null) p.spec!,
                                    if (p.cartonQty > 1) '${p.cartonQty}个/箱',
                                  ].join(' · '),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              if (existing != null)
                                Pill(
                                  '已加 ${formatQty(existing.qty, p.cartonQty)}',
                                  color: cfg.color,
                                  bg: docSoftColor(cfg.type),
                                )
                              else
                                Text(
                                  '¥${formatYuan(cfg.defaultPrice(p))}',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontFeatures: tabular,
                                  ),
                                ),
                              Text(
                                stock <= 0
                                    ? '缺货'
                                    : '库存 ${formatQty(stock, p.cartonQty)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: stock <= 0
                                      ? AppColors.danger
                                      : AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

void showMessageIn(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
