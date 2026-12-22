import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/data/database.dart';
import 'package:stock_control/pages/order_lines.dart';
import 'package:stock_control/pages/scan_page.dart';
import 'package:stock_control/ui/sheets.dart';

Product product({int carton = 12, String? unit}) => Product(
  id: 'p',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  deleted: false,
  name: '牙膏',
  cartonQty: carton,
  purchasePrice: 650,
  salePrice: 990,
  active: true,
  unit: unit,
);

void main() {
  test('一行：箱、零头、个之间怎么换', () {
    final l = OrderLine.of(product(), 30, 990);
    expect((l.byCarton, l.count, l.loose, l.qty), (true, 2, 6, 30));
    expect(l.amount, 30 * 990);

    // 换成按个：数字不变，单位变
    l.toggleUnit();
    expect((l.byCarton, l.count, l.qty), (false, 2, 2));
    l.toggleUnit();
    expect((l.byCarton, l.qty), (true, 30));

    // 扫单个的加一个，扫整箱的加一箱
    l.add(1, carton: false);
    l.add(1, carton: true);
    expect((l.count, l.loose, l.qty), (3, 7, 43));

    // 按个填的又扫到整箱
    final m = OrderLine.of(product(), 14, 990, byCarton: false);
    m.add(1, carton: true);
    expect((m.byCarton, m.count, m.loose, m.qty), (true, 2, 2, 26));

    // 不论箱的商品
    final n = OrderLine.of(product(carton: 1), 5, 100)..toggleUnit();
    n.add(1, carton: true);
    expect((n.byCarton, n.qty), (false, 6));
  });

  test('连着扫：一直对着同一个码只算一次，移开再扫才算下一个', () {
    final g = RepeatGuard();
    final t = DateTime(2026, 12, 21, 10);
    DateTime at(int ms) => t.add(Duration(milliseconds: ms));
    expect(g.accept('a', at(0)), isTrue);
    expect(g.accept('a', at(300)), isFalse);
    expect(g.accept('a', at(900)), isFalse);
    expect(g.accept('a', at(1800)), isFalse);
    expect(g.accept('a', at(3100)), isTrue);
    expect(g.accept('b', at(3200)), isTrue);
    expect(g.accept('a', at(3300)), isTrue);
  });

  test('时间段：怎么叫、往前往后翻', () {
    const today = '2026-12-21';
    expect(const DateSpan.day(today).label(today), '今天');
    expect(const DateSpan.day('2026-12-20').label(today), '昨天');
    expect(const DateSpan.day('2026-12-18').label(today), '12月18日 周五');
    final m = DateSpan.month(today);
    expect((m.from, m.to, m.label(today)), ('2026-12-01', '2026-12-31', '12月'));
    expect(m.shift(-1).label(today), '11月');
    expect(m.shift(1).label(today), '2027年1月');
    expect(DateSpan.month('2026-03-31').shift(-1).to, '2026-02-28');
    expect(DateSpan.year(today).label(today), '2026年');
    expect(DateSpan.year(today).shift(-1).from, '2025-01-01');
    const week = DateSpan('2026-12-15', '2026-12-21');
    expect(week.label(today), '12月15日 到 12月21日');
    expect(week.shift(-1), const DateSpan('2026-12-08', '2026-12-14'));
  });
}
