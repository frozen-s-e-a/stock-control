import '../data/insights.dart';
import 'kit.dart';

/// 库存列表右下角那句：还够卖几天、几天到期、没货了……
String stockNote(StockOutlook o) {
  if (!o.product.active) return '不卖了';
  if (!o.moved) return '还没进过货';
  return switch (o.care) {
    Care.negative => '对不上，该盘点了',
    Care.empty => '没货了',
    Care.expired => '过期 ${-o.expiryDays!} 天了',
    Care.expiring => expiryText(o.expiryDays!),
    _ => _sellText(o),
  };
}

String _sellText(StockOutlook o) {
  final d = o.sellDays;
  if (d == null) {
    return o.care == Care.low
        ? '不到 ${o.product.stockWarning} ${o.product.unitName}了'
        : '最近没卖';
  }
  if (d == 0) return '不够卖一天';
  return d > 365 ? '够卖一年多' : '够卖 $d 天';
}

/// 「40 天到期」「今天到期」「过期 3 天了」
String expiryText(int daysLeft) => daysLeft == 0
    ? '今天到期'
    : daysLeft < 0
    ? '过期 ${-daysLeft} 天了'
    : '$daysLeft 天到期';

/// 首页「要留意」右边那句：快没货的说剩几个，更直接
String careNote(StockOutlook o) => switch (o.care) {
  Care.low || Care.soon => '剩 ${o.product.qty(o.qty)}',
  Care.negative => '账上 ${o.product.qty(o.qty)}',
  _ => stockNote(o),
};
