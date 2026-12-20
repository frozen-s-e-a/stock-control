/// 金额与数量的格式化、解析。金额内部一律以「分」为单位的整数保存。
library;

final _yuanPattern = RegExp(r'^\d+(\.\d{0,2})?$');

/// 把输入的元（如 "12.5"）转成分（1250）。空字符串返回 0，格式不对返回 null。
int? parseYuan(String input) {
  final s = input.trim();
  if (s.isEmpty) return 0;
  if (!_yuanPattern.hasMatch(s)) return null;
  final parts = s.split('.');
  final yuan = int.parse(parts[0]);
  final fen = parts.length > 1 ? int.parse(parts[1].padRight(2, '0')) : 0;
  return yuan * 100 + fen;
}

/// 分 → "12.50"
String formatYuan(int fen) {
  final sign = fen < 0 ? '-' : '';
  final abs = fen.abs();
  return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

/// 分 → 输入框里显示的文本，去掉多余的 0（1250 → "12.5"，0 → ""）
String yuanForInput(int fen) {
  if (fen == 0) return '';
  final s = formatYuan(fen);
  return s.endsWith('.00')
      ? s.substring(0, s.length - 3)
      : s.endsWith('0')
      ? s.substring(0, s.length - 1)
      : s;
}

/// 按箱规显示数量：30 个、箱规 12 → "2箱6个"
String formatQty(int qty, int cartonQty) {
  final sign = qty < 0 ? '-' : '';
  final abs = qty.abs();
  if (cartonQty <= 1 || abs < cartonQty) return '$sign$abs个';
  final boxes = abs ~/ cartonQty;
  final rest = abs % cartonQty;
  return rest == 0 ? '$sign$boxes箱' : '$sign$boxes箱$rest个';
}

/// 克重显示：500.0 → "500g"，2.5 → "2.5g"
String formatWeight(double g) {
  final s = g == g.roundToDouble() ? g.toInt().toString() : g.toString();
  return '${s}g';
}
