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

/// 按箱规显示数量，导出和打印用：30 个、箱规 12 → "2箱6个"
String formatQty(int qty, int cartonQty, [String unit = '个']) {
  final sign = qty < 0 ? '-' : '';
  final abs = qty.abs();
  if (cartonQty <= 1 || abs < cartonQty) return '$sign$abs$unit';
  final boxes = abs ~/ cartonQty;
  final rest = abs % cartonQty;
  return rest == 0 ? '$sign$boxes箱' : '$sign$boxes箱$rest$unit';
}

/// 界面上的数量，带空格和自己的单位：54 个、箱规 24 → "2 箱 6 瓶"
String qtyText(int qty, int cartonQty, [String unit = '个']) {
  final sign = qty < 0 ? '-' : '';
  final abs = qty.abs();
  if (cartonQty <= 1 || abs < cartonQty) return '$sign$abs $unit';
  final boxes = abs ~/ cartonQty;
  final rest = abs % cartonQty;
  return rest == 0 ? '$sign$boxes 箱' : '$sign$boxes 箱 $rest $unit';
}

const _knownUnits = '个瓶袋盒包支罐桶条卷提片块双套杯听只把本张台枚粒';

/// 从规格里猜单位："60粒/瓶" → 瓶，"2kg/袋" → 袋；猜不出返回 null
String? unitFromSpec(String? spec) {
  final m = RegExp(r'[/／每一](\S)$').firstMatch(spec?.trim() ?? '');
  final u = m?[1];
  return u != null && _knownUnits.contains(u) ? u : null;
}

/// 规格读起来顺一点："60粒/瓶" → "60粒一瓶"，"2kg/袋" → "2kg 一袋"
String specText(String spec) => spec.trim().replaceFirstMapped(
  RegExp(r'(.?)[/／]([一-龥])$'),
  (m) => '${m[1]}${RegExp('[0-9A-Za-z]').hasMatch(m[1]!) ? ' ' : ''}一${m[2]}',
);

/// 克重显示：500.0 → "500g"，2.5 → "2.5g"
String formatWeight(double g) {
  final s = g == g.roundToDouble() ? g.toInt().toString() : g.toString();
  return '${s}g';
}

// ───────────────────────── 日期 ─────────────────────────

String _two(int n) => n.toString().padLeft(2, '0');

/// DateTime → "2026-12-20"
String ymd(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// 今天 "2026-12-20"
String todayYmd() => ymd(DateTime.now());

/// "2026-12-20" → DateTime
DateTime parseYmd(String s) => DateTime.parse(s);

const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

/// "2026-12-20" → "12月20日 周日"
String formatMonthDay(String date) {
  final d = parseYmd(date);
  return '${d.month}月${d.day}日 周${_weekdays[d.weekday - 1]}';
}

/// "2026-12-20" → "2026年12月20日 周日"
String formatFullDate(String date) {
  final d = parseYmd(date);
  return '${d.year}年${formatMonthDay(date)}';
}

/// "2026-12-20" → "周日"
String weekdayOf(String date) => '周${_weekdays[parseYmd(date).weekday - 1]}';

/// 界面上的日期："12月20日"；不是今年的带上年份："2025年12月20日"
String dayText(String date, {String? today}) {
  final d = parseYmd(date);
  final thisYear = parseYmd(today ?? todayYmd()).year;
  return '${d.year == thisYear ? '' : '${d.year}年'}${d.month}月${d.day}日';
}

/// "2026-12" → "12月"；不是今年的："2025年12月"
String monthText(String month, {String? today}) {
  final y = int.parse(month.substring(0, 4));
  final m = int.parse(month.substring(5, 7));
  return y == parseYmd(today ?? todayYmd()).year ? '$m月' : '$y年$m月';
}

/// 从 [from] 到 [to] 过了几天（同一天为 0，[to] 更早为负数）
int daysBetween(String from, String to) {
  DateTime utc(String s) {
    final d = parseYmd(s);
    return DateTime.utc(d.year, d.month, d.day);
  }

  return utc(to).difference(utc(from)).inDays;
}

/// "2026-12-20" → "2026-12"
String monthOf(String date) => date.substring(0, 7);

/// 本月第一天
String firstDayOfMonth(String date) => '${monthOf(date)}-01';

/// 这个月最后一天
String lastDayOfMonth(String date) {
  final d = parseYmd(date);
  return ymd(DateTime(d.year, d.month + 1, 0));
}

/// 加减天数
String addDays(String date, int days) {
  final d = parseYmd(date);
  return ymd(DateTime(d.year, d.month, d.day + days));
}

// ───────────────────────── 金额大写 ─────────────────────────

const _digits = ['零', '壹', '贰', '叁', '肆', '伍', '陆', '柒', '捌', '玖'];
const _units = ['', '拾', '佰', '仟'];
const _sections = ['', '万', '亿', '万亿'];

/// 金额（分）转中文大写，如 197880 → "壹仟玖佰柒拾捌元捌角整"
String rmbUpper(int fen) {
  if (fen == 0) return '零元整';
  final negative = fen < 0;
  fen = fen.abs();
  final yuan = fen ~/ 100;
  final jiao = (fen % 100) ~/ 10;
  final cent = fen % 10;

  final buf = StringBuffer();
  if (yuan > 0) buf.write('${_intUpper(yuan)}元');
  if (jiao == 0 && cent == 0) {
    buf.write('整');
  } else {
    if (jiao > 0) {
      buf.write('${_digits[jiao]}角');
    } else if (yuan > 0) {
      buf.write('零');
    }
    buf.write(cent > 0 ? '${_digits[cent]}分' : '整');
  }
  return '${negative ? '负' : ''}$buf';
}

String _intUpper(int n) {
  final s = n.toString();
  final len = s.length;
  final buf = StringBuffer();
  var zeroPending = false;
  for (var i = 0; i < len; i++) {
    final d = s.codeUnitAt(i) - 48;
    final pos = len - 1 - i; // 从右数第几位（0 起）
    final isSectionEnd = pos % 4 == 0;
    final section = isSectionEnd ? _sections[pos ~/ 4] : '';
    if (d == 0) {
      zeroPending = true;
      if (isSectionEnd && pos > 0) {
        // 这一节（最多 4 位）有非零数字时，补上「万」「亿」
        final groupStart = i - 3 < 0 ? 0 : i - 3;
        if (s.substring(groupStart, i + 1).contains(RegExp('[1-9]'))) {
          buf.write(section);
        }
      }
    } else {
      if (zeroPending && buf.isNotEmpty) buf.write('零');
      zeroPending = false;
      buf
        ..write(_digits[d])
        ..write(_units[pos % 4])
        ..write(section);
    }
  }
  return buf.toString();
}

/// 金额加千分位："1978.80" → "1,978.80"
String formatYuanGrouped(int fen) {
  final s = formatYuan(fen);
  final neg = s.startsWith('-');
  final body = neg ? s.substring(1) : s;
  final dot = body.indexOf('.');
  final intPart = body.substring(0, dot);
  final buf = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(',');
    buf.write(intPart[i]);
  }
  return '${neg ? '-' : ''}$buf${body.substring(dot)}';
}

/// 整元，四舍五入，带千分位：3682040 → "36,820"
String formatWholeYuan(int fen) {
  final s = formatYuanGrouped((fen / 100).round() * 100);
  return s.substring(0, s.length - 3);
}

/// 日期加几个月，月底自动收到当月最后一天：2026-01-31 加 1 个月 → 2026-02-28
String addMonths(String date, int months) {
  final d = parseYmd(date);
  final first = DateTime(d.year, d.month + months);
  final lastDay = DateTime(first.year, first.month + 1, 0).day;
  return ymd(
    DateTime(first.year, first.month, d.day > lastDay ? lastDay : d.day),
  );
}
