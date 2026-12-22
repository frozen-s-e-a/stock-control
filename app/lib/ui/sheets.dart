import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../util/format.dart';
import 'kit.dart';

/// 从底下推上来的一小页
Future<T?> showPaperSheet<T>(
  BuildContext context, {
  String? title,
  required List<Widget> Function(BuildContext context) children,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 26, bottom: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Gutter(bottom: 10, child: Text(title, style: AppText.name)),
            ...children(context),
          ],
        ),
      ),
    ),
  ),
);

/// 问一句，点 [ok] 返回 true
Future<bool> ask(
  BuildContext context,
  String message, {
  String? detail,
  required String ok,
  String cancel = '不了',
}) async =>
    await showPaperSheet<bool>(
      context,
      children: (context) => [
        Gutter(child: Text(message, style: AppText.name)),
        if (detail != null)
          Gutter(
            top: 8,
            child: Text(detail, style: AppText.note.copyWith(height: 1.55)),
          ),
        Gutter(
          top: 24,
          child: Row(
            children: [
              Expanded(
                child: PaperButton(
                  cancel,
                  onTap: () => Navigator.pop(context, false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PaperButton(
                  ok,
                  main: true,
                  onTap: () => Navigator.pop(context, true),
                ),
              ),
            ],
          ),
        ),
      ],
    ) ??
    false;

/// 选项
class Choice<T> {
  const Choice(this.value, this.title, {this.side, this.warn = false});

  final T value;
  final String title;
  final String? side;

  /// 不好撤回的动作，用橙色
  final bool warn;
}

/// 从几项里选一项；[selected] 那项后面打勾
Future<T?> choose<T>(
  BuildContext context, {
  String? title,
  String? note,
  required List<Choice<T>> items,
  T? selected,
}) => showPaperSheet<T>(
  context,
  title: title,
  children: (context) => [
    if (note != null)
      Gutter(
        bottom: 6,
        child: Text(note, style: AppText.note.copyWith(height: 1.55)),
      ),
    for (final (i, c) in items.indexed)
      LinkRow(
        title: c.title,
        titleColor: c.warn ? AppColors.orange : null,
        side: c.side,
        trailing: selected != null && c.value == selected
            ? const LineIcon(LineIcons.check, color: AppColors.blue)
            : null,
        divider: i < items.length - 1,
        onTap: () => Navigator.pop(context, c.value),
      ),
  ],
);

/// 填一小段字；取消返回 null，去掉首尾空格
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? hint,
  String initial = '',
  String ok = '好',
  TextInputType? keyboardType,
  List<TextInputFormatter>? inputFormatters,

  /// 允许清空后确定（返回空字符串）
  bool allowEmpty = false,
}) => showPaperSheet<String>(
  context,
  title: title,
  children: (context) => [
    _PromptBody(
      hint: hint,
      initial: initial,
      ok: ok,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      allowEmpty: allowEmpty,
    ),
  ],
);

class _PromptBody extends StatefulWidget {
  const _PromptBody({
    required this.hint,
    required this.initial,
    required this.ok,
    required this.keyboardType,
    required this.inputFormatters,
    required this.allowEmpty,
  });

  final String? hint;
  final String initial;
  final String ok;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final bool allowEmpty;

  @override
  State<_PromptBody> createState() => _PromptBodyState();
}

class _PromptBodyState extends State<_PromptBody> {
  // 打开时全选，直接输就是换掉
  late final _c = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _c.text.trim();
    if (v.isNotEmpty || widget.allowEmpty) Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Gutter(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Center(
            child: TextField(
              controller: _c,
              autofocus: true,
              keyboardType: widget.keyboardType,
              inputFormatters: widget.inputFormatters,
              style: AppText.body.copyWith(fontSize: 22),
              decoration: InputDecoration(hintText: widget.hint),
              onSubmitted: (_) => _submit(),
            ),
          ),
        ),
      ),
      const Gutter(child: Hairline.ink()),
      Gutter(
        top: 20,
        child: PaperButton(widget.ok, main: true, onTap: _submit),
      ),
    ],
  );
}

/// 底部一句提示；[action] 是可以点的补救动作，如「撤销」
void toast(
  BuildContext context,
  String message, {
  String? action,
  VoidCallback? onAction,
}) => toastOn(
  ScaffoldMessenger.of(context),
  message,
  action: action,
  onAction: onAction,
);

void toastOn(
  ScaffoldMessengerState messenger,
  String message, {
  String? action,
  VoidCallback? onAction,
}) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: Text(message),
      duration: Duration(seconds: action == null ? 3 : 6),
      persist: false,
      action: action == null
          ? null
          : SnackBarAction(label: action, onPressed: onAction ?? () {}),
    ),
  );

/// 做一件可能不被允许的事；不行时把原因告诉用户。成功返回 true。
Future<bool> runGuarded(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } on BusinessException catch (e) {
    if (context.mounted) toast(context, e.message);
    return false;
  }
}

/// 选一天，返回 YYYY-MM-DD
Future<String?> pickDay(
  BuildContext context, {
  required String initial,
  String? help,
  int yearsBack = 10,
  int yearsAhead = 1,
}) async {
  final now = DateTime.now();
  final first = DateTime(now.year - yearsBack);
  final last = DateTime(now.year + yearsAhead, 12, 31);
  var init = parseYmd(initial);
  if (init.isBefore(first)) init = first;
  if (init.isAfter(last)) init = last;
  final d = await showDatePicker(
    context: context,
    helpText: help,
    initialDate: init,
    firstDate: first,
    lastDate: last,
  );
  return d == null ? null : ymd(d);
}

// ───────────────────────── 时间段 ─────────────────────────

/// 一段日子，含首尾
class DateSpan {
  const DateSpan(this.from, this.to);

  const DateSpan.day(String day) : from = day, to = day;

  /// [day] 所在的整个月
  factory DateSpan.month(String day) =>
      DateSpan(firstDayOfMonth(day), lastDayOfMonth(day));

  /// [day] 所在的整年
  factory DateSpan.year(String day) {
    final y = day.substring(0, 4);
    return DateSpan('$y-01-01', '$y-12-31');
  }

  final String from;
  final String to;

  bool get isDay => from == to;
  bool get isMonth => from.endsWith('-01') && to == lastDayOfMonth(from);
  bool get isYear =>
      from.endsWith('-01-01') &&
      to.endsWith('-12-31') &&
      from.substring(0, 4) == to.substring(0, 4);

  /// 「今天」「12月」「12月1日 到 12月18日」
  String label(String today) {
    if (isDay) {
      if (from == today) return '今天';
      if (from == addDays(today, -1)) return '昨天';
      return '${dayText(from, today: today)} ${weekdayOf(from)}';
    }
    if (isMonth) return monthText(monthOf(from), today: today);
    if (isYear) return '${from.substring(0, 4)}年';
    return '${dayText(from, today: today)} 到 ${dayText(to, today: today)}';
  }

  /// 往前（-1）或往后（1）挪一段：日挪日，月挪月，年挪年，其他挪同样长
  DateSpan shift(int n) {
    final f = parseYmd(from);
    if (isYear) return DateSpan.year(ymd(DateTime(f.year + n)));
    if (isMonth) return DateSpan.month(ymd(DateTime(f.year, f.month + n)));
    final len = daysBetween(from, to) + 1;
    return DateSpan(addDays(from, len * n), addDays(to, len * n));
  }

  @override
  bool operator ==(Object other) =>
      other is DateSpan && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// 选时间段
Future<DateSpan?> pickSpan(BuildContext context, DateSpan current) async {
  final today = todayYmd();
  final presets = [
    (DateSpan.day(today), '今天'),
    (DateSpan.day(addDays(today, -1)), '昨天'),
    (DateSpan(addDays(today, -6), today), '最近 7 天'),
    (DateSpan.month(today), '这个月'),
    (DateSpan.month(today).shift(-1), '上个月'),
    (DateSpan.year(today), '今年'),
  ];
  final custom = DateSpan(current.from, '');
  final picked = await choose<DateSpan>(
    context,
    title: '看哪段时间',
    selected: current,
    items: [
      for (final (s, name) in presets) Choice(s, name),
      Choice(custom, '自己选日期'),
    ],
  );
  if (picked == null) return null;
  if (picked.to.isNotEmpty) return picked;
  if (!context.mounted) return null;
  final now = DateTime.now();
  final r = await showDateRangePicker(
    context: context,
    firstDate: DateTime(now.year - 10),
    lastDate: DateTime(now.year + 1, 12, 31),
    initialDateRange: DateTimeRange(
      start: parseYmd(current.from),
      end: parseYmd(current.to),
    ),
  );
  return r == null ? null : DateSpan(ymd(r.start), ymd(r.end));
}

/// 时间段那一行：左边点开选，右边往前、往后翻
class SpanBar extends StatelessWidget {
  const SpanBar({super.key, required this.span, required this.onChanged});

  final DateSpan span;
  final ValueChanged<DateSpan> onChanged;

  @override
  Widget build(BuildContext context) {
    final g = gutterOf(context);
    final today = todayYmd();
    final next = span.shift(1);
    return Padding(
      padding: EdgeInsets.only(left: g - 12, right: g - 12),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextTap(
                span.label(today),
                size: 17,
                color: AppColors.ink,
                trailing: const LineIcon(
                  LineIcons.down,
                  size: 16,
                  color: AppColors.grey,
                ),
                onTap: () async {
                  final s = await pickSpan(context, span);
                  if (s != null) onChanged(s);
                },
              ),
            ),
          ),
          IconTap(
            LineIcons.back,
            label: '往前',
            color: AppColors.grey,
            onTap: () => onChanged(span.shift(-1)),
          ),
          IconTap(
            LineIcons.forward,
            label: '往后',
            color: next.from.compareTo(today) > 0
                ? AppColors.track
                : AppColors.grey,
            onTap: next.from.compareTo(today) > 0
                ? null
                : () => onChanged(next),
          ),
        ],
      ),
    );
  }
}
