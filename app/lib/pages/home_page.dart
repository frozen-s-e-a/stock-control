import 'package:material_ui/material_ui.dart';

import 'category_page.dart';
import 'product_list_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final items = <_Entry>[
      _Entry(
        '产品管理',
        Icons.inventory_2_outlined,
        (c) => const ProductListPage(),
      ),
      _Entry('分类管理', Icons.category_outlined, (c) => const CategoryPage()),
      const _Entry('进货单', Icons.move_to_inbox_outlined, null),
      const _Entry('销售单', Icons.outbox_outlined, null),
      const _Entry('客户', Icons.people_outline, null),
      const _Entry('盘点', Icons.fact_check_outlined, null),
      const _Entry('报表', Icons.bar_chart_outlined, null),
      const _Entry('备份恢复', Icons.backup_outlined, null),
    ];
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('进销存')),
      body: GridView.count(
        padding: const EdgeInsets.all(16),
        crossAxisCount: 3,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        children: [
          for (final e in items)
            Card(
              key: ValueKey('home-${e.title}'),
              clipBehavior: Clip.antiAlias,
              color: e.builder == null
                  ? scheme.surfaceContainerLow
                  : scheme.primaryContainer,
              child: InkWell(
                onTap: e.builder == null
                    ? () => ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(content: Text('「${e.title}」即将推出')),
                        )
                    : () =>
                          Navigator.of(context)
                              .push(MaterialPageRoute(builder: e.builder!)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      e.icon,
                      size: 36,
                      color: e.builder == null
                          ? scheme.outline
                          : scheme.onPrimaryContainer,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      e.title,
                      style: TextStyle(
                        color: e.builder == null
                            ? scheme.outline
                            : scheme.onPrimaryContainer,
                      ),
                    ),
                    if (e.builder == null)
                      Text(
                        '即将推出',
                        style: TextStyle(fontSize: 11, color: scheme.outline),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Entry {
  const _Entry(this.title, this.icon, this.builder);

  final String title;
  final IconData icon;
  final WidgetBuilder? builder;
}
