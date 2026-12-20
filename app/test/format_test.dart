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
}
