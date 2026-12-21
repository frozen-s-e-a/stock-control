import 'package:material_ui/material_ui.dart';

import '../data/database.dart';

/// 设计稿里的颜色
abstract final class AppColors {
  static const primary = Color(0xFF1E6B8C);
  static const primaryInk = Color(0xFF0E4A63);
  static const primarySoft = Color(0xFFD9ECF4);

  /// 销售（出库）
  static const sale = Color(0xFFB8480B);
  static const saleSoft = Color(0xFFFCEBDD);

  static const danger = Color(0xFFB42318);
  static const dangerSoft = Color(0xFFFDECEA);
  static const ok = Color(0xFF1F6B45);
  static const okSoft = Color(0xFFE3F2EA);

  static const bg = Color(0xFFF3F5F7);
  static const card = Color(0xFFFFFFFF);
  static const line = Color(0xFFEEF1F3);
  static const border = Color(0xFFC9D2D9);
  static const text = Color(0xFF17212B);
  static const muted = Color(0xFF56616C);
}

/// 单据类型对应的主色：出库用橙色，入库用蓝色
Color docColor(DocType t) => switch (t) {
  DocType.sale || DocType.purchaseReturn => AppColors.sale,
  _ => AppColors.primary,
};

Color docSoftColor(DocType t) => switch (t) {
  DocType.sale || DocType.purchaseReturn => AppColors.saleSoft,
  _ => AppColors.primarySoft,
};

/// 单据类型的单字标记
String docShort(DocType t) => switch (t) {
  DocType.sale => '销',
  DocType.purchase => '进',
  DocType.saleReturn => '退',
  DocType.purchaseReturn => '退',
  DocType.adjust => '盘',
};

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    primary: AppColors.primary,
    error: AppColors.danger,
    surface: AppColors.bg,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: AppColors.text,
      titleTextStyle: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: AppColors.text,
      ),
    ),
    cardTheme: const CardThemeData(
      color: AppColors.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.line, space: 1),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      isDense: true,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.card,
      indicatorColor: AppColors.primarySoft,
      surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: s.contains(WidgetState.selected)
              ? AppColors.primaryInk
              : AppColors.muted,
        ),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AppColors.primary,
      foregroundColor: Colors.white,
    ),
  );
}
