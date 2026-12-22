import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'data/database.dart';
import 'data/db_scope.dart';
import 'pages/home_shell.dart';
import 'ui/sheets.dart';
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final m = _messenger.currentState;
      if (m != null) toastOn(m, '数据恢复好了');
    });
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
        // 手机字体调大时跟着放大，最多 1.3 倍，再大一行就放不下了
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: lightBars,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: child!,
          ),
        ),
        home: const HomeShell(),
      ),
    );
  }
}
