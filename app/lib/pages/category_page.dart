import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

class CategoryPage extends StatefulWidget {
  const CategoryPage({super.key});

  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _categories = _db.watchCategories();
  late final _counts = _db.watchCategoryProductCounts();

  Future<void> _add() async {
    final name = await promptText(context, title: '新增分类', label: '分类名称');
    if (name == null || !mounted) return;
    await runGuarded(context, () => _db.addCategory(name));
  }

  Future<void> _rename(Category c) async {
    final name = await promptText(
      context,
      title: '修改分类',
      label: '分类名称',
      initial: c.name,
    );
    if (name == null || name == c.name || !mounted) return;
    await runGuarded(context, () => _db.renameCategory(c.id, name));
  }

  Future<void> _delete(Category c) async {
    final ok = await confirm(context, '删除分类「${c.name}」？');
    if (!ok || !mounted) return;
    await runGuarded(context, () => _db.deleteCategory(c.id));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('分类管理')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('新增分类'),
      ),
      body: StreamBuilder<Map<String, int>>(
        stream: _counts,
        builder: (context, countSnap) => StreamBuilder<List<Category>>(
          stream: _categories,
          builder: (context, snap) {
            final list = snap.data;
            if (list == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (list.isEmpty) {
              return const EmptyHint(
                '还没有分类，点右下角新增',
                icon: Icons.folder_outlined,
              );
            }
            final counts = countSnap.data ?? const {};
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
              itemCount: list.length,
              itemBuilder: (context, i) {
                final c = list[i];
                return GroupItem(
                  index: i,
                  count: list.length,
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    title: Text(c.name),
                    subtitle: Text('${counts[c.id] ?? 0} 个产品'),
                    onTap: () => _rename(c),
                    trailing: IconButton(
                      tooltip: '删除',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _delete(c),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
