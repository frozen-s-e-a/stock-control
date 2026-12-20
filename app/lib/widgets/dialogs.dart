import 'package:material_ui/material_ui.dart';

import '../data/database.dart';

/// 弹出输入框，返回输入的文本（已去掉首尾空格）；取消返回 null。
Future<String?> promptText(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  TextInputType? keyboardType,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) {
      void submit() {
        final v = controller.text.trim();
        if (v.isNotEmpty) Navigator.pop(context, v);
      }

      return AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: keyboardType,
          decoration: InputDecoration(labelText: label),
          onSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(onPressed: submit, child: const Text('确定')),
        ],
      );
    },
  ).whenComplete(controller.dispose);
}

/// 确认对话框
Future<bool> confirm(
  BuildContext context,
  String message, {
  String okText = '删除',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(okText),
        ),
      ],
    ),
  );
  return ok ?? false;
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// 执行数据库操作；业务规则不允许时把原因提示给用户。成功返回 true。
Future<bool> runGuarded(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } on BusinessException catch (e) {
    if (context.mounted) showMessage(context, e.message);
    return false;
  }
}
