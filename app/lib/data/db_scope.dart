import 'package:material_ui/material_ui.dart';

import 'database.dart';

/// 把数据库提供给页面使用：`DbScope.of(context)`。
class DbScope extends InheritedWidget {
  const DbScope({super.key, required this.db, required super.child});

  final AppDatabase db;

  static AppDatabase of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DbScope>()!.db;

  @override
  bool updateShouldNotify(DbScope oldWidget) => db != oldWidget.db;
}
