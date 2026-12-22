import '../data/database.dart';
import '../data/docs.dart';
import '../data/drafts.dart';
import '../data/insights.dart';
import '../ui/kit.dart';
import '../util/format.dart';

/// 开单页上的一行：按箱填（可以加零头）或按个填
class OrderLine {
  OrderLine({
    required this.product,
    required this.byCarton,
    required this.count,
    this.loose = 0,
    required this.price,
    this.expiry,
    this.priceTouched = false,
  });

  /// 从总数量拆成箱和零头；[byCarton] 不传时，够一箱就按箱
  factory OrderLine.of(
    Product p,
    int qty,
    int price, {
    bool? byCarton,
    String? expiry,
    bool priceTouched = true,
  }) {
    final carton = p.cartonQty;
    final box = carton > 1 && (byCarton ?? qty >= carton);
    return OrderLine(
      product: p,
      byCarton: box,
      count: box ? qty ~/ carton : qty,
      loose: box ? qty % carton : 0,
      price: price,
      expiry: expiry,
      priceTouched: priceTouched,
    );
  }

  final Product product;

  /// true 按箱，false 按个
  bool byCarton;

  /// 几箱，或几个
  int count;

  /// 按箱时另外的零头（个）
  int loose;

  /// 单价（分）
  int price;

  /// 到期日 YYYY-MM-DD，进货和客户退货时可填
  String? expiry;

  /// 手动改过单价；没改过的，换客户时跟着换成他上次的价
  bool priceTouched;

  int get qty => byCarton ? count * product.cartonQty + loose : count;
  int get amount => qty * price;

  /// 箱和个来回换：数字不变，单位变
  void toggleUnit() {
    if (product.cartonQty <= 1) return;
    byCarton = !byCarton;
    if (count == 0) count = 1;
  }

  /// 再加 [n] 箱或 [n] 个
  void add(int n, {required bool carton}) {
    if (product.cartonQty <= 1 || carton == byCarton) {
      count += n;
    } else if (byCarton) {
      loose += n;
    } else {
      final pieces = count;
      byCarton = true;
      count = n + pieces ~/ product.cartonQty;
      loose = pieces % product.cartonQty;
    }
  }

  DraftLine toDraft() => DraftLine(
    product: product,
    qty: qty,
    unitPrice: price,
    byCarton: byCarton,
    expiryDate: expiry,
  );

  NewDocLine toDocLine() => NewDocLine(
    productId: product.id,
    qty: qty,
    unitPrice: price,
    expiryDate: expiry,
  );
}

/// 从已保存的单据拆出明细（改单、照着再开、退货用）
List<OrderLine> linesOf(DocDetail d, {bool keepExpiry = false}) => [
  for (final l in d.lines)
    OrderLine.of(
      l.product,
      l.line.qty,
      l.line.unitPrice,
      expiry: keepExpiry ? l.line.expiryDate : null,
    ),
];

/// 开单时要参考的：库存、上次成交价、最早到期、常买的
class PriceBook {
  const PriceBook({
    required this.type,
    this.stock = const {},
    this.lastPrices = const {},
    this.partnerName,
    this.earliestExpiry = const {},
    this.frequent = const [],
  });

  final DocType type;

  /// 当前库存 {商品 id: 个}
  final Map<String, int> stock;

  /// 这个客户 / 供应商上次的成交价
  final Map<String, LastPrice> lastPrices;
  final String? partnerName;

  /// 现有库存里最早的到期日
  final Map<String, String> earliestExpiry;

  /// 常买（常进）的商品 id，最常的在前
  final List<String> frequent;

  int stockOf(Product p) => stock[p.id] ?? 0;

  /// 商品资料里的价：跟客户的单用卖价，跟供应商的单用进价
  int standardPrice(Product p) => type.saleSide ? p.salePrice : p.purchasePrice;

  /// 开单默认带出的价：有上次的用上次的
  int defaultPrice(Product p) =>
      lastPrices[p.id]?.unitPrice ?? standardPrice(p);

  /// 单价旁边的提示：上次什么价、资料里什么价
  String? priceNote(Product p, int current) {
    final last = lastPrices[p.id];
    final std = standardPrice(p);
    final parts = [
      if (last != null)
        '上次 ${formatYuan(last.unitPrice)}，${dayText(last.date)}',
      if (std > 0 && std != current && std != last?.unitPrice)
        '${type.saleSide ? '卖价' : '进价'} ${formatYuan(std)}',
    ];
    return parts.isEmpty ? null : parts.join('，');
  }

  /// 往外出货时，提醒先发快到期的
  String? expiryNote(Product p) {
    final e = earliestExpiry[p.id];
    return e == null || !type.outgoing ? null : '有一批 ${dayText(e)} 到期，先发这批';
  }

  /// 不够卖时的提醒，够就返回 null
  String? shortNote(Product p, int qty) {
    if (!type.outgoing) return null;
    final s = stockOf(p);
    if (qty <= s) return null;
    return s <= 0 ? '没货了' : '只有 ${p.qty(s)}了';
  }
}
