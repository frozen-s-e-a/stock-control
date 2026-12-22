import '../util/format.dart';
import 'database.dart';

/// 商品的单位和数量写法，界面和导出都用
extension ProductText on Product {
  /// 单位：填了用填的，没填从规格里猜，猜不出是「个」
  String get unitName => unit ?? unitFromSpec(spec) ?? '个';

  /// 54 → "2 箱 6 瓶"
  String qty(int n) => qtyText(n, cartonQty, unitName);

  /// 导出和打印用，不带空格："2箱6瓶"
  String qtyTight(int n) => formatQty(n, cartonQty, unitName);

  /// 列表里名称下面那句：规格；没有就写箱规；再没有就写卖价
  String get specLine {
    final s = spec?.trim() ?? '';
    if (s.isNotEmpty) return specText(s);
    if (cartonQty > 1) return '$cartonQty$unitName一箱';
    return salePrice > 0 ? '卖 ${formatYuan(salePrice)}' : '';
  }
}
