import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../util/format.dart';
import 'icons.dart';
import 'theme.dart';

export '../data/product_text.dart';
export 'icons.dart';
export 'theme.dart';

// ───────────────────────── 版面 ─────────────────────────

/// 左右留白：一般 28，窄屏手机 24，平板上内容居中
double gutterOf(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  if (w > 620) return (w - 564) / 2;
  return w < 380 ? 24 : 28;
}

/// 左右按统一留白缩进
class Gutter extends StatelessWidget {
  const Gutter({super.key, required this.child, this.top = 0, this.bottom = 0});

  final Widget child;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final g = gutterOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(g, top, g, bottom),
      child: child,
    );
  }
}

/// 一页白纸：顶上一行、中间内容、底下按钮
class Paper extends StatelessWidget {
  const Paper({super.key, this.header, required this.child, this.bottom});

  final Widget? header;
  final Widget child;

  /// 固定在底部的按钮；键盘弹出时会被键盘盖住，把地方让给内容
  final Widget? bottom;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?header,
          Expanded(child: child),
        ],
      ),
    ),
    bottomNavigationBar: bottom,
  );
}

/// 页面最上面一行：返回、页名（小字）、右边的动作
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    this.label,
    this.actions = const [],
    this.onBack,
  });

  final String? label;
  final List<Widget> actions;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final g = gutterOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(g - 14, 10, g - 12, 0),
      child: Row(
        children: [
          IconTap(
            LineIcons.back,
            label: '返回',
            onTap: onBack ?? () => Navigator.maybePop(context),
          ),
          Expanded(
            child: Text(
              label ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.note,
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// 四个主页面最上面一行：26 号页名、右边的图标
class TabHeader extends StatelessWidget {
  const TabHeader(this.title, {super.key, this.actions = const []});

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final g = gutterOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(g, 10, g - 12, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(title, style: AppText.title),
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

/// 固定在底部的一块
class BottomPanel extends StatelessWidget {
  const BottomPanel({super.key, required this.child, this.aboveNav = false});

  final Widget child;

  /// 下面还有底部导航时，不用再留手势条的位置
  final bool aboveNav;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    return ColoredBox(
      color: AppColors.paper,
      child: Gutter(
        top: 12,
        bottom: aboveNav ? 14 : math.max(20, safe + 12),
        child: child,
      ),
    );
  }
}

/// 细线
class Hairline extends StatelessWidget {
  const Hairline({super.key, this.color = AppColors.line});

  /// 深色的，用在一组内容的开头
  const Hairline.ink({super.key}) : color = AppColors.ink;

  final Color color;

  @override
  Widget build(BuildContext context) => Container(height: 1, color: color);
}

// ───────────────────────── 能点的 ─────────────────────────

/// 整行可点，按下时整行变浅灰
class Tap extends StatelessWidget {
  const Tap({super.key, this.onTap, this.onLongPress, required this.child});

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(onTap: onTap, onLongPress: onLongPress, child: child),
  );
}

/// 44 × 44 的图标按钮
class IconTap extends StatelessWidget {
  const IconTap(
    this.icon, {
    super.key,
    required this.label,
    required this.onTap,
    this.color = AppColors.ink,
  });

  final LineIcons icon;

  /// 长按和读屏时说的话
  final String label;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Material(
      type: MaterialType.transparency,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox.square(
          dimension: 44,
          child: Center(child: LineIcon(icon, color: color)),
        ),
      ),
    ),
  );
}

/// 能点的一小段字，高度够手指点
class TextTap extends StatelessWidget {
  const TextTap(
    this.text, {
    super.key,
    required this.onTap,
    this.color = AppColors.blue,
    this.size = 15,
    this.weight = FontWeight.w400,
    this.trailing,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
  });

  final String text;
  final VoidCallback? onTap;
  final Color color;
  final double size;
  final FontWeight weight;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Semantics(
        button: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: padding,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.note.copyWith(
                      color: onTap == null ? AppColors.hint : color,
                      fontSize: size,
                      fontWeight: weight,
                    ),
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 6), trailing!],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// 底部的大按钮。[main] 为蓝底，一页最多一个。
class PaperButton extends StatelessWidget {
  const PaperButton(
    this.label, {
    super.key,
    required this.onTap,
    this.main = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool main;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.4 : 1,
    child: Material(
      color: main ? AppColors.blue : AppColors.soft,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        highlightColor: main
            ? const Color(0x22000000)
            : const Color(0xFFE9E9E6),
        onTap: onTap,
        child: Semantics(
          button: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            // heightFactor 让按钮只占自己的高度，不会撑满
            child: Center(
              heightFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: AppText.strong.copyWith(
                      color: main ? Colors.white : AppColors.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 一排按钮：主按钮宽一些
class ButtonRow extends StatelessWidget {
  const ButtonRow(this.buttons, {super.key});

  final List<PaperButton> buttons;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < buttons.length; i++) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(flex: buttons[i].main ? 17 : 10, child: buttons[i]),
      ],
    ],
  );
}

/// 圆形的加、减
class RoundTap extends StatelessWidget {
  const RoundTap(this.sign, {super.key, required this.label, this.onTap});

  /// − 或 +
  final String sign;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Material(
      color: AppColors.soft,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        highlightColor: const Color(0xFFE4E4E1),
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: SizedBox.square(
          dimension: 44,
          child: CustomPaint(
            painter: _SignPainter(
              plus: sign == '+',
              color: onTap == null ? AppColors.track : AppColors.ink,
            ),
          ),
        ),
      ),
    ),
  );
}

class _SignPainter extends CustomPainter {
  const _SignPainter({required this.plus, required this.color});

  final bool plus;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c.translate(-6, 0), c.translate(6, 0), p);
    if (plus) canvas.drawLine(c.translate(0, -6), c.translate(0, 6), p);
  }

  @override
  bool shouldRepaint(_SignPainter old) =>
      old.plus != plus || old.color != color;
}

/// 文字标签页：选中的是黑字，其余灰字；多了可以横着滑
class TextTabs<T> extends StatelessWidget {
  const TextTabs({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    this.trailing,
  });

  final List<(T, String)> items;
  final T value;
  final ValueChanged<T> onChanged;

  /// 靠右放的小动作，如「按金额」
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final g = gutterOf(context);
    final tabs = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.only(left: g - 10, right: 10),
      child: Row(
        children: [
          for (final (v, name) in items)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Semantics(
                selected: v == value,
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onChanged(v),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      name,
                      style: AppText.body.copyWith(
                        fontSize: 16,
                        color: v == value ? AppColors.ink : AppColors.grey,
                        fontWeight: v == value
                            ? FontWeight.w500
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return Material(
      type: MaterialType.transparency,
      child: trailing == null
          ? tabs
          : Row(
              children: [
                Expanded(child: tabs),
                Padding(
                  padding: EdgeInsets.only(right: g - 12),
                  child: trailing,
                ),
              ],
            ),
    );
  }
}

// ───────────────────────── 一行内容 ─────────────────────────

/// 两行一组：上面名称和数，下面说明和补充，底下一条细线
class LineItem extends StatelessWidget {
  const LineItem({
    super.key,
    required this.title,
    this.value,
    this.note,
    this.side,
    this.strong = true,
    this.valueColor,
    this.noteColor,
    this.sideColor,
    this.onTap,
    this.onLongPress,
    this.divider = true,
    this.noteLines = 2,
    this.expanded,
  });

  final String title;
  final String? value;
  final String? note;
  final String? side;

  /// 名称用中等粗细；列表里只有一行时用常规
  final bool strong;
  final Color? valueColor;
  final Color? noteColor;
  final Color? sideColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool divider;

  /// 说明最多几行
  final int noteLines;

  /// 展开后多出来的部分
  final Widget? expanded;

  @override
  Widget build(BuildContext context) {
    final head = Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: strong ? AppText.strong : AppText.body,
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 14),
                Text(value!, style: AppText.amount.copyWith(color: valueColor)),
              ],
            ],
          ),
          if (note != null || side != null)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      note ?? '',
                      maxLines: noteLines,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.note.copyWith(color: noteColor),
                    ),
                  ),
                  if (side != null) ...[
                    const SizedBox(width: 12),
                    Text(side!, style: AppText.note.copyWith(color: sideColor)),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tap(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Gutter(child: head),
        ),
        if (expanded != null) Gutter(child: expanded!),
        if (divider) const Gutter(child: Hairline()),
      ],
    );
  }
}

/// 只有一行的列表项：左边名称，右边一小段说明
class LinkRow extends StatelessWidget {
  const LinkRow({
    super.key,
    required this.title,
    this.side,
    this.sideColor,
    this.titleColor,
    this.trailing,
    this.onTap,
    this.divider = true,
    this.height = 60,
    this.sideSize = 15,
  });

  final String title;
  final String? side;
  final double sideSize;
  final Color? sideColor;
  final Color? titleColor;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool divider;
  final double height;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Tap(
        onTap: onTap,
        child: Gutter(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      title,
                      style: AppText.body.copyWith(color: titleColor),
                    ),
                  ),
                ),
                if (side != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * 0.56,
                      ),
                      child: Text(
                        side!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: AppText.note.copyWith(
                          color: sideColor,
                          fontSize: sideSize,
                          fontFeatures: tabular,
                        ),
                      ),
                    ),
                  ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
      if (divider) const Gutter(child: Hairline()),
    ],
  );
}

/// 灰色的标签配一个值，用在商品资料里
class KeyValue extends StatelessWidget {
  const KeyValue(this.label, this.value, {super.key, this.color, this.onTap});

  final String label;
  final String value;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    child: Gutter(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Row(
          children: [
            Text(label, style: AppText.note.copyWith(fontSize: 16)),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: AppText.body.copyWith(
                  fontSize: 16,
                  color: color,
                  fontFeatures: tabular,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ───────────────────────── 大数字 ─────────────────────────

/// 钱：整数大，小数小而灰。放不下时整体缩小，不折行。
class BigMoney extends StatelessWidget {
  const BigMoney(this.fen, {super.key, this.size = 74});

  final int fen;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = formatYuanGrouped(fen).replaceFirst('-', '−');
    final dot = s.length - 3;
    final style = AppText.big(size);
    return _BigBox(
      child: Text.rich(
        TextSpan(
          text: s.substring(0, dot),
          style: style,
          children: [
            TextSpan(
              text: s.substring(dot),
              style: style.copyWith(
                fontSize: size * 0.46,
                letterSpacing: -0.0046 * size,
                color: AppColors.grey,
              ),
            ),
          ],
        ),
        maxLines: 1,
        softWrap: false,
        textScaler: TextScaler.noScaling,
      ),
    );
  }
}

/// 个数：大数字后面跟一个 20 号的单位
class BigCount extends StatelessWidget {
  const BigCount(this.number, this.unit, {super.key, this.size = 74});

  final int number;
  final String unit;
  final double size;

  @override
  Widget build(BuildContext context) => _BigBox(
    child: Text.rich(
      TextSpan(
        text: '$number'.replaceFirst('-', '−'),
        style: AppText.big(size),
        children: [
          // 数字和单位之间空 8 像素
          TextSpan(
            text: ' ',
            style: AppText.body.copyWith(fontSize: 20, letterSpacing: 4),
          ),
          TextSpan(
            text: unit,
            style: AppText.body.copyWith(fontSize: 20, letterSpacing: 0),
          ),
        ],
      ),
      maxLines: 1,
      softWrap: false,
      textScaler: TextScaler.noScaling,
    ),
  );
}

/// 数字左边有一点空隙，往左挪 3 像素，和下面的字对齐
class _BigBox extends StatelessWidget {
  const _BigBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Transform.translate(
    offset: const Offset(-3, 0),
    child: Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(fit: BoxFit.scaleDown, child: child),
    ),
  );
}

// ───────────────────────── 一条线加一个点 ─────────────────────────

/// 一条线走到哪，点就在哪。[at] 为 0–1。
class LineAndDot extends StatelessWidget {
  const LineAndDot({
    super.key,
    required this.at,
    required this.color,
    this.radius = 3.5,
    this.ring = 2.5,
  });

  final double at;

  /// 点的颜色：橙色是要留意，黑色是正常
  final Color color;
  final double radius;
  final double ring;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(double.infinity, radius * 2),
    painter: _LineAndDotPainter(at.clamp(0.0, 1.0), color, radius, ring),
  );
}

class _LineAndDotPainter extends CustomPainter {
  const _LineAndDotPainter(this.at, this.color, this.radius, this.ring);

  final double at;
  final Color color;
  final double radius;
  final double ring;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    // 点不能超出两头
    final x = radius + (size.width - radius * 2) * at;
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width, y),
      Paint()
        ..color = AppColors.track
        ..strokeWidth = 1,
    );
    canvas.drawLine(
      Offset(0, y),
      Offset(x, y),
      Paint()
        ..color = AppColors.ink
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(
      Offset(x, y),
      radius + ring,
      Paint()..color = AppColors.paper,
    );
    canvas.drawCircle(Offset(x, y), radius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LineAndDotPainter old) =>
      old.at != at || old.color != color;
}

// ───────────────────────── 输入 ─────────────────────────

/// 页面顶上的大搜索框：下面一条黑线，右边可以扫码
class SearchLine extends StatelessWidget {
  const SearchLine({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.onScan,
    this.autofocus = false,
    this.focusNode,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback? onScan;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Gutter(
        child: Row(
          children: [
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Center(
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    autofocus: autofocus,
                    onChanged: onChanged,
                    textInputAction: TextInputAction.search,
                    style: AppText.body.copyWith(fontSize: 22),
                    decoration: InputDecoration(
                      hintText: hint,
                      hintMaxLines: 1,
                    ),
                  ),
                ),
              ),
            ),
            if (controller.text.isNotEmpty)
              IconTap(
                LineIcons.close,
                label: '清空',
                color: AppColors.grey,
                onTap: () {
                  controller.clear();
                  onChanged('');
                },
              ),
            if (onScan != null)
              Transform.translate(
                offset: const Offset(12, 0),
                child: IconTap(
                  LineIcons.scan,
                  label: '扫码',
                  color: AppColors.blue,
                  onTap: onScan,
                ),
              ),
          ],
        ),
      ),
      const Gutter(child: Hairline.ink()),
    ],
  );
}

/// 表单的一行：左边灰色的名称，右边直接填
class FieldRow extends StatelessWidget {
  const FieldRow({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.suffix,
    this.trailing,
    this.keyboardType,
    this.inputFormatters,
    this.validator,
    this.autofocus = false,
    this.maxLines = 1,
    this.onChanged,
    this.textInputAction = TextInputAction.next,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? suffix;
  final Widget? trailing;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final FormFieldValidator<String>? validator;
  final bool autofocus;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final TextInputAction textInputAction;

  static const labelWidth = 84.0;

  @override
  Widget build(BuildContext context) => FormField<String>(
    validator: validator == null ? null : (_) => validator!(controller.text),
    builder: (state) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Gutter(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Row(
              children: [
                SizedBox(
                  width: labelWidth,
                  child: Text(label, style: AppText.note),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      keyboardType: keyboardType,
                      inputFormatters: inputFormatters,
                      minLines: 1,
                      maxLines: maxLines,
                      textInputAction: maxLines > 1 ? null : textInputAction,
                      style: AppText.body.copyWith(fontFeatures: tabular),
                      onChanged: (v) {
                        if (state.hasError) state.validate();
                        onChanged?.call(v);
                      },
                      decoration: InputDecoration(hintText: hint),
                    ),
                  ),
                ),
                if (suffix != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(suffix!, style: AppText.note),
                  ),
                if (trailing != null)
                  Transform.translate(
                    offset: const Offset(12, 0),
                    child: trailing,
                  ),
              ],
            ),
          ),
        ),
        if (state.hasError)
          Gutter(
            bottom: 10,
            child: Text(
              state.errorText!,
              style: AppText.small.copyWith(color: AppColors.orange),
            ),
          ),
        Gutter(
          child: Hairline(
            color: state.hasError ? AppColors.orange : AppColors.line,
          ),
        ),
      ],
    ),
  );
}

// ───────────────────────── 其他 ─────────────────────────

/// 没内容时的一句话，可以带一个下一步
class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Gutter(
    top: 24,
    bottom: 16,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: AppText.note.copyWith(height: 1.6)),
        if (action != null)
          TextTap(
            action!,
            onTap: onAction,
            size: 17,
            weight: FontWeight.w500,
            padding: const EdgeInsets.symmetric(vertical: 8),
          ),
      ],
    ),
  );
}

/// 一组内容上面的灰色小标题
class GroupTitle extends StatelessWidget {
  const GroupTitle(this.text, {super.key, this.top = 28, this.trailing});

  final String text;
  final double top;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Gutter(
    top: top,
    bottom: 6,
    child: Row(
      children: [
        Expanded(child: Text(text, style: AppText.note)),
        ?trailing,
      ],
    ),
  );
}

/// 单据在界面上的叫法（打印出来仍用「销售单」这类正式名称）
extension DocTypeText on DocType {
  String get plain => switch (this) {
    DocType.sale => '卖货',
    DocType.purchase => '进货',
    DocType.saleReturn => '客户退货',
    DocType.purchaseReturn => '退给供应商',
    DocType.adjust => '盘点',
  };

  /// 是不是跟客户有关（否则跟供应商）
  bool get saleSide => this == DocType.sale || this == DocType.saleReturn;

  /// 库存往外走
  bool get outgoing => this == DocType.sale || this == DocType.purchaseReturn;
}

/// 页面切换
Future<T?> push<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));
