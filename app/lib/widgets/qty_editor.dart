import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import 'common.dart';

/// 按「箱 + 个」输入数量、填单价，显示金额和库存提示。
class QtyEditor extends StatefulWidget {
  const QtyEditor({
    super.key,
    required this.product,
    required this.initialQty,
    required this.initialPrice,
    required this.priceLabel,
    required this.color,
    required this.confirmLabel,
    required this.onConfirm,
    this.stock,
    this.outgoing = false,
    this.onDelete,
    this.askExpiry = false,
    this.initialExpiry,
    this.priceHint,
    this.stockNote,
  });

  final Product product;
  final int initialQty;
  final int initialPrice;

  /// 「单价（默认售价）」等
  final String priceLabel;
  final Color color;
  final String confirmLabel;
  final void Function(int qty, int unitPrice, String? expiry) onConfirm;

  /// 当前库存（个），用于提示
  final int? stock;

  /// 是否出库（销售、进货退货）：出库时提示库存不足
  final bool outgoing;
  final VoidCallback? onDelete;

  /// 是否填到期日（进货、销售退货）
  final bool askExpiry;
  final String? initialExpiry;

  /// 单价下面的提示，如「上次给张记 ¥28.00（12-15）」
  final String? priceHint;

  /// 库存补充说明，如「最早 2027-03-01 到期」
  final String? stockNote;

  @override
  State<QtyEditor> createState() => _QtyEditorState();
}

class _QtyEditorState extends State<QtyEditor> {
  late final int _carton = widget.product.cartonQty;
  late final _boxes = TextEditingController(
    text: _carton > 1 ? '${widget.initialQty ~/ _carton}' : '0',
  );
  late final _pieces = TextEditingController(
    text: '${_carton > 1 ? widget.initialQty % _carton : widget.initialQty}',
  );
  late final _price = TextEditingController(
    text: formatYuan(widget.initialPrice),
  );

  int get _qty =>
      (int.tryParse(_boxes.text) ?? 0) * (_carton > 1 ? _carton : 0) +
      (int.tryParse(_pieces.text) ?? 0);

  int? get _unitPrice => parseYuan(_price.text);

  late String? _expiry = widget.initialExpiry;

  Future<void> _pickExpiry({required bool byProduction}) async {
    final months = widget.product.shelfLifeMonths;
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      helpText: byProduction ? '选择生产日期' : '选择到期日',
      initialDate: byProduction
          ? now
          : (_expiry != null ? parseYmd(_expiry!) : now),
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 20),
    );
    if (d == null) return;
    setState(() {
      _expiry = byProduction && months != null
          ? addMonths(ymd(d), months)
          : ymd(d);
    });
  }

  Widget _expiryRow() {
    final months = widget.product.shelfLifeMonths;
    final left = _expiry == null
        ? null
        : parseYmd(_expiry!).difference(DateTime.now()).inDays;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.event_outlined, size: 18, color: AppColors.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _expiry == null
                  ? '到期：未填'
                  : '到期 $_expiry${left != null && left < 0 ? '（已过期）' : ''}',
              style: TextStyle(
                fontSize: 14,
                color: _expiry == null
                    ? AppColors.muted
                    : (left != null && left < 0
                          ? AppColors.danger
                          : AppColors.text),
                fontFeatures: tabular,
              ),
            ),
          ),
          if (months != null)
            TextButton(
              onPressed: () => _pickExpiry(byProduction: true),
              child: const Text('生产日期'),
            ),
          TextButton(
            onPressed: () => _pickExpiry(byProduction: false),
            child: const Text('到期日'),
          ),
          if (_expiry != null)
            IconButton(
              tooltip: '清除到期日',
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => _expiry = null),
              icon: const Icon(Icons.close, size: 18),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _boxes.dispose();
    _pieces.dispose();
    _price.dispose();
    super.dispose();
  }

  void _step(TextEditingController c, int delta) {
    final v = (int.tryParse(c.text) ?? 0) + delta;
    setState(() => c.text = '${v < 0 ? 0 : v}');
  }

  Widget _stepper(String label, TextEditingController c, String unit) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
      const SizedBox(height: 4),
      Container(
        height: 46,
        decoration: BoxDecoration(
          color: AppColors.card,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: '减一$unit',
              onPressed: () => _step(c, -1),
              icon: const Icon(Icons.remove),
            ),
            Expanded(
              child: TextField(
                controller: c,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabular,
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            IconButton(
              tooltip: '加一$unit',
              onPressed: () => _step(c, 1),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final qty = _qty;
    final price = _unitPrice;
    final stock = widget.stock;
    final after = stock == null
        ? null
        : (widget.outgoing ? stock - qty : stock + qty);
    String? hint;
    var hintColor = AppColors.muted;
    if (stock != null && widget.outgoing && qty > stock) {
      hint = '库存只有 ${formatQty(stock, _carton)}，超出 ${qty - stock} 个';
      hintColor = AppColors.danger;
    } else if (after != null && qty > 0) {
      hint = '开单后库存 ${formatQty(after, _carton)}';
      if (p.stockWarning != null && after < p.stockWarning!) {
        hint = '$hint，低于预警 ${p.stockWarning} 个';
        hintColor = AppColors.danger;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    [
                      if (p.spec != null) p.spec!,
                      if (p.weightG != null) formatWeight(p.weightG!),
                      if (_carton > 1) '$_carton个/箱',
                    ].join(' · '),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            if (stock != null)
              Pill(
                '库存 ${formatQty(stock, _carton)}',
                color: stock > 0 ? AppColors.ok : AppColors.danger,
                bg: stock > 0 ? AppColors.okSoft : AppColors.dangerSoft,
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            if (_carton > 1) ...[
              Expanded(child: _stepper('箱', _boxes, '箱')),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: _stepper(_carton > 1 ? '零散（个）' : '数量（个）', _pieces, '个'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: 17, fontFeatures: tabular),
                decoration: InputDecoration(
                  labelText: widget.priceLabel,
                  prefixText: '¥ ',
                  errorText: price == null ? '金额格式不对' : null,
                  filled: true,
                  fillColor: AppColors.card,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '共 $qty 个',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.muted,
                      fontFeatures: tabular,
                    ),
                  ),
                  FittedBox(
                    child: Text(
                      '¥${formatYuanGrouped(qty * (price ?? 0))}',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: widget.color,
                        fontFeatures: tabular,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (widget.priceHint != null) ...[
          const SizedBox(height: 6),
          Text(
            widget.priceHint!,
            style: const TextStyle(fontSize: 12, color: AppColors.primaryInk),
          ),
        ],
        if (widget.askExpiry) ...[
          const SizedBox(height: 10),
          _expiryRow(),
          if (widget.product.shelfLifeMonths != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Text(
                '保质期 ${widget.product.shelfLifeMonths} 个月，选生产日期自动算到期日；可不填',
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ),
        ],
        if (hint != null) ...[
          const SizedBox(height: 8),
          Text(hint, style: TextStyle(fontSize: 12, color: hintColor)),
        ],
        if (widget.stockNote != null) ...[
          const SizedBox(height: 4),
          Text(
            widget.stockNote!,
            style: const TextStyle(fontSize: 12, color: AppColors.sale),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            if (widget.onDelete != null) ...[
              Expanded(
                child: OutlinedButton(
                  onPressed: widget.onDelete,
                  style: pillButton(AppColors.danger, outlined: true),
                  child: const Text('删除'),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: qty > 0 && price != null
                    ? () => widget.onConfirm(
                        qty,
                        price,
                        widget.askExpiry ? _expiry : null,
                      )
                    : null,
                style: pillButton(widget.color),
                child: Text(widget.confirmLabel),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
