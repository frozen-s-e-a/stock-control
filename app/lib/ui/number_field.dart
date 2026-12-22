import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'kit.dart';

/// 填数字的小框：点一下就全选，直接输新的
class NumberField extends StatefulWidget {
  const NumberField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.style,
    this.hint,
    this.decimal = false,
    this.underline = false,
    this.autofocus = false,
    this.textInputAction = TextInputAction.done,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;
  final TextStyle? style;
  final String? hint;

  /// 允许小数（金额）
  final bool decimal;

  /// 下面加一条细线，看得出能填
  final bool underline;
  final bool autofocus;
  final TextInputAction textInputAction;
  final VoidCallback? onSubmitted;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focus.addListener(_selectAll);
  }

  @override
  void dispose() {
    _focus.removeListener(_selectAll);
    _own?.dispose();
    super.dispose();
  }

  void _selectAll() {
    if (!_focus.hasFocus) return;
    // 等点击把光标放好以后再全选，不然会被点击盖掉
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focus.hasFocus) return;
      widget.controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.controller.text.length,
      );
    });
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    focusNode: _focus,
    autofocus: widget.autofocus,
    textAlign: TextAlign.center,
    keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
    textInputAction: widget.textInputAction,
    onSubmitted: widget.onSubmitted == null
        ? null
        : (_) => widget.onSubmitted!(),
    inputFormatters: [
      widget.decimal
          ? FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))
          : FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(widget.decimal ? 10 : 6),
    ],
    onChanged: widget.onChanged,
    scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 90),
    style: widget.style ?? AppText.body.copyWith(fontFeatures: tabular),
    decoration: InputDecoration(
      hintText: widget.hint,
      contentPadding: const EdgeInsets.symmetric(vertical: 5),
      enabledBorder: widget.underline
          ? const UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.track),
            )
          : InputBorder.none,
      focusedBorder: widget.underline
          ? const UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.blue),
            )
          : InputBorder.none,
    ),
  );
}
