import 'package:material_ui/material_ui.dart';

import '../data/database.dart';

/// 颜色：取自账本和送货单——账本封皮的墨绿、印泥的朱红、账页的浅灰绿。
abstract final class AppColors {
  /// 墨绿：入库、进货、主要操作
  static const primary = Color(0xFF0F5C4A);
  static const primaryInk = Color(0xFF0A3F33);
  static const primarySoft = Color(0xFFD5E8E1);

  /// 朱红：销售（收钱）
  static const sale = Color(0xFFC23B22);
  static const saleSoft = Color(0xFFF8E1DB);

  /// 琥珀：库存不足、临期等提醒
  static const warn = Color(0xFF9A5B00);
  static const warnSoft = Color(0xFFFBEACF);

  /// 错误、过期、删除
  static const danger = Color(0xFFA4161A);
  static const dangerSoft = Color(0xFFF7DCDC);

  /// 毛利、成功
  static const ok = Color(0xFF2F7A4D);
  static const okSoft = Color(0xFFDFF0E5);

  /// 账页底色
  static const bg = Color(0xFFECF0EE);
  static const card = Color(0xFFFFFFFF);
  static const line = Color(0xFFE2E8E5);
  static const border = Color(0xFFC2CCC7);
  static const text = Color(0xFF17201C);
  static const muted = Color(0xFF56635C);
}

/// 金额、数量用的数字字体；中文自动用系统字体。
const numFont = 'PlexCond';

/// 金额、数量的文字样式
TextStyle numStyle(
  double size, {
  FontWeight weight = FontWeight.w600,
  Color? color,
}) => TextStyle(
  fontFamily: numFont,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: 1.15,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// 单据类型对应的主色：出库用朱红，入库用墨绿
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
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        primary: AppColors.primary,
        secondary: AppColors.sale,
        error: AppColors.danger,
        surface: AppColors.bg,
      ).copyWith(
        surfaceContainerLowest: AppColors.card,
        surfaceContainerHighest: const Color(0xFFDDE4E0),
        outline: AppColors.border,
        outlineVariant: AppColors.line,
        onSurface: AppColors.text,
        onSurfaceVariant: AppColors.muted,
      );
  const radius = BorderRadius.all(Radius.circular(20));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    textTheme: const TextTheme(
      headlineSmall: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
      titleLarge: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
      titleMedium: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 16),
      bodyMedium: TextStyle(fontSize: 15),
      labelLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: AppColors.text,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 20,
      titleTextStyle: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: AppColors.text,
      ),
    ),
    cardTheme: const CardThemeData(
      color: AppColors.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.line, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.card,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.primary, width: 2),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      backgroundColor: AppColors.card,
      indicatorColor: AppColors.primarySoft,
      surfaceTintColor: Colors.transparent,
      indicatorShape: const StadiumBorder(),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          size: 26,
          color: s.contains(WidgetState.selected)
              ? AppColors.primaryInk
              : AppColors.muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 13,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: s.contains(WidgetState.selected)
              ? AppColors.primaryInk
              : AppColors.muted,
        ),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AppColors.primary,
      foregroundColor: Colors.white,
      elevation: 2,
      extendedTextStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        minimumSize: const Size(64, 46),
        selectedBackgroundColor: AppColors.primary,
        selectedForegroundColor: Colors.white,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: AppColors.primaryInk,
      unselectedLabelColor: AppColors.muted,
      indicatorColor: AppColors.primary,
      labelStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      unselectedLabelStyle: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w500,
      ),
      dividerColor: Colors.transparent,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppColors.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.text,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    listTileTheme: const ListTileThemeData(
      minVerticalPadding: 10,
      titleTextStyle: TextStyle(fontSize: 16, color: AppColors.text),
      subtitleTextStyle: TextStyle(fontSize: 13, color: AppColors.muted),
    ),
  );
}
