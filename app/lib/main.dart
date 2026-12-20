import 'package:material_ui/material_ui.dart';

import 'data/database.dart';
import 'data/db_scope.dart';
import 'pages/home_shell.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(StockControlApp(openDb: AppDatabase.new));
}

class StockControlApp extends StatefulWidget {
  const StockControlApp({super.key, required this.openDb});

  /// 打开数据库；测试时传入内存数据库
  final AppDatabase Function() openDb;

  @override
  State<StockControlApp> createState() => _StockControlAppState();
}

class _StockControlAppState extends State<StockControlApp> {
  late AppDatabase _db = widget.openDb();
  int _generation = 0;
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  Future<void> _reopen(Future<void> Function(AppDatabase old) replace) async {
    await replace(_db);
    setState(() {
      _db = widget.openDb();
      _generation++;
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _messenger.currentState?.showSnackBar(
        const SnackBar(content: Text('已从备份恢复数据')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DbScope(
      db: _db,
      reopen: _reopen,
      child: MaterialApp(
        key: ValueKey(_generation),
        scaffoldMessengerKey: _messenger,
        title: '进销存',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const HomeShell(),
      ),
    );
  }
}
