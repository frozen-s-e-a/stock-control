import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../ui/theme.dart';

const tabular = [FontFeature.tabularFigures()];

/// 白色大圆角容器
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

/// 分组列表：每一行是独立的白色块，之间留细缝；整组上下两端是大圆角。
/// （Android 16 设置里的列表样式）
class ListGroup extends StatelessWidget {
  const ListGroup({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  final List<Widget> children;

  /// 每一行的内边距
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final n = children.length;
    return Column(
      children: [
        for (var i = 0; i < n; i++)
          GroupItem(index: i, count: n, padding: padding, child: children[i]),
      ],
    );
  }
}

/// 分组列表里的一行。长列表配合 ListView.builder 用，圆角和间隔与 [ListGroup] 一致：
/// 首行顶部、末行底部是大圆角，中间是小圆角，行与行之间留 3 像素缝。
class GroupItem extends StatelessWidget {
  const GroupItem({
    super.key,
    required this.index,
    required this.count,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  final int index;
  final int count;
  final Widget child;
  final EdgeInsetsGeometry padding;

  static const _outer = Radius.circular(22);
  static const _inner = Radius.circular(6);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: index == 0 ? 0 : 3),
      child: Material(
        color: AppColors.card,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.vertical(
          top: index == 0 ? _outer : _inner,
          bottom: index == count - 1 ? _outer : _inner,
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// 分组小标题
class GroupLabel extends StatelessWidget {
  const GroupLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 20, 0, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// 单据类型的印章：销 / 进 / 退 / 盘
class DocBadge extends StatelessWidget {
  const DocBadge(this.type, {super.key, this.size = 34});

  final DocType type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = docColor(type);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: docSoftColor(type),
        border: Border.all(color: c, width: 1.6),
        borderRadius: BorderRadius.circular(size * 0.24),
      ),
      child: Text(
        docShort(type),
        style: TextStyle(
          fontSize: size * 0.5,
          height: 1,
          fontWeight: FontWeight.w800,
          color: c,
        ),
      ),
    );
  }
}

/// 小色块标签
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, required this.color, required this.bg});

  final String text;
  final Color color;
  final Color bg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        color: color,
        fontWeight: FontWeight.w600,
        fontFeatures: tabular,
      ),
    ),
  );
}

/// 统计数字：小标签 + 大数字（放在 [StatRow] 里）
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.color = AppColors.text,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 13, color: AppColors.muted),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: numStyle(22, color: color)),
        ),
      ],
    ),
  );
}

/// 一排统计数字，放在一个白色块里，中间用竖线隔开
class StatRow extends StatelessWidget {
  const StatRow(this.tiles, {super.key});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(22),
      child: Row(
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0)
              const SizedBox(
                height: 36,
                child: VerticalDivider(width: 1, color: AppColors.line),
              ),
            Expanded(child: tiles[i]),
          ],
        ],
      ),
    ),
  );
}

/// 可选中的筛选按钮
class FilterPill extends StatelessWidget {
  const FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.color,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// 强调色（如「需补货」用琥珀色）
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppColors.primary;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: selected ? accent : AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? accent : AppColors.border),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          onTap: onTap,
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  const Icon(Icons.check, size: 16, color: Colors.white),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    color: selected ? Colors.white : (color ?? AppColors.text),
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 空列表提示
class EmptyHint extends StatelessWidget {
  const EmptyHint(this.text, {super.key, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Container(
              width: 64,
              height: 64,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: const BoxDecoration(
                color: AppColors.primarySoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: AppColors.primary),
            ),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              color: AppColors.muted,
              height: 1.6,
            ),
          ),
        ],
      ),
    ),
  );
}

/// 一行「标签 …… 值 ›」，放在 [ListGroup] 里
class LabeledRow extends StatelessWidget {
  const LabeledRow({
    super.key,
    required this.label,
    this.value,
    this.valueColor,
    this.onTap,
    this.subtitle,
    this.trailing,
    this.leading,
  });

  final String label;
  final String? value;
  final Color? valueColor;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final IconData? leading;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          if (leading != null) ...[
            Icon(leading, size: 22, color: AppColors.primary),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 16)),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (value != null)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text(
                  value!,
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    color: valueColor ?? AppColors.muted,
                    fontFeatures: tabular,
                  ),
                ),
              ),
            ),
          ?trailing,
          if (onTap != null && trailing == null)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: Icon(
                Icons.chevron_right,
                size: 22,
                color: AppColors.muted,
              ),
            ),
        ],
      ),
    ),
  );
}

/// 底部固定操作栏
class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: AppColors.card,
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      boxShadow: [
        BoxShadow(
          color: Color(0x14000000),
          blurRadius: 16,
          offset: Offset(0, -2),
        ),
      ],
    ),
    padding: EdgeInsets.fromLTRB(
      16,
      14,
      16,
      12 + MediaQuery.paddingOf(context).bottom,
    ),
    child: child,
  );
}

/// 大按钮样式：[outlined] 为描边按钮
ButtonStyle pillButton(Color color, {bool outlined = false}) {
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  const text = TextStyle(fontSize: 16, fontWeight: FontWeight.w600);
  return outlined
      ? OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color, width: 1.4),
          minimumSize: const Size.fromHeight(52),
          shape: shape,
          textStyle: text,
        )
      : FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: shape,
          textStyle: text,
        );
}
