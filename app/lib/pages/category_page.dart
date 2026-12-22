import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../ui/kit.dart';
import '../ui/sheets.dart';

/// 新建分类，返回新分类的 id；取消或重名返回 null
Future<String?> addCategory(BuildContext context) async {
  final db = DbScope.of(context);
  final name = await promptText(context, title: '新分类', hint: '如 保健品');
  if (name == null || !context.mounted) return null;
  if (!await runGuarded(context, () => db.addCategory(name))) return null;
  final all = await db.watchCategories().first;
  return all.where((c) => c.name == name).map((c) => c.id).firstOrNull;
}

/// 商品分类
class CategoryPage extends StatefulWidget {
  const CategoryPage({super.key});

  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _categories = _db.watchCategories();
  late final _counts = _db.watchCategoryProductCounts();

  Future<void> _open(Category c, int count) async {
    final v = await choose<String>(
      context,
      title: c.name,
      items: [
        const Choice('rename', '改名'),
        Choice(
          'delete',
          '删掉',
          side: count > 0 ? '里面还有 $count 种' : null,
          warn: true,
        ),
      ],
    );
    if (v == null || !mounted) return;
    if (v == 'delete') {
      await runGuarded(context, () => _db.deleteCategory(c.id));
      return;
    }
    final name = await promptText(context, title: '改分类名', initial: c.name);
    if (name == null || name == c.name || !mounted) return;
    await runGuarded(context, () => _db.renameCategory(c.id, name));
  }

  @override
  Widget build(BuildContext context) => Paper(
    header: const PageHeader(),
    child: StreamBuilder<Map<String, int>>(
      stream: _counts,
      builder: (context, countSnap) => StreamBuilder<List<Category>>(
        stream: _categories,
        builder: (context, snap) {
          final list = snap.data;
          if (list == null) return const SizedBox.shrink();
          final counts = countSnap.data ?? const {};
          return ListView(
            padding: EdgeInsets.only(
              top: 8,
              bottom: 24 + MediaQuery.viewPaddingOf(context).bottom,
            ),
            children: [
              const Gutter(
                bottom: 14,
                child: Text('商品分类', style: AppText.title),
              ),
              for (final c in list)
                LinkRow(
                  title: c.name,
                  side: '${counts[c.id] ?? 0} 种',
                  onTap: () => _open(c, counts[c.id] ?? 0),
                ),
              LinkRow(
                title: '加分类',
                titleColor: AppColors.blue,
                divider: false,
                onTap: () => addCategory(context),
              ),
            ],
          );
        },
      ),
    ),
  );
}
