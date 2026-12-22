import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 黑白灰之外只有两个颜色：
/// 蓝 = 主要的动作、能点的字、今天；橙 = 要留意的。
abstract final class AppColors {
  static const blue = Color(0xFF1E6B8C);
  static const orange = Color(0xFFB8480B);

  static const ink = Color(0xFF1A1A1A);
  static const grey = Color(0xFF6B6B6B);

  /// 输入框里的提示字
  static const hint = Color(0xFF767676);

  /// 行与行之间的细线
  static const line = Color(0xFFE8E8E5);

  /// 「一条线加一个点」里没走到的那一段
  static const track = Color(0xFFDDDDD9);

  /// 次要按钮的底色、按下时的底色
  static const soft = Color(0xFFF4F4F2);
  static const paper = Color(0xFFFFFFFF);
}

/// 数字每个一样宽，上下行的小数点对得齐
const tabular = [FontFeature.tabularFigures()];

/// 字号只有这几档：大数字、26 页名、20 名称、17 正文、15 说明、13 小字
abstract final class AppText {
  static const _even = TextLeadingDistribution.even;

  static const body = TextStyle(
    fontSize: 17,
    height: 1.4,
    leadingDistribution: _even,
    fontWeight: FontWeight.w400,
    color: AppColors.ink,
  );
  static const strong = TextStyle(
    fontSize: 17,
    height: 1.4,
    leadingDistribution: _even,
    fontWeight: FontWeight.w500,
    color: AppColors.ink,
  );
  static const note = TextStyle(
    fontSize: 15,
    height: 1.4,
    leadingDistribution: _even,
    fontWeight: FontWeight.w400,
    color: AppColors.grey,
  );
  static const small = TextStyle(
    fontSize: 13,
    height: 1.4,
    leadingDistribution: _even,
    fontWeight: FontWeight.w400,
    color: AppColors.grey,
  );
  static const title = TextStyle(
    fontSize: 26,
    height: 1.3,
    leadingDistribution: _even,
    fontWeight: FontWeight.w500,
    color: AppColors.ink,
  );
  static const name = TextStyle(
    fontSize: 20,
    height: 1.35,
    leadingDistribution: _even,
    fontWeight: FontWeight.w500,
    color: AppColors.ink,
  );
  static const amount = TextStyle(
    fontSize: 18,
    height: 1.4,
    leadingDistribution: _even,
    fontWeight: FontWeight.w500,
    color: AppColors.ink,
    fontFeatures: tabular,
  );

  /// 大数字：细、紧
  static TextStyle big(double size) => TextStyle(
    fontSize: size,
    height: 1,
    leadingDistribution: _even,
    fontWeight: FontWeight.w300,
    letterSpacing: -0.03 * size,
    color: AppColors.ink,
  );
}

const lightBars = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: AppColors.paper,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarDividerColor: Colors.transparent,
);

ThemeData buildTheme() {
  const pale = Color(0xFFE4EEF2);
  const scheme = ColorScheme.light(
    primary: AppColors.blue,
    primaryContainer: pale,
    onPrimaryContainer: AppColors.blue,
    secondary: AppColors.blue,
    onSecondary: Colors.white,
    secondaryContainer: pale,
    onSecondaryContainer: AppColors.ink,
    tertiary: AppColors.blue,
    error: AppColors.orange,
    onSurface: AppColors.ink,
    onSurfaceVariant: AppColors.grey,
    outline: AppColors.track,
    outlineVariant: AppColors.line,
    surfaceTint: Colors.transparent,
  );
  const sheetShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  );
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Figtree',
    fontFamilyFallback: const ['sans-serif'],
    scaffoldBackgroundColor: AppColors.paper,
    canvasColor: AppColors.paper,
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: AppColors.soft,
    hoverColor: AppColors.soft,
    focusColor: AppColors.soft,
    dividerTheme: const DividerThemeData(
      color: AppColors.line,
      space: 1,
      thickness: 1,
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: AppColors.blue,
      selectionColor: Color(0x331E6B8C),
      selectionHandleColor: AppColors.blue,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: InputBorder.none,
      isDense: true,
      contentPadding: EdgeInsets.zero,
      hintStyle: TextStyle(color: AppColors.hint),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.paper,
      modalBackgroundColor: AppColors.paper,
      surfaceTintColor: Colors.transparent,
      shape: sheetShape,
      clipBehavior: Clip.antiAlias,
      showDragHandle: false,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      contentTextStyle: AppText.note.copyWith(color: Colors.white),
      actionTextColor: const Color(0xFFA9D3E6),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: AppColors.paper,
      surfaceTintColor: Colors.transparent,
      rangePickerBackgroundColor: AppColors.paper,
      rangePickerSurfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      headerHelpStyle: AppText.note,
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.blue,
        textStyle: AppText.strong,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? AppColors.blue : AppColors.track,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.ink,
      linearTrackColor: AppColors.line,
      linearMinHeight: 1.5,
    ),
  );
}
