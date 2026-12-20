import 'package:material_ui/material_ui.dart';

import 'database.dart';

/// 把数据库提供给页面使用：`DbScope.of(context)`。
class DbScope extends InheritedWidget {
  const DbScope({
    super.key,
    required this.db,
    required this.reopen,
    required super.child,
  });

  final AppDatabase db;

  /// 先执行 [replace]（此时可关闭并替换数据库文件），再重新打开数据库、回到首页。
  final Future<void> Function(Future<void> Function(AppDatabase old) replace)
  reopen;

  static AppDatabase of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DbScope>()!.db;

  static DbScope scopeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DbScope>()!;

  @override
  bool updateShouldNotify(DbScope oldWidget) => db != oldWidget.db;
}
