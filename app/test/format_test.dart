import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/util/format.dart';

void main() {
  test('parseYuan 元转分', () {
    expect(parseYuan(''), 0);
    expect(parseYuan('12'), 1200);
    expect(parseYuan('12.5'), 1250);
    expect(parseYuan(' 12.05 '), 1205);
    expect(parseYuan('0.1'), 10);
    expect(parseYuan('12.'), 1200);
    expect(parseYuan('12.345'), isNull);
    expect(parseYuan('abc'), isNull);
    expect(parseYuan('-1'), isNull);
  });

  test('formatYuan 分转元', () {
    expect(formatYuan(0), '0.00');
    expect(formatYuan(1250), '12.50');
    expect(formatYuan(5), '0.05');
    expect(formatYuan(-1205), '-12.05');
  });

  test('yuanForInput 输入框显示', () {
    expect(yuanForInput(0), '');
    expect(yuanForInput(1200), '12');
    expect(yuanForInput(1250), '12.5');
    expect(yuanForInput(1205), '12.05');
  });

  test('formatQty 按箱规显示', () {
    expect(formatQty(5, 1), '5个');
    expect(formatQty(5, 12), '5个');
    expect(formatQty(24, 12), '2箱');
    expect(formatQty(30, 12), '2箱6个');
    expect(formatQty(-30, 12), '-2箱6个');
    expect(formatQty(0, 12), '0个');
  });

  test('formatWeight', () {
    expect(formatWeight(500), '500g');
    expect(formatWeight(2.5), '2.5g');
  });

  test('rmbUpper 金额大写', () {
    expect(rmbUpper(197880), '壹仟玖佰柒拾捌元捌角整');
    expect(rmbUpper(100), '壹元整');
    expect(rmbUpper(0), '零元整');
    expect(rmbUpper(50), '伍角整');
    expect(rmbUpper(5), '伍分');
    expect(rmbUpper(1005), '壹拾元零伍分');
    expect(rmbUpper(2005), '贰拾元零伍分');
    expect(rmbUpper(120000), '壹仟贰佰元整');
    expect(rmbUpper(100100), '壹仟零壹元整');
    expect(rmbUpper(1000000), '壹万元整');
    expect(rmbUpper(1010000), '壹万零壹佰元整');
    expect(rmbUpper(10010000), '壹拾万零壹佰元整');
    expect(rmbUpper(100000005), '壹佰万元零伍分');
    expect(rmbUpper(10000000100), '壹亿零壹元整');
    expect(rmbUpper(1000100000000), '壹佰亿零壹佰万元整');
    expect(rmbUpper(123456789), '壹佰贰拾叁万肆仟伍佰陆拾柒元捌角玖分');
    expect(rmbUpper(-1250), '负壹拾贰元伍角整');
  });

  test('formatYuanGrouped 千分位', () {
    expect(formatYuanGrouped(197880), '1,978.80');
    expect(formatYuanGrouped(12), '0.12');
    expect(formatYuanGrouped(123456789), '1,234,567.89');
    expect(formatYuanGrouped(-100000), '-1,000.00');
  });

  test('日期', () {
    expect(formatMonthDay('2026-12-20'), '12月20日 周日');
    expect(formatFullDate('2026-12-15'), '2026年12月15日 周二');
    expect(addDays('2026-12-31', 1), '2027-01-01');
    expect(firstDayOfMonth('2026-12-20'), '2026-12-01');
  });

  test('界面上的数量：带空格和单位', () {
    expect(qtyText(5, 1, '瓶'), '5 瓶');
    expect(qtyText(17, 12, '瓶'), '1 箱 5 瓶');
    expect(qtyText(24, 12), '2 箱');
    expect(qtyText(-13, 12), '-1 箱 1 个');
    expect(qtyText(0, 12), '0 个');
  });

  test('从规格里猜单位', () {
    expect(unitFromSpec('60粒/瓶'), '瓶');
    expect(unitFromSpec('2kg/袋 '), '袋');
    expect(unitFromSpec('24瓶/箱'), isNull);
    expect(unitFromSpec('120g'), isNull);
    expect(unitFromSpec(null), isNull);
    expect(specText('60粒/瓶'), '60粒一瓶');
    expect(specText('2kg/袋'), '2kg 一袋');
    expect(specText('500ml*12'), '500ml*12');
  });

  test('日期的说法', () {
    const today = '2026-12-21';
    expect(dayText('2026-12-01', today: today), '12月1日');
    expect(dayText('2027-01-30', today: today), '2027年1月30日');
    expect(monthText('2026-12', today: today), '12月');
    expect(monthText('2025-09', today: today), '2025年9月');
    expect(weekdayOf('2026-12-20'), '周日');
    expect(daysBetween('2026-12-21', '2027-01-30'), 40);
    expect(daysBetween('2026-12-21', '2026-12-18'), -3);
    expect(lastDayOfMonth('2028-02-10'), '2028-02-29');
    expect(addDays('2026-03-01', -1), '2026-02-28');
  });

  test('整元', () {
    expect(formatWholeYuan(3682040), '36,820');
    expect(formatWholeYuan(3682050), '36,821');
    expect(formatWholeYuan(0), '0');
    expect(formatWholeYuan(-150000), '-1,500');
  });
}
